# Issues Bulk Write API テスト仕様書

## 概要

`POST /issues/bulk_write` のテスト仕様。複数の Issue の作成/更新を 1 リクエストで完結させるエンドポイント。

Redmine 本体の POST /issues.json は notes をサポートせず、また 1 リクエスト = 1 Issue のため、大量作成/更新のシナリオで認証・セッション・DB 接続のオーバヘッドが N 倍になる問題を解消するために追加された。

## 機能の内部実装

| 項目 | 値 |
|------|-----|
| Controller | `IssuesBulkWriteController` |
| ファイル | `app/controllers/issues_bulk_write_controller.rb` |
| ルーティング | `POST /issues/bulk_write` |
| View ファイル | `app/views/issues_bulk_write/create.api.rsb` |
| 認証 | API キー必須（`accept_api_auth :create`） |
| レスポンス形式 | JSON / XML 両対応 |
| 全部取り消し（`"atomic": true`） | `app/models/atomic_issue_creator.rb`（取引・セーブポイント・行の確かめ・フックの順）、`app/models/issue_create_builder.rb`（ふつうの道と共通の組み立て） |
| 依頼番号 | `app/models/bulk_write_request.rb`・`db/migrate/011_create_bulk_write_requests.rb`（表 `bulk_write_requests`） |
| 結果の問い合わせ | `BulkWriteRequestsController`（`GET /bulk_write_requests/:request_id`、`app/views/bulk_write_requests/show.api.rsb`） |
| 返事の組み立て | `app/helpers/bulk_write_helper.rb` |

### リクエスト

```json
{
  "operations": [
    { "op": "create", "issue": { "project_id": 1, "tracker_id": 2, "subject": "...", "notes": "..." } },
    { "op": "update", "id": 123, "issue": { "subject": "...", "notes": "..." } }
  ]
}
```

### レスポンス (200)

```json
{
  "results": [
    { "index": 0, "op": "create", "success": true, "issue": { "id": 100, ... } },
    { "index": 1, "op": "update", "success": false, "errors": ["Subject cannot be blank"] }
  ]
}
```

### Redmine 本体との差分

| 項目 | 本体 | bulk_write |
|------|------|-----------|
| `notes` on create | silent no-op (init_journal 未呼び出し) | init_journal で明示処理、journal に載る |
| Response | 単一 issue | operations 配列に対応した results 配列 |
| Partial success | N/A (1 issue のみ) | 各 op 独立、成功/失敗を個別に返す |
| 権限チェック | `authorize` before_action | 明示的な `User.current.allowed_to?` |
| 主要処理 | 標準 `IssuesController#create/#update` | 上記を踏襲、time_entry/attachments 未サポート |

### 未サポート機能 (v1)

- `time_entry`（1 API 呼び出しで時間記録も同時作成）
- `attachments` / `uploads`
- `copy_from`（Issue コピー）
- `include=xxx` パラメータ（response の追加フィールド）

## 環境パラメータ

接続先（BaseUrl）と管理者の認証情報は実行環境から注入する（プレースホルダの契約は `test/README.md`）。HTTP 例の相対パスは BaseUrl に続けて実行する。

## テスト前提条件

### テストデータ（HTTP テストの用意で作る）

| データ | 用途 |
|-------|------|
| プロジェクト `ibw-spec-<印>`（JSON の `ProjectId`） | テスト用プロジェクト |
| トラッカー: 既存の並び順の先頭（`TrackerId`） | 既存を使用 |
| カスタムフィールド `IBW_Spec_CF_String_<印>` (issue, string。`CfStringId`) | Redmine 標準 CF |
| カスタムフィールド `IBW_Spec_CF_List_<印>` (issue, list, values: ["A", "B", "C"]。`CfListId`) | list 型 CF |
| ユーザー writer（用意で作るロール: 閲覧・追加・編集・注記。API キー `WriterKey`） | 権限あり |
| ユーザー viewer（用意で作るロール: 閲覧だけ。API キー `ViewerKey`） | 権限なし |
| ユーザー atomic（用意で作るロール: 閲覧・追加・編集・注記・子チケットの管理。API キー `AtomicKey`・番号 `AtomicId`） | 全部取り消しの試験（2.G） |
| トラッカー `IBW_Spec_OtherTracker_<印>`（プロジェクトでは使わない。`OtherTrackerId`） | 使えないトラッカー（2.G） |
| カスタムフィールド `IBW_Spec_CF_Off_<印>`（issue, string。プロジェクトで使わない。`CfOffId`） | 当てられないカスタムフィールド（2.G） |
| 既存 Issue #X・#Y・#Z・#W・#P・#Q（`IssueX` など） | update 系・等価性の試験 |

writer には「子チケットの管理」が無く、writer・atomic のどちらにも「プライベートチケットの設定」が無い（2.G で当てられない項目に使う）。

`<印>` は `SecureRandom.hex(3)` の 6 桁。HTTP テストの前に用意を流し、あとで後片付けを流す（その場で作って消す）。

## 1. Runner テスト

### [1-1] コントローラクラスの存在確認

**確認方法:**
```ruby
loc = IssuesBulkWriteController.instance_method(:create).source_location
puts loc.first.include?('plugins/redmine_studio_plugin/app/controllers/issues_bulk_write_controller.rb') ? 'PASS' : "FAIL: #{loc.inspect}"
```

**期待結果:**
- 定義元パスが `plugins/redmine_studio_plugin/app/controllers/issues_bulk_write_controller.rb` を含む（`PASS`）

### [1-2] ルーティングの登録確認

**確認方法:**
```ruby
r = Rails.application.routes.recognize_path('/issues/bulk_write', method: :post)
puts r[:controller] == 'issues_bulk_write' && r[:action] == 'create' ? 'PASS' : "FAIL: #{r.inspect}"
```

**期待結果:**
- `{controller: "issues_bulk_write", action: "create"}` が返る（`PASS`）

### [1-3] View ファイルの存在確認

**確認方法:**
```ruby
puts File.exist?(Rails.root.join('plugins', 'redmine_studio_plugin', 'app', 'views', 'issues_bulk_write', 'create.api.rsb')) ? 'PASS' : 'FAIL'
```

**期待結果:**
- true（`PASS`）

### [1-4] 結果の問い合わせのルーティング

**確認方法:**
```ruby
r = Rails.application.routes.recognize_path('/bulk_write_requests/abc_DEF-1.json', method: :get)
max = Rails.application.routes.recognize_path("/bulk_write_requests/#{'a' * 64}.json", method: :get)
bad = begin; Rails.application.routes.recognize_path("/bulk_write_requests/#{'a' * 65}.json", method: :get)[:controller]; rescue ActionController::RoutingError; nil; end
puts r[:controller] == 'bulk_write_requests' && r[:action] == 'show' && r[:request_id] == 'abc_DEF-1' &&
     max[:controller] == 'bulk_write_requests' && max[:request_id] == 'a' * 64 && bad != 'bulk_write_requests' ? 'PASS' : "FAIL: #{r.inspect} #{max.inspect} #{bad.inspect}"
```

**期待結果:**
- `{controller: "bulk_write_requests", action: "show", request_id: "abc_DEF-1"}` が返る。64 文字ちょうどの番号は当たり、65 文字の番号は当たらない（`PASS`）

### [1-5] 依頼番号の表

**確認方法:**
```ruby
c = ActiveRecord::Base.connection
ok = c.table_exists?(:bulk_write_requests) &&
     c.indexes(:bulk_write_requests).any? { |i| i.unique && i.columns == %w[user_id request_id] }
puts ok ? 'PASS' : 'FAIL'
```

**期待結果:**
- 表 `bulk_write_requests` があり、（`user_id`, `request_id`）に重複を許さない索引がある（`PASS`）

### [1-6] 保存の後のフックと通知は確定の後だけ

HTTP テストの用意を流した後に、1 つの `rails runner` で流す（引用符を含むので、コードをファイルにしてコンテナにコピーし、`rails runner <ファイル>` で流す）。全部取り消しの部品を直接呼び、フックの呼ばれ方と、送られたメールの数を数える。メールはこの runner の中だけ、送らずに数える設定にする。通知する事柄の設定は一時的に変え、最後に戻す。

**確認方法:**
```ruby
prj = Project.where('identifier LIKE ?', 'ibw-spec-%').order(:id).last
u = User.where('login LIKE ?', 'ibw_spec_atomic_%').order(:id).last
tracker_id = prj.trackers.first.id
User.current = u
u.update_columns(mail_notification: 'all')
u.pref.no_self_notified = false
u.pref.save!
events = Setting.notified_events
ActionMailer::Base.delivery_method = :test
ActionMailer::Base.perform_deliveries = true
ActiveJob::Base.queue_adapter = :inline
run = lambda do |second_subject|
  calls = []
  hook = ->(name, _context) { calls << name }
  ops = [{ 'op' => 'create', 'key' => 'r1', 'issue' => { 'project_id' => prj.id, 'tracker_id' => tracker_id, 'subject' => 'BulkWrite_1-6_a' } },
         { 'op' => 'create', 'key' => 'r2', 'issue' => { 'project_id' => prj.id, 'tracker_id' => tracker_id, 'subject' => second_subject } }]
  rid = "ibw-spec-#{SecureRandom.hex(8)}"
  ActionMailer::Base.deliveries.clear
  out = AtomicIssueCreator.new(u, rid, AtomicIssueCreator.parse_request(rid, ops), hook: hook).call
  [out.committed, calls, ActionMailer::Base.deliveries.size]
end
begin
  Setting.notified_events = events | ['issue_added']
  ok = run.call('BulkWrite_1-6_b')
  ng = run.call('')
ensure
  Setting.notified_events = events
end
b = :controller_issues_new_before_save
a = :controller_issues_new_after_save
pass = ok[0] == true && ok[1] == [b, b, a, a] && ok[2] >= 2 &&
       ng[0] == false && ng[1] == [b, b] && ng[2] == 0
puts pass ? 'PASS' : "FAIL: ok=#{ok.inspect} ng=#{ng.inspect}"
```

**期待結果:** `PASS`（次をすべて確かめる）
- 確定した組：`committed` が true。フックは「保存の前 → 保存の前 → 保存の後 → 保存の後」の順（保存の後のフックは、全部の行を作って確定した後に行の順で呼ぶ）。メールが 2 通以上送られる（送る設定が効いていることの確かめを兼ねる）
- 全部取り消しの組（2 行目の題名が空）：`committed` が false。保存の前のフックは 2 回呼ぶが、保存の後のフックは呼ばない。メールは 0 通
- 確定した組のメールが 0 通のときは、送る設定が効いていない。全部取り消しの組の 0 通も確かめにならないので、FAIL として原因を見る

### [1-7] 保存の前のフックの中の DB の誤りは、その行だけを戻す（セーブポイント）

[1-6] と同じく、HTTP テストの用意を流した後に、ファイルにした `rails runner` で流す。2 行目の保存の前のフックの中で、わざと失敗する SQL（無い表への SELECT）を流す。PostgreSQL では、取引の中で SQL が失敗すると、セーブポイントまで戻さない限り後の文がすべて断られる。行ごとのセーブポイントが効いていれば、3 行目は作れて、全部取り消しで `rolled_back` になる（取引が使えなくなった誤りや 503 にならない）。どの DB でも流す。PostgreSQL では [2-G-16] のとおり必ず流す。

