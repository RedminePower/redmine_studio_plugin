# frozen_string_literal: true

# 一括作成の 1 行から、保存する前のチケットを組み立てる。
# Redmine 本体の IssuesController#create・#build_new_issue_from_params に沿う（権限・'me'・トラッカーとステータスの既定）。
# 本体との差：notes があれば init_journal で最初のコメントにする（本体の作成は notes を黙って捨てる）。
# 部分成功の道と全部取り消しの道で、値の当て方を同じにするために使う
class IssueCreateBuilder
  attr_reader :issue, :error, :requested_params

  # issue_params：文字のキーのハッシュ（書き換えないように写して使う）
  def initialize(user, issue_params)
    @user = user
    @params = issue_params.deep_dup
  end

  # 組み立てられれば true（issue に入る）。だめなら false（error に英語の文が入る）
  def build
    project = resolve_project
    return failure('project not found or not visible') unless project

    # 本体 IssuesController#create の権限の確かめと同じ
    return failure('forbidden: add_issues permission required') unless @user.allowed_to?(:add_issues, project, global: true)

    issue = Issue.new
    issue.project = project
    issue.author ||= @user
    issue.start_date ||= @user.today if Setting.default_issue_start_date_to_creation_date?

    # notes は safe_attributes= では当たらない（新しいチケットには current_journal が無い）ので、先に取り出して init_journal に渡す
    notes = @params.delete('notes')
    issue.init_journal(@user, notes.to_s.presence || '')

    # 本体 build_new_issue_from_params と同じく 'me' を本人に置き換える
    @params['assigned_to_id'] = @user.id if @params['assigned_to_id'] == 'me'

    @requested_params = @params.deep_dup
    issue.send(:safe_attributes=, @params, @user)

    # 本体と同じトラッカー・ステータスの既定
    if issue.tracker.nil?
      issue.tracker = issue.allowed_target_trackers.first
      return failure('no tracker allowed for new issue in project') unless issue.tracker
    end
    return failure('no default issue status') if issue.status.nil?

    @issue = issue
    true
  end

  private

  def failure(message)
    @error = message
    false
  end

  # project_id は番号でも identifier でも受ける（本体の safe_attributes= と同じ）
  def resolve_project
    pid = @params['project_id']
    return nil if pid.blank?

    if pid.is_a?(String) && !/\A\d*\z/.match?(pid)
      Project.find_by(identifier: pid)
    else
      Project.find_by(id: pid.to_i)
    end
  end
end
