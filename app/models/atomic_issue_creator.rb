# frozen_string_literal: true

# 全部取り消しの一括作成。1 つの取引の中で、依頼番号の行を書き、行を並びの順に行ごとのセーブポイントの中で作る。
# 1 行でも作れなければ取引ごと巻き戻し（依頼番号の行も消える）、全部作れたら結果を書いて確定する。
# 保存の後のフック（controller_issues_new_after_save）は確定の後に行の順に呼ぶ（巻き戻したチケットの通知を出さない）
class AtomicIssueCreator
  MAX_ROWS = 100
  MAX_KEY_LENGTH = 64
  # 同じ依頼番号の 1 回目の終わりを待つ上限（アプリの読み取りの時間切れより短くする）
  LOCK_WAIT_SECONDS = 60

  # 値を比べて、送った値と違えば誤りにする項目（当てられないときも本体は黙って既定に替えるため）
  COMPARED_FIELDS = %w[tracker_id status_id parent_issue_id].freeze
  # 当てられない項目の数え方から外すもの（プロジェクトは組み立てで解決し、トラッカーとステータスは値で比べる）
  NOT_COUNTED_FIELDS = %w[project_id tracker_id status_id custom_field_values custom_fields].freeze

  MSG_ROLLED_BACK = 'Rolled back because another row failed'
  MSG_MISSING = 'The created issue was deleted or is not visible'
  MSG_ROLLED_BACK_BY_HOOK = 'The row was rolled back before it was saved'

  # 同じ依頼番号の依頼がまだ処理中（待ちの上限を超えた）
  class BusyError < StandardError; end
  # 同じ依頼番号の行がもうある（依頼番号の行を書いたときだけ出す。確定の後の処理の重複の誤りと取り違えないため）
  class DuplicateRequest < StandardError; end

  # status：:done（確定した・全部取り消した・前の結果を返した）／:busy（409）／:retryable（503）
  Outcome = Struct.new(:status, :request_id, :committed, :replayed, :results, keyword_init: true)

  # 依頼そのものの確かめ。誤りなら英語の文、正しければ行の配列（{ index:, key:, parent_key:, issue: }）を返す
  def self.parse_request(request_id, operations)
    unless request_id.is_a?(String) && BulkWriteRequest::REQUEST_ID_FORMAT.match?(request_id)
      return "request_id must be 1 to 64 characters of letters, digits, '_' or '-'"
    end
    return "operations can have at most #{MAX_ROWS} items" if operations.size > MAX_ROWS

    keys = {}
    rows = []
    operations.each_with_index do |op_hash, index|
      return "operations[#{index}]: atomic requests accept only the create op" unless op_hash['op'] == 'create'

      key = op_hash['key'].to_s
      return "operations[#{index}]: key is required" if key.empty?
      return "operations[#{index}]: key must be at most #{MAX_KEY_LENGTH} characters" if key.length > MAX_KEY_LENGTH
      return "operations[#{index}]: key is duplicated: #{key}" if keys.key?(key)

      issue = op_hash['issue'] || {}
      issue = issue.to_unsafe_hash if issue.respond_to?(:to_unsafe_hash)
      return "operations[#{index}]: issue must be an object" unless issue.is_a?(Hash)

      issue = issue.stringify_keys
      parent_key = op_hash['parent_key'].presence&.to_s
      if parent_key
        return "operations[#{index}]: parent_key and issue.parent_issue_id cannot be used together" if issue['parent_issue_id'].present?
        return "operations[#{index}]: parent_key must refer to an earlier row: #{parent_key}" unless keys.key?(parent_key)
      end

      keys[key] = true
      rows << { index: index, key: key, parent_key: parent_key, issue: issue }
    end
    rows
  end

  # 確定した結果を、チケットを今の中身で読み直して返す（同じ依頼番号の 2 回目・結果の問い合わせ）。
  # 見えない・消えたチケットの行は missing にする
  def self.replay(user, request)
    rows = request.result_rows
    issues = Issue.visible(user).where(id: rows.map { |r| r['issue_id'] }).index_by(&:id)
    results = rows.map do |row|
      result = { index: row['index'], op: row['op'] || 'create', key: row['key'] }
      issue = issues[row['issue_id']]
      if issue
        result.merge(success: true, issue: issue)
      else
        result.merge(success: false, reason: 'missing', errors: [MSG_MISSING])
      end
    end
    Outcome.new(status: :done, request_id: request.request_id, committed: true, replayed: true, results: results)
  end

  # hook：保存の前後のフックを呼ぶもの（コントローラーの call_hook。->(name, context) {}）
  def initialize(user, request_id, rows, hook:)
    @user = user
    @request_id = request_id
    @rows = rows
    @hook = hook
  end

  def call
    BulkWriteRequest.purge_expired
    # 巻き戻しは一番外の取引で行う（中の取引ではセーブポイントにしかならない）
    raise 'AtomicIssueCreator must not run inside a transaction' if ActiveRecord::Base.connection.transaction_open?

    @created = {}
    results = nil
    committed = false
    begin
      ActiveRecord::Base.transaction do
        request = insert_request_row
        results = create_rows
        if results.all? { |r| r[:success] }
          request.update_columns(result: { rows: result_rows(results) }.to_json)
          committed = true
        else
          raise ActiveRecord::Rollback
        end
      end
    rescue DuplicateRequest
      # 同じ依頼番号が確定していた。取引の外で読み直す（PostgreSQL では誤りの後の取引は使えない）
      return replay_existing
    rescue BusyError
      return Outcome.new(status: :busy, request_id: @request_id)
    rescue StandardError => e
      # 確定の後の例外（after_commit など）は、依頼番号の行があるかで確定したかを見分ける
      if committed && request_committed?
        Rails.logger.error "bulk_write: request_id=#{@request_id} error after commit: #{e.class} #{e.message}"
      elsif retryable?(e)
        Rails.logger.warn "bulk_write: request_id=#{@request_id} rolled back: #{e.class} #{e.message}"
        return Outcome.new(status: :retryable, request_id: @request_id)
      else
        raise
      end
    end

    if committed
      call_after_save_hooks
      results = reload_created(results)
    else
      results = results.map { |r| r[:success] ? rolled_back(r) : r }
    end
    Outcome.new(status: :done, request_id: @request_id, committed: committed, replayed: false, results: results)
  end

  private

  # ---- 依頼番号 ----------------------------------------------------------

  # 取引の最初の文として依頼番号の行を書く。同じ番号の 1 回目が処理中なら、その終わりを待つ（上限つき）
  def insert_request_row
    with_lock_wait_limit do
      BulkWriteRequest.create!(user_id: @user.id, request_id: @request_id)
    end
  rescue ActiveRecord::LockWaitTimeout
    raise BusyError
  rescue ActiveRecord::RecordNotUnique
    raise DuplicateRequest
  rescue ActiveRecord::StatementInvalid => e
    raise BusyError if sqlite_busy?(e)

    raise
  end

  # 依頼番号の行を書く間だけ、鍵の待ちを LOCK_WAIT_SECONDS にする（チケットの作成は DB の既定のまま）
  def with_lock_wait_limit
    conn = BulkWriteRequest.connection
    case conn.adapter_name
    when /postg/i
      previous = conn.select_value('SHOW lock_timeout')
      conn.execute("SET LOCAL lock_timeout = '#{LOCK_WAIT_SECONDS}s'")
      result = yield
      # 待ちの誤りで取引が使えなくなったときは戻さない（SET LOCAL は巻き戻しで消える）
      conn.execute("SET LOCAL lock_timeout = #{conn.quote(previous)}")
      result
    when /mysql|trilogy/i
      previous = conn.select_value('SELECT @@SESSION.innodb_lock_wait_timeout').to_i
      conn.execute("SET SESSION innodb_lock_wait_timeout = #{LOCK_WAIT_SECONDS}")
      begin
        yield
      ensure
        conn.execute("SET SESSION innodb_lock_wait_timeout = #{previous}")
      end
    else
      # SQLite は書き込みの鍵が DB 全体で 1 つ。待ちは database.yml の timeout に従う
      yield
    end
  end

  def sqlite_busy?(error)
    BulkWriteRequest.connection.adapter_name =~ /sqlite/i &&
      (error.cause.class.name == 'SQLite3::BusyException' || error.message =~ /database is locked/i)
  end

  def replay_existing
    request = BulkWriteRequest.find_by(user_id: @user.id, request_id: @request_id)
    return Outcome.new(status: :busy, request_id: @request_id) unless request

    self.class.replay(@user, request)
  end

  def request_committed?
    BulkWriteRequest.where(user_id: @user.id, request_id: @request_id).where.not(result: nil).exists?
  rescue StandardError
    false
  end

  # 行と関係ない失敗（デッドロック・鍵の待ち・接続・PostgreSQL の使えなくなった取引）。依頼ごと巻き戻し、送り直してよい
  def retryable?(error)
    return true if error.is_a?(ActiveRecord::TransactionRollbackError) # Deadlocked・SerializationFailure を含む
    return true if error.is_a?(ActiveRecord::LockWaitTimeout)
    return true if error.is_a?(ActiveRecord::ConnectionNotEstablished)
    return true if defined?(ActiveRecord::ConnectionFailed) && error.is_a?(ActiveRecord::ConnectionFailed)
    return true if error.is_a?(ActiveRecord::StatementInvalid) && error.cause.class.name == 'PG::InFailedSqlTransaction'
    return true if error.is_a?(ActiveRecord::StatementInvalid) && sqlite_busy?(error)
    # 5.1 以降の MySQL で、親子の並びを書くときの全体の鍵が取れなかった
    return true if error.class.name == 'WithAdvisoryLock::FailedToAcquireLock'
    # Rails 6.1 では、接続の切れは StatementInvalid（元の例外が DB の接続の誤り）で届く
    return true if error.is_a?(ActiveRecord::StatementInvalid) && connection_error?(error.cause)

    false
  end

  MYSQL_CONNECTION_ERRORS = [2002, 2003, 2006, 2013].freeze # 接続できない・切れた
  PG_CONNECTION_ERRORS = %w[PG::ConnectionBad PG::UnableToSend].freeze

  def connection_error?(cause)
    return false if cause.nil?
    return true if PG_CONNECTION_ERRORS.include?(cause.class.name)

    cause.class.name.start_with?('Mysql2::Error') && cause.respond_to?(:error_number) &&
      MYSQL_CONNECTION_ERRORS.include?(cause.error_number)
  end

  # ---- 行 ----------------------------------------------------------------

  def create_rows
    @rows.map do |row|
      result = { index: row[:index], op: 'create', key: row[:key] }
      if row[:parent_key] && !@created.key?(row[:parent_key])
        next failed(result, 'parent_failed', ["Not created because the parent row failed: #{row[:parent_key]}"])
      end

      attrs = row[:issue].dup
      attrs['parent_issue_id'] = @created[row[:parent_key]].id if row[:parent_key]
      begin
        # セーブポイントの中で作る。だめなら、その行の書き込みだけを戻す
        ActiveRecord::Base.transaction(requires_new: true) do
          create_row(result, row[:key], attrs)
        end
      rescue StandardError => e
        # rescue はセーブポイントの外に置く。行と関係ない失敗は依頼ごと止める
        raise if retryable?(e)

        failed(result, 'invalid', ["#{e.class}: #{e.message}"])
      end
      # 保存の前のフックなどが ActiveRecord::Rollback を投げると、セーブポイントが飲み込んで結果が入らない
      failed(result, 'invalid', [MSG_ROLLED_BACK_BY_HOOK]) unless result.key?(:success)
      result
    end
  end

  # 1 行を作る。だめなら result に理由を入れ、ActiveRecord::Rollback でセーブポイントを戻す
  def create_row(result, key, attrs)
    builder = IssueCreateBuilder.new(@user, attrs)
    unless builder.build
      failed(result, 'invalid', [builder.error])
      raise ActiveRecord::Rollback
    end

    issue = builder.issue
    params = builder.requested_params
    ignored_fields = ignored_standard_fields(issue, params)
    ignored_cf_ids = ignored_custom_field_ids(issue, params)
    if ignored_fields.any? || ignored_cf_ids.any?
      issue.valid?
      errors = ignored_messages(ignored_fields, ignored_cf_ids) + issue.errors.full_messages
      failed(result, 'invalid', errors, ignored_fields: ignored_fields, ignored_custom_field_ids: ignored_cf_ids)
      raise ActiveRecord::Rollback
    end

    @hook.call(:controller_issues_new_before_save, { issue: issue })
    unless issue.save
      failed(result, 'invalid', issue.errors.full_messages)
      raise ActiveRecord::Rollback
    end

    # 子の行を確かめ続けるため、値が違ってもセーブポイントの中に残す（後で取引ごと巻き戻す）
    @created[key] = issue
    mismatches = mismatched_fields(issue, params)
    if mismatches.any?
      failed(result, 'invalid', mismatch_messages(issue, params, mismatches), mismatches: mismatches)
    else
      result.merge!(success: true, issue: issue)
    end
  end

  # 送ったが、その人が当てられない標準の項目（safe_attributes= で捨てられるもの）。
  # 空・既定の値と、本体の safe attributes に無いキーは数えない
  def ignored_standard_fields(issue, params)
    allowed = issue.safe_attribute_names(@user)
    params.keys.select do |name|
      next false if NOT_COUNTED_FIELDS.include?(name)
      next false unless all_safe_attribute_names.include?(name)
      next false if blank_value?(params[name])

      !allowed.include?(name)
    end
  end

  def ignored_custom_field_ids(issue, params)
    editable = issue.editable_custom_field_values(@user).map(&:custom_field_id)
    sent_custom_field_values(params).reject { |_, value| blank_value?(value) }.keys.reject { |id| editable.include?(id) }
  end

  # custom_field_values（{ "5" => "v" }）と custom_fields（[{ "id" => 5, "value" => "v" }]）の両方を受ける
  def sent_custom_field_values(params)
    values = {}
    cfv = params['custom_field_values']
    cfv = cfv.to_unsafe_hash if cfv.respond_to?(:to_unsafe_hash)
    cfv.each { |id, value| values[id.to_s.to_i] = value } if cfv.is_a?(Hash)
    cfs = params['custom_fields']
    if cfs.is_a?(Array)
      cfs.each do |cf|
        cf = cf.to_unsafe_hash if cf.respond_to?(:to_unsafe_hash)
        values[cf['id'].to_s.to_i] = cf['value'] if cf.is_a?(Hash) && cf['id'].present?
      end
    end
    values.reject { |id, _| id <= 0 }
  end

  def all_safe_attribute_names
    @all_safe_attribute_names ||= Issue.safe_attributes.flat_map { |names, _| names.map(&:to_s) }.uniq
  end

  # アプリは is_private: false・空の start_date などを毎回送るので、空・既定の値は数えない
  def blank_value?(value)
    return true if value.nil? || value == false || value == 'false'
    return value.all? { |v| blank_value?(v) } if value.is_a?(Array)

    value.respond_to?(:empty?) && value.empty?
  end

  def mismatched_fields(issue, params)
    COMPARED_FIELDS.select do |name|
      next false if params[name].blank?

      sent_value(params, name) != saved_value(issue, name)
    end
  end

  def sent_value(params, name)
    params[name].to_s.to_i
  end

  def saved_value(issue, name)
    name == 'parent_issue_id' ? issue.parent_id : issue.send(name)
  end

  def ignored_messages(fields, cf_ids)
    messages = []
    messages << "Cannot set these fields: #{fields.join(', ')}" if fields.any?
    messages << "Cannot set these custom fields: #{cf_ids.join(', ')}" if cf_ids.any?
    messages
  end

  def mismatch_messages(issue, params, names)
    names.map { |name| "#{name} was saved as #{saved_value(issue, name).inspect}, not #{sent_value(params, name)}" }
  end

  def failed(result, reason, errors, mismatches: [], ignored_fields: [], ignored_custom_field_ids: [])
    result.merge!(success: false, reason: reason, errors: errors)
    if reason == 'invalid'
      result.merge!(mismatches: mismatches, ignored_fields: ignored_fields, ignored_custom_field_ids: ignored_custom_field_ids)
    end
    result
  end

  def rolled_back(result)
    result.except(:issue).merge(success: false, reason: 'rolled_back', errors: [MSG_ROLLED_BACK])
  end

  def result_rows(results)
    results.map { |r| { index: r[:index], op: r[:op], key: r[:key], issue_id: r[:issue].id } }
  end

  # ---- 確定の後 -----------------------------------------------------------

  # 確定の後に、保存の後のフックを行の順に呼ぶ。例外は記録して続ける（確定は取り消せない）
  def call_after_save_hooks
    @created.each_value do |issue|
      @hook.call(:controller_issues_new_after_save, { issue: issue })
    rescue StandardError => e
      Rails.logger.error "bulk_write: request_id=#{@request_id} after_save hook failed for issue #{issue.id}: #{e.class} #{e.message}"
    end
  end

  # 作ったチケットを読み直して返す（フック・コールバックで変わった中身を返すため）
  def reload_created(results)
    issues = Issue.where(id: results.map { |r| r[:issue].id }).index_by(&:id)
    results.map do |r|
      issue = issues[r[:issue].id]
      issue ? r.merge(issue: issue) : r.except(:issue).merge(success: false, reason: 'missing', errors: [MSG_MISSING])
    end
  end
end
