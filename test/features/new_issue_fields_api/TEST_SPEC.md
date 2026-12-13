# New Issue Fields API テスト仕様書

## 概要

redmine_studio_plugin の New Issue Fields API（`GET /new_issue_fields`）のテスト仕様。

トラッカー×ステータスごとの必須・読み取り専用が Redmine の新しいチケットの画面（必須の印・出す欄）と同じであること、本体のチケットの作成が、必須が抜けると断り、そろえば作ることを確かめる。あわせて、見えないカスタムフィールドを出さないこと、`creatable`（権限なし・トラッカーを絞ったロール・終了したプロジェクト）、初めのステータス、カスタムフィールドの選択肢、引数の誤り（422）、見えない・無いプロジェクト（`not_found`）、XML、未認証（401）を確かめる。

対象バージョン: 5.x / 6.x / 7.x

接続先・認証情報・コンテナ名は実行環境から注入する（プレースホルダの契約は `test/README.md`）。

## 機能の内部実装

| 項目 | 値 |
|------|-----|
| プラグインID | `:redmine_studio_plugin` |
| コントローラ | `NewIssueFieldsController`（`app/controllers/new_issue_fields_controller.rb`） |
| 判定 | `NewIssueFieldsQuery`（`app/models/new_issue_fields_query.rb`） |
| View | `app/views/new_issue_fields/index.api.rsb` |
| エンドポイント | `GET /new_issue_fields.json` / `.xml`（`project_ids` は 1〜100 個） |
| 認証 | ログイン必須（本体の `login_required` 設定に関わらず一律。未認証は 401） |

---

## テスト実行フロー

### フェーズ 0: Runner テストの流し方

Puma は止めずに、動かしたまま Runner テストを流す。公式 Docker イメージでは Puma がコンテナの PID 1 なので、止めるとコンテナごと止まり、`docker exec` が使えなくなる。

各バッチの Ruby スクリプトはファイルにしてコンテナにコピーし、`redmine` 利用者で実行する。`bash -c "... rails runner '...'"` の形でコードを直接渡すと、`!` や引用符の扱いで壊れやすい。

```bash
docker cp batch1.rb {Container}:/tmp/new_issue_fields_batch1.rb
docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rails runner /tmp/new_issue_fields_batch1.rb
```

- `bash` のブロックは bash で流す（Windows では Git Bash で、`MSYS_NO_PATHCONV=1` を付ける。付けないと `/usr/src/redmine` や `/tmp/...` が Windows のパスに書き換わる）
- `-u redmine` を付けずに root で動かすと、ログや `files` の中に root の持ち物のファイルができ、あとで Redmine から書けなくなることがある。root が要る手順だけ `-u` を付けずに行う
- `SQLite3::BusyException`（database is locked）が出たときは、少し待ってそのバッチを流し直す
- 出力にはリクエストのログも混ざるので、`[1-` / `[2-` で始まる行だけを見る（例: `... | grep "^\[[12]-"`）

### フェーズ 1: Runner テスト（構成）

### フェーズ 2: Runner テスト（API と新しいチケットの画面を呼んで比べる）

Runner の中から `ActionDispatch::Integration::Session` で API を呼ぶ。テスト用のステータス・トラッカー・ロール・ワークフロー・カスタムフィールド・プロジェクト・ユーザーを作り、API の答えを、同じユーザーでログインして開いた新しいチケットの画面（`/projects/{識別子}/issues/new`）と、本体のチケットの作成（`POST /issues.json`）の結果と比べる。

二要素認証を「必須」にしている環境では、画面へのログインが通らないので、その間だけ設定を外して流す。

### フェーズ 3: HTTP テスト

---

## 1. Runner テスト（構成）

バッチ 1 として、次の 3 つを 1 つのスクリプトにまとめて流す。

### [1-1] Route が登録されている

```ruby
route = Rails.application.routes.routes.find do |r|
  r.defaults[:controller] == 'new_issue_fields' && r.defaults[:action] == 'index'
end
puts route && route.verb == 'GET' && route.path.spec.to_s == '/new_issue_fields(.:format)' ? '[1-1] OK' : "[1-1] NG: #{route.inspect}"
```

**期待結果:** `[1-1] OK`

### [1-2] `/issues/...` の下に置いていない（本体の `issues#show` に当たらない）

```ruby
r = Rails.application.routes.recognize_path('/new_issue_fields.json', :method => :get)
puts r[:controller] == 'new_issue_fields' && r[:action] == 'index' ? '[1-2] OK' : "[1-2] NG: #{r.inspect}"
```

**期待結果:** `[1-2] OK`

### [1-3] View ファイルが存在する

```ruby
plugin_dir = Redmine::Plugin.registered_plugins[:redmine_studio_plugin].directory
puts File.exist?(File.join(plugin_dir, 'app/views/new_issue_fields/index.api.rsb')) ? '[1-3] OK' : '[1-3] NG'
```

**期待結果:** `[1-3] OK`

---

## 2. Runner テスト（API と新しいチケットの画面を呼んで比べる）

