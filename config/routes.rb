# frozen_string_literal: true

Rails.application.routes.draw do
  # Plugins
  resources :plugins, :only => [:index, :show]

  # Info
  get 'info', to: 'info#show'

  # OAuth Client (サインイン開始用に client_id / scopes を返す唯一の匿名窓口)
  get 'oauth_client', to: 'oauth_client#show'

  # Activity Info
  get 'activity_infos', to: 'activity_infos#index'

  # Cache Bundle
  get 'cache_bundle', to: 'cache_bundles#show'

  # Server Logs (JSON only)
  get 'server_logs', to: 'server_logs#index', defaults: { format: 'json' }, constraints: { format: 'json' }
  get 'server_logs/content', to: 'server_logs#content', defaults: { format: 'json' }, constraints: { format: 'json' }

  # Issues Bulk Write (create/update multiple issues in one request)
  post 'issues/bulk_write', to: 'issues_bulk_write#create'
  # 全部取り消しの一括作成の、確定した結果の問い合わせ
  get 'bulk_write_requests/:request_id', to: 'bulk_write_requests#show', constraints: { request_id: /[A-Za-z0-9_-]{1,64}/ }

  # New Issue Fields（新しいチケットの項目の決まり。issues/ の下に置くと本体の issues#show に当たるので外に置く）
  get 'new_issue_fields', to: 'new_issue_fields#index'

  # Issues With Extras (issues API with plugin-provided extra fields: reply_count / children_count)
  resources :issues_with_extras, only: [:index, :show]

  # Time Entry Summaries (digest of time entries per user x spent_on x project)
  resources :time_entry_summaries, only: [:index]

  # Teams Button
  get 'teams_button/user_email/:id', to: 'teams_button#user_email'

  # Auto Close
  resources :auto_closes

  # Date Independent
  resources :date_independents

  # Studio Settings
  resources :studio_settings, only: [:index, :show, :create, :update, :destroy] do
    collection do
      # 版だけを返す軽い問い合わせ（中身は返さない）
      post 'versions', to: 'studio_settings#versions'
    end
    member do
      get 'users', to: 'studio_setting_users#index'
      put 'users', to: 'studio_setting_users#replace'
      post 'users/:user_id', to: 'studio_setting_users#add', as: 'add_user'
      delete 'users/:user_id', to: 'studio_setting_users#remove', as: 'remove_user'
      post 'restore', to: 'studio_setting_histories#restore'
    end
    resources :histories, controller: 'studio_setting_histories', only: [:index, :show, :destroy], param: :version
  end

  # Journals List (AJAX) - show_all を先に定義（:id より前にマッチさせる）
  get 'journals_list/show_all', to: 'journals_list#show_all', as: 'journals_list_show_all'
  get 'journals_list/:id', to: 'journals_list#show', as: 'journals_list_show'

  # User's Studio Settings
  get 'users/:id/studio_settings', to: 'user_studio_settings#index', as: 'user_studio_settings'

  # Wiki Preview
  post 'wiki_preview', to: 'wiki_previews#create'
end
