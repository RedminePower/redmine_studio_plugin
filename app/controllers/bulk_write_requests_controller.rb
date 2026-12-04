# frozen_string_literal: true

# 全部取り消しの一括作成の、確定した結果の問い合わせ（本人の依頼番号だけ）。
# 無い・期間を過ぎた・ほかの人の番号・まだ処理中・全部取り消した は、どれも 404（区別しない）。
# 作れたかを確かめるには同じ依頼番号で POST し直す（処理中なら待って答えが返る）。この口は補助
class BulkWriteRequestsController < ApplicationController
  helper :custom_fields
  helper :bulk_write

  before_action :require_login
  accept_api_auth :show

  # GET /bulk_write_requests/:request_id.json
  def show
    bulk_request = BulkWriteRequest.live.where.not(result: nil)
                                   .find_by(user_id: User.current.id, request_id: params[:request_id])
    return render_404 unless bulk_request

    @outcome = AtomicIssueCreator.replay(User.current, bulk_request)
    respond_to do |format|
      format.api
    end
  end
end