バッチ 2 として、下のスクリプトをそのまま流す。テストの区切りは次のとおり。

用意するデータ（名前・識別子・ログインは `nif-test` で始める）:

- ステータス `new`・`doing`。トラッカー `feature`（既定のステータス `new`・進捗率を使わない）と `bug`（既定のステータス `doing`）
- ロール `mgr`（チケットの閲覧・追加・編集。親チケットの管理は無し）、`view`（閲覧だけ）、`bug-only`（追加は `bug` だけ）、`other`（隠しカスタムフィールドを見られるロール。だれにも付けない）
- `mgr` のワークフロー: 新しいチケットで `feature` は `new`・`doing`、`bug` は `new` だけを選べる。`feature` の項目の権限は、`new` で期日・`req`・カテゴリー・対象バージョンが必須、開始日・`ro` が読み取り専用。`doing` で予定工数が必須
- カスタムフィールド（`feature` だけで使う）: `req`・`ro`（文字）、`always`（文字・カスタムフィールド自体が必須）、`hidden`（`other` のロールにだけ見える）、`list`（選択肢 `alpha`・`beta`）、`user`（ユーザー）
- プロジェクト `p1`（非公開・`feature`・`bug`）、`closed`（終了）、`other`（だれもメンバーでない非公開）
- ユーザー `mgr`（`p1`・`closed` で `mgr`）、`view`（`p1` で `view`）、`bug`（`p1` で `bug-only`）

| ID | 確かめること |
|----|-------------|
| [2-1] | 重なった ID は 1 つにまとめ、指定の順で返す。見えないプロジェクト・無い ID は `{"project": {"id": N}, "reason": "not_found"}` で、ほかは返す。トラッカーはプロジェクトのトラッカーをすべて返す |
| [2-2] | `feature` の `new`・`doing` ごとの必須・読み取り専用が設定どおり。カテゴリー・バージョンの無いプロジェクトでは、ワークフローで必須でも `category_id`・`fixed_version_id` を含まない。カスタムフィールド自体の「必須」（`always`）を含む |
| [2-3] | [2-2] の答えが、新しいチケットの画面と同じ（必須の印の付いた標準の項目・カスタムフィールド、出すカスタムフィールドの欄、読み取り専用の項目の欄が出ない、選べるステータス） |
| [2-4] | 初めのステータス: `feature` は `new`。`bug` はトラッカーの既定（`doing`）が選べないので選べる最初の `new`。どちらも画面の初めに選ばれたステータスと同じ |
| [2-5] | 出す項目: `feature` の `enabled_standard_fields` に、トラッカーで使わない進捗率・権限の無い親チケットが無く、読み取り専用の開始日はある。題名・優先度は入り（5.0 でも）、プロジェクト・トラッカー・プライベートの印は入らない。画面にも期日の欄がある。`custom_field_ids` とプロジェクトの `custom_fields` に `hidden` が無い。システム管理者には `hidden` が出る |
| [2-6] | 選択肢: `list` は `value`・`label` が `alpha`・`beta`。`user` は `value` がユーザーの ID の文字、`label` が名前で、「<< 自分 >>」は入らない。文字の形式は空 |
| [2-7] | 本体の作成: 必須（期日・`req`・`always`）が抜けると 422 で、誤りの数が API の必須の数と同じ。そろえると 201 |
| [2-8] | カテゴリーと割り当てられるバージョンを足すと、`category_id`・`fixed_version_id` が必須に入り、画面の必須の印とも同じ |
| [2-9] | `creatable`: `mgr` は両方 `true`、`bug-only` は `bug` だけ `true`、閲覧だけの人は全部 `false`（トラッカーは返す）、終了したプロジェクトは全部 `false` |
| [2-10] | XML: 配列の要素名（`new_issue_field`・`tracker`・`status`・`field`・`id`）と、`not_found` の形 |
| [2-11] | 引数の誤りは 422 と文（無い・数字でない・空の要素〔末尾も〕・101 個）。重なりをまとめて 100 個なら 200。配列の形（`project_ids[]=`）も受ける |
| [2-12] | 未認証は 401 |
| [2-13] | トラッカーが無いプロジェクトは、`trackers`・`custom_fields` が空（`not_found` にしない） |
| [2-14] | ロールが 2 つある人: 両方のロールで同じ決まりはそのまま効く。片方が必須・片方が読み取り専用の項目は必須。片方のロールにしか無い決まりは効かない。画面の必須の印と同じ |
| [2-15] | ワークフローで題名を読み取り専用にすると、`read_only_fields` に `subject` が入り、`enabled_standard_fields` にも残る。画面に題名の欄が出ない |

試験の前に 2 段階認証が必須なら、試験の間だけ任意にして、終わったら戻す。システム管理者に API キーが無かったら、試験で作った API キーを終わったら消す。

