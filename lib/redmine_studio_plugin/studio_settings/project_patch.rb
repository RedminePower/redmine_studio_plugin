# frozen_string_literal: true

module RedmineStudioPlugin
  module StudioSettings
    # プロジェクトを消したら、そのプロジェクトの範囲の設定も消す
    # （残すと、割り当てられた人の一覧や管理者の一覧に出続け、ID が使い回される DB では別のプロジェクトの設定に見えてしまう）
    module ProjectPatch
      def self.included(base)
        base.after_destroy :destroy_studio_project_settings
        base.after_destroy :remove_from_studio_setting_readable_projects
      end

      private

      def destroy_studio_project_settings
        # 論理削除したものも含めて物理削除で消す（割り当て・履歴も dependent で一緒に消える）
        ::StudioSetting.where(scope_type: ::StudioSetting::SCOPE_PROJECT, scope_id: id).destroy_all
      end

      # ほかの設定の読める範囲からも外す（ID が使い回される DB で、別のプロジェクトのメンバーに読めてしまわないように）。
      # 履歴に写した番号は、その時点の写しなので残す（返すときに見えるものだけに絞る）
      def remove_from_studio_setting_readable_projects
        ::StudioSettingReadableProject.where(project_id: id).delete_all
      end
    end
  end
end