**確認方法:**
```ruby
prj = Project.where('identifier LIKE ?', 'ibw-spec-%').order(:id).last
u = User.where('login LIKE ?', 'ibw_spec_atomic_%').order(:id).last
tracker_id = prj.trackers.first.id
User.current = u
before = Issue.where(project_id: prj.id).count
hook = lambda do |name, context|
  next unless name == :controller_issues_new_before_save && context[:issue].subject == 'BulkWrite_1-7_b'

  ActiveRecord::Base.connection.select_value('SELECT 1 FROM ibw_spec_no_such_table')
end
ops = %w[a b c].each_with_index.map do |s, i|
  { 'op' => 'create', 'key' => "r#{i + 1}", 'issue' => { 'project_id' => prj.id, 'tracker_id' => tracker_id, 'subject' => "BulkWrite_1-7_#{s}" } }
end
rid = "ibw-spec-#{SecureRandom.hex(8)}"
out = AtomicIssueCreator.new(u, rid, AtomicIssueCreator.parse_request(rid, ops), hook: hook).call
r = out.results.index_by { |x| x[:key] }
pass = out.status == :done && out.committed == false &&
       r['r1'][:reason] == 'rolled_back' &&
       r['r2'][:reason] == 'invalid' && r['r2'][:errors].size == 1 && r['r2'][:errors].first.start_with?('ActiveRecord::StatementInvalid') &&
       r['r3'][:reason] == 'rolled_back' &&
       Issue.where(project_id: prj.id).count == before && !BulkWriteRequest.where(request_id: rid).exists?
puts pass ? 'PASS' : "FAIL: #{out.status} #{out.results.map { |x| x.except(:issue) }.inspect}"
```

**期待結果:** `PASS`（次をすべて確かめる）
- 全体：`status == :done`（HTTP では 200。503 にしない）、`committed == false`
- 1 行目・3 行目：`reason == "rolled_back"`（3 行目は、2 行目の誤りの後も作れている）
- 2 行目：`reason == "invalid"`、`errors` が `ActiveRecord::StatementInvalid` で始まる文 1 つ
- チケットは 1 件も残らず、依頼番号の行も残らない

### [1-8] 保存の前のフックが行を巻き戻したときは、その行が invalid

[1-7] と同じ形で、2 行目の保存の前のフックが `ActiveRecord::Rollback` を投げる。行のセーブポイントがこの例外を飲み込むので、行の結果が空のまま残らないことを確かめる。

**確認方法:**
```ruby
prj = Project.where('identifier LIKE ?', 'ibw-spec-%').order(:id).last
u = User.where('login LIKE ?', 'ibw_spec_atomic_%').order(:id).last
tracker_id = prj.trackers.first.id
User.current = u
before = Issue.where(project_id: prj.id).count
hook = lambda do |name, context|
  raise ActiveRecord::Rollback if name == :controller_issues_new_before_save && context[:issue].subject == 'BulkWrite_1-8_b'
end
ops = %w[a b c].each_with_index.map do |s, i|
  { 'op' => 'create', 'key' => "r#{i + 1}", 'issue' => { 'project_id' => prj.id, 'tracker_id' => tracker_id, 'subject' => "BulkWrite_1-8_#{s}" } }
end
rid = "ibw-spec-#{SecureRandom.hex(8)}"
out = AtomicIssueCreator.new(u, rid, AtomicIssueCreator.parse_request(rid, ops), hook: hook).call
r = out.results.index_by { |x| x[:key] }
pass = out.status == :done && out.committed == false &&
       r['r1'][:reason] == 'rolled_back' &&
       r['r2'][:success] == false && r['r2'][:reason] == 'invalid' && r['r2'][:errors] == ['The row was rolled back before it was saved'] &&
       r['r3'][:reason] == 'rolled_back' &&
       Issue.where(project_id: prj.id).count == before
puts pass ? 'PASS' : "FAIL: #{out.status} #{out.results.map { |x| x.except(:issue) }.inspect}"
```

**期待結果:** `PASS`（次をすべて確かめる）
- 全体：`status == :done`、`committed == false`
- 2 行目：`success == false`・`reason == "invalid"`・`errors == ["The row was rolled back before it was saved"]`
- 1 行目・3 行目：`reason == "rolled_back"`。チケットは 1 件も残らない

## 2. HTTP テスト

**実行方法:** 下の用意を流して JSON を受け取り、各試験のブロックの `{ProjectId}`・`{WriterKey}` などを JSON の値に、`{BaseUrl}`・`{ApiKey}`（管理者）を実行環境の値にして流す。チケットの中身の確認は管理者の API キーで `GET /issues/<id>.json?include=journals` を見る。最後に後片付けを流す。

**用意（HTTP テストの前に 1 回）:** 前回の残りを消してから、上の「テストデータ」を作る。最後の行に JSON を出す。

```ruby
Project.where('identifier LIKE ?', 'ibw-spec-%').order(id: :desc).each(&:destroy)
BulkWriteRequest.where('request_id LIKE ?', 'ibw-spec-%').delete_all
User.where('login LIKE ?', 'ibw_spec_%').each(&:destroy)
Role.where('name LIKE ?', 'IBW_Spec_%').each(&:destroy)
IssueCustomField.where('name LIKE ?', 'IBW_Spec_%').each(&:destroy)
Tracker.where('name LIKE ?', 'IBW_Spec_%').each(&:destroy)
sfx = SecureRandom.hex(3)
admin = User.find(1)
tracker = Tracker.sorted.first
priority = IssuePriority.default || IssuePriority.active.first
prj = Project.new(name: "IBW_Spec_#{sfx}", identifier: "ibw-spec-#{sfx}", is_public: false)
prj.enabled_module_names = %w[issue_tracking]
prj.trackers = [tracker]
prj.save!
cf_s = IssueCustomField.create!(name: "IBW_Spec_CF_String_#{sfx}", field_format: 'string', is_for_all: false, visible: true, projects: [prj], trackers: [tracker])
cf_l = IssueCustomField.create!(name: "IBW_Spec_CF_List_#{sfx}", field_format: 'list', possible_values: %w[A B C], is_for_all: false, visible: true, projects: [prj], trackers: [tracker])
w_role = Role.create!(name: "IBW_Spec_Writer_#{sfx}", permissions: [:view_issues, :add_issues, :edit_issues, :add_issue_notes], assignable: true)
v_role = Role.create!(name: "IBW_Spec_Viewer_#{sfx}", permissions: [:view_issues])
# エラー文を英語で比べるので、言語は en にする
mk_user = ->(name, role) {
  u = User.new(login: "ibw_spec_#{name}_#{sfx}", firstname: 'IBW', lastname: name, mail: "ibw_spec_#{name}_#{sfx}@example.com", status: User::STATUS_ACTIVE, language: 'en')
  u.password = u.password_confirmation = "Pw-#{sfx}-x9Z"
  u.save!
  Member.create!(principal: u, project: prj, roles: [role])
  [u, Token.create!(user: u, action: 'api').value]
}
writer, writer_key = mk_user.call('writer', w_role)
viewer, viewer_key = mk_user.call('viewer', v_role)
# 全部取り消し（2.G）で使うもの
a_role = Role.create!(name: "IBW_Spec_Atomic_#{sfx}", permissions: [:view_issues, :add_issues, :edit_issues, :add_issue_notes, :manage_subtasks], assignable: true)
atomic, atomic_key = mk_user.call('atomic', a_role)
other_tracker = Tracker.create!(name: "IBW_Spec_OtherTracker_#{sfx}", default_status: tracker.default_status)
cf_off = IssueCustomField.create!(name: "IBW_Spec_CF_Off_#{sfx}", field_format: 'string', is_for_all: false, visible: true, trackers: [tracker])
# 更新の試験で使うチケット（試験ごとに別のもの）
mk = ->(name, attrs = {}) { Issue.create!({ project: prj, tracker: tracker, subject: "BulkWrite_#{name}_#{sfx}", author: writer, priority: priority }.merge(attrs)).id }
puts({ Sfx: sfx, ProjectId: prj.id, TrackerId: tracker.id, StatusId: tracker.default_status.id, PriorityId: priority.id,
       CfStringId: cf_s.id, CfListId: cf_l.id, WriterId: writer.id, WriterKey: writer_key, ViewerKey: viewer_key,
       AtomicId: atomic.id, AtomicKey: atomic_key, OtherTrackerId: other_tracker.id, CfOffId: cf_off.id,
       IssueX: mk.call('Original'), IssueY: mk.call('Y'), IssueZ: mk.call('Z', assigned_to: writer), IssueW: mk.call('W'),
       IssueP: mk.call('E2_Orig'), IssueQ: mk.call('E2_Orig') }.to_json)
```

**後片付け（HTTP テストのあとに 1 回）:**

```ruby
Project.where('identifier LIKE ?', 'ibw-spec-%').order(id: :desc).each(&:destroy)
BulkWriteRequest.where('request_id LIKE ?', 'ibw-spec-%').delete_all
User.where('login LIKE ?', 'ibw_spec_%').each(&:destroy)
Role.where('name LIKE ?', 'IBW_Spec_%').each(&:destroy)
IssueCustomField.where('name LIKE ?', 'IBW_Spec_%').each(&:destroy)
Tracker.where('name LIKE ?', 'IBW_Spec_%').each(&:destroy)
puts 'cleanup: ok'
```

### 2.A create 系

#### [2-A-1] 単一 create (最小構成)

書き手（用意で作る writer。API キー `{WriterKey}`）で送る。

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2A1_Simple"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-A-1] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and $x.op -eq 'create' -and $x.issue.id -is [long] -and $x.issue.subject -eq 'BulkWrite_2A1_Simple' -and $x.issue.tracker.id -eq {TrackerId} -and $x.issue.status.id -eq {StatusId} -and $x.issue.author.id -eq {WriterId}) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-1] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- `results[0].op == "create"`
- `results[0].issue.id` が数値で存在
- `results[0].issue.subject == "BulkWrite_2A1_Simple"`
- `results[0].issue.tracker.id` が正常に設定されている（デフォルト tracker）
- `results[0].issue.status.id` が正常に設定されている（デフォルト status）
- `results[0].issue.author.id` が 書き手 の ID

#### [2-A-2] create with notes

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2A2_Notes","notes":"初期コメント"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
$js = @((Get-Issue $x.issue.id).journals)
"[2-A-2] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and $js.Count -eq 1 -and $js[0].notes -eq '初期コメント') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-2] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- 作成された Issue に **journal が 1 件存在**し、notes が「初期コメント」
- 検証は Runner で `Issue.find(id).journals.count == 1 && journals.first.notes == "初期コメント"`

#### [2-A-3] create with notes (空文字)

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2A3_EmptyNotes","notes":""}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
$js = @((Get-Issue $x.issue.id).journals)
"[2-A-3] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and $js.Count -eq 0) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-3] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- 作成された Issue に **journal が 0 件**（空 notes は保存されない、本体の journal.rb line 105 と整合）

#### [2-A-4] create with custom fields

`<cf_string_id>`・`<cf_list_id>` は用意で作る文字列・リストのカスタムフィールド（`{CfStringId}`・`{CfListId}`）。

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2A4_CF","custom_field_values":{"{CfStringId}":"CFValue1","{CfListId}":"A"}}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
$cf = @($x.issue.custom_fields | Where-Object { $_.id -in {CfStringId}, {CfListId} } | ForEach-Object { "$($_.id)=$($_.value)" })
"[2-A-4] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and ($cf -join ',') -eq '{CfStringId}=CFValue1,{CfListId}=A') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-4] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- `results[0].issue.custom_fields` に 2 個のエントリが含まれる（値: "CFValue1", "A"）

#### [2-A-5] create with assigned_to_id: "me"

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2A5_Me","assigned_to_id":"me"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-A-5] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and $x.issue.assigned_to.id -eq {WriterId}) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-5] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- `results[0].issue.assigned_to.id == <書き手の user id（`{WriterId}`）>`（"me" → current user への変換）