```ruby
# New Issue Fields API: 項目の決まりが新しいチケットの画面・本体の作成と合うか（Runner から API と画面を呼ぶ）
require 'nokogiri'

PREFIX = 'nif-test'
PASSWORD = 'NewFields-Test-1234'
# いつも必須の項目（API の必須には入れない）
ALWAYS = %w[project_id tracker_id subject priority_id status_id is_private]

def cleanup
  Project.where("identifier LIKE ?", "#{PREFIX}%").order(:id => :desc).each(&:destroy)
  Tracker.where("name LIKE ?", "#{PREFIX}%").each(&:destroy)
  IssueStatus.where("name LIKE ?", "#{PREFIX}%").each(&:destroy)
  Role.where("name LIKE ?", "#{PREFIX}%").each(&:destroy)
  IssueCustomField.where("name LIKE ?", "#{PREFIX}%").each(&:destroy)
  User.where("login LIKE ?", "#{PREFIX}%").each(&:destroy)
end

def result(id)
  ok, reason = yield
  puts(ok ? "[#{id}] OK" : "[#{id}] NG: #{reason}")
rescue => e
  puts "[#{id}] NG: #{e.class}: #{e.message} #{e.backtrace.first}"
end

# Redmine をサブディレクトリの下で動かしているとき（RAILS_RELATIVE_URL_ROOT）は、ログインの cookie の path もその下になる。
# 実際の要求と同じ形で呼ぶよう、アプリをその下に置き、呼ぶ道の頭に付ける（サブディレクトリが無ければ PFX は空）
PFX = Redmine::Utils.relative_url_root.to_s
APP = PFX.empty? ? Rails.application : Rack::URLMap.new(PFX => Rails.application)

$api = ActionDispatch::Integration::Session.new(APP)
$api.host = 'localhost'

def call_api(key, query, format = 'json')
  headers = key ? { 'X-Redmine-API-Key' => key } : {}
  $api.get "#{PFX}/new_issue_fields.#{format}?#{query}", :headers => headers
  body = $api.response.body
  body = (JSON.parse(body) rescue {}) if format == 'json'
  [$api.response.status, body]
end

def fields_of(key, ids)
  status, body = call_api(key, "project_ids=#{ids.join(',')}")
  raise "status #{status} #{body}" unless status == 200

  body['new_issue_fields']
end

def proj(list, project)
  list.find { |x| x['project']['id'] == project.id }
end

def trk(p, tracker)
  p['trackers'].find { |t| t['id'] == tracker.id }
end

def sts(t, status)
  t['statuses'].find { |s| s['id'] == status.id }
end

# 画面にログインした利用者
def web_login(login)
  s = ActionDispatch::Integration::Session.new(APP)
  s.host = 'localhost'
  s.get "#{PFX}/login"
  token = s.response.body[/name="authenticity_token" value="([^"]+)"/, 1]
  s.post "#{PFX}/login", :params => { :username => login, :password => PASSWORD, :authenticity_token => CGI.unescapeHTML(token.to_s) }
  raise "login failed: #{login} #{s.response.status} #{s.response.location}" unless s.response.status == 302 && s.response.location.to_s !~ %r{/login}

  s
end

# 新しいチケットの画面の、必須の印・出す欄・ステータスの選択肢
def new_issue_form(sess, project, tracker, status = nil)
  issue = { :tracker_id => tracker.id }
  issue[:status_id] = status.id if status
  sess.get "#{PFX}/projects/#{project.identifier}/issues/new", :params => { :issue => issue }
  raise "form status #{sess.response.status}" unless sess.response.status == 200

  doc = Nokogiri::HTML(sess.response.body)
  required = doc.css('label').select { |l| l.at_css('span.required') }.map { |l| l['for'].to_s }
  selected = doc.at_css('select#issue_status_id option[selected]')
  {
    :required_fields => (required.map { |f| f[/\Aissue_([a-z_]+)\z/, 1] }.compact - ALWAYS).sort,
    :required_cf_ids => required.map { |f| f[/\Aissue_custom_field_values_(\d+)\z/, 1] }.compact.map(&:to_i).sort,
    :ids => doc.css('[id]').map { |e| e['id'] },
    :cf_ids => doc.css('[id^="issue_custom_field_values_"]').map { |e| e['id'][/\Aissue_custom_field_values_(\d+)/, 1] }.compact.map(&:to_i).uniq.sort,
    :status_options => doc.css('select#issue_status_id option').map { |o| o['value'].to_i },
    :selected_status => selected ? selected['value'].to_i : nil
  }
end

old_rest = Setting.rest_api_enabled
old_twofa = Setting.twofa
admin = User.where(:admin => true, :status => User::STATUS_ACTIVE).first
# 試験の前に API キーが無かったら、試験で作った API キーを後で消す
admin_had_key = Token.where(:user_id => admin.id, :action => 'api').exists?
Setting.rest_api_enabled = '1'
# 2 段階認証が必須だと画面にログインできないので、試験の間は任意にする（後で戻す）
Setting.twofa = '1' if Setting.twofa == '2'
cleanup

begin
  priority = IssuePriority.default || IssuePriority.active.first

  s_new = IssueStatus.create!(:name => "#{PREFIX}-new")
  s_doing = IssueStatus.create!(:name => "#{PREFIX}-doing")
  t_feature = Tracker.new(:name => "#{PREFIX}-feature", :default_status => s_new)
  t_feature.core_fields = Tracker::CORE_FIELDS - %w[done_ratio]
  t_feature.save!
  t_bug = Tracker.create!(:name => "#{PREFIX}-bug", :default_status => s_doing)

  r_mgr = Role.create!(:name => "#{PREFIX}-mgr", :permissions => [:view_issues, :add_issues, :edit_issues], :issues_visibility => 'all')
  r_view = Role.create!(:name => "#{PREFIX}-view", :permissions => [:view_issues], :issues_visibility => 'all')
  r_bug = Role.new(:name => "#{PREFIX}-bug-only", :permissions => [:view_issues, :add_issues], :issues_visibility => 'all')
  r_bug.permissions_all_trackers = { 'view_issues' => '1', 'add_issues' => '0' }
  r_bug.permissions_tracker_ids = { 'add_issues' => [t_bug.id.to_s] }
  r_bug.save!
  r_other = Role.create!(:name => "#{PREFIX}-other", :permissions => [:view_issues], :issues_visibility => 'all')

  # 新しいチケットで選べるステータス（old_status_id 0 = 新しいチケット）
  [[t_feature, s_new], [t_feature, s_doing], [t_bug, s_new]].each do |tracker, status|
    WorkflowTransition.create!(:role_id => r_mgr.id, :tracker_id => tracker.id, :old_status_id => 0, :new_status_id => status.id)
  end

  mk_cf = lambda do |name, attrs = {}|
    IssueCustomField.create!({ :name => "#{PREFIX}-#{name}", :field_format => 'string', :is_for_all => true,
                               :tracker_ids => [t_feature.id] }.merge(attrs))
  end
  cf_req = mk_cf.call('req')
  cf_ro = mk_cf.call('ro')
  cf_always = mk_cf.call('always', :is_required => true)
  cf_hidden = mk_cf.call('hidden', :visible => false, :role_ids => [r_other.id])
  cf_list = mk_cf.call('list', :field_format => 'list', :possible_values => %w[alpha beta])
  cf_user = mk_cf.call('user', :field_format => 'user')

  rules = {
    s_new => { 'due_date' => 'required', cf_req.id.to_s => 'required', 'category_id' => 'required',
               'fixed_version_id' => 'required', 'start_date' => 'readonly', cf_ro.id.to_s => 'readonly' },
    s_doing => { 'estimated_hours' => 'required' }
  }
  rules.each do |status, fields|
    fields.each do |field, rule|
      WorkflowPermission.create!(:role_id => r_mgr.id, :tracker_id => t_feature.id, :old_status_id => status.id,
                                 :field_name => field, :rule => rule)
    end
  end

  mk_project = lambda do |name|
    Project.create!(:name => "#{PREFIX}-#{name}", :identifier => "#{PREFIX}-#{name}", :is_public => false,
                    :enabled_module_names => %w[issue_tracking], :tracker_ids => [t_feature.id, t_bug.id])
  end
  p1 = mk_project.call('p1')
  p_closed = mk_project.call('closed')
  p_other = mk_project.call('other')

  mk_user = lambda do |name|
    u = User.new(:firstname => name, :lastname => 'Test', :mail => "#{PREFIX}-#{name}@example.com")
    u.login = "#{PREFIX}-#{name}"
    u.password = u.password_confirmation = PASSWORD
    u.save!
    u
  end
  u_mgr = mk_user.call('mgr')
  u_view = mk_user.call('view')
  u_bug = mk_user.call('bug')
  Member.create!(:principal => u_mgr, :project => p1, :role_ids => [r_mgr.id])
  Member.create!(:principal => u_mgr, :project => p_closed, :role_ids => [r_mgr.id])
  Member.create!(:principal => u_view, :project => p1, :role_ids => [r_view.id])
  Member.create!(:principal => u_bug, :project => p1, :role_ids => [r_bug.id])
  p_closed.update_column(:status, Project::STATUS_CLOSED)

  k_mgr = u_mgr.api_key
  missing_id = Project.maximum(:id) + 1000
  web = web_login(u_mgr.login)

  result('2-1') do
    list = fields_of(k_mgr, [p1.id, p_other.id, missing_id, p1.id])
    ids = list.map { |x| x['project']['id'] }
    nf = list.select { |x| x['reason'] }
    pa = proj(list, p1)
    [ids == [p1.id, p_other.id, missing_id] &&
      nf == [{ 'project' => { 'id' => p_other.id }, 'reason' => 'not_found' }, { 'project' => { 'id' => missing_id }, 'reason' => 'not_found' }] &&
      pa['project']['name'] == p1.name && pa['trackers'].map { |t| t['id'] } == [t_feature.id, t_bug.id],
     "ids=#{ids} nf=#{nf} trackers=#{pa && pa['trackers'].map { |t| t['id'] }}"]
  end

  result('2-2') do
    f = trk(proj(fields_of(k_mgr, [p1.id]), p1), t_feature)
    a = sts(f, s_new)
    b = sts(f, s_doing)
    ok_new = a['required_fields'] == ['due_date'] &&
             a['required_custom_field_ids'].sort == [cf_req.id, cf_always.id].sort &&
             a['read_only_fields'] == ['start_date'] && a['read_only_custom_field_ids'] == [cf_ro.id]
    ok_doing = b['required_fields'] == ['estimated_hours'] && b['required_custom_field_ids'] == [cf_always.id] &&
               b['read_only_fields'] == [] && b['read_only_custom_field_ids'] == []
    [ok_new && ok_doing, "new=#{a} doing=#{b}"]
  end

  result('2-3') do
    f = trk(proj(fields_of(k_mgr, [p1.id]), p1), t_feature)
    errors = []
    [s_new, s_doing].each do |status|
      s = sts(f, status)
      form = new_issue_form(web, p1, t_feature, status)
      errors << "#{status.name} required #{form[:required_fields]} != #{s['required_fields'].sort}" unless form[:required_fields] == s['required_fields'].sort
      errors << "#{status.name} required cf #{form[:required_cf_ids]} != #{s['required_custom_field_ids'].sort}" unless form[:required_cf_ids] == s['required_custom_field_ids'].sort
      shown_cf = (f['custom_field_ids'] - s['read_only_custom_field_ids']).sort
      errors << "#{status.name} cf #{form[:cf_ids]} != #{shown_cf}" unless form[:cf_ids] == shown_cf
      ro_shown = s['read_only_fields'].select { |name| form[:ids].include?("issue_#{name}") }
      errors << "#{status.name} read-only shown #{ro_shown}" unless ro_shown.empty?
      errors << "#{status.name} statuses #{form[:status_options]}" unless form[:status_options] == f['statuses'].map { |x| x['id'] }
    end
    [errors.empty?, errors.join(' / ')]
  end

  result('2-4') do
    pa = proj(fields_of(k_mgr, [p1.id]), p1)
    f = trk(pa, t_feature)
    b = trk(pa, t_bug)
    form_f = new_issue_form(web, p1, t_feature)
    form_b = new_issue_form(web, p1, t_bug)
    [f['default_status']['id'] == s_new.id && f['statuses'].map { |x| x['id'] } == [s_new.id, s_doing.id] &&
      b['default_status']['id'] == s_new.id && b['statuses'].map { |x| x['id'] } == [s_new.id] &&
      form_f[:selected_status] == s_new.id && form_b[:selected_status] == s_new.id,
     "feature=#{f['default_status']} #{f['statuses'].map { |x| x['id'] }} bug=#{b['default_status']} #{b['statuses'].map { |x| x['id'] }} form=#{form_f[:selected_status]},#{form_b[:selected_status]}"]
  end

  result('2-5') do
    pa = proj(fields_of(k_mgr, [p1.id]), p1)
    f = trk(pa, t_feature)
    enabled = f['enabled_standard_fields']
    form = new_issue_form(web, p1, t_feature, s_doing)
    cf_ids = [cf_req, cf_ro, cf_always, cf_list, cf_user].map(&:id).sort
    pa_admin = proj(fields_of(admin.api_key, [p1.id]), p1)
    # 題名・優先度も入る（5.0 は優先度をトラッカーで外せないので、いつも入る）
    ok = !enabled.include?('done_ratio') && !enabled.include?('parent_issue_id') &&
         %w[subject priority_id start_date due_date estimated_hours].all? { |n| enabled.include?(n) } &&
         !(enabled & %w[project_id tracker_id is_private]).any? &&
         !form[:ids].include?('issue_done_ratio') && !form[:ids].include?('issue_parent_issue_id') &&
         form[:ids].include?('issue_due_date') &&
         f['custom_field_ids'].sort == cf_ids && pa['custom_fields'].map { |c| c['id'] }.sort == cf_ids &&
         trk(pa, t_bug)['custom_field_ids'] == [] &&
         trk(pa_admin, t_feature)['custom_field_ids'].include?(cf_hidden.id) &&
         pa_admin['custom_fields'].any? { |c| c['id'] == cf_hidden.id }
    [ok, "enabled=#{enabled} cf=#{f['custom_field_ids']} defs=#{pa['custom_fields'].map { |c| c['id'] }} admin=#{trk(pa_admin, t_feature)['custom_field_ids']}"]
  end

  result('2-6') do
    defs = proj(fields_of(k_mgr, [p1.id]), p1)['custom_fields'].index_by { |c| c['id'] }
    list = defs[cf_list.id]
    user = defs[cf_user.id]
    str = defs[cf_req.id]
    ok = list['field_format'] == 'list' && list['multiple'] == false &&
         list['possible_values'] == [{ 'value' => 'alpha', 'label' => 'alpha' }, { 'value' => 'beta', 'label' => 'beta' }] &&
         user['field_format'] == 'user' && user['possible_values'].include?({ 'value' => u_mgr.id.to_s, 'label' => u_mgr.name }) &&
         # 本体の画面が先頭に足す「<< 自分 >>」は入れない（同じ値が 2 回出ない）
         user['possible_values'].none? { |v| v['label'].start_with?('<<') } &&
         user['possible_values'].map { |v| v['value'] }.uniq.size == user['possible_values'].size &&
         str['field_format'] == 'string' && str['possible_values'] == []
    [ok, "list=#{list} user=#{user} str=#{str}"]
  end

  result('2-7') do
    s = sts(trk(proj(fields_of(k_mgr, [p1.id]), p1), t_feature), s_new)
    required_count = s['required_fields'].size + s['required_custom_field_ids'].size
    headers = { 'X-Redmine-API-Key' => k_mgr, 'CONTENT_TYPE' => 'application/json' }
    body = { 'issue' => { 'project_id' => p1.id, 'tracker_id' => t_feature.id, 'subject' => "#{PREFIX} create", 'priority_id' => priority.id } }
    $api.post "#{PFX}/issues.json", :params => body.to_json, :headers => headers
    st1 = $api.response.status
    errors = (JSON.parse($api.response.body)['errors'] rescue [])
    body['issue']['due_date'] = (Date.today + 30).to_s  # 開始日は作成日になるので、その後の日
    body['issue']['custom_fields'] = [{ 'id' => cf_req.id, 'value' => 'x' }, { 'id' => cf_always.id, 'value' => 'y' }]
    $api.post "#{PFX}/issues.json", :params => body.to_json, :headers => headers
    st2 = $api.response.status
    [st1 == 422 && errors.size == required_count && required_count == 3 && st2 == 201,
     "without=#{st1} #{errors} required=#{required_count} with=#{st2} #{$api.response.body[0, 200]}"]
  end

  result('2-8') do
    IssueCategory.create!(:project => p1, :name => "#{PREFIX}-cat")
    Version.create!(:project => p1, :name => "#{PREFIX}-ver")
    s = sts(trk(proj(fields_of(k_mgr, [p1.id]), p1), t_feature), s_new)
    form = new_issue_form(web, p1, t_feature, s_new)
    [s['required_fields'].sort == %w[category_id due_date fixed_version_id] && form[:required_fields] == s['required_fields'].sort,
     "api=#{s['required_fields']} form=#{form[:required_fields]}"]
  end

  result('2-9') do
    creatable = lambda do |user, project|
      p = proj(fields_of(user.api_key, [project.id]), project)
      p['trackers'].map { |t| [t['id'], t['creatable']] }.to_h
    end
    mgr = creatable.call(u_mgr, p1)
    bug = creatable.call(u_bug, p1)
    view = creatable.call(u_view, p1)
    closed = creatable.call(u_mgr, p_closed)
    [mgr == { t_feature.id => true, t_bug.id => true } && bug == { t_feature.id => false, t_bug.id => true } &&
      view == { t_feature.id => false, t_bug.id => false } && closed == { t_feature.id => false, t_bug.id => false },
     "mgr=#{mgr} bug=#{bug} view=#{view} closed=#{closed}"]
  end

  result('2-10') do
    status, xml = call_api(k_mgr, "project_ids=#{p1.id},#{p_other.id}", 'xml')
    doc = Nokogiri::XML(xml)
    feature = doc.xpath("//new_issue_field/trackers/tracker[id='#{t_feature.id}']").first
    st = feature && feature.xpath("statuses/status[id='#{s_new.id}']").first
    nf = doc.xpath("//new_issue_field[project/@id='#{p_other.id}']").first
    ok = status == 200 && doc.root.name == 'new_issue_fields' && doc.root['type'] == 'array' &&
         doc.xpath("//new_issue_field/project[@id='#{p1.id}']/@name").map(&:value) == [p1.name] &&
         st && st.xpath('required_fields/field').map(&:text).include?('due_date') &&
         st.xpath('required_custom_field_ids/id').map { |n| n.text.to_i }.include?(cf_req.id) &&
         feature.xpath('custom_field_ids/id').size == 5 &&
         nf && nf.xpath('reason').text == 'not_found' && nf.xpath('trackers').empty?
    [ok, "status=#{status} #{xml[0, 300]}"]
  end

  result('2-11') do
    cases = {
      '' => [422, 'project_ids is required'],
      'project_ids=' => [422, 'project_ids is required'],
      'project_ids=a' => [422, 'project_ids must be a list of integers'],
      'project_ids=1,,2' => [422, 'project_ids must be a list of integers'],
      'project_ids=1,2,' => [422, 'project_ids must be a list of integers'],
      'project_ids=,' => [422, 'project_ids is required'],
      'project_ids=' + (1..101).to_a.join(',') => [422, 'project_ids can have at most 100 items'],
      'project_ids=' + ((1..100).to_a + [1]).join(',') => [200, nil],
      "project_ids[]=#{p1.id}&project_ids[]=#{p1.id}" => [200, nil]
    }
    bad = cases.reject do |query, (code, msg)|
      status, body = call_api(k_mgr, query)
      status == code && (msg ? body['errors'] == [msg] : body['new_issue_fields'].is_a?(Array))
    end
    _, arr = call_api(k_mgr, "project_ids[]=#{p1.id}&project_ids[]=#{p1.id}")
    [bad.empty? && arr['new_issue_fields'].size == 1, "bad=#{bad.keys.map { |k| k[0, 40] }}"]
  end

  result('2-12') do
    status, = call_api(nil, "project_ids=#{p1.id}")
    status_xml, = call_api(nil, "project_ids=#{p1.id}", 'xml')
    [status == 401 && status_xml == 401, "json=#{status} xml=#{status_xml}"]
  end

  result('2-13') do
    p_none = Project.create!(:name => "#{PREFIX}-none", :identifier => "#{PREFIX}-none", :is_public => false,
                             :enabled_module_names => %w[issue_tracking], :tracker_ids => [])
    Member.create!(:principal => u_mgr, :project => p_none, :role_ids => [r_mgr.id])
    pa = proj(fields_of(k_mgr, [p_none.id]), p_none)
    [pa && pa['reason'].nil? && pa['trackers'] == [] && pa['custom_fields'] == [], "p=#{pa}"]
  end

  result('2-14') do
    # 2 つ目のロール: 新しいチケットで feature の new を選べる。期日・開始日が必須、ro が読み取り専用（req・カテゴリー・対象バージョンの決まりは無い）
    r_mgr2 = Role.create!(:name => "#{PREFIX}-mgr2", :permissions => [:view_issues, :add_issues, :edit_issues], :issues_visibility => 'all')
    WorkflowTransition.create!(:role_id => r_mgr2.id, :tracker_id => t_feature.id, :old_status_id => 0, :new_status_id => s_new.id)
    { 'due_date' => 'required', 'start_date' => 'required', cf_ro.id.to_s => 'readonly' }.each do |field, rule|
      WorkflowPermission.create!(:role_id => r_mgr2.id, :tracker_id => t_feature.id, :old_status_id => s_new.id,
                                 :field_name => field, :rule => rule)
    end
    u_multi = mk_user.call('multi')
    Member.create!(:principal => u_multi, :project => p1, :role_ids => [r_mgr.id, r_mgr2.id])
    s = sts(trk(proj(fields_of(u_multi.api_key, [p1.id]), p1), t_feature), s_new)
    form = new_issue_form(web_login(u_multi.login), p1, t_feature, s_new)
    # 両方のロールで同じ決まりはそのまま。必須と読み取り専用で分かれた開始日は必須。片方にしか無い決まりは効かない
    ok = s['required_fields'].sort == %w[due_date start_date] && s['read_only_fields'] == [] &&
         s['required_custom_field_ids'] == [cf_always.id] && s['read_only_custom_field_ids'] == [cf_ro.id] &&
         form[:required_fields] == s['required_fields'].sort && form[:required_cf_ids] == s['required_custom_field_ids'].sort
    [ok, "api=#{s} form=#{form[:required_fields]} #{form[:required_cf_ids]}"]
  end

  result('2-15') do
    # bug の new で題名を読み取り専用にする
    WorkflowPermission.create!(:role_id => r_mgr.id, :tracker_id => t_bug.id, :old_status_id => s_new.id,
                               :field_name => 'subject', :rule => 'readonly')
    b = trk(proj(fields_of(k_mgr, [p1.id]), p1), t_bug)
    s = sts(b, s_new)
    form = new_issue_form(web, p1, t_bug)
    [b['enabled_standard_fields'].include?('subject') && s['read_only_fields'] == ['subject'] &&
      !s['required_fields'].include?('subject') && !form[:ids].include?('issue_subject'),
     "enabled=#{b['enabled_standard_fields']} status=#{s} form_subject=#{form[:ids].include?('issue_subject')}"]
  end
ensure
  cleanup
  Token.where(:user_id => admin.id, :action => 'api').delete_all unless admin_had_key
  Setting.twofa = old_twofa
  Setting.rest_api_enabled = old_rest
end
```

