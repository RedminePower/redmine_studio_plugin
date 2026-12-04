# frozen_string_literal: true

# 読める範囲が projects の設定で、加えて読めるプロジェクト
class StudioSettingReadableProject < ActiveRecord::Base
  belongs_to :studio_setting, foreign_key: 'setting_id'
  belongs_to :project

  validates :project_id, presence: true
end