#### [2-A-6] create: project_id 未指定

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"subject":"No Project"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-A-6] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and ($x.errors -join ' ') -match 'project not found or not visible') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-6] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "project not found or not visible" を含む

#### [2-A-7] create: 存在しない project_id

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":99999,"subject":"Ghost"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-A-7] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and ($x.errors -join ' ') -match 'project not found or not visible') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-7] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "project not found or not visible" を含む

#### [2-A-8] create: 権限なし (Reporter で add_issues 不可)

閲覧者（用意で作る viewer。`view_issues` だけ。API キー `{ViewerKey}`）で送る。

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{ViewerKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2A8_NoPerm"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-A-8] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and ($x.errors -join ' ') -match 'forbidden|add_issues permission') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-8] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "forbidden" または "add_issues permission" を含む

#### [2-A-9] create: validation error (subject 空)

書き手の言語は用意で en にしてある（エラー文の属性名を英語で比べる）。

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":""}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-A-9] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and @($x.errors | Where-Object { $_ -like 'Subject*' }).Count -gt 0) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-A-9] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "Subject" で始まるメッセージを含む（ロケール非依存: 属性名のみ確認）

### 2.B update 系

#### [2-B-1] 単一 update (subject 変更)

既存 Issue #X は用意で作る（`{IssueX}`、subject: `BulkWrite_Original_<印>`）。

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"update","id":{IssueX},"issue":{"subject":"BulkWrite_2B1_Updated"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
$i = Get-Issue {IssueX}; $js = @($i.journals)
"[2-B-1] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and $i.subject -eq 'BulkWrite_2B1_Updated' -and $js.Count -eq 1 -and -not $js[0].notes -and @($js[0].details | Where-Object { $_.name -eq 'subject' }).Count -eq 1) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-B-1] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- Issue #X の subject が "BulkWrite_2B1_Updated" に変更されている
- journal が 1 件追加され、subject の変更履歴を含む（notes は空）

#### [2-B-2] update with notes

既存 Issue #Y は用意で作る（`{IssueY}`）。

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"update","id":{IssueY},"issue":{"notes":"コメント追加"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
$js = @((Get-Issue {IssueY}).journals)
"[2-B-2] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and $js.Count -eq 1 -and $js[0].notes -eq 'コメント追加') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-B-2] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- Issue #Y に journal が 1 件追加され、notes が「コメント追加」

#### [2-B-3] update: id 未指定

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"update","issue":{"subject":"no id"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-B-3] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and ($x.errors -join ' ') -match 'id is required') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-B-3] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "id is required" を含む

#### [2-B-4] update: 存在しない id

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"update","id":99999,"issue":{"subject":"Ghost"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-B-4] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and ($x.errors -join ' ') -match 'not found') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-B-4] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "not found" を含む

#### [2-B-5] update: 権限なし (viewer で edit_issues 不可)

閲覧者（`{ViewerKey}`）で、見られるが編集できない Issue #X（`{IssueX}`）を更新する。

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{ViewerKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"update","id":{IssueX},"issue":{"subject":"no perm"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-B-5] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and ($x.errors -join ' ') -match 'forbidden') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-B-5] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "forbidden" を含む

#### [2-B-6] update: replace_none_values_with_blank

Issue #Z は用意で作る（`{IssueZ}`、担当者は書き手）。

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"update","id":{IssueZ},"issue":{"assigned_to_id":"none"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
$i = Get-Issue {IssueZ}
"[2-B-6] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $true -and $null -eq $i.assigned_to) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-B-6] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == true`
- Issue #Z の assigned_to が nil にクリアされている

### 2.C 混在

#### [2-C-1] create + update 混在

既存 Issue #W は用意で作る（`{IssueW}`）。

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2C1_New"}},{"op":"update","id":{IssueW},"issue":{"subject":"BulkWrite_2C1_Updated"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $rs = @($j.results)
"[2-C-1] " + $(if ($r.StatusCode -eq 200 -and $rs.Count -eq 2 -and $rs[0].success -and $rs[0].op -eq 'create' -and $rs[1].success -and $rs[1].op -eq 'update' -and (Get-Issue $rs[0].issue.id).subject -eq 'BulkWrite_2C1_New' -and (Get-Issue {IssueW}).subject -eq 'BulkWrite_2C1_Updated') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-C-1] PASS`（次をすべて確かめる）
- Status: 200
- `results.length == 2`
- `results[0].success == true`, `results[0].op == "create"`
- `results[1].success == true`, `results[1].op == "update"`
- 両 Issue が期待通り DB に反映

#### [2-C-2] Partial success (成功 + 失敗)

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"Good"}},{"op":"create","issue":{"project_id":99999,"subject":"Bad"}},{"op":"create","issue":{"project_id":{ProjectId},"subject":"Good2"}}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $rs = @($j.results)
"[2-C-2] " + $(if ($r.StatusCode -eq 200 -and $rs.Count -eq 3 -and $rs[0].success -and -not $rs[1].success -and ($rs[1].errors -join ' ') -match 'project not found' -and $rs[2].success -and (Get-Issue $rs[0].issue.id).subject -eq 'Good' -and (Get-Issue $rs[2].issue.id).subject -eq 'Good2') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-C-2] PASS`（次をすべて確かめる）
- Status: 200
- `results.length == 3`
- `results[0].success == true`
- `results[1].success == false`（project not found）
- `results[2].success == true`
- 成功した 2 件は DB に存在（部分成功: 失敗による全 rollback ではない）

#### [2-C-3] 14 件 create（実運用想定）

14 件の create operations（実運用で報告のあった件数と同じシナリオ）。かかった時間も出す。

```powershell
$ops = 1..14 | ForEach-Object { @{ op = 'create'; issue = @{ project_id = {ProjectId}; subject = "BulkWrite_2C3_$_" } } }
$body = @{ operations = @($ops) } | ConvertTo-Json -Depth 5 -Compress
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -SkipHttpErrorCheck
$sw.Stop()
$rs = @(($r.Content | ConvertFrom-Json).results)
$ids = @($rs | Where-Object { $_.success } | ForEach-Object { $_.issue.id })
$found = @((Invoke-RestMethod -Uri "{BaseUrl}/issues.json?issue_id=$($ids -join ',')&status_id=*&limit=100" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issues).Count
"[2-C-3] " + $(if ($r.StatusCode -eq 200 -and $rs.Count -eq 14 -and $ids.Count -eq 14 -and $found -eq 14) { 'PASS' } else { "FAIL: $($r.StatusCode) results=$($rs.Count) ok=$($ids.Count) found=$found" })
"elapsed: $([math]::Round($sw.Elapsed.TotalSeconds, 1)) 秒"
```

**期待結果:** `[2-C-3] PASS`（次をすべて確かめる）
- Status: 200
- `results.length == 14`
- 全て `success == true`
- 14 件が DB に作成されている
- レスポンス時間の目安: 5 秒以内（本 API 導入の主目的の確認）。`elapsed:` で見る（`PASS` の判定には入れない）

### 2.D エラー入力

#### [2-D-1] operations が空配列

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[]}')) -SkipHttpErrorCheck
"[2-D-1] " + $(if ($r.StatusCode -eq 422 -and $r.Content.Contains('operations must not be empty')) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-D-1] PASS`（次をすべて確かめる）
- Status: 422
- レスポンスに "operations must not be empty" を含む

#### [2-D-2] operations が配列でない

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":"not an array"}')) -SkipHttpErrorCheck
"[2-D-2] " + $(if ($r.StatusCode -eq 422 -and $r.Content.Contains('operations must be an array')) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-D-2] PASS`（次をすべて確かめる）
- Status: 422
- レスポンスに "operations must be an array" を含む

#### [2-D-3] operations 未指定

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{}')) -SkipHttpErrorCheck
"[2-D-3] " + $(if ($r.StatusCode -eq 422 -and $r.Content.Contains('operations must be an array')) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-D-3] PASS`（次をすべて確かめる）
- Status: 422
- レスポンスに "operations must be an array" を含む

#### [2-D-4] 未知の op

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"delete","id":1}]}')) -SkipHttpErrorCheck
$j = $r.Content | ConvertFrom-Json; $x = $j.results[0]
"[2-D-4] " + $(if ($r.StatusCode -eq 200 -and $x.success -eq $false -and ($x.errors -join ' ') -match 'unknown op') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-D-4] PASS`（次をすべて確かめる）
- Status: 200
- `results[0].success == false`
- `results[0].errors` に "unknown op" を含む

#### [2-D-5] 認証なし

Authorization ヘッダなし + 空 operations（`{"operations":[]}`）

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{} -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[]}')) -SkipHttpErrorCheck
"[2-D-5] " + $(if ($r.StatusCode -eq 401) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-D-5] PASS`（次をすべて確かめる）
- Status: 401（`before_action :require_login` により認証必須）
- 標準 Redmine POST /issues.json も無認証で 401 を返すため、その挙動に揃えている

### 2.E Redmine 本体との等価性

**目的:** bulk_write で作成/更新した Issue が、標準 API (POST /issues.json / PUT /issues/:id.json) で作成/更新した Issue と同一の状態になることを保証する。

#### [2-E-1] create 等価性

**手順:**
1. **A**: 標準 API `POST /issues.json` で subject/description/tracker/status/assigned_to/priority/custom_field_values を指定して作成 → issue_A
2. **B**: bulk_write で同じパラメータで create → issue_B
3. 両 Issue を GET で取得し、比較

**比較対象フィールド:**
- subject, description, tracker_id, status_id, assigned_to_id, priority_id
- custom_field_values（各 CF の値）
- author_id, project_id
- journals（両者とも空、または本 API に notes 指定した場合は片方だけ 1 件のはず）

**実行:**
手順の 1〜3 を、notes を付けない組と、B にだけ notes を付ける組の 2 回行う（subject は組ごとに変え、比べるときは組の中で同じになる）。

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$h = @{ 'X-Redmine-API-Key' = '{WriterKey}' }
function Pair($sfx, $notes) {
    $issue = [ordered]@{ project_id = {ProjectId}; subject = "BulkWrite_E1_$sfx"; description = 'E1 description'; tracker_id = {TrackerId}; status_id = {StatusId}
                         assigned_to_id = {WriterId}; priority_id = {PriorityId}; custom_field_values = @{ '{CfStringId}' = 'E1'; '{CfListId}' = 'B' } }
    # A: 標準 API
    $a = (Invoke-RestMethod -Uri '{BaseUrl}/issues.json' -Method Post -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes((@{ issue = $issue } | ConvertTo-Json -Depth 5 -Compress)))).issue.id
    # B: bulk_write（notes を付けるときは B だけ）
    if ($notes) { $issue.notes = $notes }
    $body = @{ operations = @(@{ op = 'create'; issue = $issue }) } | ConvertTo-Json -Depth 6 -Compress
    $b = ((Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))).Content | ConvertFrom-Json).results[0].issue.id
    $view = { param($i) ($i.subject, $i.description, $i.tracker.id, $i.status.id, $i.assigned_to.id, $i.priority.id, $i.author.id, $i.project.id,
              (@($i.custom_fields | Sort-Object id | ForEach-Object { "$($_.id)=$($_.value)" }) -join ',')) -join '|' }
    $ia = Get-Issue $a; $ib = Get-Issue $b
    [pscustomobject]@{ Same = (& $view $ia) -eq (& $view $ib); A = @($ia.journals).Count; B = @($ib.journals).Count; View = (& $view $ib) }
}
$plain = Pair 'plain' $null
$noted = Pair 'notes' 'E1 notes'
"[2-E-1] " + $(if ($plain.Same -and $plain.A -eq 0 -and $plain.B -eq 0 -and $noted.Same -and $noted.A -eq 0 -and $noted.B -eq 1) { 'PASS' } else { "FAIL: plain=$($plain | ConvertTo-Json -Compress) notes=$($noted | ConvertTo-Json -Compress)" })
```

