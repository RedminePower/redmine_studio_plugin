# frozen_string_literal: true

class StudioSettingHistoriesController < ApplicationController
  accept_api_auth :index, :show, :destroy, :restore
  helper :studio_setting_user_names

  before_action :require_login
  before_action :find_studio_setting
  before_action :authorize_studio_setting, only: [:index, :show]
  before_action :authorize_edit_studio_setting, only: [:destroy, :restore]
  before_action :find_history, only: [:show, :destroy]

  # GET /studio_settings/:studio_setting_id/histories
  def index
    scope = @studio_setting.histories.ordered

    # Pagination
    @offset, @limit = api_offset_and_limit
    @total_count = scope.count
    @histories = scope.limit(@limit).offset(@offset)
    @include_payload = params[:include].to_s.include?('payload')
    @include_readable_projects = include_readable_projects?

    respond_to do |format|
      format.api
    end
  end

  # GET /studio_settings/:studio_setting_id/histories/:version
  def show
    @include_readable_projects = include_readable_projects?
    respond_to do |format|
      format.api
    end
  end

  # DELETE /studio_settings/:studio_setting_id/histories/:version
  def destroy
    # 論理削除した設定の履歴は消さない（［復元］で戻せる版が、直せる人の判断で失われないように）
    if @studio_setting.deleted?
      respond_to do |format|
        format.api { render_api_errors('Cannot delete a version of a deleted setting') }
      end
      return
    end

    unless @history.deletable?
      respond_to do |format|
        format.api { render_api_errors('Cannot delete the current version') }
      end
      return
    end

    @history.destroy

    respond_to do |format|
      format.api { head :no_content }
    end
  end

  # POST /studio_settings/:id/restore
  def restore
    # version・comment の形と長さは、今の版か・版があるかを確かめるより前に断る
    version = restore_version_param
    comment = params[:comment]
    messages = version.nil? ? ['version must be an integer'] : []
    messages += StudioSettingHistory.comment_errors(comment)
    if messages.any?
      respond_to do |format|
        format.api { render_api_errors(*messages) }
      end
      return
    end

    # Check if trying to restore to current version
    if version == @studio_setting.current_history_version
      respond_to do |format|
        format.api { render_api_errors('Cannot restore to the current version') }
      end
      return
    end

    # Check if version exists
    unless @studio_setting.histories.exists?(version: version)
      render_404
      return
    end

    if @studio_setting.restore_from_version(version, User.current, comment: comment)
      respond_to do |format|
        format.api do
          @include_options = { include_payload: true, include_readable_projects: include_readable_projects? }
          render 'studio_settings/show', status: :ok
        end
      end
    else
      respond_to do |format|
        format.api { render_validation_errors(@studio_setting) }
      end
    end
  end

  private

  def find_studio_setting
    # member routes use :id, nested routes use :studio_setting_id
    setting_id = params[:studio_setting_id] || params[:id]
    @studio_setting = StudioSetting.find(setting_id)
  rescue ActiveRecord::RecordNotFound
    render_404
  end

  # 戻す版。整数か整数の文字列でなければ nil
  def restore_version_param
    raw = params[:version]
    return raw if raw.is_a?(Integer)
    return nil unless raw.is_a?(String) && raw.strip.match?(/\A\d+\z/)

    raw.strip.to_i
  end

  def include_readable_projects?
    params[:include].to_s.split(',').map(&:strip).include?('readable_projects')
  end

  def find_history
    @history = @studio_setting.histories.find_by(version: params[:version])
    render_404 unless @history
  end

  def authorize_studio_setting
    render_403 unless @studio_setting.visible?(User.current)
  end

  # 本人の設定は、本人と管理者だけが履歴を消したり戻したりできる
  def authorize_edit_studio_setting
    render_403 unless @studio_setting.editable?(User.current)
  end
end
