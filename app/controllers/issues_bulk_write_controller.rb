# frozen_string_literal: true

# Issues Bulk Write API
#
# 複数の Issue の作成/更新を 1 リクエストで完結させるエンドポイント。
# Redmine 本体の POST /issues.json は notes をサポートせず、また 1 リクエスト = 1 Issue のため、
# 大量作成/更新のシナリオ（例: RedmineStudio のチケット表編集「一括追加」→「Redmineに反映」）で
# 認証・セッション・DB 接続のオーバヘッドが N 倍になる問題を解消する。
#
# 主な特徴:
# - create/update 混在可能（op で切り替え）
# - create 時に notes を指定すると初期コメントとして journal に載る
#   （Redmine 本体の POST /issues.json は notes を silent no-op で無視するが、本 API は init_journal で明示的に処理する）
# - Partial success: 各 operation は独立トランザクション。1 件失敗しても他は commit
# - "atomic": true なら全部取り消し：1 行でも作れなければ 1 件も作らない（AtomicIssueCreator。create だけ）
# - レスポンスは operation ごとの結果配列（成功: issue / 失敗: errors）
# - Redmine 本体の IssuesController#create / #update の処理を可能な限り踏襲し、既存 API と結果差分ゼロを目指す
#   （call_hook、safe_attributes、権限チェックを踏襲）
class IssuesBulkWriteController < ApplicationController
  # .api.rsb ビューで render_api_custom_values（CustomFieldsHelper）を使うため helper 参照が必要
  helper :custom_fields
  helper :bulk_write

  # 全部取り消しの指定とみなす値（JSON の true・1・"true"・"1"。XML は文字の "true"・"1" で届く）
  ATOMIC_VALUES = [true, 'true', '1', 1].freeze

  # 状態変更 API のため必ず認証を要求する。accept_api_auth と併用することで API キー認証もサポートする。
  # 標準 Redmine の POST /issues.json は無認証で 401 を返すため、その挙動に揃える。
  before_action :require_login
  accept_api_auth :create

  # POST /issues/bulk_write
  #
  # Request body:
  #   {
  #     "operations": [
  #       { "op": "create", "issue": { "project_id": 1, "tracker_id": 2, "subject": "...", "notes": "..." } },
  #       { "op": "update", "id": 123, "issue": { "subject": "...", "notes": "..." } }
  #     ]
  #   }
  #
  # Response body (200):
  #   {
  #     "results": [
  #       { "index": 0, "op": "create", "success": true, "issue": { "id": 100, ... } },
  #       { "index": 1, "op": "update", "success": false, "errors": ["Subject cannot be blank"] }
  #     ]
  #   }
  def create
    # XML は一番外の要素が 1 つ要るので、全部取り消しの依頼は bulk_write で包んで送られる。包みがあればその中から読む
    src = params[:bulk_write].is_a?(ActionController::Parameters) ? params[:bulk_write] : params
    operations = src[:operations]
    unless operations.is_a?(Array) || operations.is_a?(ActionController::Parameters)
      return respond_to { |format| format.api { render_api_errors('operations must be an array') } }
    end

    ops = operations.respond_to?(:to_unsafe_hash) ? operations.map(&:to_unsafe_hash) : operations.map { |o| o.respond_to?(:to_unsafe_hash) ? o.to_unsafe_hash : o }
    ops = ops.map { |o| o.is_a?(Hash) ? o.stringify_keys : {} }

    if ops.empty?
      return respond_to { |format| format.api { render_api_errors('operations must not be empty') } }
    end

    return create_atomic(src, ops) if ATOMIC_VALUES.include?(src[:atomic])

    # 全部取り消しの項目を、今の道で黙って捨てない
    if src.key?(:request_id) || ops.any? { |o| o.key?('key') || o.key?('parent_key') }
      return respond_to { |format| format.api { render_api_errors('key, parent_key and request_id need "atomic": true') } }
    end

    @results = ops.each_with_index.map do |op_hash, index|
      process_operation(op_hash, index)
    end

    respond_to do |format|
      format.api
    end
  end

  private

  # ---- atomic（全部取り消し） ------------------------------------------

  def create_atomic(src, ops)
    rows = AtomicIssueCreator.parse_request(src[:request_id], ops)
    return respond_to { |format| format.api { render_api_errors(rows) } } if rows.is_a?(String)

    hook = ->(name, context) { call_hook(name, { params: params }.merge(context)) }
    @outcome = AtomicIssueCreator.new(User.current, src[:request_id], rows, hook: hook).call

    case @outcome.status
    when :busy
      # 同じ依頼番号の依頼がまだ処理中。結果は分からないので、同じ番号で送り直してもらう
      render_status_errors(:conflict, 'request is being processed')
    when :retryable
      # 行と関係ない失敗（デッドロック・鍵の待ち・接続など）で巻き戻した。同じ番号で送り直してよい
      render_status_errors(:service_unavailable, 'request was rolled back by a temporary database error; send it again with the same request_id')
    else
      respond_to do |format|
        format.api
      end
    end
  end

  def render_status_errors(status, message)
    @error_messages = [message]
    render template: 'common/error_messages', formats: [:api], status: status, layout: nil
  end

  # 1 operation を独立トランザクションで処理する。
  # 例外・バリデーションエラー・権限エラーは result hash に変換して返す。
  def process_operation(op_hash, index)
    op = op_hash['op'] || op_hash[:op]
    case op
    when 'create'
      process_create(op_hash, index)
    when 'update'
      process_update(op_hash, index)
    else
      { index: index, op: op, success: false, errors: ["unknown op: #{op.inspect}"] }
    end
  rescue => e
    Rails.logger.error "bulk_write: index=#{index} op=#{op} unexpected error: #{e.class} #{e.message}\n#{e.backtrace.first(5).join("\n")}"
    { index: index, op: op, success: false, errors: ["#{e.class}: #{e.message}"] }
  end

  # ---- create ---------------------------------------------------------
  #
  # Redmine 本体の IssuesController#create + #build_new_issue_from_params 相当の処理を行う（IssueCreateBuilder）。
  def process_create(op_hash, index)
    # 組み立て（権限・notes・'me'・トラッカーとステータスの既定）は全部取り消しの道と同じ部品で行う
    builder = IssueCreateBuilder.new(User.current, extract_issue_params(op_hash))
    unless builder.build
      return { index: index, op: 'create', success: false, errors: [builder.error] }
    end

    issue = builder.issue
    call_hook(:controller_issues_new_before_save, params: params, issue: issue)

    if issue.save
      call_hook(:controller_issues_new_after_save, params: params, issue: issue)
      { index: index, op: 'create', success: true, issue: issue }
    else
      { index: index, op: 'create', success: false, errors: issue.errors.full_messages }
    end
  end

  # ---- update ---------------------------------------------------------
  #
  # Redmine 本体の IssuesController#update + #update_issue_from_params + #save_issue_with_child_records
  # 相当の処理を行う。ただし time_entry / attachments は本 API では未サポート。
  def process_update(op_hash, index)
    id = op_hash['id'] || op_hash[:id]
    if id.blank?
      return { index: index, op: 'update', success: false, errors: ['id is required for update'] }
    end

    issue = Issue.visible.find_by(id: id)
    unless issue
      return { index: index, op: 'update', success: false, errors: ["issue #{id} not found or not visible"] }
    end

    # 本体は before_action :authorize（controller レベル）で権限チェックしている。
    # accept_api_auth のため controller_name / action_name を渡す形での明示チェックが必要。
    unless User.current.allowed_to?({ controller: 'issues', action: 'update' }, issue.project)
      return { index: index, op: 'update', success: false, errors: ["forbidden: edit_issues permission required for issue #{id}"] }
    end

    # 本体 IssuesController#update_issue_from_params (line 561-) を踏襲
    issue.init_journal(User.current)

    issue_params = extract_issue_params(op_hash)
    if issue_params['assigned_to_id'] == 'me'
      issue_params['assigned_to_id'] = User.current.id
    end

    # 本体 update_issue_from_params (line 583) 相当: 'none' 文字列を空文字に置換
    # （明示的な unset 操作: dropdown で「なし」選択に相当）
    issue_params = replace_none_values_with_blank(issue_params)

    apply_safe_attributes(issue, issue_params)

    # 本体 IssuesController#save_issue_with_child_records (line 660-) を踏襲
    # time_entry / attachments は未サポートのため省略
    saved = false
    begin
      Issue.transaction do
        call_hook(
          :controller_issues_edit_before_save,
          params: params, issue: issue, time_entry: nil, journal: issue.current_journal
        )
        if issue.save
          call_hook(
            :controller_issues_edit_after_save,
            params: params, issue: issue, time_entry: nil, journal: issue.current_journal
          )
          saved = true
        else
          raise ActiveRecord::Rollback
        end
      end
    rescue ActiveRecord::StaleObjectError
      return { index: index, op: 'update', success: false, errors: ["stale object: issue #{id} was modified by another user"] }
    end

    if saved
      { index: index, op: 'update', success: true, issue: issue }
    else
      { index: index, op: 'update', success: false, errors: issue.errors.full_messages }
    end
  end

  # ---- helpers --------------------------------------------------------

  # op_hash から issue 属性ハッシュを取り出す。文字列/シンボルキー両対応。
  def extract_issue_params(op_hash)
    raw = op_hash['issue'] || op_hash[:issue] || {}
    raw = raw.to_unsafe_hash if raw.respond_to?(:to_unsafe_hash)
    raw.stringify_keys
  end

  # 本体の safe_attributes= を呼ぶ。attrs の変更は自動的に safe_attributes= 側で filter される。
  def apply_safe_attributes(issue, issue_params)
    issue.safe_attributes = issue_params
  end
end