**期待結果:** `[2-E-1] PASS`（次をすべて確かめる）
- notes 指定なしの場合: 全フィールド一致（journal も 0 件同士）。subject も同じにして比べる
- notes 指定ありの場合: A は notes なし（silent no-op）、B は notes あり → 想定通りの差分

#### [2-E-2] update 等価性

**手順:**
1. 既存 Issue #P と #Q を用意（同じ内容）
2. **A**: `PUT /issues/#P.json` で subject/notes を指定して更新
3. **B**: bulk_write で `#Q` を同じパラメータで update
4. 両 Issue を GET で取得し、比較

**実行:**
#P・#Q は用意で作る同じ内容のチケット（`{IssueP}`・`{IssueQ}`、subject: `BulkWrite_E2_Orig_<印>`）。

```powershell
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
$h = @{ 'X-Redmine-API-Key' = '{WriterKey}' }
$upd = @{ subject = 'BulkWrite_E2_Updated'; notes = 'E2 notes' }
# A: 標準 API で #P を更新
Invoke-WebRequest -Uri '{BaseUrl}/issues/{IssueP}.json' -Method Put -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes((@{ issue = $upd } | ConvertTo-Json -Compress))) | Out-Null
# B: bulk_write で #Q を同じパラメータで更新
$body = @{ operations = @(@{ op = 'update'; id = {IssueQ}; issue = $upd }) } | ConvertTo-Json -Depth 5 -Compress
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) -SkipHttpErrorCheck
$view = { param($i) $i.subject + '|' + ((@($i.journals) | ForEach-Object { $_.notes + ':' + ((@($_.details) | ForEach-Object { "$($_.property)/$($_.name)/$($_.old_value)/$($_.new_value)" }) -join ';') }) -join '#') }
$a = & $view (Get-Issue {IssueP}); $b = & $view (Get-Issue {IssueQ})
"[2-E-2] " + $(if ($r.StatusCode -eq 200 -and $a -eq $b -and $a.StartsWith('BulkWrite_E2_Updated|E2 notes:attr/subject/')) { 'PASS' } else { "FAIL: A=$a B=$b" })
```

**期待結果:** `[2-E-2] PASS`（次をすべて確かめる）
- subject, journals の内容（notes, details）が一致
- updated_on・journal の created_on は微差あり（実行時刻）なので比べない。その他の journal 内容は一致

### 2.F XML 対応

#### [2-F-1] XML リクエスト → XML レスポンス

**リクエスト:**
```http
POST /issues/bulk_write.xml
Content-Type: application/xml

<?xml version="1.0" encoding="UTF-8"?>
<operations type="array">
  <operation>
    <op>create</op>
    <issue>
      <project_id>{ProjectId}</project_id>
      <subject>BulkWrite_2F1_XML</subject>
    </issue>
  </operation>
</operations>
```

**注意**: Rails の XML パーサーは root 要素名を top-level params キーとして使用する。`<params>` の外側ラッパーは不要で、直接 `<operations>` を root にする。

**実行:**
上の XML を `POST /issues/bulk_write.xml`（`Content-Type: application/xml`）で送る。`<project_id>` は用意で作るプロジェクト（`{ProjectId}`）。

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.xml' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}' } -ContentType 'application/xml; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('<?xml version="1.0" encoding="UTF-8"?><operations type="array"><operation><op>create</op><issue><project_id>{ProjectId}</project_id><subject>BulkWrite_2F1_XML</subject></issue></operation></operations>')) -SkipHttpErrorCheck
$x = [xml]$r.Content
"[2-F-1] " + $(if ($r.StatusCode -eq 200 -and ($r.Headers['Content-Type'] -join '') -match 'application/xml' -and @($x.SelectNodes('//result')).Count -eq 1 -and $x.SelectSingleNode('//result/success').InnerText -eq 'true' -and $null -ne $x.SelectSingleNode('//result/issue')) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-F-1] PASS`（次をすべて確かめる）
- Status: 200
- Content-Type: `application/xml`
- XML レスポンスに `<result>` 要素が 1 個含まれ、`<success>true</success>` と `<issue>` 要素を持つ

#### [2-F-2] JSON リクエスト → XML レスポンス (Accept ヘッダで指定)

**リクエスト:**
```http
POST /issues/bulk_write.xml
Content-Type: application/json
Accept: application/xml

{ "operations": [{ "op": "create", "issue": { "project_id": {ProjectId}, "subject": "..." } }] }
```

**実行:**
JSON の本文を `POST /issues/bulk_write.xml`（`Accept: application/xml`）で送る。

```powershell
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.xml' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{WriterKey}'; 'Accept' = 'application/xml' } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes('{"operations":[{"op":"create","issue":{"project_id":{ProjectId},"subject":"BulkWrite_2F2_JsonToXml"}}]}')) -SkipHttpErrorCheck
$x = [xml]$r.Content
"[2-F-2] " + $(if ($r.StatusCode -eq 200 -and ($r.Headers['Content-Type'] -join '') -match 'application/xml' -and @($x.SelectNodes('//result')).Count -eq 1 -and $x.SelectSingleNode('//result/success').InnerText -eq 'true') { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-F-2] PASS`（次をすべて確かめる）
- Status: 200
- Content-Type: `application/xml`
- XML 形式のレスポンス（同一構造）

### 2.G 全部取り消し（atomic）

`"atomic": true` を付けた要求（`docs/issues_bulk_write_api.md`「全部取り消し（atomic）」）の試験。5.x / 6.x / 7.x（と 5.x-oldest-ruby）で回す。取引の動きは DB で変わるので、[2-G-16] のとおり PostgreSQL・MySQL でも 1 度回す。

ふつうの道（2.A〜2.F）は、作る部分を全部取り消しと共通の部品に移したので、全部取り消しを足した後もすべてそのまま通ることを確かめる（2.A〜2.F がその試験）。

送るのは、特に書いていなければ atomic（`{AtomicKey}`。子チケットの管理あり・プライベートの設定なし・言語 en）。依頼番号は試験ごとに新しく作る（`ibw-spec-` で始め、後片付けで消す）。

**準備（2.G の各ブロックの前に、同じ PowerShell で 1 回流す）:**

```powershell
function New-Rid { 'ibw-spec-' + [guid]::NewGuid().ToString('N') }
function Send-Bw($body, $apiKey = '{AtomicKey}') {
    $json = $body | ConvertTo-Json -Depth 10 -Compress
    $r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -Headers @{ 'X-Redmine-API-Key' = $apiKey } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($json)) -SkipHttpErrorCheck
    $j = $null; try { $j = $r.Content | ConvertFrom-Json } catch { }
    [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $j; Content = [string]$r.Content }
}
function Get-Bw($rid, $apiKey = '{AtomicKey}') {
    $r = Invoke-WebRequest -Uri "{BaseUrl}/bulk_write_requests/$rid.json" -Headers @{ 'X-Redmine-API-Key' = $apiKey } -SkipHttpErrorCheck
    $j = $null; try { $j = $r.Content | ConvertFrom-Json } catch { }
    [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $j; Content = [string]$r.Content }
}
# 1 行を作る。$extra で issue の項目を足す・上書きする
function New-Row($key, $subject, $parentKey = $null, $extra = @{}) {
    $issue = [ordered]@{ project_id = {ProjectId}; tracker_id = {TrackerId}; subject = $subject }
    foreach ($name in $extra.Keys) { $issue[$name] = $extra[$name] }
    $row = [ordered]@{ op = 'create'; key = $key; issue = $issue }
    if ($parentKey) { $row['parent_key'] = $parentKey }
    $row
}
function Get-IssueCount { (Invoke-RestMethod -Uri '{BaseUrl}/issues.json?project_id={ProjectId}&status_id=*&limit=1' -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).total_count }
function Get-ByKey($j) { $h = @{}; foreach ($x in @($j.results)) { $h[$x.key] = $x }; $h }
function Get-Issue($id) { (Invoke-RestMethod -Uri "{BaseUrl}/issues/$id.json?include=journals" -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue }
function Test-HasProp($o, $name) { $o.PSObject.Properties.Name -contains $name }
```

#### [2-G-1] 全部作れる（同じ依頼の中の親子孫）

親・子・孫を `parent_key` でつなぎ、notes・`assigned_to_id: "me"`・2 つの形のカスタムフィールド・空の値を混ぜる。

```powershell
$before = Get-IssueCount
$rid = New-Rid
$body = @{ atomic = $true; request_id = $rid; operations = @(
    (New-Row 'r1' 'BulkWrite_2G1_Parent' $null @{ notes = '最初のコメント'; is_private = $false; start_date = ''; custom_field_values = @{ '{CfStringId}' = 'G1' } }),
    (New-Row 'r2' 'BulkWrite_2G1_Child' 'r1' @{ custom_fields = @(@{ id = {CfListId}; value = 'B' }) }),
    (New-Row 'r3' 'BulkWrite_2G1_Grandchild' 'r2' @{ assigned_to_id = 'me' })) }
$r = Send-Bw $body; $k = Get-ByKey $r.Json
$ok = $r.Status -eq 200 -and $r.Json.committed -eq $true -and $r.Json.replayed -eq $false -and $r.Json.request_id -eq $rid -and
      (@($r.Json.results | ForEach-Object { "$($_.index):$($_.key):$($_.success)" }) -join ',') -eq '0:r1:True,1:r2:True,2:r3:True' -and
      $k['r2'].issue.parent.id -eq $k['r1'].issue.id -and $k['r3'].issue.parent.id -eq $k['r2'].issue.id -and
      $k['r3'].issue.assigned_to.id -eq {AtomicId} -and
      @($k['r1'].issue.custom_fields | Where-Object { $_.id -eq {CfStringId} -and $_.value -eq 'G1' }).Count -eq 1 -and
      @($k['r2'].issue.custom_fields | Where-Object { $_.id -eq {CfListId} -and $_.value -eq 'B' }).Count -eq 1 -and
      -not (Test-HasProp $k['r1'] 'reason') -and (Get-IssueCount) -eq $before + 3 -and
      @((Get-Issue $k['r1'].issue.id).journals | Where-Object { $_.notes -eq '最初のコメント' }).Count -eq 1
"[2-G-1] " + $(if ($ok) { 'PASS' } else { "FAIL: $($r.Status) $($r.Content)" })
```

**期待結果:** `[2-G-1] PASS`（次をすべて確かめる）
- Status: 200、`committed == true`・`replayed == false`・`request_id` が送った番号
- `results` が要求の順（`index` 0〜2・`key` r1〜r3）で、すべて `success == true`。作れた行に `reason` は付かない
- r2 の親が r1、r3 の親が r2 のチケット（`parent_key` が `parent_issue_id` として当たる）
- r3 の担当者が atomic（"me" の置き換え）。`custom_field_values` と `custom_fields` の両方の形で値が当たる
- `is_private: false`・空の `start_date` は、当てられない項目に数えない（プライベートの設定の権限が無くても誤りにならない）
- チケットが 3 件増え、r1 に notes が最初のコメントとして載る

#### [2-G-2] 1 行の誤り → 1 件も作らず、理由がそろう

2 行目の題名を空にし、3 行目をその子にする。直して同じ依頼番号で送り直すと、新しい依頼として作る。2 行目の誤りは Redmine の検証で止まり、SQL は失敗しないので、PostgreSQL のセーブポイントの確かめにはならない（それは [1-7]）。

```powershell
$before = Get-IssueCount
$rid = New-Rid
$ops = @((New-Row 'r1' 'BulkWrite_2G2_OK1'), (New-Row 'r2' ''), (New-Row 'r3' 'BulkWrite_2G2_ChildOfBad' 'r2'), (New-Row 'r4' 'BulkWrite_2G2_OK2'))
$r = Send-Bw @{ atomic = $true; request_id = $rid; operations = $ops }; $k = Get-ByKey $r.Json
$g = Get-Bw $rid
$rolledBack = $r.Status -eq 200 -and $r.Json.committed -eq $false -and $r.Json.replayed -eq $false -and
    @($r.Json.results | Where-Object { $_.success }).Count -eq 0 -and @($r.Json.results | Where-Object { @($_.errors).Count -lt 1 }).Count -eq 0 -and
    $k['r1'].reason -eq 'rolled_back' -and ($k['r1'].errors -join ' ') -eq 'Rolled back because another row failed' -and -not (Test-HasProp $k['r1'] 'issue') -and -not (Test-HasProp $k['r1'] 'mismatches') -and
    $k['r2'].reason -eq 'invalid' -and @($k['r2'].errors | Where-Object { $_ -like 'Subject*' }).Count -ge 1 -and
    (Test-HasProp $k['r2'] 'mismatches') -and @($k['r2'].mismatches).Count -eq 0 -and @($k['r2'].ignored_fields).Count -eq 0 -and @($k['r2'].ignored_custom_field_ids).Count -eq 0 -and
    $k['r3'].reason -eq 'parent_failed' -and ($k['r3'].errors -join ' ') -eq 'Not created because the parent row failed: r2' -and
    $k['r4'].reason -eq 'rolled_back' -and (Get-IssueCount) -eq $before -and $g.Status -eq 404
$ops[1].issue.subject = 'BulkWrite_2G2_Fixed'
$r2 = Send-Bw @{ atomic = $true; request_id = $rid; operations = $ops }
$resent = $r2.Status -eq 200 -and $r2.Json.committed -eq $true -and $r2.Json.replayed -eq $false -and (Get-IssueCount) -eq $before + 4
"[2-G-2] " + $(if ($rolledBack -and $resent) { 'PASS' } else { "FAIL: rolledBack=$rolledBack resent=$resent $($r.Content) / $($r2.Content)" })
```

**期待結果:** `[2-G-2] PASS`（次をすべて確かめる）
- Status: 200、`committed == false`・`replayed == false`。成功した行は無く、すべての行に `errors` がある
- r1・r4：`reason == "rolled_back"`・`errors == ["Rolled back because another row failed"]`。`issue`・`mismatches` などは付かない
- r2：`reason == "invalid"`、`errors` に "Subject" で始まる文。`mismatches`・`ignored_fields`・`ignored_custom_field_ids` は空の配列で返る
- r3：`reason == "parent_failed"`・`errors == ["Not created because the parent row failed: r2"]`
- チケットは 1 件も増えない。全部取り消しは覚えないので、結果の問い合わせは 404
- 直して同じ依頼番号で送ると、新しい依頼として 4 件作る（`committed == true`・`replayed == false`）

#### [2-G-3] 使えないトラッカー → 全部取り消し

プロジェクトで使わないトラッカーを送る（Redmine は黙ってプロジェクトのトラッカーに替える）。

```powershell
$before = Get-IssueCount
$r = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = @((New-Row 'r1' 'BulkWrite_2G3_OK'), (New-Row 'r2' 'BulkWrite_2G3_Tracker' $null @{ tracker_id = {OtherTrackerId} })) }
$k = Get-ByKey $r.Json
"[2-G-3] " + $(if ($r.Status -eq 200 -and $r.Json.committed -eq $false -and $k['r1'].reason -eq 'rolled_back' -and
    $k['r2'].reason -eq 'invalid' -and (@($k['r2'].mismatches) -join ',') -eq 'tracker_id' -and
    ($k['r2'].errors -join ' ') -match 'tracker_id was saved as {TrackerId}, not {OtherTrackerId}' -and (Get-IssueCount) -eq $before) { 'PASS' } else { "FAIL: $($r.Status) $($r.Content)" })
