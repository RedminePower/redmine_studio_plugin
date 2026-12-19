# frozen_string_literal: true

require 'yaml'

Rails.logger.info 'Starting Redmine Studio Plugin'

# Load integrated plugins list from config
plugin_root = File.dirname(__FILE__)
config_path = File.join(plugin_root, 'config', 'integrated_plugins.yml')
config = YAML.load_file(config_path)
integrated_plugins = config['integrated_plugins'] || []

# Server Logs API (パッチを当てないので、競合があっても読み込む)
require_relative 'lib/redmine_studio_plugin/server_logs/log_directory'
require_relative 'lib/redmine_studio_plugin/server_logs/read_slots'
require_relative 'lib/redmine_studio_plugin/server_logs/range_reader'
require_relative 'lib/redmine_studio_plugin/server_logs/app_server_info'
require_relative 'lib/redmine_studio_plugin/server_logs/admin_access'

# Check for conflicting plugins (integrated plugins that still exist)
plugins_dir = Rails.root.join('plugins')
conflicting_plugins = integrated_plugins.select do |plugin|
  plugin_path = plugins_dir.join(plugin)
  # Check if plugin folder exists AND contains init.rb (valid plugin)
  File.directory?(plugin_path) && File.exist?(plugin_path.join('init.rb'))
end

if conflicting_plugins.any?
  # Warning message for console and log
  message = "WARNING: Setup is not complete. " \
            "Run 'bundle exec rake redmine_studio_plugin:install RAILS_ENV=production' to complete setup."
  Rails.logger.warn message
  puts message

  # Register plugin with warning in description
  Redmine::Plugin.register :redmine_studio_plugin do
    name 'Redmine Studio plugin'
    author 'Redmine Power'
    description "WARNING: Setup is not complete. " \
                "Run 'bundle exec rake redmine_studio_plugin:install RAILS_ENV=production'. " \
                "Until then, integrated features are disabled to prevent conflicts."
    version '2.6.0'
    url 'https://github.com/RedminePower/redmine_studio_plugin'
    author_url 'https://www.redmine-power.com/'
  end