**期待結果:** `[2-1] OK` 〜 `[2-15] OK` がすべて出る

---

## 3. HTTP テスト

### 用意（HTTP テスト）

[3-1]・[3-2] で渡すプロジェクトを作る（プロジェクトが 1 つも無い Redmine でも流せるように）。前に止まって残っていたら、先に消してから作る。

```powershell
$h = @{'X-Redmine-API-Key'='{ApiKey}'}
Invoke-WebRequest -Uri '{BaseUrl}/projects/nif-http.json' -Method Delete -Headers $h -SkipHttpErrorCheck | Out-Null
$body = @{ project = @{ name = 'nif-http'; identifier = 'nif-http' } } | ConvertTo-Json
$pid1 = (Invoke-RestMethod -Uri '{BaseUrl}/projects.json' -Method Post -Headers $h -Body $body -ContentType 'application/json').project.id
Write-Host "created: $($pid1 -gt 0)"
```

**期待結果:** `created: True`

### [3-1] JSON で返る

用意で作ったプロジェクトの ID を渡す。

```powershell
$h = @{'X-Redmine-API-Key'='{ApiKey}'}
$pid1 = (Invoke-RestMethod -Uri '{BaseUrl}/projects/nif-http.json' -Headers $h).project.id
$r = Invoke-WebRequest -Uri "{BaseUrl}/new_issue_fields.json?project_ids=$pid1" -Headers $h -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json
Write-Host "status: $($r.StatusCode)"
Write-Host "project: $($j.new_issue_fields[0].project.id -eq $pid1)"
Write-Host "has_trackers: $($j.new_issue_fields[0].PSObject.Properties.Name -contains 'trackers')"
```