```

**期待結果:** `[2-G-3] PASS`（次をすべて確かめる）
- Status: 200、`committed == false`
- r2：`reason == "invalid"`・`mismatches == ["tracker_id"]`・`errors` に `tracker_id was saved as <プロジェクトのトラッカー>, not <送ったトラッカー>`
- r1：`rolled_back`。チケットは増えない

#### [2-G-4] 当てられない項目 → 全部取り消し

プライベートの設定の権限が無いのに `is_private: true` を送り、プロジェクトで使わないカスタムフィールドに値を送る。利用者が値を送れる項目（safe attributes）に無いキー（`updated_on`）も混ぜる。

```powershell
$before = Get-IssueCount
$r = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = @(
    (New-Row 'r1' 'BulkWrite_2G4_Ignored' $null @{ is_private = $true; updated_on = '2020-01-01T00:00:00Z'; custom_field_values = @{ '{CfOffId}' = 'x'; '{CfStringId}' = 'ok' } }),
    (New-Row 'r2' 'BulkWrite_2G4_OK')) }
$k = Get-ByKey $r.Json
"[2-G-4] " + $(if ($r.Status -eq 200 -and $r.Json.committed -eq $false -and
    $k['r1'].reason -eq 'invalid' -and (@($k['r1'].ignored_fields) -join ',') -eq 'is_private' -and (@($k['r1'].ignored_custom_field_ids) -join ',') -eq '{CfOffId}' -and
    @($k['r1'].mismatches).Count -eq 0 -and @($k['r1'].errors) -contains 'Cannot set these fields: is_private' -and @($k['r1'].errors) -contains 'Cannot set these custom fields: {CfOffId}' -and
    $k['r2'].reason -eq 'rolled_back' -and (Get-IssueCount) -eq $before) { 'PASS' } else { "FAIL: $($r.Status) $($r.Content)" })
```

**期待結果:** `[2-G-4] PASS`（次をすべて確かめる）
- Status: 200、`committed == false`
- r1：`reason == "invalid"`・`ignored_fields == ["is_private"]`（`updated_on` は数えない）・`ignored_custom_field_ids == [<CfOffId>]`・`mismatches == []`
- r1 の `errors` に `Cannot set these fields: is_private` と `Cannot set these custom fields: <CfOffId>`
- r2：`rolled_back`。チケットは増えない

#### [2-G-5] 空・既定の値は数えない

当てられない項目でも、値が空・既定なら数えない（アプリは毎回送るため）。

```powershell
$before = Get-IssueCount
$r = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = @(
    (New-Row 'r1' 'BulkWrite_2G5_Blank1' $null @{ is_private = $false; start_date = ''; due_date = $null; description = ''; custom_field_values = @{ '{CfOffId}' = '' } }),
    (New-Row 'r2' 'BulkWrite_2G5_Blank2' $null @{ is_private = 'false'; custom_fields = @(@{ id = {CfOffId}; value = '' }) })) }
"[2-G-5] " + $(if ($r.Status -eq 200 -and $r.Json.committed -eq $true -and @($r.Json.results | Where-Object { $_.success }).Count -eq 2 -and (Get-IssueCount) -eq $before + 2) { 'PASS' } else { "FAIL: $($r.Status) $($r.Content)" })
```

**期待結果:** `[2-G-5] PASS`（次をすべて確かめる）
- Status: 200、`committed == true`、2 行とも `success == true`、チケットが 2 件増える
- `false`・`"false"`・`""`・`null` の値は、当てられない項目（`is_private`・使えないカスタムフィールド）でも誤りにしない

#### [2-G-6] 親が捨てられる（子チケットの管理が無い人）

writer（`{WriterKey}`。子チケットの管理なし）で、`parent_key` で親子をつなぐ。

```powershell
$before = Get-IssueCount
$r = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = @((New-Row 'r1' 'BulkWrite_2G6_Parent'), (New-Row 'r2' 'BulkWrite_2G6_Child' 'r1')) } '{WriterKey}'
$k = Get-ByKey $r.Json
"[2-G-6] " + $(if ($r.Status -eq 200 -and $r.Json.committed -eq $false -and $k['r1'].reason -eq 'rolled_back' -and
    $k['r2'].reason -eq 'invalid' -and (@($k['r2'].ignored_fields) -join ',') -eq 'parent_issue_id' -and
    @($k['r2'].errors) -contains 'Cannot set these fields: parent_issue_id' -and (Get-IssueCount) -eq $before) { 'PASS' } else { "FAIL: $($r.Status) $($r.Content)" })
```

**期待結果:** `[2-G-6] PASS`（次をすべて確かめる）
- Status: 200、`committed == false`
- r2：`reason == "invalid"`・`ignored_fields == ["parent_issue_id"]`（親が黙って捨てられて親の無いチケットになる代わりに、誤りにする）
- r1：`rolled_back`。チケットは増えない

#### [2-G-7] 100 行は受け、101 行は断る

かかった時間も出す（MySQL で回したときは、記録に残す）。

```powershell
$before = Get-IssueCount
$ops100 = @(1..100 | ForEach-Object { New-Row "r$_" "BulkWrite_2G7_$_" })
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = $ops100 }
$sw.Stop()
$after100 = Get-IssueCount
$ops101 = @(1..101 | ForEach-Object { New-Row "r$_" "BulkWrite_2G7_101_$_" })
$r2 = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = $ops101 }
"[2-G-7] " + $(if ($r.Status -eq 200 -and $r.Json.committed -eq $true -and @($r.Json.results | Where-Object { $_.success }).Count -eq 100 -and $after100 -eq $before + 100 -and
    $r2.Status -eq 422 -and (@($r2.Json.errors) -join '') -eq 'operations can have at most 100 items' -and (Get-IssueCount) -eq $after100) { 'PASS' } else { "FAIL: $($r.Status) $($r2.Status) $($r2.Content)" })
