# frozen_string_literal: true

class AddReadableScopeToStudioSettings < ActiveRecord::Migration[6.1]
  def up
    # 読める範囲の種類。members（範囲のプロジェクトのメンバーだけ）・projects（選んだプロジェクトのメンバーも）・all（ログインしている人すべて）
    add_column :studio_settings, :readable_scope, :string, null: false, default: 'members'

    # readable_scope が projects のときに、加えて読めるプロジェクト
    create_table :studio_setting_readable_projects do |t|
      t.bigint :setting_id, null: false
      t.integer :project_id, null: false
    end
    add_index :studio_setting_readable_projects, [:setting_id, :project_id], unique: true,
              name: 'index_studio_setting_readable_projects_on_setting_and_project'
    add_index :studio_setting_readable_projects, :project_id
    add_foreign_key :studio_setting_readable_projects, :studio_settings,
                    column: :setting_id, on_delete: :cascade

    # 履歴には、その版の時点の読める範囲を写す（前からある履歴は空。members と読む）
    add_column :studio_setting_histories, :readable_scope, :string
    add_column :studio_setting_histories, :readable_project_ids, :text
  end

  def down
    remove_column :studio_setting_histories, :readable_project_ids
    remove_column :studio_setting_histories, :readable_scope
    drop_table :studio_setting_readable_projects
    # SQLite は列を消すときに表を作り直す。履歴の外部キー（消したら一緒に消す）が付いたままだと、
    # 作り直しで履歴がすべて消えるので、外してから消し、付け直す
    remove_foreign_key :studio_setting_histories, :studio_settings, column: :studio_setting_id
    remove_column :studio_settings, :readable_scope
    add_foreign_key :studio_setting_histories, :studio_settings,
                    column: :studio_setting_id, on_delete: :cascade
  end
end