**期待結果:**
- `status: 200`
- `project: True`
- `has_trackers: True`

### [3-2] XML で返る

```powershell
$h = @{'X-Redmine-API-Key'='{ApiKey}'}
$pid1 = (Invoke-RestMethod -Uri '{BaseUrl}/projects/nif-http.json' -Headers $h).project.id
$r = Invoke-WebRequest -Uri "{BaseUrl}/new_issue_fields.xml?project_ids=$pid1" -Headers $h -SkipHttpErrorCheck
Write-Host "status: $($r.StatusCode)"
Write-Host "root: $($r.Content -match '<new_issue_fields type=\"array\"')"
```

**期待結果:**
- `status: 200`
- `root: True`

### [3-3] 数字でない ID は 422 で理由が返る

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/new_issue_fields.json?project_ids=a' -Headers @{'X-Redmine-API-Key'='{ApiKey}'} -SkipHttpErrorCheck
Write-Host "status: $($r.StatusCode)"
Write-Host "errors: $(($r.Content | ConvertFrom-Json).errors -join ', ')"
```

**期待結果:**
- `status: 422`
- `errors: project_ids must be a list of integers`

### [3-4] 101 個は 422

```powershell
$ids = (1..101) -join ','
$r = Invoke-WebRequest -Uri "{BaseUrl}/new_issue_fields.json?project_ids=$ids" -Headers @{'X-Redmine-API-Key'='{ApiKey}'} -SkipHttpErrorCheck
Write-Host "status: $($r.StatusCode)"
Write-Host "errors: $(($r.Content | ConvertFrom-Json).errors -join ', ')"
```

**期待結果:**
- `status: 422`
- `errors: project_ids can have at most 100 items`

### [3-5] 未認証は 401

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/new_issue_fields.json?project_ids=1' -SkipHttpErrorCheck
Write-Host "status: $($r.StatusCode)"
```