"elapsed (100 rows): $([math]::Round($sw.Elapsed.TotalSeconds, 1)) 秒"
```

**期待結果:** `[2-G-7] PASS`（次をすべて確かめる）
- 100 行：Status 200、`committed == true`、100 行とも成功、チケットが 100 件増える
- 101 行：Status 422、`errors == ["operations can have at most 100 items"]`、チケットは増えない
- `elapsed:` は判定に入れない

#### [2-G-8] 依頼そのものの誤り（422）

どれも Status 422 で、`errors` が表の文 1 つだけになり、チケットは作られない。

```powershell
$before = Get-IssueCount
$one = @(New-Row 'r1' 'BulkWrite_2G8_X')
$plain = @{ op = 'create'; issue = @{ project_id = {ProjectId}; subject = 'BulkWrite_2G8_X' } }
$ridMsg = "request_id must be 1 to 64 characters of letters, digits, '_' or '-'"
$needAtomic = 'key, parent_key and request_id need "atomic": true'
$cases = @(
    @{ n = 'request_id 無し';            b = @{ atomic = $true; operations = $one };                                   m = $ridMsg },
    @{ n = 'request_id の形';            b = @{ atomic = $true; request_id = 'a b'; operations = $one };               m = $ridMsg },
    @{ n = 'request_id 65 文字';         b = @{ atomic = $true; request_id = ('a' * 65); operations = $one };          m = $ridMsg },
    @{ n = 'request_id が数';            b = @{ atomic = $true; request_id = 12345; operations = $one };               m = $ridMsg },
    @{ n = 'update';                     b = @{ atomic = $true; request_id = (New-Rid); operations = @([ordered]@{ op = 'update'; key = 'u1'; id = {IssueX}; issue = @{ subject = 'x' } }) }; m = 'operations[0]: atomic requests accept only the create op' },
    @{ n = 'key 無し';                   b = @{ atomic = $true; request_id = (New-Rid); operations = @($plain) };      m = 'operations[0]: key is required' },
    @{ n = 'key 65 文字';                b = @{ atomic = $true; request_id = (New-Rid); operations = @(New-Row ('k' * 65) 'x') }; m = 'operations[0]: key must be at most 64 characters' },
    @{ n = 'key の重複';                 b = @{ atomic = $true; request_id = (New-Rid); operations = @((New-Row 'r1' 'x'), (New-Row 'r1' 'y')) }; m = 'operations[1]: key is duplicated: r1' },
    @{ n = 'issue がオブジェクトでない'; b = @{ atomic = $true; request_id = (New-Rid); operations = @([ordered]@{ op = 'create'; key = 'r1'; issue = 'x' }) }; m = 'operations[0]: issue must be an object' },
    @{ n = 'parent_key と parent_issue_id'; b = @{ atomic = $true; request_id = (New-Rid); operations = @((New-Row 'r1' 'x'), (New-Row 'r2' 'y' 'r1' @{ parent_issue_id = {IssueX} })) }; m = 'operations[1]: parent_key and issue.parent_issue_id cannot be used together' },
    @{ n = '親が後ろ';                   b = @{ atomic = $true; request_id = (New-Rid); operations = @((New-Row 'r1' 'x' 'r2'), (New-Row 'r2' 'y')) }; m = 'operations[0]: parent_key must refer to an earlier row: r2' },
    @{ n = '親が無い';                   b = @{ atomic = $true; request_id = (New-Rid); operations = @(New-Row 'r1' 'x' 'zz') }; m = 'operations[0]: parent_key must refer to an earlier row: zz' },
    @{ n = 'atomic 無しの key';          b = @{ operations = $one };                                                   m = $needAtomic },
    @{ n = 'atomic 無しの request_id';   b = @{ request_id = (New-Rid); operations = @($plain) };                      m = $needAtomic },
    @{ n = 'atomic: false の parent_key'; b = @{ atomic = $false; operations = @([ordered]@{ op = 'create'; parent_key = 'r0'; issue = @{ project_id = {ProjectId}; subject = 'x' } }) }; m = $needAtomic }
)
$bad = @(foreach ($c in $cases) { $x = Send-Bw $c.b; if (-not ($x.Status -eq 422 -and @($x.Json.errors).Count -eq 1 -and @($x.Json.errors)[0] -eq $c.m)) { "$($c.n): $($x.Status) $($x.Content)" } })
$mid = Get-IssueCount
# 上限ちょうど（request_id 64 文字・key 64 文字）は受ける
$rid64 = 'ibw-spec-' + [guid]::NewGuid().ToString('N') + ('a' * 23)
$edge = Send-Bw @{ atomic = $true; request_id = $rid64; operations = @(New-Row ('k' * 64) 'BulkWrite_2G8_Max') }
$edgeOk = $rid64.Length -eq 64 -and $edge.Status -eq 200 -and $edge.Json.committed -eq $true -and $edge.Json.request_id -eq $rid64 -and
    $edge.Json.results[0].key -eq ('k' * 64) -and $edge.Json.results[0].success -eq $true -and (Get-IssueCount) -eq $mid + 1
"[2-G-8] " + $(if ($bad.Count -eq 0 -and $mid -eq $before -and $edgeOk) { 'PASS' } else { "FAIL: $($bad -join ' / ') / $($edge.Status) $($edge.Content)" })
```

**期待結果:** `[2-G-8] PASS`（次をすべて確かめる）。下の表の場合は、どれも 422 で、チケットは作られない

| 場合 | 文 |
|------|----|
| `request_id` が無い・形が違う（空白を含む）・65 文字・数 | `request_id must be 1 to 64 characters of letters, digits, '_' or '-'` |
| update の行 | `operations[0]: atomic requests accept only the create op` |
| `key` が無い | `operations[0]: key is required` |
| `key` が 65 文字 | `operations[0]: key must be at most 64 characters` |
| `key` の重複 | `operations[1]: key is duplicated: r1` |
| `issue` が文字 | `operations[0]: issue must be an object` |
| `parent_key` と `issue.parent_issue_id` の両方 | `operations[1]: parent_key and issue.parent_issue_id cannot be used together` |
| 親の行が後ろ・無い | `operations[0]: parent_key must refer to an earlier row: <parent_key>` |
| `atomic` が無い（`false` も）のに `key`・`request_id`・`parent_key` | `key, parent_key and request_id need "atomic": true` |

- 表の場合では、チケットは 1 件も増えない
- 上限ちょうど（`request_id` 64 文字・`key` 64 文字）は、Status 200・`committed == true` で作れる（チケットが 1 件増える）
- 101 行の場合は [2-G-7]、`operations` が空・配列でない場合は 2.D

#### [2-G-9] 同じ依頼番号の 2 回目・結果の問い合わせ・ほかの人の番号

```powershell
$before = Get-IssueCount
$rid = New-Rid
$body = @{ atomic = $true; request_id = $rid; operations = @((New-Row 'r1' 'BulkWrite_2G9_A'), (New-Row 'r2' 'BulkWrite_2G9_B' 'r1')) }
$diff = @{ atomic = $true; request_id = $rid; operations = @(New-Row 'x1' 'BulkWrite_2G9_Other') }
$r1 = Send-Bw $body; $ids = (@($r1.Json.results | ForEach-Object { $_.issue.id }) -join ',')
$r2 = Send-Bw $body
$r3 = Send-Bw $diff
$afterReplay = Get-IssueCount
$g = Get-Bw $rid
$gUnknown = Get-Bw (New-Rid)
$gOther = Get-Bw $rid '{WriterKey}'
$w = Send-Bw $diff '{WriterKey}'
$idsOf = { param($x) (@($x.Json.results | ForEach-Object { $_.issue.id }) -join ',') }
"[2-G-9] " + $(if ($r1.Status -eq 200 -and $r1.Json.committed -eq $true -and
    $r2.Status -eq 200 -and $r2.Json.committed -eq $true -and $r2.Json.replayed -eq $true -and (& $idsOf $r2) -eq $ids -and
    $r3.Status -eq 200 -and $r3.Json.replayed -eq $true -and (@($r3.Json.results.key) -join ',') -eq 'r1,r2' -and (& $idsOf $r3) -eq $ids -and
    $afterReplay -eq $before + 2 -and
    $g.Status -eq 200 -and $g.Json.replayed -eq $true -and $g.Json.committed -eq $true -and $g.Json.request_id -eq $rid -and (& $idsOf $g) -eq $ids -and
    $gUnknown.Status -eq 404 -and $gOther.Status -eq 404 -and
    $w.Status -eq 200 -and $w.Json.committed -eq $true -and $w.Json.replayed -eq $false -and (Get-IssueCount) -eq $before + 3) { 'PASS' } else { "FAIL: $($r2.Content) / $($r3.Content) / $($g.Status) $($gUnknown.Status) $($gOther.Status) / $($w.Content)" })
```

**期待結果:** `[2-G-9] PASS`（次をすべて確かめる）
- 同じ中身の 2 回目：Status 200、`replayed == true`・`committed == true`、1 回目と同じチケットの番号。チケットは増えない
- 同じ番号で中身が違う 3 回目：中身を比べず、1 回目の結果（`key` r1・r2）を返す。チケットは増えない
- 結果の問い合わせ（本人）：200、`replayed == true`・`committed == true`、同じ番号
- 来ていない番号・ほかの人（writer）からの問い合わせ：404
- ほかの人（writer）が同じ番号で送ると、別の依頼として作る（`replayed == false`、チケットが 1 件増える）

#### [2-G-10] 2 回目までに消したチケットは missing

```powershell
$rid = New-Rid
$body = @{ atomic = $true; request_id = $rid; operations = @((New-Row 'r1' 'BulkWrite_2G10_Keep'), (New-Row 'r2' 'BulkWrite_2G10_Delete')) }
$r1 = Send-Bw $body; $k1 = Get-ByKey $r1.Json
Invoke-WebRequest -Uri "{BaseUrl}/issues/$($k1['r2'].issue.id).json" -Method Delete -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' } | Out-Null
$r2 = Send-Bw $body; $k2 = Get-ByKey $r2.Json
$g = Get-Bw $rid; $kg = Get-ByKey $g.Json
"[2-G-10] " + $(if ($r2.Status -eq 200 -and $r2.Json.committed -eq $true -and $r2.Json.replayed -eq $true -and
    $k2['r1'].success -eq $true -and $k2['r1'].issue.id -eq $k1['r1'].issue.id -and
    $k2['r2'].success -eq $false -and $k2['r2'].reason -eq 'missing' -and ($k2['r2'].errors -join ' ') -eq 'The created issue was deleted or is not visible' -and -not (Test-HasProp $k2['r2'] 'issue') -and
    $g.Status -eq 200 -and $kg['r2'].reason -eq 'missing') { 'PASS' } else { "FAIL: $($r2.Content) / $($g.Content)" })
```

**期待結果:** `[2-G-10] PASS`（次をすべて確かめる）
- 2 回目：Status 200、`committed == true`・`replayed == true`
- 残っている r1 は `success == true` で、今の中身を返す
- 消した r2 は `success == false`・`reason == "missing"`・`errors == ["The created issue was deleted or is not visible"]`、`issue` は付かない
- 結果の問い合わせでも r2 は `missing`

#### [2-G-11] 確定した結果は期間（24 時間）を過ぎると消える

依頼番号の行の作った時刻を、Runner で 25 時間前に書き換える。

```powershell
$rid = New-Rid
$body = @{ atomic = $true; request_id = $rid; operations = @(New-Row 'r1' 'BulkWrite_2G11') }
$r1 = Send-Bw $body; $firstId = $r1.Json.results[0].issue.id
$rb = Join-Path $env:TEMP 'ibw_expire.rb'
@'
n = BulkWriteRequest.where(request_id: ENV.fetch('RID')).update_all(created_on: 25.hours.ago)
puts "expired #{n}"
'@ | Set-Content -Path $rb -Encoding utf8
docker cp $rb '{Container}:/tmp/ibw_expire.rb'
$out = (docker exec -u redmine -w /usr/src/redmine -e "RID=$rid" {Container} bundle exec rails runner /tmp/ibw_expire.rb) -join "`n"
$g = Get-Bw $rid
$r2 = Send-Bw $body
"[2-G-11] " + $(if ($r1.Json.committed -eq $true -and $out -match 'expired 1' -and $g.Status -eq 404 -and
    $r2.Status -eq 200 -and $r2.Json.committed -eq $true -and $r2.Json.replayed -eq $false -and $r2.Json.results[0].issue.id -ne $firstId) { 'PASS' } else { "FAIL: $out / $($g.Status) / $($r2.Content)" })
```

**期待結果:** `[2-G-11] PASS`（次をすべて確かめる）
- 期間を過ぎた結果は、問い合わせで 404
- 同じ番号で送ると、前の結果は返らず（片付けで消える）、新しい依頼として別のチケットを作る（`replayed == false`、別の番号）。docs の「期間を過ぎた依頼は送り直さない」の根拠

#### [2-G-12] 処理中の同じ依頼番号（409）

テスト用に依頼を遅らせる口は無いので、Runner で依頼番号の行を書いたまま取引を開けておき（DB の鍵を手で握る）、その間に同じ利用者・同じ番号で送る。握る時間（`HOLD`）は、待ちの上限より長くする。PostgreSQL・MySQL の上限は 60 秒なので 90 秒にする。SQLite の上限は `database.yml` の `timeout` なので、それより長くする（`timeout` が `HOLD` より長いと、後の依頼は鍵が離れるまで待って 200 になり、409 を確かめられない）。

```powershell
$rid = New-Rid
$body = @{ atomic = $true; request_id = $rid; operations = @(New-Row 'r1' 'BulkWrite_2G12') }
$rb = Join-Path $env:TEMP 'ibw_hold.rb'
@'
ActiveRecord::Base.transaction do
  BulkWriteRequest.create!(user_id: ENV.fetch('HOLD_USER_ID').to_i, request_id: ENV.fetch('RID'))
  puts 'holding'
  $stdout.flush
  sleep ENV.fetch('HOLD').to_i
  raise ActiveRecord::Rollback
