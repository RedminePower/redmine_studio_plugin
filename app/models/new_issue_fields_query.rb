# frozen_string_literal: true

# 新しいチケットを作るときの、プロジェクト・トラッカー・初めのステータスごとの項目の決まりを組み立てる。
# 判定は本体の部品（Issue の新しいチケットの組み立て・ワークフロー・カスタムフィールドの見える範囲）で行い、
# 新しいチケットの画面と同じ答えにする。保存はしない
class NewIssueFieldsQuery
  MAX_PROJECTS = 100

  # 返さない項目（プライベートの印は、トラッカーの既定や権限で決まり、必須・読み取り専用の一覧に入れない）
  EXCLUDED_FIELDS = %w[is_private].freeze
  # 使える項目に並べないもの（作る場所そのもの）
  NOT_LISTED_FIELDS = (%w[project_id tracker_id] + EXCLUDED_FIELDS).freeze

  def initialize(user, project_ids)
    @user = user
    @project_ids = project_ids
  end

  # プロジェクトごとの答えの配列。見えない・無いプロジェクトは { project_id:, reason: 'not_found' }
  def call
    projects = Project.visible(@user).where(id: @project_ids).index_by(&:id)
    @project_ids.map do |id|
      project = projects[id]
      project ? project_fields(project) : { project_id: id, reason: 'not_found' }
    end
  end

  private

  def project_fields(project)
    can_add = @user.allowed_to?(:add_issues, project)
    allowed_tracker_ids = can_add ? Issue.allowed_target_trackers(project, @user).pluck(:id) : []
    custom_fields = {}

    trackers = project.trackers.sorted.to_a.map do |tracker|
      issue = new_issue(project, tracker)
      visible_values = issue.visible_custom_field_values(@user)
      visible_values.each { |v| custom_fields[v.custom_field.id] ||= custom_field_def(v.custom_field, issue) }
      cf_ids = visible_values.map(&:custom_field_id)
      enabled = enabled_standard_fields(issue)

      statuses = issue.new_statuses_allowed_to(@user)
      {
        tracker: tracker,
        creatable: allowed_tracker_ids.include?(tracker.id),
        default_status: issue.status,
        enabled_standard_fields: enabled,
        custom_field_ids: cf_ids,
        statuses: statuses.map { |status| status_rules(issue, status, enabled, cf_ids) }
      }
    end

    { project: project, custom_fields: custom_fields.values.sort_by { |cf| [cf[:position], cf[:id]] }, trackers: trackers }
  end

  # 本体の新しいチケットの組み立てと同じく、トラッカーを当ててから safe_attributes= で初めのステータスを決めさせる。
  # トラッカーは直接当てる（safe_attributes= は作れないトラッカーを当てないが、作れないトラッカーの決まりも返すため）
  def new_issue(project, tracker)
    issue = Issue.new
    issue.project = project
    issue.author = @user
    issue.tracker = tracker
    issue.send(:safe_attributes=, {}, @user)
    issue
  end

  # 標準の項目のうち、その人が当てられるもの（ワークフローの読み取り専用は、ステータスで変わるので含める）。
  # ワークフローで読み取り専用にできる項目（題名・優先度など、トラッカーで外せないものも含む）をすべて対象にする。
  # プロジェクト・トラッカーは作る場所そのもの、プライベートは EXCLUDED_FIELDS のとおり返さない
  def enabled_standard_fields(issue)
    settable = issue.safe_attribute_names(@user) | standard_names(issue.read_only_attribute_names(@user))
    (Tracker::CORE_FIELDS_ALL - NOT_LISTED_FIELDS - issue.disabled_core_fields) & settable
  end

  def status_rules(issue, status, enabled, cf_ids)
    issue.status = status
    required = issue.required_attribute_names(@user)
    read_only = issue.read_only_attribute_names(@user)
    editable_cf_ids = issue.editable_custom_field_values(@user).map(&:custom_field_id)
    required_cf_ids = (custom_field_ids_in(required) | issue.available_custom_fields.select(&:is_required).map(&:id)) &
                      editable_cf_ids

    {
      status: status,
      required_fields: required_standard_fields(issue, required, read_only),
      required_custom_field_ids: cf_ids & required_cf_ids,
      read_only_fields: standard_names(read_only) & enabled,
      read_only_custom_field_ids: cf_ids & custom_field_ids_in(read_only)
    }
  end

  # ワークフローの必須のうち、本体の確かめ（Issue#validate_required_fields）でも断られる標準の項目。
  # カテゴリーが無いプロジェクトのカテゴリー・割り当てられるバージョンが無いときの対象バージョンは、本体も断らない
  def required_standard_fields(issue, required, read_only)
    names = standard_names(required) - issue.disabled_core_fields - standard_names(read_only) - EXCLUDED_FIELDS
    names -= %w[category_id] if issue.project.issue_categories.empty?
    names -= %w[fixed_version_id] if issue.assignable_versions.blank?
    names.select { |name| issue.respond_to?(name) }
  end

  def standard_names(names)
    names.reject { |name| name.match?(/\A\d+\z/) } - EXCLUDED_FIELDS
  end

  def custom_field_ids_in(names)
    names.select { |name| name.match?(/\A\d+\z/) }.map(&:to_i)
  end

  # 選択肢は、そのプロジェクトで選べるもの（ユーザー・バージョンの形式はプロジェクトで変わる）
  def custom_field_def(custom_field, issue)
    options =
      if custom_field.field_format == 'user'
        # 本体が先頭に足す「<< 自分 >>」は入れない（同じ人が名前でも入っていて、値が 2 回出るため）
        custom_field.format.possible_values_records(custom_field, issue).map { |u| [u.name, u.id.to_s] }
      else
        custom_field.possible_values_options(issue)
      end
    values = options.map do |label, value|
      { value: (value || label).to_s, label: label.to_s }
    end
    {
      id: custom_field.id,
      name: custom_field.name,
      field_format: custom_field.field_format,
      multiple: custom_field.multiple?,
      default_value: custom_field.default_value,
      possible_values: values,
      position: custom_field.position
    }
  end
end