**期待結果:** `status: 401`

### 後片付け（HTTP テスト）

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/projects/nif-http.json' -Method Delete -Headers @{'X-Redmine-API-Key'='{ApiKey}'} -SkipHttpErrorCheck
Write-Host "status: $($r.StatusCode)"
```

**期待結果:** `status: 204`

---

## テスト実行方法

1. フェーズ 0: Runner テストの流し方を確かめる（Puma は止めない）
2. フェーズ 1: Runner テスト（構成）を実行
3. フェーズ 2: Runner テスト（API と新しいチケットの画面を呼んで比べる）を実行
4. フェーズ 3: HTTP テストを実行

### テストデータの管理

- バッチ 2 は、名前・識別子・ログインが `nif-test` で始まるステータス・トラッカー・ロール・カスタムフィールド・プロジェクト・ユーザーを作り、最初と最後（`ensure`）に消す。ワークフロー・チケット・カテゴリー・バージョンは、ロール・トラッカー・プロジェクトと一緒に消える。途中で止まっても、流し直せば最初に消してから作り直す
- バッチ 2 は REST API の設定を一時的に有効にし、最後に元の値に戻す
- カスタムフィールドは「すべてのプロジェクト」向けに作るが、テスト用のトラッカーだけで使うので、ほかのプロジェクトのチケットには影響しない
- HTTP テストは、用意でプロジェクト `nif-http` を作り、後片付けで消す

### Runner テスト実行時の注意事項

- バッチごとに 1 つのスクリプトにまとめ、各テストの結果を `[1-1] OK` / `[1-1] NG: <理由>` の形で出す。1 つのテストが例外で止まっても、後続のテストは流れるように、テストごとに `begin`〜`rescue` で囲む
- スクリプトはファイルにして渡す（フェーズ 0）。bash の引数に Ruby のコードを直接書くと、`!` が履歴展開されたり引用符がずれたりする
- SQLite のロックエラーが出たときは、少し待ってそのバッチを流し直す（フェーズ 0）
- [2-3]・[2-4]・[2-8] は、画面の HTML の作り（必須の印 `label span.required`・欄の `id`・ステータスの `select#issue_status_id`）を読む。Redmine の版で HTML の作りが変わって NG になったときは、まず画面を開いて、API の答えと画面の必須の印が合っているかを目で見て、スクリプトの読み方を直す