end
puts 'released'
'@ | Set-Content -Path $rb -Encoding utf8
docker cp $rb '{Container}:/tmp/ibw_hold.rb'
$job = Start-Job -ScriptBlock { param($rid) docker exec -u redmine -w /usr/src/redmine -e "RID=$rid" -e 'HOLD_USER_ID={AtomicId}' -e 'HOLD=90' {Container} bundle exec rails runner /tmp/ibw_hold.rb } -ArgumentList $rid
do { Start-Sleep -Seconds 1; $held = (Receive-Job $job -Keep) -join "`n" } until ($held -match 'holding' -or $job.State -ne 'Running')
$sw = [Diagnostics.Stopwatch]::StartNew()
$r = Send-Bw $body
$sw.Stop()
Wait-Job $job | Out-Null; $log = (Receive-Job $job) -join "`n"; Remove-Job $job
$r2 = Send-Bw $body
"[2-G-12] " + $(if ($held -match 'holding' -and $r.Status -eq 409 -and (@($r.Json.errors) -join '') -eq 'request is being processed' -and
    $log -match 'released' -and $r2.Status -eq 200 -and $r2.Json.committed -eq $true -and $r2.Json.replayed -eq $false) { 'PASS' } else { "FAIL: $($r.Status) $($r.Content) / $log / $($r2.Content)" })
"waited: $([math]::Round($sw.Elapsed.TotalSeconds, 1)) 秒"
```

**期待結果:** `[2-G-12] PASS`（次をすべて確かめる）
- 鍵を握っている間の依頼：Status 409、`errors == ["request is being processed"]`
- `waited:` が、PostgreSQL・MySQL では約 60 秒、SQLite では `database.yml` の `timeout` 程度（判定には入れず、記録する）
- 鍵を離した（握った側が巻き戻した）後に同じ番号で送ると、新しい依頼として作る（`committed == true`・`replayed == false`）

#### [2-G-13] XML（`<bulk_write>` で包む）

```powershell
$rid = New-Rid
$send = { param($xml) Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.xml' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{AtomicKey}' } -ContentType 'application/xml; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($xml)) -SkipHttpErrorCheck }
$ok = & $send @"
<?xml version="1.0" encoding="UTF-8"?>
<bulk_write><atomic>true</atomic><request_id>$rid</request_id><operations type="array">
<operation><op>create</op><key>x1</key><issue><project_id>{ProjectId}</project_id><tracker_id>{TrackerId}</tracker_id><subject>BulkWrite_2G13_Parent</subject><is_private>false</is_private></issue></operation>
<operation><op>create</op><key>x2</key><parent_key>x1</parent_key><issue><project_id>{ProjectId}</project_id><tracker_id>{TrackerId}</tracker_id><subject>BulkWrite_2G13_Child</subject></issue></operation>
</operations></bulk_write>
"@
$x = [xml]$ok.Content
$p = $x.SelectSingleNode("/bulk_write/results/result[key='x1']/issue/id").InnerText
$c = $x.SelectSingleNode("/bulk_write/results/result[key='x2']/issue/parent/@id").Value
$g = Invoke-WebRequest -Uri "{BaseUrl}/bulk_write_requests/$rid.xml" -Headers @{ 'X-Redmine-API-Key' = '{AtomicKey}' } -SkipHttpErrorCheck
$gx = [xml]$g.Content
$ng = & $send @"
<?xml version="1.0" encoding="UTF-8"?>
<bulk_write><atomic>true</atomic><request_id>$(New-Rid)</request_id><operations type="array">
<operation><op>create</op><key>x1</key><issue><project_id>{ProjectId}</project_id><tracker_id>{OtherTrackerId}</tracker_id><subject>BulkWrite_2G13_Bad</subject></issue></operation>
</operations></bulk_write>
"@
$nx = [xml]$ng.Content
"[2-G-13] " + $(if ($ok.StatusCode -eq 200 -and $x.DocumentElement.Name -eq 'bulk_write' -and $x.SelectSingleNode('/bulk_write/committed').InnerText -eq 'true' -and
    $x.SelectSingleNode('/bulk_write/request_id').InnerText -eq $rid -and @($x.SelectNodes('/bulk_write/results/result')).Count -eq 2 -and $p -and $c -eq $p -and
    $g.StatusCode -eq 200 -and $gx.SelectSingleNode('/bulk_write/replayed').InnerText -eq 'true' -and
    $ng.StatusCode -eq 200 -and $nx.SelectSingleNode('/bulk_write/committed').InnerText -eq 'false' -and $nx.SelectSingleNode('//result/reason').InnerText -eq 'invalid' -and
    $nx.SelectSingleNode('//result/mismatches/field').InnerText -eq 'tracker_id' -and $null -ne $nx.SelectSingleNode('//result/ignored_fields') -and $null -ne $nx.SelectSingleNode('//result/ignored_custom_field_ids')) { 'PASS' } else { "FAIL: $($ok.Content) / $($g.Content) / $($ng.Content)" })
```

**期待結果:** `[2-G-13] PASS`（次をすべて確かめる）
- `<bulk_write>` で包んだ要求を受け、返事も `<bulk_write>` が一番外（`request_id`・`committed`・`replayed`・`results`）
- `<atomic>true</atomic>` で全部取り消しになり、`parent_key` で親子がつながる
- 結果の問い合わせ（`.xml`）も `<bulk_write>` で包み、`<replayed>true</replayed>`
- 行の誤り：`<reason>invalid</reason>`、`<mismatches type="array"><field>tracker_id</field></mismatches>`、空の `ignored_fields`・`ignored_custom_field_ids` も要素として出る

#### [2-G-14] ふつうの道の返事は前と同じ形

`atomic` を付けない要求の返事に、全部取り消しの項目が出ないこと（2.A〜2.F と合わせて、ふつうの道が前と同じであることを確かめる）。

```powershell
$r = Send-Bw @{ operations = @(@{ op = 'create'; issue = @{ project_id = {ProjectId}; subject = 'BulkWrite_2G14_OK' } }, @{ op = 'create'; issue = @{ project_id = 99999; subject = 'BulkWrite_2G14_Bad' } }) } '{WriterKey}'
$rs = @($r.Json.results)
"[2-G-14] " + $(if ($r.Status -eq 200 -and $rs.Count -eq 2 -and $rs[0].success -and -not $rs[1].success -and
    -not (Test-HasProp $r.Json 'committed') -and -not (Test-HasProp $r.Json 'request_id') -and -not (Test-HasProp $r.Json 'replayed') -and
    -not (Test-HasProp $rs[0] 'key') -and -not (Test-HasProp $rs[1] 'key') -and -not (Test-HasProp $rs[1] 'reason')) { 'PASS' } else { "FAIL: $($r.Content)" })
```

**期待結果:** `[2-G-14] PASS`（次をすべて確かめる）
- 部分成功のまま（1 行目は作れ、2 行目は失敗）
- 一番外に `committed`・`request_id`・`replayed` が無く、行に `key`・`reason` が無い

#### [2-G-15] 認証なし（401）

```powershell
$p = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.json' -Method Post -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes((@{ atomic = $true; request_id = (New-Rid); operations = @(New-Row 'r1' 'x') } | ConvertTo-Json -Depth 10 -Compress))) -SkipHttpErrorCheck
$g = Invoke-WebRequest -Uri "{BaseUrl}/bulk_write_requests/$(New-Rid).json" -SkipHttpErrorCheck
"[2-G-15] " + $(if ($p.StatusCode -eq 401 -and $g.StatusCode -eq 401) { 'PASS' } else { "FAIL: $($p.StatusCode) $($g.StatusCode)" })
```

**期待結果:** `[2-G-15] PASS`
- 全部取り消しの POST・結果の問い合わせの GET とも、認証が無ければ 401

#### [2-G-16] PostgreSQL・MySQL でも 1 度回す

セーブポイント・鍵の待ちの上限の書き方が DB ごとに違うので、ふだんの環境に加えて、PostgreSQL と MySQL で動かした Redmine（5.x / 6.x / 7.x のどれか 1 つでよい）でも、用意・[1-6]〜[1-8]・2.G・後片付けを 1 度流す。どの DB・どの版で回したかを実行の記録に残す。

**確かめる所:**
- [1-6]〜[1-8] と 2.G がすべて `PASS`
- [1-7]（PostgreSQL）：2 行目の保存の前のフックで SQL が失敗した後も、3 行目が `invalid`（取引が使えなくなった誤り）でなく `rolled_back` になり、全体は 503 にならない
- [2-G-12]：`waited:` が約 60 秒（待ちの上限が DB に効いている）
- [2-G-20]（MySQL）：大文字と小文字だけが違う依頼番号が、別の依頼になる（MySQL の既定の照合順序は大文字と小文字を区別しないため）
- [2-G-7]（MySQL）：100 行の `elapsed:` を記録する（Redmine 5.1 以降の MySQL は、チケットを作るたびに DB 全体の鍵を取るため）

#### [2-G-17] 親の行が値の食い違いで invalid でも、子の行は作って確かめ続ける

親の行に、プロジェクトで使わないトラッカーを送る（保存はできるが `mismatches` で `invalid`）。子の行は `parent_failed` にならず、作れた上で全部取り消しの `rolled_back` になる。

```powershell
$before = Get-IssueCount
$r = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = @(
    (New-Row 'r1' 'BulkWrite_2G17_Parent' $null @{ tracker_id = {OtherTrackerId} }),
    (New-Row 'r2' 'BulkWrite_2G17_Child' 'r1')) }
$k = Get-ByKey $r.Json
"[2-G-17] " + $(if ($r.Status -eq 200 -and $r.Json.committed -eq $false -and
    $k['r1'].reason -eq 'invalid' -and (@($k['r1'].mismatches) -join ',') -eq 'tracker_id' -and
    $k['r2'].reason -eq 'rolled_back' -and ($k['r2'].errors -join ' ') -eq 'Rolled back because another row failed' -and (Get-IssueCount) -eq $before) { 'PASS' } else { "FAIL: $($r.Status) $($r.Content)" })
```

**期待結果:** `[2-G-17] PASS`（次をすべて確かめる）
- Status: 200、`committed == false`
- r1：`reason == "invalid"`・`mismatches == ["tracker_id"]`
- r2：`reason == "rolled_back"`（`parent_failed` でない）。チケットは増えない

#### [2-G-18] ステータスの食い違い → 全部取り消し

新しいチケットに使えないステータス（初めのステータス以外。用意のロールにはワークフローが無いので、初めのステータスしか使えない）を送る。Redmine は黙って初めのステータスに替える。

```powershell
$before = Get-IssueCount
$otherStatus = @((Invoke-RestMethod -Uri '{BaseUrl}/issue_statuses.json' -Headers @{ 'X-Redmine-API-Key' = '{ApiKey}' }).issue_statuses | Where-Object { $_.id -ne {StatusId} })[0].id
$r = Send-Bw @{ atomic = $true; request_id = (New-Rid); operations = @((New-Row 'r1' 'BulkWrite_2G18_OK'), (New-Row 'r2' 'BulkWrite_2G18_Status' $null @{ status_id = $otherStatus })) }
$k = Get-ByKey $r.Json
"[2-G-18] " + $(if ($otherStatus -and $r.Status -eq 200 -and $r.Json.committed -eq $false -and $k['r1'].reason -eq 'rolled_back' -and
    $k['r2'].reason -eq 'invalid' -and (@($k['r2'].mismatches) -join ',') -eq 'status_id' -and @($k['r2'].ignored_fields).Count -eq 0 -and
    ($k['r2'].errors -join ' ') -match "status_id was saved as {StatusId}, not $otherStatus" -and (Get-IssueCount) -eq $before) { 'PASS' } else { "FAIL: $otherStatus $($r.Status) $($r.Content)" })
