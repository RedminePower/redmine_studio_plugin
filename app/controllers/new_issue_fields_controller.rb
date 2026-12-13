# frozen_string_literal: true

# 新しいチケットの項目 API
#
# プロジェクトを受け、トラッカーごとに「作れるか」・選べる初めのステータス、ステータスごとに必須・読み取り専用の項目、
# 出す項目とカスタムフィールドの形式・選択肢を返す。判定は NewIssueFieldsQuery（本体の部品）で行う
class NewIssueFieldsController < ApplicationController
  accept_api_auth :index

  before_action :require_login

  # GET /new_issue_fields.json?project_ids=1,2
  def index
    ids = project_ids_param
    return render_api_errors(ids) if ids.is_a?(String)

    @results = NewIssueFieldsQuery.new(User.current, ids).call

    respond_to do |format|
      format.api
    end
  end

  private

  # "1,2" でも ["1", "2"] でも受ける。誤りなら英語の文を返す
  def project_ids_param
    raw = params[:project_ids]
    list = raw.is_a?(Array) ? raw : raw.to_s.split(',', -1)
    list = list.map { |v| v.to_s.strip }
    return 'project_ids is required' if list.empty? || list.all?(&:empty?)
    return 'project_ids must be a list of integers' unless list.all? { |v| v.match?(/\A\d+\z/) }

    ids = list.map(&:to_i).uniq
    return "project_ids can have at most #{NewIssueFieldsQuery::MAX_PROJECTS} items" if ids.size > NewIssueFieldsQuery::MAX_PROJECTS

    ids
  end
end