else
  # Normal registration with all features enabled
  Redmine::Plugin.register :redmine_studio_plugin do
    name 'Redmine Studio plugin'
    author 'Redmine Power'
    description 'Provides features for Redmine Studio (Windows client application provided by Redmine Power).'
    version '2.6.0'
    url 'https://github.com/RedminePower/redmine_studio_plugin'
    author_url 'https://www.redmine-power.com/'

    # Reply Button module (same name as original plugin for settings inheritance)
    project_module :reply_button do
      # Only registers the module. Nothing checks it, so keep it public (hidden from roles)
      permission :reply_button, { :reply_button => [:index] }, :public => true
    end

    # Teams Button module (same name as original plugin for settings inheritance)
    project_module :teams_button do
      # Only registers the module. Nothing checks it, so keep it public (hidden from roles)
      permission :teams_button, { :teams_button => [:index] }, :public => true
    end

    # Auto Close - admin menu
    menu :admin_menu, :auto_closes,
         { controller: 'auto_closes', action: 'index' },
         caption: :label_auto_close,
         html: { class: 'icon icon-auto_close' },
         if: proc { User.current.admin? }

    # Date Independent - admin menu
    menu :admin_menu, :date_independents,
         { controller: 'date_independents', action: 'index' },
         caption: :di_label_date_independent,
         html: { class: 'icon icon-date_independent' },
         if: proc { User.current.admin? }

    # Plugin settings (Status Background / Subtask List Accordion)
    settings default: {
      'status_background_enabled' => false,
      'status_background_colors' => {},
      'status_background_custom_colors' => {},
      'subtask_list_accordion_enable_server_scripting_mode' => true,
      'subtask_list_accordion_expand_all' => false,
      'subtask_list_accordion_collapsed_trackers' => '',
      'subtask_list_accordion_collapsed_tracker_ids' => []
    }, partial: 'settings/redmine_studio_plugin'
  end

  # Load hooks only when no conflicts
  require_relative 'lib/redmine_studio_plugin/rsp_icons/hooks'
  require_relative 'lib/redmine_studio_plugin/reply_button/hooks'
  require_relative 'lib/redmine_studio_plugin/teams_button/hooks'

  # Load Auto Close
  require_relative 'lib/redmine_studio_plugin/auto_close/hooks'
  require_relative 'lib/redmine_studio_plugin/auto_close/auto_close_service'
  require_relative 'lib/redmine_studio_plugin/auto_close/issue_patch'

  # Load Date Independent
  require_relative 'lib/redmine_studio_plugin/date_independent/hooks'
  require_relative 'lib/redmine_studio_plugin/date_independent/issue_patch'

  # Load Status Background
  require_relative 'lib/redmine_studio_plugin/status_background/style_builder'
  require_relative 'lib/redmine_studio_plugin/status_background/hooks'

  # Load Wiki Lists macros
  require_relative 'lib/redmine_studio_plugin/wiki_lists/visible_lookup'
  require_relative 'lib/redmine_studio_plugin/wiki_lists/macro_error'
  require_relative 'lib/redmine_studio_plugin/wiki_lists/nesting_guard'
  require_relative 'lib/redmine_studio_plugin/wiki_lists/wiki_list'
  require_relative 'lib/redmine_studio_plugin/wiki_lists/issue_name_link'
  require_relative 'lib/redmine_studio_plugin/wiki_lists/ref_issues/parser'
  require_relative 'lib/redmine_studio_plugin/wiki_lists/ref_issues'

  # Load Subtask List Accordion
  require_relative 'lib/redmine_studio_plugin/subtask_list_accordion/hooks'
  require_relative 'lib/redmine_studio_plugin/subtask_list_accordion/issues_helper_patch'
  require_relative 'lib/redmine_studio_plugin/subtask_list_accordion/user_preference_patch'

  # Load Journals List (query_column は QueryColumn 定義後にロードする必要があるため後で require)
  require_relative 'lib/redmine_studio_plugin/journals_list/issue_patch'
  require_relative 'lib/redmine_studio_plugin/journals_list/issue_query_patch'
  require_relative 'lib/redmine_studio_plugin/journals_list/queries_helper_patch'

  # Load Reply Count
  require_relative 'lib/redmine_studio_plugin/reply_count/issue_patch'
  require_relative 'lib/redmine_studio_plugin/reply_count/issue_query_patch'
  require_relative 'lib/redmine_studio_plugin/reply_count/queries_helper_patch'

  # Load Children Count
  require_relative 'lib/redmine_studio_plugin/children_count/issue_patch'
  require_relative 'lib/redmine_studio_plugin/children_count/issue_query_patch'
  require_relative 'lib/redmine_studio_plugin/children_count/queries_helper_patch'

  # Load Spent Hours By User (API 専用。HTML 一覧カラムではないため query_column 等は無し)
  require_relative 'lib/redmine_studio_plugin/spent_hours_by_user/issue_patch'

  # Load Studio Settings (利用者・プロジェクトを消したときの設定の後片付け)
  require_relative 'lib/redmine_studio_plugin/studio_settings/user_patch'
  require_relative 'lib/redmine_studio_plugin/studio_settings/project_patch'

  # Load OAuth Client (サインイン用アプリの自己修復登録・スコープ定義)
  require_relative 'lib/redmine_studio_plugin/oauth_client/scope_provider'
  require_relative 'lib/redmine_studio_plugin/oauth_client/app_registrar'
  require_relative 'lib/redmine_studio_plugin/oauth_client/doorkeeper_client_credentials_patch'

  # 前段 Basic 認証ゲート下でも /oauth/token を通す
  # （Doorkeeper がゲートの Basic をクライアント資格情報と誤読しないよう、未登録 uid の Basic は無視させる）
  if defined?(Doorkeeper::OAuth::Client::Credentials)
    # Doorkeeper（OAuth2 プロバイダ）は Redmine 6.1 以降のみ。無い版ではサインイン用 patch ごとスキップする
    Doorkeeper::OAuth::Client::Credentials.singleton_class.prepend(RedmineStudioPlugin::OauthClient::DoorkeeperClientCredentialsPatch)
  end

  # Apply patches directly (init.rb is already executed inside to_prepare)
  Issue.include RedmineStudioPlugin::AutoClose::IssuePatch
  Issue.prepend RedmineStudioPlugin::DateIndependent::IssuePatch

  # Subtask List Accordion patches
  UserPreference.prepend RedmineStudioPlugin::SubtaskListAccordion::UserPreferencePatch
  IssuesHelper.include RedmineStudioPlugin::SubtaskListAccordion::IssuesHelperPatch

  # Journals List patches
  Issue.include RedmineStudioPlugin::JournalsList::IssuePatch
  IssueQuery.prepend RedmineStudioPlugin::JournalsList::IssueQueryPatch
  QueriesHelper.include RedmineStudioPlugin::JournalsList::QueriesHelperPatch

  # Reply Count patches
  Issue.include RedmineStudioPlugin::ReplyCount::IssuePatch
  IssueQuery.prepend RedmineStudioPlugin::ReplyCount::IssueQueryPatch
  QueriesHelper.include RedmineStudioPlugin::ReplyCount::QueriesHelperPatch

  # Children Count patches
  Issue.include RedmineStudioPlugin::ChildrenCount::IssuePatch
  IssueQuery.prepend RedmineStudioPlugin::ChildrenCount::IssueQueryPatch
  QueriesHelper.include RedmineStudioPlugin::ChildrenCount::QueriesHelperPatch

  # Spent Hours By User patch
  Issue.include RedmineStudioPlugin::SpentHoursByUser::IssuePatch

  # Studio Settings patches
  User.include RedmineStudioPlugin::StudioSettings::UserPatch
  Project.include RedmineStudioPlugin::StudioSettings::ProjectPatch

  # Register columns (QueryColumn が利用可能になった後にロード)
  require_relative 'lib/redmine_studio_plugin/journals_list/query_column'
  IssueQuery.add_available_column(RedmineStudioPlugin::JournalsList::QueryColumn.new)

  require_relative 'lib/redmine_studio_plugin/reply_count/query_column'
  IssueQuery.add_available_column(RedmineStudioPlugin::ReplyCount::QueryColumn.new)

  require_relative 'lib/redmine_studio_plugin/children_count/query_column'
  IssueQuery.add_available_column(RedmineStudioPlugin::ChildrenCount::QueryColumn.new)

  # サインイン用 OAuth アプリを起動のたびに自己修復登録する（未登録なら登録・スコープ差は追従）
  Rails.application.config.after_initialize do
    RedmineStudioPlugin::OauthClient::AppRegistrar.ensure_registered
  end
end