```

**期待結果:** `[2-G-18] PASS`（次をすべて確かめる）
- Status: 200、`committed == false`
- r2：`reason == "invalid"`・`mismatches == ["status_id"]`（`ignored_fields` には入らない）・`errors` に `status_id was saved as <初めのステータス>, not <送ったステータス>`
- r1：`rolled_back`。チケットは増えない
- `parent_issue_id` の食い違いは試験しない（当てられないときは `ignored_fields`〔[2-G-6]〕、当てられて不正なときは Redmine の検証の誤りになり、保存されて値だけが違う形を外から作れないため）

#### [2-G-19] atomic で受ける値

JSON の `atomic` に、`true` のほか `"1"`・`1`・`"true"` を送っても全部取り消しになる。それ以外の値（`"yes"`）は、ふつうの道として扱う（`key`・`request_id` があるので 422）。

```powershell
$before = Get-IssueCount
$bad = @(foreach ($v in @('1', 1, 'true')) {
    $x = Send-Bw @{ atomic = $v; request_id = (New-Rid); operations = @(New-Row 'r1' "BulkWrite_2G19_$v") }
    if (-not ($x.Status -eq 200 -and $x.Json.committed -eq $true -and $x.Json.results[0].key -eq 'r1')) { "$($v.GetType().Name) ${v}: $($x.Status) $($x.Content)" }
})
$no = Send-Bw @{ atomic = 'yes'; request_id = (New-Rid); operations = @(New-Row 'r1' 'BulkWrite_2G19_yes') }
"[2-G-19] " + $(if ($bad.Count -eq 0 -and (Get-IssueCount) -eq $before + 3 -and
    $no.Status -eq 422 -and (@($no.Json.errors) -join '') -eq 'key, parent_key and request_id need "atomic": true') { 'PASS' } else { "FAIL: $($bad -join ' / ') / $($no.Status) $($no.Content)" })
```

**期待結果:** `[2-G-19] PASS`（次をすべて確かめる）
- `"1"`（文字）・`1`（数）・`"true"`（文字）：どれも Status 200・`committed == true`（全部取り消しの返事）。チケットが 3 件増える
- `"yes"`：Status 422・`errors == ['key, parent_key and request_id need "atomic": true']`

#### [2-G-20] 大文字と小文字だけが違う依頼番号は、別の依頼

```powershell
$before = Get-IssueCount
$base = 'ibw-spec-' + [guid]::NewGuid().ToString('N')
$up = Send-Bw @{ atomic = $true; request_id = "$base-ABC"; operations = @(New-Row 'r1' 'BulkWrite_2G20_Upper') }
$low = Send-Bw @{ atomic = $true; request_id = "$base-abc"; operations = @(New-Row 'r1' 'BulkWrite_2G20_Lower') }
$g = Get-Bw "$base-ABC"
"[2-G-20] " + $(if ($up.Status -eq 200 -and $up.Json.committed -eq $true -and
    $low.Status -eq 200 -and $low.Json.committed -eq $true -and $low.Json.replayed -eq $false -and $low.Json.request_id -eq "$base-abc" -and
    $low.Json.results[0].issue.id -ne $up.Json.results[0].issue.id -and (Get-IssueCount) -eq $before + 2 -and
    $g.Status -eq 200 -and $g.Json.results[0].issue.id -eq $up.Json.results[0].issue.id) { 'PASS' } else { "FAIL: $($up.Content) / $($low.Content) / $($g.Content)" })
```

**期待結果:** `[2-G-20] PASS`（次をすべて確かめる）
- 小文字の番号の依頼は、大文字の番号の結果を返さず（`replayed == false`）、新しく作る。チケットが 2 件増える
- 大文字の番号の結果の問い合わせは、大文字の依頼で作ったチケットを返す
- MySQL でも同じ（[2-G-16]）

#### [2-G-21] XML の `<atomic>1</atomic>`

```powershell
$rid = New-Rid
$before = Get-IssueCount
$xml = @"
<?xml version="1.0" encoding="UTF-8"?>
<bulk_write><atomic>1</atomic><request_id>$rid</request_id><operations type="array">
<operation><op>create</op><key>x1</key><issue><project_id>{ProjectId}</project_id><tracker_id>{TrackerId}</tracker_id><subject>BulkWrite_2G21</subject></issue></operation>
</operations></bulk_write>
"@
$r = Invoke-WebRequest -Uri '{BaseUrl}/issues/bulk_write.xml' -Method Post -Headers @{ 'X-Redmine-API-Key' = '{AtomicKey}' } -ContentType 'application/xml; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($xml)) -SkipHttpErrorCheck
$x = [xml]$r.Content
"[2-G-21] " + $(if ($r.StatusCode -eq 200 -and $x.SelectSingleNode('/bulk_write/committed').InnerText -eq 'true' -and
    $x.SelectSingleNode('/bulk_write/request_id').InnerText -eq $rid -and $x.SelectSingleNode("/bulk_write/results/result[key='x1']/success").InnerText -eq 'true' -and
    (Get-IssueCount) -eq $before + 1) { 'PASS' } else { "FAIL: $($r.StatusCode) $($r.Content)" })
```

**期待結果:** `[2-G-21] PASS`（Status 200・`<committed>true</committed>`・`request_id` が送った番号・行 `x1` が `success` で、チケットが 1 件増える）

#### [2-G-22] 422 で断った依頼の依頼番号は、使い直せる

```powershell
$rid = New-Rid
$bad = Send-Bw @{ atomic = $true; request_id = $rid; operations = @((New-Row 'r1' 'BulkWrite_2G22_X'), (New-Row 'r1' 'BulkWrite_2G22_Y')) }
$ok = Send-Bw @{ atomic = $true; request_id = $rid; operations = @(New-Row 'r1' 'BulkWrite_2G22') }
"[2-G-22] " + $(if ($bad.Status -eq 422 -and $ok.Status -eq 200 -and $ok.Json.committed -eq $true -and $ok.Json.replayed -eq $false -and
    $ok.Json.results[0].success -eq $true) { 'PASS' } else { "FAIL: $($bad.Status) $($bad.Content) / $($ok.Content)" })
```

**期待結果:** `[2-G-22] PASS`
- 1 回目（`key` の重複）：Status 422
- 同じ番号の 2 回目：新しい依頼として作る（`committed == true`・`replayed == false`）

## 3. ブラウザテスト

該当なし（API 専用エンドポイントのため）。

## 網羅性チェック

| 実装ロジック | 対応テスト |
|-------------|-----------|
| operations 型チェック | [2-D-1, 2-D-2, 2-D-3] |
| unknown op | [2-D-4] |
| process_create - project 解決 | [2-A-1, 2-A-6, 2-A-7] |
| process_create - add_issues 権限 | [2-A-8] |
| process_create - init_journal with notes | [2-A-2, 2-A-3] |
| process_create - assigned_to_id: 'me' | [2-A-5] |
| process_create - safe_attributes | [2-A-1, 2-A-4] |
| process_create - tracker default | [2-A-1] |
| process_create - save + call_hook | [2-A-1] |
| process_create - validation error | [2-A-9] |
| process_update - id required | [2-B-3] |
| process_update - Issue.visible.find | [2-B-4] |
| process_update - edit_issues 権限 | [2-B-5] |
| process_update - init_journal + notes | [2-B-2] |
| process_update - assigned_to_id: 'me' | (implicit in 2-B-6 pattern) |
| process_update - replace_none_values_with_blank | [2-B-6] |
| process_update - transaction + save | [2-B-1] |
| Partial success | [2-C-2] |
| 混在シナリオ | [2-C-1] |
| 大量シナリオ (14 件) | [2-C-3] |
| 認証 | [2-D-5] |
| XML 対応 | [2-F-1, 2-F-2] |
| Redmine 本体との差分ゼロ | [2-E-1, 2-E-2] |
| 全部取り消し - ルーティング・依頼番号の表 | [1-4, 1-5] |
| 全部取り消し - 全部作れる・`parent_key`・notes・'me'・2 つの形のカスタムフィールド | [2-G-1] |
| 全部取り消し - 1 行の誤りで巻き戻し・`invalid`／`parent_failed`／`rolled_back` | [2-G-2] |
| 全部取り消し - 作った後の値の食い違い（`mismatches`。`tracker_id`・`status_id`） | [2-G-3, 2-G-18] |
| 全部取り消し - 親の行が食い違いで `invalid` でも子の行を作って確かめ続ける | [2-G-17] |
| 全部取り消し - `atomic` で受ける値（`true`・`1`・`"1"`・`"true"`） | [2-G-1, 2-G-19] |
| 全部取り消し - 保存の前のフックの中の DB の誤り（行のセーブポイント） | [1-7] |
| 全部取り消し - 保存の前のフックが行を巻き戻した（`ActiveRecord::Rollback`） | [1-8] |
| 全部取り消し - 依頼番号の大文字と小文字を区別する | [2-G-20] |
| 全部取り消し - 上限ちょうど（`request_id`・`key` 64 文字） | [1-4, 2-G-8] |
| 全部取り消し - 当てられない項目（`ignored_fields`・`ignored_custom_field_ids`・safe attributes に無いキーは数えない） | [2-G-4, 2-G-6] |
| 全部取り消し - 空・既定の値は数えない | [2-G-1, 2-G-5] |
| 全部取り消し - 100 行まで | [2-G-7] |
| 全部取り消し - 依頼そのものの誤り（422）・`atomic` 無しの `key` など | [2-G-8] |
| 全部取り消し - 同じ依頼番号の 2 回目・中身を比べない・全部取り消し・422 は覚えない | [2-G-2, 2-G-9, 2-G-22] |
| 全部取り消し - 結果の問い合わせ（本人だけ・404） | [2-G-2, 2-G-9, 2-G-10, 2-G-11] |
| 全部取り消し - 消した・見えないチケットは `missing` | [2-G-10] |
| 全部取り消し - 24 時間で消える（片付け） | [2-G-11] |
| 全部取り消し - 処理中（409）・待ちの上限 | [2-G-12] |
| 全部取り消し - 保存の後のフック・通知は確定の後だけ | [1-6] |
| 全部取り消し - XML（`<bulk_write>` で包む・`<atomic>1</atomic>`） | [2-G-13, 2-G-21] |
| 全部取り消し - ふつうの道の返事が前と同じ（`IssueCreateBuilder` に移した後） | [2-A〜2-F, 2-G-14] |
| 全部取り消し - 認証 | [2-G-15] |
| 全部取り消し - DB ごとの違い（PostgreSQL のセーブポイント・待ちの上限・MySQL の大文字と小文字） | [2-G-16]（[1-7]・[2-G-12]・[2-G-20] を各 DB で） |
| 全部取り消し - 一時的な DB の誤り（503。デッドロック・鍵の待ち・接続の切れ・MySQL の全体の鍵） | 再現の手段が無いので試験しない（デッドロックなどを起こす口を作らない）。行の誤り（[1-7]）が 503 にならないことだけ確かめる |
