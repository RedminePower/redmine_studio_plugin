# frozen_string_literal: true

# 一括作成・更新の返事（issues_bulk_write・bulk_write_requests）を組むための部品
module BulkWriteHelper
  # 作れたチケットの reply_items / children_items / 最終更新者・最新コメント・作業時間を一括で読み、N+1 を避ける
  def bulk_write_preload(issues)
    Issue.load_reply_items(issues)
    Issue.load_children_counts(issues)
    Issue.load_visible_last_updated_by(issues)
    Issue.load_visible_last_notes(issues)
    Issue.load_spent_hours_by_user(issues)
  end

  # 全部取り消しの返事。JSON は一番外に並べ、XML は一番外の要素が 1 つ要るので bulk_write で包む
  def render_bulk_write_outcome(api, outcome)
    bulk_write_preload(outcome.results.select { |r| r[:success] }.map { |r| r[:issue] })
    # api（XML の builder）に is_a? などを聞くと要素になってしまうので、要求の形式で分ける
    if request.format.xml?
      api.bulk_write { render_bulk_write_outcome_body(api, outcome) }
    else
      render_bulk_write_outcome_body(api, outcome)
    end
  end

  def render_bulk_write_outcome_body(api, outcome)
    api.request_id outcome.request_id
    api.committed outcome.committed
    api.replayed outcome.replayed
    api.array :results do
      outcome.results.each do |result|
        api.result do
          api.index result[:index]
          api.op result[:op]
          api.key result[:key]
          api.success result[:success]
          if result[:success]
            render_bulk_write_issue(api, result[:issue])
          else
            api.reason result[:reason]
            render_bulk_write_errors(api, result[:errors])
            if result.key?(:mismatches)
              api.array(:mismatches) { result[:mismatches].each { |name| api.field name } }
              api.array(:ignored_fields) { result[:ignored_fields].each { |name| api.field name } }
              api.array(:ignored_custom_field_ids) { result[:ignored_custom_field_ids].each { |id| api.id id } }
            end
          end
        end
      end
    end
  end

  def render_bulk_write_errors(api, messages)
    api.array :errors do
      messages.each { |msg| api.error msg }
    end
  end

  def render_bulk_write_issue(api, issue)
    api.issue do
      api.id issue.id
      api.project(:id => issue.project_id, :name => issue.project.name) unless issue.project.nil?
      api.tracker(:id => issue.tracker_id, :name => issue.tracker.name) unless issue.tracker.nil?
      api.status(:id => issue.status_id, :name => issue.status.name, :is_closed => issue.status.is_closed) unless issue.status.nil?
      api.priority(:id => issue.priority_id, :name => issue.priority.name) unless issue.priority.nil?
      api.author(:id => issue.author_id, :name => issue.author.name) unless issue.author.nil?
      api.assigned_to(:id => issue.assigned_to_id, :name => issue.assigned_to.name) unless issue.assigned_to.nil?
      api.category(:id => issue.category_id, :name => issue.category.name) unless issue.category.nil?
      api.fixed_version(:id => issue.fixed_version_id, :name => issue.fixed_version.name) unless issue.fixed_version.nil?
      api.parent(:id => issue.parent_id) unless issue.parent.nil?

      api.subject issue.subject
      api.description issue.description
      api.start_date issue.start_date
      api.due_date issue.due_date
      api.done_ratio issue.done_ratio
      api.is_private issue.is_private
      api.estimated_hours issue.estimated_hours
      api.total_estimated_hours issue.total_estimated_hours
      if User.current.allowed_to?(:view_time_entries, issue.project)
        api.spent_hours(issue.spent_hours)
        api.total_spent_hours(issue.total_spent_hours)
      end

      render_api_custom_values issue.visible_custom_field_values, api

      api.created_on issue.created_on
      api.updated_on issue.updated_on
      api.closed_on issue.closed_on

      # redmine_studio_plugin: reply_count / children_count を返す
      # count は件数、items は表示の元情報 (reply: 担当者の遷移、children: 子チケット先頭 10 件)。
      # 整形 (ラベル化・省略・他N件) はクライアント側の責務とする。
      api.reply_count do
        api.count issue.reply_count_value
        api.array :items do
          issue.reply_items.each do |item|
            api.item(:id => item[:id], :name => item[:name])
          end
        end
      end
      api.children_count do
        api.count issue.children_count_value
        api.array :items do
          issue.children_items.each do |item|
            api.item(:id => item[:id], :name => item[:name])
          end
        end
      end

      # redmine_studio_plugin: 最終更新者 / 最新コメントを返す (core の last_updated_by / last_notes を利用)
      last_updated_by = issue.last_updated_by
      api.last_updated_by(:id => last_updated_by.id, :name => last_updated_by.name) if last_updated_by.present?
      api.last_notes issue.last_notes

      # redmine_studio_plugin: 担当者(ユーザー)ごとの subtree 作業時間を返す
      # アプリは担当者切り替え時にこの配列から工数を引き、per-issue の作業時間再取得を避ける。
      api.array :spent_hours_by_user do
        issue.spent_hours_by_user_items.each do |item|
          api.item(:user_id => item[:user_id], :hours => item[:hours])
        end
      end
    end
  end
end
