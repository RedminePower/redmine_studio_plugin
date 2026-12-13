# Studio Settings API テスト仕様書

## 概要

Redmine Studio の汎用設定を Redmine サーバー側に保存・取得するための API 機能のテスト仕様。

**主な機能:**
- 汎用設定の CRUD 操作
- 論理削除 / 物理削除のサポート（プロジェクトを削除すると、その範囲の設定も物理削除）
- ユーザーへの設定割り当て管理
- 本人の設定（`scope_type = user`。1 人に 1 種類 1 つ・本人と admin だけが書ける・履歴なし・削除は物理削除・利用者を削除すると一緒に消える）
- 版（`version`）による書き込みの衝突検出と、版だけを返すエンドポイント（`versions`）
- 送った値の形と長さの検証（形の違う値・長すぎる値・実在しないプロジェクトを、何が悪いかの分かる 422 で断る）
- 読める範囲（`readable_scope` = `members`・`projects`・`all`。project スコープの設定を、範囲のプロジェクトのメンバー以外にも読ませる。書けるのはメンバーと admin だけ）と、プロジェクトで使える設定の絞り込み（`usable_in_project_id`）

## 機能の内部実装

| 項目 | 値 |
|------|-----|
| モデル | `StudioSetting`, `StudioSettingAssignment`, `StudioSettingHistory`, `StudioSettingReadableProject` |
| DBテーブル | `studio_settings`, `studio_setting_assignments`, `studio_setting_histories`, `studio_setting_readable_projects` |
| コントローラ | `StudioSettingsController`, `StudioSettingUsersController`, `UserStudioSettingsController`, `StudioSettingHistoriesController` |
| パッチ | `User` に `RedmineStudioPlugin::StudioSettings::UserPatch`（利用者の削除のあとに本人の設定を消す）、`Project` に `RedmineStudioPlugin::StudioSettings::ProjectPatch`（プロジェクトの削除のあとにその範囲の設定を消し、ほかの設定の読める範囲からも外す） |
| 対象の Redmine | 5.x / 6.x / 7.x |
| 認証 | API キー必須（未認証で 401） |

### API エンドポイント

| メソッド | パス | 説明 |
|---------|------|------|
| GET | `/studio_settings.json` | 設定一覧取得 |
| GET | `/studio_settings/:id.json` | 設定詳細取得 |
| POST | `/studio_settings.json` | 設定作成 |
| POST | `/studio_settings/versions.json` | 本人の設定（`own`: schema_type の配列）と id で頼んだ設定（`ids`: id の配列）の版だけを返す |
| PUT | `/studio_settings/:id.json` | 設定更新 |
| DELETE | `/studio_settings/:id.json` | 設定削除（論理/物理） |
| GET | `/studio_settings/:id/users.json` | ユーザー割り当て一覧 |
| PUT | `/studio_settings/:id/users.json` | ユーザー割り当て置換 |
| POST | `/studio_settings/:id/users/:user_id.json` | ユーザー割り当て追加 |
| DELETE | `/studio_settings/:id/users/:user_id.json` | ユーザー割り当て削除 |
| GET | `/users/:id/studio_settings.json` | ユーザーの設定一覧 |
| GET | `/studio_settings/:id/histories.json` | 履歴一覧取得 |
| GET | `/studio_settings/:id/histories/:version.json` | 履歴詳細取得 |
| POST | `/studio_settings/:id/restore.json` | 履歴から復元 |
| DELETE | `/studio_settings/:id/histories/:version.json` | 履歴削除 |

### レスポンス形式

API は JSON と XML の両方をサポートする。
すべてのエンドポイントで `.api.rsb` ビューを使用しており、
Redmine 標準の形式切り替え機構により両形式に対応している。

テストは JSON 形式で実施する（XML は同じビューから生成されるため）。

| 拡張子 | Content-Type |
|--------|--------------|
| `.json` | application/json |
| `.xml` | application/xml |

**エラーレスポンス:**
- 404 Not Found: 標準的な 404 ステータスを返す（ボディなし）
- 422 Unprocessable Entity: `{ "errors": [...] }` 形式でエラー内容を返す

### API リクエスト/レスポンス構造

**PUT /studio_settings/:id/users リクエストボディ:**
```json
{ "user_ids": [1, 2, 3] }
```

**設定一覧:**
```json
{
  "studio_settings": [
    { "id": 1, "name": "...", ... },
    { "id": 2, "name": "...", ... }
  ],
  "total_count": 2,
  "offset": 0,
  "limit": 25
}
```

**設定単体:**
```json
{
  "studio_setting": {
    "id": 1,
    "name": "設定名",
    "schema_type": "review",
    "scope_type": "global",
    "scope_id": null,
    "readable_scope": "members",
    "schema_version": 0,
    "version": 1,
    "payload": "{...}",
    "created_on": "2026-02-19T...",
    "created_by": { "id": 1, "name": "Admin" },
    "updated_on": "2026-02-19T...",
    "updated_by": { "id": 1, "name": "Admin" },
    "deleted_on": null,
    "editable": true
  }
}
```

**注意:** `created_by`, `updated_by`, `deleted_by` は nullable なネストオブジェクト。
nil の場合はプロパティ自体が省略される（`"deleted_by": null` ではなく、プロパティが存在しない）。

**version:** 作成時 1、書き込み（更新・論理削除・復元）が成功するたびに 1 進む（すべてのスコープ。中身が同じ PUT でも進む）。履歴の `version`（履歴の通し番号）とは別物。
PUT の `studio_setting` の中に `expected_version` を添えると、今の版と違えば 409 で今の設定（payload 込み）を返す。`studio_setting` の外に置いたものは見ない。
数として読めない `expected_version`（`"1.0"`・`"abc"`・`true` など）は、スコープを問わず 422（`expected_version must be an integer`）。
user スコープでは `expected_version` が必須（無ければ 422 `expected_version is required`）。

**scope_type:** `global`・`project`・`user` のどれか（それ以外は 422。大文字小文字も区別する）。

**user スコープ（本人の設定）:**

| 操作 | 振る舞い |
|------|----------|
| 作成 | `scope_id` を省くと自分。他人の分を作れるのは admin だけ（403）。持ち主は実在の利用者（いなければ 422）。同じ持ち主・同じ schema_type が既にあれば 409 で今ある設定を返す |
| 取得 | 持ち主を見られる人（本人を含む）と admin が読める（一覧でもまとめて読める）。見られない人は 403、一覧・versions にも出ない。ロック中の持ち主の分は admin だけ |
| 更新・削除・履歴の操作 | 本人と admin だけ（403） |
| 割り当て | 一覧は、設定を読める人が読める。置換・追加は本人と admin 以外は 403、本人と admin でも 422（本人の設定は人に割り当てない）。削除は本人と admin 以外は 403 |
| 更新 | `scope_type` の user への／からの付け替えは 422（`scope_type cannot be changed to or from user`）。`scope_id` と `schema_type` は送っても無視する |
| 削除 | 常に物理削除（以後 404）。同じ schema_type で作り直せる |
| 履歴 | 残さない |

**版だけの取得（POST /studio_settings/versions）:**
```json
// リクエスト
{ "own": ["work_settings"], "ids": [12, 34] }
// レスポンス
{
  "studio_setting_versions": {
    "own":  [ { "id": 5, "schema_type": "work_settings", "version": 3 } ],
    "team": [ { "id": 12, "version": 7 } ]
  }
}
```
- `own` は自分の本人の設定（削除済みでないもの）だけ。`team` は `ids` で頼んだうち、見える・削除済みでない設定（スコープは問わない。user スコープも返す）
- 求めたのに返らないものは「無い」。payload は返さない
- `own`・`ids` は配列で送る。どちらも無いとき・配列でないとき・`ids` に整数でない値があるときは 422（読めない依頼を 200 の空で返さない）。明示の空配列は 200
- リクエストは `studio_setting_versions` で包んでもよい（XML は一番外側の要素が 1 つ要るので、包んで送る。JSON はどちらでも可）。XML の配列には `type="array"` が要る（無いと 422）

**ユーザー割り当て一覧:**
```json
{
  "studio_setting_assignments": [
    { "id": 1, "setting_id": 1, "user": { "id": 1, "name": "Admin" }, "assigned_on": "...", "assigned_by": { "id": 1, "name": "Admin" } }
  ],
  "total_count": 1,
  "offset": 0,
  "limit": 25
}
```

**ユーザー割り当て単体（作成時）:**
```json
{
  "studio_setting_assignment": {
    "id": 1,
    "setting_id": 1,
    "user": { "id": 2, "name": "John" },
    "assigned_on": "...",
    "assigned_by": { "id": 1, "name": "Admin" }
  }
}
```

**削除時:** HTTP 204 No Content（ボディなし）

**履歴一覧:**
```json
{
  "studio_setting_histories": [
    {
      "id": 3,
      "studio_setting_id": 1,
      "version": 3,
      "name": "設定名",
      "schema_type": "review",
      "scope_type": "project",
      "scope_id": 1,
      "readable_scope": "members",
      "schema_version": 2,
      "change_type": "update",
      "restored_from_version": null,
      "comment": "変更コメント",
      "is_current": true,
      "changed_on": "2026-03-03T15:00:00Z",
      "changed_by": { "id": 1, "name": "Admin" }
    }
  ],
  "total_count": 3,
  "offset": 0,
  "limit": 25
}
```

**履歴単体（詳細）:**
```json
{
  "studio_setting_history": {
    "id": 3,
    "studio_setting_id": 1,
    "version": 3,
    "name": "設定名",
    "schema_type": "review",
    "scope_type": "project",
    "scope_id": 1,
    "readable_scope": "members",
    "schema_version": 2,
    "change_type": "update",
    "restored_from_version": null,
    "comment": "変更コメント",
    "is_current": true,
    "changed_on": "2026-03-03T15:00:00Z",
    "changed_by": { "id": 1, "name": "Admin" },
    "payload": "{...}"
  }
}
```

**change_type の種類:**

| change_type | 説明 | restored_from_version |
|-------------|------|----------------------|
| `create` | 新規作成 | null |
| `update` | 更新 | null |
| `delete` | 論理削除 | null |
| `undelete` | 論理削除からの復活 | null または 復元元バージョン |
| `restore` | 履歴からの復元（削除状態でない場合） | 復元元バージョン |

**include パラメータ:**
- `include=payload` - payload フィールドを含める（一覧取得時）
- `include=assignments` - assignments フィールドを含める（設定取得時）
- `include=payload,assignments` - 複数指定可能
- `include=readable_projects` - 読める範囲に選んだプロジェクト（読む人から見えるものだけ）を含める（設定の一覧・取得・作成と更新の返事、履歴）

**絞り込み:** 一覧の `usable_in_project_id=N` で、プロジェクト N で使える設定に絞る（一覧の外に `creatable` が付く）。`project` の範囲で、読む人から見えないプロジェクトの `scope_id` は `null` で返る（管理者は除く）

---

## テスト実行フロー

### フェーズ 0: Runner テストの流し方

Puma は止めずに、動かしたまま Runner テストを流す。公式 Docker イメージでは Puma がコンテナの PID 1 なので、止めるとコンテナごと止まり、`docker exec` が使えなくなる。

各バッチの Ruby スクリプトはファイルにしてコンテナにコピーし、`redmine` 利用者で実行する。`bash -c "... rails runner '...'"` の形でコードを直接渡すと、`!` や引用符の扱いで壊れやすい。

```bash
docker cp batch1.rb {Container}:/tmp/studio_settings_api_batch1.rb
docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rails runner /tmp/studio_settings_api_batch1.rb
```

- `bash` のブロックは bash で流す（Windows では Git Bash で、`MSYS_NO_PATHCONV=1` を付ける。付けないと `/usr/src/redmine` や `/tmp/...` が Windows のパスに書き換わる）
- `-u redmine` を付けずに root で動かすと、ログや `files` の中に root の持ち物のファイルができ、あとで Redmine から書けなくなることがある。root が要る手順だけ `-u` を付けずに行う
- `SQLite3::BusyException`（database is locked）が出たときは、少し待ってそのバッチを流し直す

### フェーズ 1: Runner テスト（バッチ 1-5）

プラグインの登録状態と、設定・履歴・可視性の動きを確認する。

- バッチ 1: [1-1] ～ [1-12] を1つのスクリプトにまとめて実行（設定・割り当て基本機能）
- バッチ 2: [1-13] ～ [1-29] を1つのスクリプトにまとめて実行（履歴機能）
- バッチ 3: [1-30] ～ [1-35] を1つのスクリプトにまとめて実行（可視性・属性名の翻訳）
- バッチ 4: [1-36] ～ [1-54] を1つのスクリプトにまとめて実行（本人の設定と版、利用者・プロジェクトの削除の後片付け、入力の検証、割り当ての相手、割り当ての重複、置き換えのやり直し、本人の設定を作るときの競合）
- バッチ 5: [1-55] ～ [1-61] を1つのスクリプトにまとめて実行（読める範囲）。そのあと [1-62] を手順どおり分けて流す（マイグレーションの down／up。終わったらコンテナを再起動する）
- どの試験も、要るデータをその場で作って消し、前の試験が作った物に頼らない。バッチの順・分け方は変えてよく、1 つずつでも流せる

### フェーズ 2: HTTP テスト

API の動作を確認する。コンテナの再起動は要らない。Runner テストで変えるのは DB の中身だけで、Puma はリクエストのたびに DB を読む。

---

## 1. 登録確認テスト（Runner テスト）

### [1-1] StudioSetting モデル確認

**確認方法:**
```ruby
puts defined?(StudioSetting)
puts StudioSetting.ancestors.include?(ActiveRecord::Base)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-2] StudioSettingAssignment モデル確認

**確認方法:**
```ruby
puts defined?(StudioSettingAssignment)
puts StudioSettingAssignment.ancestors.include?(ActiveRecord::Base)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-3] studio_settings テーブル確認

**確認方法:**
```ruby
columns = ActiveRecord::Base.connection.columns(:studio_settings).map(&:name)
expected = %w[id name schema_type scope_type scope_id payload schema_version created_on created_by_id updated_on updated_by_id deleted_on deleted_by_id]
puts (expected - columns).empty?
```

**期待結果:**
- `true` が出力される

### [1-4] studio_setting_assignments テーブル確認

**確認方法:**
```ruby
columns = ActiveRecord::Base.connection.columns(:studio_setting_assignments).map(&:name)
expected = %w[id setting_id user_id assigned_on assigned_by_id]
puts (expected - columns).empty?
```

**期待結果:**
- `true` が出力される

### [1-5] StudioSettingsController 確認

**確認方法:**
```ruby
puts defined?(StudioSettingsController)
puts StudioSettingsController.ancestors.include?(ApplicationController)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-6] StudioSettingUsersController 確認

**確認方法:**
```ruby
puts defined?(StudioSettingUsersController)
puts StudioSettingUsersController.ancestors.include?(ApplicationController)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-7] UserStudioSettingsController 確認

**確認方法:**
```ruby
puts defined?(UserStudioSettingsController)
puts UserStudioSettingsController.ancestors.include?(ApplicationController)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-8] ルーティング確認

**確認方法:**
```ruby
routes = [
  { path: '/studio_settings', method: :get, expected: { controller: 'studio_settings', action: 'index' } },
  { path: '/studio_settings/1', method: :get, expected: { controller: 'studio_settings', action: 'show', id: '1' } },
  { path: '/studio_settings', method: :post, expected: { controller: 'studio_settings', action: 'create' } },
  { path: '/studio_settings/1', method: :put, expected: { controller: 'studio_settings', action: 'update', id: '1' } },
  { path: '/studio_settings/1', method: :delete, expected: { controller: 'studio_settings', action: 'destroy', id: '1' } },
  { path: '/studio_settings/1/users', method: :get, expected: { controller: 'studio_setting_users', action: 'index', id: '1' } },
  { path: '/studio_settings/1/users', method: :put, expected: { controller: 'studio_setting_users', action: 'replace', id: '1' } },
  { path: '/studio_settings/1/users/2', method: :post, expected: { controller: 'studio_setting_users', action: 'add', id: '1', user_id: '2' } },
  { path: '/studio_settings/1/users/2', method: :delete, expected: { controller: 'studio_setting_users', action: 'remove', id: '1', user_id: '2' } },
  { path: '/users/1/studio_settings', method: :get, expected: { controller: 'user_studio_settings', action: 'index', id: '1' } },
]

results = routes.map do |r|
  recognized = Rails.application.routes.recognize_path(r[:path], method: r[:method])
  r[:expected].all? { |k, v| recognized[k].to_s == v.to_s }
end

puts results.all?
```

**期待結果:**
- `true` が出力される

### [1-9] StudioSetting バリデーション確認

**確認方法:**
```ruby
# name 必須
rs = StudioSetting.new(schema_type: 'review', scope_type: 'global', schema_version: 0)
rs.created_by = User.current
rs.updated_by = User.current
puts rs.valid? == false
puts rs.errors[:name].any?  # ロケールによりメッセージが異なるため .any? で確認

# schema_type 必須
rs = StudioSetting.new(name: 'Test', scope_type: 'global', schema_version: 0)
rs.created_by = User.current
rs.updated_by = User.current
puts rs.valid? == false
puts rs.errors[:schema_type].any?

# scope_type 必須
rs = StudioSetting.new(name: 'Test', schema_type: 'review', schema_version: 0)
rs.created_by = User.current
rs.updated_by = User.current
puts rs.valid? == false
puts rs.errors[:scope_type].any?

# scope_type は global / project / user のどれか（大文字小文字も区別する）
rs = StudioSetting.new(name: 'Test', schema_type: 'review', scope_type: 'USER', scope_id: 1, schema_version: 0)
rs.created_by = User.current
rs.updated_by = User.current
puts rs.valid? == false
puts rs.errors[:scope_type].any?

# schema_version >= 0
rs = StudioSetting.new(name: 'Test', schema_type: 'review', scope_type: 'global', schema_version: -1)
rs.created_by = User.current
rs.updated_by = User.current
puts rs.valid? == false

# schema_version は整数のみ
rs = StudioSetting.new(name: 'Test', schema_type: 'review', scope_type: 'global', schema_version: 1.5)
rs.created_by = User.current
rs.updated_by = User.current
puts rs.valid? == false
```

**期待結果:**
- 全て `true` が出力される（10回）

**備考:**
- バリデーションエラーメッセージはロケールにより異なる（"can't be blank" / "cannot be blank"）
- エラーの存在確認には `.any?` を使用する

### [1-10] StudioSettingAssignment バリデーション確認

**確認方法:**
```ruby
# テスト用設定を作成
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'ValidationTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)

# 正常ケース
assignment = StudioSettingAssignment.new(setting: setting, user: admin, assigned_by: admin)
puts assignment.valid?

# uniqueness 制約（同一 setting_id + user_id）
assignment.save
dup = StudioSettingAssignment.new(setting: setting, user: admin, assigned_by: admin)
puts dup.valid? == false
puts dup.errors[:user_id].any?

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（3回）

### [1-11] soft_delete メソッド確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'SoftDeleteTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)

puts setting.deleted? == false
puts setting.deleted_on.nil?

setting.soft_delete(admin)

puts setting.deleted?
puts setting.deleted_on.present?
puts setting.deleted_by_id == admin.id

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（5回）

### [1-12] dependent: :destroy 確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'DependentTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
assignment = StudioSettingAssignment.create(setting: setting, user: admin, assigned_by: admin)
assignment_id = assignment.id

puts StudioSettingAssignment.exists?(assignment_id)

setting.destroy

puts StudioSettingAssignment.exists?(assignment_id) == false
```

**期待結果:**
- `true` が出力される（2回）

### [1-13] StudioSettingHistory モデル確認

**確認方法:**
```ruby
puts defined?(StudioSettingHistory)
puts StudioSettingHistory.ancestors.include?(ActiveRecord::Base)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-14] studio_setting_histories テーブル確認

**確認方法:**
```ruby
columns = ActiveRecord::Base.connection.columns(:studio_setting_histories).map(&:name)
expected = %w[id studio_setting_id name schema_type scope_type scope_id payload schema_version version change_type restored_from_version comment is_current changed_on changed_by_id]
puts (expected - columns).empty?
```

**期待結果:**
- `true` が出力される

### [1-15] StudioSettingHistoriesController 確認

**確認方法:**
```ruby
puts defined?(StudioSettingHistoriesController)
puts StudioSettingHistoriesController.ancestors.include?(ApplicationController)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-16] 履歴ルーティング確認

**確認方法:**
```ruby
routes = [
  { path: '/studio_settings/1/histories', method: :get, expected: { controller: 'studio_setting_histories', action: 'index', studio_setting_id: '1' } },
  { path: '/studio_settings/1/histories/1', method: :get, expected: { controller: 'studio_setting_histories', action: 'show', studio_setting_id: '1', version: '1' } },
  { path: '/studio_settings/1/histories/1', method: :delete, expected: { controller: 'studio_setting_histories', action: 'destroy', studio_setting_id: '1', version: '1' } },
  { path: '/studio_settings/1/restore', method: :post, expected: { controller: 'studio_setting_histories', action: 'restore', id: '1' } },
]

results = routes.map do |r|
  recognized = Rails.application.routes.recognize_path(r[:path], method: r[:method])
  r[:expected].all? { |k, v| recognized[k].to_s == v.to_s }
end

puts results.all?
```

**期待結果:**
- `true` が出力される

### [1-17] create_history メソッド確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'HistoryTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
setting.create_history('create', admin, comment: 'Initial creation')

history = setting.histories.last
puts history.present?
puts history.version == 1
puts history.change_type == 'create'
puts history.is_current == true
puts history.comment == 'Initial creation'
puts history.changed_by_id == admin.id

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（6回）

### [1-18] is_current フラグ管理確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'IsCurrentTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
setting.create_history('create', admin)

# version 1 が is_current
puts setting.histories.find_by(version: 1).is_current == true

# 2回目の履歴作成
setting.payload = '{"updated": true}'
setting.save
setting.create_history('update', admin)

# version 2 が is_current、version 1 は false
puts setting.histories.find_by(version: 1).is_current == false
puts setting.histories.find_by(version: 2).is_current == true

# is_current: true は常に1件のみ
puts setting.histories.where(is_current: true).count == 1

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（4回）

### [1-19] restore_from_version メソッド確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'RestoreTest', schema_type: 'review', scope_type: 'global', schema_version: 0, payload: '{"v1": true}', created_by: admin, updated_by: admin)
setting.create_history('create', admin)

# 更新
setting.payload = '{"v2": true}'
setting.schema_version = 1
setting.save
setting.create_history('update', admin)

# version 1 に復元
result = setting.restore_from_version(1, admin, comment: 'Restore to v1')

puts result == true
puts setting.payload == '{"v1": true}'
puts setting.schema_version == 0

# 復元後の履歴を確認
restore_history = setting.histories.find_by(version: 3)
puts restore_history.change_type == 'restore'
puts restore_history.restored_from_version == 1
puts restore_history.comment == 'Restore to v1'

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（6回）

### [1-20] restore 時に name は復元されないことの確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'OriginalName', schema_type: 'review', scope_type: 'global', schema_version: 0, payload: '{"v1": true}', created_by: admin, updated_by: admin)
setting.create_history('create', admin)

# 名前と payload を更新
setting.name = 'UpdatedName'
setting.payload = '{"v2": true}'
setting.save
setting.create_history('update', admin)

# version 1 に復元
setting.restore_from_version(1, admin)

# payload は v1 に戻るが、name は UpdatedName のまま
puts setting.payload == '{"v1": true}'
puts setting.name == 'UpdatedName'

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（2回）

### [1-21] 履歴の CASCADE 削除確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'CascadeTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
setting.create_history('create', admin)

history_id = setting.histories.last.id
puts StudioSettingHistory.exists?(history_id)

setting.destroy

puts StudioSettingHistory.exists?(history_id) == false
```

**期待結果:**
- `true` が出力される（2回）

### [1-22] StudioSettingHistory バリデーション確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'ValidationTest2', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)

# 正常ケース
history = StudioSettingHistory.new(
  studio_setting: setting,
  name: 'Test',
  schema_type: 'review',
  scope_type: 'global',
  schema_version: 0,
  version: 1,
  change_type: 'create',
  is_current: true,
  changed_on: Time.current,
  changed_by: admin
)
puts history.valid?

# change_type 必須
history2 = StudioSettingHistory.new(
  studio_setting: setting,
  name: 'Test',
  schema_type: 'review',
  scope_type: 'global',
  schema_version: 0,
  version: 2,
  is_current: false,
  changed_on: Time.current,
  changed_by: admin
)
puts history2.valid? == false
puts history2.errors[:change_type].any?

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（3回）

### [1-23] deletable? メソッド確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'DeletableTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
setting.create_history('create', admin)
setting.payload = '{"v2": true}'
setting.save
setting.create_history('update', admin)

history1 = setting.histories.find_by(version: 1)
history2 = setting.histories.find_by(version: 2)

# version 1 (is_current: false) は削除可能
puts history1.deletable? == true

# version 2 (is_current: true) は削除不可
puts history2.deletable? == false

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（2回）

### [1-24] version の一意性制約確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'UniqueVersionTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
setting.create_history('create', admin)

# 同じ version で履歴を作成しようとする
dup_history = StudioSettingHistory.new(
  studio_setting: setting,
  name: 'Test',
  schema_type: 'review',
  scope_type: 'global',
  schema_version: 0,
  version: 1,  # 既に存在する version
  change_type: 'update',
  is_current: false,
  changed_on: Time.current,
  changed_by: admin
)
puts dup_history.valid? == false
puts dup_history.errors[:version].any?

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（2回）

### [1-25] ordered スコープ確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'OrderedScopeTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
setting.create_history('create', admin)
setting.payload = '{"v2": true}'
setting.save
setting.create_history('update', admin)
setting.payload = '{"v3": true}'
setting.save
setting.create_history('update', admin)

# ordered スコープで取得
ordered = setting.histories.ordered
puts ordered.first.version == 3  # 最新が先頭
puts ordered.last.version == 1   # 最古が末尾

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（2回）

### [1-26] current_history_version メソッド確認（履歴の最新の通し番号）

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'CurrentVersionTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)

# 履歴なしの場合は 0
puts setting.current_history_version == 0

# 履歴作成後
setting.create_history('create', admin)
puts setting.current_history_version == 1

setting.payload = '{"v2": true}'
setting.save
setting.create_history('update', admin)
puts setting.current_history_version == 2

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（3回）

### [1-27] change_type の inclusion バリデーション確認

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
setting = StudioSetting.create(name: 'ChangeTypeValidationTest', schema_type: 'review', scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)

# 有効な change_type
%w[create update delete undelete restore].each do |ct|
  history = StudioSettingHistory.new(
    studio_setting: setting,
    name: 'Test',
    schema_type: 'review',
    scope_type: 'global',
    schema_version: 0,
    version: 99,
    change_type: ct,
    is_current: false,
    changed_on: Time.current,
    changed_by: admin
  )
  puts history.errors[:change_type].empty? || history.valid?
end

# 無効な change_type
invalid_history = StudioSettingHistory.new(
  studio_setting: setting,
  name: 'Test',
  schema_type: 'review',
  scope_type: 'global',
  schema_version: 0,
  version: 100,
  change_type: 'invalid_type',
  is_current: false,
  changed_on: Time.current,
  changed_by: admin
)
puts invalid_history.valid? == false
puts invalid_history.errors[:change_type].any?

# クリーンアップ
setting.destroy
```

**期待結果:**
- `true` が出力される（7回: 有効5回 + 無効2回）

### [1-28] studio_setting_histories テーブルのインデックス確認

**確認方法:**
```ruby
indexes = ActiveRecord::Base.connection.indexes(:studio_setting_histories)

# studio_setting_id のインデックス
puts indexes.any? { |i| i.columns == ['studio_setting_id'] }

# [studio_setting_id, version] の一意インデックス
unique_idx = indexes.find { |i| i.columns == ['studio_setting_id', 'version'] }
puts unique_idx.present?
puts unique_idx&.unique == true

# [studio_setting_id, is_current] のインデックス
puts indexes.any? { |i| i.columns == ['studio_setting_id', 'is_current'] }
```

**期待結果:**
- `true` が出力される（4回）

### [1-29] 外部キー制約（CASCADE 削除）の確認

**確認方法:**
```ruby
foreign_keys = ActiveRecord::Base.connection.foreign_keys(:studio_setting_histories)
fk = foreign_keys.find { |fk| fk.to_table == 'studio_settings' }

puts fk.present?
puts fk&.column == 'studio_setting_id'
puts fk&.on_delete == :cascade
```

**期待結果:**
- `true` が出力される（3回）

---

## 1B. 可視性（Runner テスト）

`StudioSetting.visible` scope / `visible?` を検証する。global は全ログインユーザーに可視、project スコープは当該プロジェクトのメンバーのみ、user スコープは持ち主を見られる（`User.visible`）人のみ、admin は全件。見る人（member・nonmember・limited・hidden・locked）・プロジェクト（proj_a・proj_b）・設定（global・proj_a・proj_b）は、各試験の頭でその場で作り、終わったら消す（1 つずつでも流せる）。[1-30] は、作ったデータが前提どおりかを確かめる。

### [1-30] 可視性テストデータの前提

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  puts member.member_of?(proj_a)
  puts nonmember.member_of?(proj_a) == false
  puts [vis_global, vis_proj_a, vis_proj_b].all?(&:persisted?)
  puts (User.visible(limited).where(id: hidden.id).exists? == false && locked.locked?)
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 4 回出力される（member は proj_a 所属／nonmember は非所属／設定 3 件が永続化／limited から hidden は見えず、locked はロック中）

### [1-31] visible scope: admin は全件

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  names = StudioSetting.visible(admin).pluck(:name)
  puts names.include?(vis_global.name)
  puts names.include?(vis_proj_a.name)
  puts names.include?(vis_proj_b.name)
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 3 回（admin は他プロジェクトの設定も見える）

### [1-32] visible scope: 非メンバーは global のみ（project 設定は除外）

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  names = StudioSetting.visible(nonmember).pluck(:name)
  puts names.include?(vis_global.name)
  puts (names.include?(vis_proj_a.name) == false)
  puts (names.include?(vis_proj_b.name) == false)
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 3 回（global は可視・非所属 project 2 件は除外＝除外が効いたことを確認）

### [1-33] visible scope: メンバーは自分の project を含み他 project は除外

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  names = StudioSetting.visible(member).pluck(:name)
  puts names.include?(vis_global.name)
  puts names.include?(vis_proj_a.name)
  puts (names.include?(vis_proj_b.name) == false)
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 3 回（global＋所属 proj_a は可視・非所属 proj_b は除外）

### [1-34] visible? 単体判定

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  puts vis_global.visible?(nonmember)
  puts vis_proj_a.visible?(member)
  puts (vis_proj_a.visible?(nonmember) == false)
  puts vis_proj_a.visible?(admin)
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 4 回（global は非メンバーも true／project はメンバー・admin が true・非メンバーは false）

### [1-35] 属性名の翻訳確認

バリデーションエラーメッセージ（`render_validation_errors` → `full_messages`）の属性名は `human_attribute_name` で解決される。
モデルは `ActiveRecord::Base` 直接継承のため Redmine の `field_*` 探索（Redmine 6.x では `ApplicationRecord` にある）を通らず、
Rails 標準の `activerecord.attributes.<モデル>.*` キーで翻訳する（locale: `studio_settings_ja.yml` / `studio_settings_en.yml` / `studio_settings_fr.yml` / `studio_settings_de.yml`）。
本テストはロケールを明示して翻訳値を確認する（意図が翻訳確認のため、ロケール固定は正当）。

**確認方法:**
```ruby
ja_expected = {
  StudioSetting => { name: '名称', schema_type: 'スキーマ種別', scope_type: 'スコープ種別', schema_version: 'スキーマバージョン' },
  StudioSettingAssignment => { setting_id: '設定', user_id: 'ユーザー', assigned_by_id: '割り当て実行者' },
  StudioSettingHistory => { name: '名称', version: 'バージョン', change_type: '変更種別', changed_by_id: '変更者' },
}
ja_ok = I18n.with_locale(:ja) do
  ja_expected.all? { |klass, attrs| attrs.all? { |attr, label| klass.human_attribute_name(attr) == label } }
end
en_ok = I18n.with_locale(:en) do
  StudioSetting.human_attribute_name(:schema_type) == 'Schema type' &&
    StudioSettingAssignment.human_attribute_name(:user_id) == 'User'
end
puts ja_ok
puts en_ok
```

**期待結果:** `true` が 2 回出力される

---

## 1C. 本人の設定と版・入力の検証（Runner テスト）

user スコープ（本人の設定）と版（`version`）、利用者・プロジェクトを削除したときの後片付け、入力の検証（長さ・プロジェクトの実在・comment）を、モデルと DB で確かめる。**バッチ 4**（[1-36]〜[1-54]）としてまとめて実行する。見る人が要る試験は、1B と同じ形でその場で作り、終わったら消す。各テストは `schema_type` に毎回違う値（`SecureRandom.hex`）を使い、最後に作ったデータを消すので、何度流してもよい。

### [1-36] studio_settings の version / owner_id 列

**確認方法:**
```ruby
cols = ActiveRecord::Base.connection.columns(:studio_settings).index_by(&:name)
puts cols['version'].present?
puts cols['version']&.null == false
puts cols['version']&.default.to_s == '1'
puts cols['owner_id'].present?
puts cols['owner_id']&.null == true
```

**期待結果:**
- `true` が 5 回（version は NOT NULL・既定値 1、owner_id は NULL 可）

### [1-37] (schema_type, owner_id) の一意インデックス

**確認方法:**
```ruby
idx = ActiveRecord::Base.connection.indexes(:studio_settings).find { |i| i.columns == %w[schema_type owner_id] }
puts idx.present?
puts idx&.unique == true
# 持ち主のある行だけに効く条件付きの索引（MySQL は条件を持てないので条件なし。MySQL は NULL どうしを重ならないとみなすので同じ働き）
if ActiveRecord::Base.connection.adapter_name =~ /mysql/i
  puts idx&.where.blank?
else
  puts idx&.where.to_s.include?('owner_id IS NOT NULL')
end
```

**期待結果:**
- `true` が 3 回

### [1-38] user スコープのバリデーションと持ち主

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  admin = User.find_by_login('{Username}')
  User.current = admin
  t = "rt_user_#{SecureRandom.hex(4)}"
  attrs = { name: 'p', schema_type: t, scope_type: 'user', schema_version: 0, created_by: admin, updated_by: admin }

  # scope_id（持ち主）必須
  s = StudioSetting.new(attrs)
  puts s.valid? == false
  puts s.errors[:scope_id].any?

  # 保存すると owner_id = scope_id、版は 1
  s.scope_id = admin.id
  puts s.save
  puts s.owner_id == admin.id
  puts s.version == 1

  # 同じ持ち主・同じ schema_type は 2 つ目を作れない
  dup = StudioSetting.new(attrs.merge(scope_id: admin.id))
  puts dup.valid? == false
  puts dup.errors[:schema_type].any?

  # 持ち主が違えば同じ schema_type でも作れる
  other = StudioSetting.new(attrs.merge(scope_id: member.id))
  puts other.save

  # user 以外は owner_id を持たず、同じ schema_type をいくつでも作れる
  g1 = StudioSetting.create(attrs.merge(scope_type: 'global'))
  g2 = StudioSetting.create(attrs.merge(scope_type: 'global'))
  puts g1.persisted? && g2.persisted?
  puts g1.owner_id.nil? && g2.owner_id.nil?

  [s, other, g1, g2].each { |x| x.destroy if x.persisted? }
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 10 回

### [1-39] 版は書き込みのたびに進む（全スコープ）

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_ver_#{SecureRandom.hex(4)}"
u = StudioSetting.create!(name: 'p', schema_type: t, scope_type: 'user', scope_id: admin.id, schema_version: 0, created_by: admin, updated_by: admin)
g = StudioSetting.create!(name: 'g', schema_type: t, scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
puts u.version == 1 && g.version == 1

u.update!(payload: '{"a":1}')
g.update!(payload: '{"a":1}')
puts u.reload.version == 2
puts g.reload.version == 2

u.update!(payload: '{"a":2}')
puts u.reload.version == 3

[u, g].each(&:destroy)
```

**期待結果:**
- `true` が 4 回

### [1-40] user スコープの visible? / editable?

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  admin = User.find_by_login('{Username}')
  User.current = admin
  t = "rt_perm_#{SecureRandom.hex(4)}"
  s = StudioSetting.create!(name: 'p', schema_type: t, scope_type: 'user', scope_id: member.id, schema_version: 0, created_by: member, updated_by: member)

  # 読めるのは持ち主を見られる人（nonmember から member が見えることは、下の前提の行で確かめる）
  puts s.visible?(member)
  puts s.visible?(nonmember)
  puts s.visible?(User.anonymous) == false
  puts StudioSetting.visible(nonmember).where(id: s.id).exists?

  # 持ち主を見られない人は読めない（limited から hidden は見えない。用意の前提）
  h = StudioSetting.create!(name: 'p', schema_type: t, scope_type: 'user', scope_id: hidden.id, schema_version: 0, created_by: hidden, updated_by: hidden)
  puts User.visible(nonmember).where(id: member.id).exists? && User.visible(limited).where(id: hidden.id).exists? == false
  puts h.visible?(limited) == false
  puts StudioSetting.visible(limited).where(id: h.id).exists? == false
  puts h.visible?(hidden)
  puts h.visible?(admin)
  puts StudioSetting.visible(admin).where(id: h.id).exists?
  h.destroy

  # 書けるのは本人と admin だけ
  puts s.editable?(member)
  puts s.editable?(admin)
  puts s.editable?(nonmember) == false
  puts s.editable?(User.anonymous) == false

  s.destroy
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 14 回

### [1-41] user スコープは履歴を残さない

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_hist_#{SecureRandom.hex(4)}"
u = StudioSetting.create!(name: 'p', schema_type: t, scope_type: 'user', scope_id: admin.id, schema_version: 0, created_by: admin, updated_by: admin)
u.create_history('create', admin)
puts u.histories.count == 0

g = StudioSetting.create!(name: 'g', schema_type: t, scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
g.create_history('create', admin)
puts g.histories.count == 1

[u, g].each(&:destroy)
```

**期待結果:**
- `true` が 2 回（user は 0 件、global は従来どおり 1 件）

### [1-42] DB の一意インデックスはバリデーションを通さなくても重複を断る

2 台の端末が同時に初回保存したとき、検証をすり抜けても DB が止めることを確かめる。

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_uniq_#{SecureRandom.hex(4)}"
attrs = { name: 'p', schema_type: t, scope_type: 'user', scope_id: admin.id, schema_version: 0, created_by: admin, updated_by: admin }
first = StudioSetting.create!(attrs)

raised = false
begin
  # 検証を飛ばす（validate: false は before_validation も飛ばすので、owner_id は自分で入れる。
  # 2 台がどちらも検証を通った後に保存する状況にそろえる）
  dup = StudioSetting.new(attrs)
  dup.owner_id = admin.id
  dup.save(validate: false)
rescue ActiveRecord::RecordNotUnique
  raised = true
end
puts raised
puts StudioSetting.where(schema_type: t).count == 1

StudioSetting.where(schema_type: t).destroy_all
```

**期待結果:**
- `true` が 2 回

### [1-43] versions のルーティング

**確認方法:**
```ruby
r = Rails.application.routes.recognize_path('/studio_settings/versions', method: :post)
puts r[:controller] == 'studio_settings' && r[:action] == 'versions'
# versions は POST だけ。GET は versions に向かない（show の :id = 'versions' として扱われ、404 になる）
r2 = Rails.application.routes.recognize_path('/studio_settings/versions', method: :get) rescue nil
puts r2.nil? || r2[:action] != 'versions'
```

**期待結果:**
- `true` が 2 回

### [1-44] 本人の設定は範囲・持ち主・種類を変えられない（モデル）

コントローラーを通らない書き込み（runner・復元など）でも守られることを確かめる。

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  admin = User.find_by_login('{Username}')
  User.current = admin
  t = "rt_immut_#{SecureRandom.hex(4)}"
  u = StudioSetting.create!(name: 'p', schema_type: t, scope_type: 'user', scope_id: admin.id, schema_version: 0, created_by: admin, updated_by: admin)
  g = StudioSetting.create!(name: 'g', schema_type: t, scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)

  # user → global、global → user は断る
  u.scope_type = 'global'
  puts u.save == false
  u.reload
  g.scope_type = 'user'
  g.scope_id = admin.id
  puts g.save == false
  g.reload

  # 本人の設定の持ち主・種類は変えられない
  u.scope_id = member.id
  puts u.save == false
  u.reload
  u.schema_type = "#{t}_x"
  puts u.save == false
  u.reload

  # ほかの範囲どうしの付け替えは従来どおりできる
  g.scope_type = 'project'
  g.scope_id = proj_a.id
  puts g.save
  puts u.reload.version == 1

  [u, g].each(&:destroy)
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 6 回

### [1-45] 本人の設定の持ち主は実在の利用者

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_owner_#{SecureRandom.hex(4)}"
attrs = { name: 'p', schema_type: t, scope_type: 'user', schema_version: 0, created_by: admin, updated_by: admin }

# いない ID・匿名・グループは持ち主にできない
puts StudioSetting.new(attrs.merge(scope_id: 999_999)).valid? == false
puts StudioSetting.new(attrs.merge(scope_id: User.anonymous.id)).valid? == false
group = Group.create!(lastname: "SS_Group_#{SecureRandom.hex(3)}")
puts StudioSetting.new(attrs.merge(scope_id: group.id)).valid? == false
group.destroy

# 実在の利用者なら作れる
s = StudioSetting.new(attrs.merge(scope_id: admin.id))
puts s.save
s.destroy
```

**期待結果:**
- `true` が 4 回（グループはその場で作って消す）

### [1-46] 論理削除・復元も版を進め、履歴を同じ取引の中で作る

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_lock_#{SecureRandom.hex(4)}"
g = StudioSetting.create!(name: 'g', schema_type: t, scope_type: 'global', schema_version: 0, payload: '{"a":1}', created_by: admin, updated_by: admin)
g.create_history('create', admin)
puts g.version == 1

# 論理削除：版が 2、履歴が 2 件（delete）
puts g.soft_delete(admin)
puts g.reload.version == 2
puts g.histories.count == 2 && g.histories.find_by(is_current: true).change_type == 'delete'

# 復元：版が 3、履歴が 3 件（undelete）、削除の印が消える
puts g.restore_from_version(1, admin)
puts g.reload.version == 3
puts g.deleted_on.nil?
puts g.histories.count == 3 && g.histories.find_by(is_current: true).change_type == 'undelete'
puts g.current_history_version == 3

g.destroy
```

**期待結果:**
- `true` が 9 回

### [1-47] 利用者を削除すると、その人の本人の設定も消える

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_userdel_#{SecureRandom.hex(4)}"
mk = ->(login) {
  u = User.new(firstname: 'Del', lastname: login, mail: "#{login}@example.invalid")
  u.login = login
  u.password = u.password_confirmation = 'Passw0rd!Passw0rd!'
  u.save!
  u
}
gone = mk.call("#{t}_a")
stay = mk.call("#{t}_b")
attrs = { name: 'p', schema_type: t, schema_version: 0 }
mine  = StudioSetting.create!(attrs.merge(scope_type: 'user', scope_id: gone.id, created_by: gone, updated_by: gone))
other = StudioSetting.create!(attrs.merge(scope_type: 'user', scope_id: stay.id, created_by: stay, updated_by: stay))
team  = StudioSetting.create!(attrs.merge(scope_type: 'global', created_by: gone, updated_by: gone))
team.assignments.create!(user_id: stay.id, assigned_by: admin)

gone.destroy

# 消した人の本人の設定だけが消え、ほかの人の本人の設定・チームの設定とその割り当ては残る
puts !StudioSetting.exists?(mine.id)
puts StudioSetting.exists?(other.id)
puts StudioSetting.exists?(team.id) && team.reload.deleted_on.nil?
puts team.assignments.count == 1

StudioSetting.where(schema_type: t).destroy_all
stay.destroy
```

**期待結果:**
- `true` が 4 回

### [1-48] プロジェクトを削除すると、そのプロジェクトの範囲の設定も消える

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_projdel_#{SecureRandom.hex(4)}"
parent = Project.create!(name: "#{t}_p", identifier: "#{t}-p".tr('_', '-'))
child  = Project.create!(name: "#{t}_c", identifier: "#{t}-c".tr('_', '-'), parent_id: parent.id)
keep   = Project.create!(name: "#{t}_k", identifier: "#{t}-k".tr('_', '-'))
attrs = { name: 'p', schema_type: t, schema_version: 0, scope_type: 'project', created_by: admin, updated_by: admin }
on_parent = StudioSetting.create!(attrs.merge(scope_id: parent.id))
on_parent.assignments.create!(user_id: admin.id, assigned_by: admin)
on_child  = StudioSetting.create!(attrs.merge(scope_id: child.id))
on_child.soft_delete(admin)
on_keep   = StudioSetting.create!(attrs.merge(scope_id: keep.id))
team      = StudioSetting.create!(attrs.merge(scope_type: 'global', scope_id: nil))

parent.destroy

# 消したプロジェクト（子プロジェクトと、論理削除したものを含む）の設定と割り当てが消え、ほかのプロジェクト・チームの設定は残る
puts !StudioSetting.exists?(on_parent.id) && !StudioSettingAssignment.exists?(setting_id: on_parent.id)
puts !Project.exists?(child.id) && !StudioSetting.exists?(on_child.id)
puts StudioSetting.exists?(on_keep.id)
puts StudioSetting.exists?(team.id)

StudioSetting.where(schema_type: t).destroy_all
keep.destroy
```

**期待結果:**
- `true` が 4 回

### [1-49] 入力の検証（長さ・プロジェクトの実在・comment）と、何が悪いかのメッセージ

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
t = "rt_valid_#{SecureRandom.hex(4)}"
attrs = { name: 'n', schema_type: t, scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin }
msgs = ->(s, locale) { I18n.with_locale(locale) { s.valid?; s.errors.full_messages } }

# name・schema_type は 255 文字まで（どの DB でも検証で断る）
long = StudioSetting.new(attrs.merge(name: 'x' * 256, schema_type: 'x' * 256))
puts msgs.call(long, :en) == ['Name is too long (maximum is 255 characters)', 'Schema type is too long (maximum is 255 characters)']
t255 = t + 'z' * (255 - t.length)
puts StudioSetting.new(attrs.merge(name: 'y' * 255, schema_type: t255)).valid?

# project スコープは実在するプロジェクトに付ける
no_id = StudioSetting.new(attrs.merge(scope_type: 'project'))
ghost = StudioSetting.new(attrs.merge(scope_type: 'project', scope_id: 999_999))
puts msgs.call(no_id, :en) == ['Scope cannot be blank']
puts msgs.call(ghost, :en) == ['Scope must be an existing project']
puts msgs.call(ghost, :ja) == ['スコープ には実在するプロジェクトを指定してください']

# user スコープの持ち主がいないときも、何が悪いかが分かる
ghost_user = StudioSetting.new(attrs.merge(scope_type: 'user', scope_id: 999_999))
puts msgs.call(ghost_user, :en) == ['Scope must be an existing user']

# 付け替えでは確かめるが、プロジェクトを変えない更新は、前からある行もそのまま通す
proj = Project.create!(name: "SS_#{t}", identifier: "ss-#{t}".tr('_', '-'), is_public: false)
s = StudioSetting.create!(attrs.merge(scope_type: 'project', scope_id: proj.id))
s.scope_id = 999_999
puts I18n.with_locale(:en) { s.save == false && s.errors.full_messages == ['Scope must be an existing project'] }
s.reload
s.update_column(:scope_id, 999_998)   # 前からある「プロジェクトの無い行」を作る
s.reload
s.name = 'renamed'
puts s.save

# 範囲を project へ変えるときも確かめる
g = StudioSetting.create!(attrs)
g.update_column(:scope_id, 999_998)
g.reload
g.scope_type = 'project'
puts I18n.with_locale(:en) { g.save == false && g.errors.full_messages == ['Scope must be an existing project'] }

# 前からある行（scope_id の無い project の行・256 文字の名前の行）も、論理削除できる
old_blank = StudioSetting.create!(attrs)
old_blank.update_columns(scope_type: 'project', scope_id: nil)
old_long = StudioSetting.create!(attrs)
old_long.update_columns(name: 'x' * 256)
puts old_blank.reload.soft_delete(admin) && old_long.reload.soft_delete(admin)

# コメントの形と長さ
puts StudioSettingHistory.comment_errors(nil) == [] && StudioSettingHistory.comment_errors('c' * 255) == []
puts StudioSettingHistory.comment_errors({ 'a' => 1 }) == ['comment must be a string']
puts StudioSettingHistory.comment_errors('c' * 256) == ['comment is too long (maximum is 255 characters)']

StudioSetting.where(schema_type: [t, t255]).destroy_all
proj.destroy
```

**期待結果:**
- `true` が 13 回

### [1-50] 割り当てられる相手（割り当てる人から見える・有効な利用者、project の設定はその設定を読める人だけ）

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  admin = User.find_by_login('{Username}')
  User.current = admin
  t = "rt_assign_#{SecureRandom.hex(4)}"
  g = StudioSetting.create!(name: 'g', schema_type: t, scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
  pa = StudioSetting.create!(name: 'pa', schema_type: t, scope_type: 'project', scope_id: proj_a.id, schema_version: 0, created_by: admin, updated_by: admin)
  check = ->(setting, user_id, by) {
    a = StudioSettingAssignment.new(setting: setting, user_id: user_id, assigned_by: by)
    I18n.with_locale(:en) { a.valid? ? 'ok' : a.errors.full_messages.join }
  }

  # 見えない人は、いない人と同じ文で断る
  puts check.(g, hidden.id, limited) == "User does not exist: #{hidden.id}"
  puts check.(g, 999_999, limited) == 'User does not exist: 999999'
  # 見える人（同じプロジェクトのメンバー）には割り当てられる。管理者はだれにでも
  puts check.(g, member.id, limited) == 'ok' && check.(g, hidden.id, admin) == 'ok'
  # ロック中・匿名は、管理者でも割り当てられない
  puts check.(g, locked.id, admin) == "User does not exist: #{locked.id}"
  puts check.(g, User.anonymous.id, admin) == "User does not exist: #{User.anonymous.id}"
  # project の設定は、その設定を読める人にだけ（ここでは読める範囲が members なのでメンバー。管理者はメンバーでなくても開けるので割り当てられる）
  puts check.(pa, nonmember.id, admin) == "User cannot read this setting: #{nonmember.id}"
  puts admin.member_of?(Project.find(pa.scope_id)) == false && check.(pa, member.id, admin) == 'ok' && check.(pa, admin.id, admin) == 'ok'
  # 見えず、しかもメンバーでない人も、いない人と同じ文（メンバーかどうかで、いることを知らせない）
  puts check.(pa, hidden.id, limited) == "User does not exist: #{hidden.id}"
  # 文は利用者の言語で返る
  puts I18n.with_locale(:ja) { a = StudioSettingAssignment.new(setting: g, user_id: 999_999, assigned_by: limited); a.valid?; a.errors.full_messages } == ['ユーザー には実在するユーザーを指定してください: 999999']

  # 前からある割り当ては、相手がロックされた後も、ほかの保存で断られない
  old = StudioSettingAssignment.new(setting: g, user_id: locked.id, assigned_by: admin)
  old.save(validate: false)
  puts old.reload.valid?

  StudioSetting.where(schema_type: t).destroy_all
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 10 回

### [1-51] 割り当ては何度送っても同じ結果（同時に届いて先に書かれた場合も、今ある割り当てを返す）

同時に届いた同じ依頼が「確かめてから書くまでの間」に先に書く場面を作る。
先に書いた依頼の行（割り当てた人は member）を、次の 2 か所で差し込む。

- 検証の前：保存の途中で行を差し込む。検証の重複の確かめで断られる
- 書く時点：DB の重複禁止の索引で断られると取引が巻き戻り、同じ取引で差し込んだ行も消える。そのため、行は先に書いておく。そのうえで、書く処理（`assign_locked`）が索引で断られたことにして作る

**確認方法:**
```ruby
# 見る人・プロジェクト・設定を、その場で作る（終わったら消す）
admin = User.find(1)
User.current = admin
vis_sfx = SecureRandom.hex(3)
vis_made = { settings: [], projects: [], users: [], roles: [] }
vis_cleanup = -> {
  User.current = User.find(1)
  vis_made[:settings].each { |s| StudioSetting.find_by(id: s.id)&.destroy }
  vis_made[:projects].each { |pr| Project.find_by(id: pr.id)&.destroy }
  vis_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  vis_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
vis_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "vis_#{name}_#{vis_sfx}", firstname: 'Vis', lastname: name, mail: "vis_#{name}_#{vis_sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  vis_made[:users] << u
  u
}
vis_project = ->(name) {
  # 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、nonmember から member が見える）
  pr = Project.new(name: "Vis_#{name}_#{vis_sfx}", identifier: "vis-#{name.downcase}-#{vis_sfx}", is_public: true)
  pr.save!
  vis_made[:projects] << pr
  pr
}
vis_setting = ->(name, scope_type, scope_id) {
  vis_s = StudioSetting.create!(name: "Vis_#{name}_#{vis_sfx}", schema_type: 'work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
  vis_made[:settings] << vis_s
  vis_s
}
# メンバーのロール（「表示できるユーザー」はすべて）と、「表示できるユーザー」を絞ったロール
vis_role = Role.create!(name: "Vis_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'all')
vis_made[:roles] << vis_role
vis_limited_role = Role.create!(name: "Vis_Limited_#{vis_sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
vis_made[:roles] << vis_limited_role
# member：proj_a のメンバー。nonmember：どこのメンバーでもない。limited：絞ったロールだけで proj_a に入る。
# hidden：どこのメンバーでもない（limited からは見えない）。locked：ロック中
member = vis_user.call('member')
nonmember = vis_user.call('nonmember')
limited = vis_user.call('limited')
hidden = vis_user.call('hidden')
locked = vis_user.call('locked', User::STATUS_LOCKED)
proj_a = vis_project.call('ProjA')
proj_b = vis_project.call('ProjB')
Member.create!(principal: member, project: proj_a, roles: [vis_role])
Member.create!(principal: limited, project: proj_a, roles: [vis_limited_role])
vis_global = vis_setting.call('Global', 'global', nil)
vis_proj_a = vis_setting.call('ProjA', 'project', proj_a.id)
vis_proj_b = vis_setting.call('ProjB', 'project', proj_b.id)
[member, nonmember, limited, hidden, locked].each(&:reload)
begin
  admin = User.find_by_login('{Username}')
  User.current = admin
  t = "rt_assign_race_#{SecureRandom.hex(4)}"
  g = StudioSetting.create!(name: 'g', schema_type: t, scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
  first_writer = ->(uid) { StudioSettingAssignment.insert_all([{ setting_id: g.id, user_id: uid, assigned_by_id: member.id, assigned_on: Time.current }]) }

  # 検証の前に行を差し込む仕掛け
  $ssa_inject = nil
  StudioSettingAssignment.class_eval do
    def ssa_test_inject
      f = $ssa_inject
      $ssa_inject = nil
      f&.call
    end
  end
  StudioSettingAssignment.set_callback(:validation, :before, :ssa_test_inject)
  # 書く処理が、DB の索引で断られたことにする仕掛け（1 回だけ）
  $ssa_not_unique = false
  StudioSettingAssignment.singleton_class.prepend(Module.new do
    def assign_locked(*args)
      if $ssa_not_unique
        $ssa_not_unique = false
        raise ActiveRecord::RecordNotUnique, 'simulated'
      end
      super
    end
  end)

  begin
    # 1 回目は作る、2 回目は今ある割り当てを返す
    a1, c1 = StudioSettingAssignment.assign(g, member.id, admin)
    a2, c2 = StudioSettingAssignment.assign(g, member.id, admin)
    puts a1.persisted? && c1 == true && a2.id == a1.id && c2 == false

    # 検証の前に先に書かれた → 検証の重複で断られるが、先に書かれた割り当てを返す
    $ssa_inject = -> { first_writer.(admin.id) }
    a3, c3 = StudioSettingAssignment.assign(g, admin.id, admin)
    puts a3.persisted? && c3 == false && a3.assigned_by_id == member.id

    # 書く時点で DB の索引に断られた → 先に書かれた割り当てを返す
    first_writer.(limited.id)
    $ssa_not_unique = true
    a4, c4 = StudioSettingAssignment.assign(g, limited.id, admin)
    # 仕掛けが使われた（索引で断られた道を通った）ことも確かめる
    puts a4.persisted? && c4 == false && a4.assigned_by_id == member.id && $ssa_not_unique == false

    # 本物の DB の索引も、検証を通さない重複を RecordNotUnique で断る
    raised = false
    begin
      StudioSettingAssignment.new(setting: g, user_id: member.id, assigned_by: admin).save(validate: false)
    rescue ActiveRecord::RecordNotUnique
      raised = true
    end
    puts raised

    # 割り当ての行は 1 人 1 行のまま
    puts g.assignments.group(:user_id).count.values.uniq == [1] && g.assignments.count == 3

    # 重複でない理由で断られたときは、保存していない割り当てを返す（今までどおり 422 になる）
    a5, c5 = StudioSettingAssignment.assign(g, 999_999, admin)
    puts a5.new_record? && c5 == false && a5.errors.of_kind?(:user_id, :user_not_found)
  ensure
    StudioSettingAssignment.skip_callback(:validation, :before, :ssa_test_inject)
    $ssa_not_unique = false
    StudioSetting.where(schema_type: t).destroy_all
  end
ensure
  vis_cleanup.call
end
```

**期待結果:**
- `true` が 6 回

---

### [1-52] 割り当ての置き換えも、同時に届いた依頼と書き込みがぶつかったら 1 度だけやり直す

置き換えで、読んでから書くまでの間にほかの依頼が同じ人を先に書くと、DB の重複禁止の索引で断られる。
そのときは、今の割り当てを読み直して 1 度だけやり直す。2 度目もぶつかったら、何も変えずに `RecordNotUnique` を上げる（受け口は 409 にする）。
割り当てを作る処理（`create!`）が索引で断られたことにして確かめる（外す人を消した後で断られるので、本物の巻き戻しを通る）。
差し替えは、印（`$ssa_create_conflicts` の残りの回数）があるときだけ働き、最後に印を下ろす。

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
sfx = SecureRandom.hex(3)
users = 3.times.map do |i|
  u = User.new(login: "ss52_#{i}_#{sfx}", firstname: 'SS', lastname: "U#{i}", mail: "ss52_#{i}_#{sfx}@example.com", status: User::STATUS_ACTIVE)
  u.password = u.password_confirmation = 'password123'
  u.save!
  u
end
setting = StudioSetting.create!(name: 'race', schema_type: "rt_replace_race_#{SecureRandom.hex(3)}", scope_type: 'global', payload: '{}', schema_version: 1, created_by: admin, updated_by: admin)
$ssa_create_conflicts = 0
# 印の回数だけ、割り当てを作る時点でほかの依頼とぶつかったことにする
StudioSettingAssignment.singleton_class.prepend(Module.new do
  define_method(:create!) do |*a, **kw, &b|
    if $ssa_create_conflicts > 0
      $ssa_create_conflicts -= 1
      raise ActiveRecord::RecordNotUnique, 'simulated'
    end
    super(*a, **kw, &b)
  end
end)
begin
  # 1 回目だけぶつかる → 読み直してやり直し、置き換わる
  $ssa_create_conflicts = 1
  result = StudioSettingAssignment.replace(setting, users[0..1].map(&:id), admin)
  puts $ssa_create_conflicts == 0 && result.map(&:user_id) == users[0..1].map(&:id) && setting.assignments.reload.count == 2

  # 2 回ともぶつかる → 上げる。外したはずの users[1] は残り（巻き戻った）、足すはずの users[2] は無い
  $ssa_create_conflicts = 2
  raised = begin
    StudioSettingAssignment.replace(setting, [users[0].id, users[2].id], admin)
    false
  rescue ActiveRecord::RecordNotUnique
    true
  end
  puts raised && $ssa_create_conflicts == 0 && setting.assignments.reload.map(&:user_id).sort == users[0..1].map(&:id).sort
ensure
  $ssa_create_conflicts = 0
  setting.destroy
  users.each { |u| u.destroy if User.exists?(u.id) }
end
```

**期待結果:**
- `true` が 2 回（1 回目はやり直して置き換わる。2 回ともぶつかると上げて、割り当ては前のまま。外す人を消した分も巻き戻る）

---

### [1-53] 置き換えが 2 度ぶつかったら 409（errors の形）で返す

置き換えの受け口が、2 度目もぶつかったときに 409 を返すことを、Rails の結合試験の部品で API キーを付けて呼んで確かめる。
409 の本文は、本人の設定・版の 409（今の設定を返す）と違い、`{ "errors": [...] }` の形。

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
sfx = SecureRandom.hex(3)
users = 2.times.map do |i|
  u = User.new(login: "ss53_#{i}_#{sfx}", firstname: 'SS', lastname: "U#{i}", mail: "ss53_#{i}_#{sfx}@example.com", status: User::STATUS_ACTIVE)
  u.password = u.password_confirmation = 'password123'
  u.save!
  u
end
setting = StudioSetting.create!(name: 'race', schema_type: "rt_replace_409_#{SecureRandom.hex(3)}", scope_type: 'global', payload: '{}', schema_version: 1, created_by: admin, updated_by: admin)
# 印が立っている間だけ、書く処理が毎回ぶつかったことにする（最後に印を下ろす）
$ssa_replace_409 = false
StudioSettingAssignment.singleton_class.prepend(Module.new do
  define_method(:replace_locked) { |*a| $ssa_replace_409 ? raise(ActiveRecord::RecordNotUnique, 'simulated') : super(*a) }
end)
begin
  $ssa_replace_409 = true
  s = ActionDispatch::Integration::Session.new(Rails.application)
  s.host! 'localhost'
  headers = { 'X-Redmine-API-Key' => admin.api_key, 'CONTENT_TYPE' => 'application/json' }
  s.put "/studio_settings/#{setting.id}/users.json", params: { user_ids: users.map(&:id) }.to_json, headers: headers
  json = JSON.parse(s.response.body) rescue {}
  puts s.response.status == 409 && json['errors'].is_a?(Array) && json['errors'].any? && setting.assignments.reload.empty?
  s.put "/studio_settings/#{setting.id}/users.xml", params: '<user_ids type="array"><user_id>' + users.first.id.to_s + '</user_id></user_ids>', headers: headers.merge('CONTENT_TYPE' => 'application/xml')
  puts s.response.status == 409 && s.response.body.include?('<errors')
ensure
  $ssa_replace_409 = false
  setting.destroy
  users.each { |u| u.destroy if User.exists?(u.id) }
end
```

**期待結果:**
- `true` が 2 回（JSON・XML とも 409 で `errors` を返し、割り当ては作らない）

---

### [1-54] 本人の設定を作るとき、確かめた直後にほかの端末が作っていたら :exists を返す

本人の設定は、作る前に今ある設定を確かめる。確かめた直後にほかの端末が同じ種類の設定を作った場面を、`save` の差し替えで作る。
ほかの端末の行は、検証の重複の確かめで断られる場合と、DB の重複禁止の索引で断られる場合の 2 つがあり、どちらも :exists にする。
本人の設定でない範囲（global）で索引に断られたときは、そのまま上げる。差し替えは印が立っている間だけ働く。

**確認方法:**
```ruby
admin = User.find_by_login('{Username}')
User.current = admin
sfx = SecureRandom.hex(3)
types = []
mk = ->(t, scope = 'user') { StudioSetting.new(name: 'p', schema_type: t, scope_type: scope, scope_id: (scope == 'user' ? admin.id : nil), schema_version: 0, created_by: admin, updated_by: admin) }
# 印（:validation・:index・:raise）があるとき、保存の前にほかの端末が作ったことにする
$ss_create_race = nil
StudioSetting.prepend(Module.new do
  def save(*a, **kw)
    mode = $ss_create_race
    $ss_create_race = nil
    return super if mode.nil?
    raise ActiveRecord::RecordNotUnique, 'simulated' if mode == :raise

    StudioSetting.create!(name: 'other', schema_type: schema_type, scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: created_by, updated_by: updated_by)
    return super if mode == :validation

    # 検証を通さずに書く（検証の前の owner_id の用意も通らないので、ここで入れる）
    self.owner_id = scope_id
    super(validate: false)
  end
end)
begin
  # 検証の重複の確かめで断られる
  t1 = "rt_create_race_v_#{sfx}"; types << t1
  $ss_create_race = :validation
  r1 = mk.(t1).create_with_history(admin)
  puts r1 == :exists && StudioSetting.where(schema_type: t1).count == 1

  # DB の重複禁止の索引で断られる
  t2 = "rt_create_race_i_#{sfx}"; types << t2
  $ss_create_race = :index
  r2 = mk.(t2).create_with_history(admin)
  # この試験では、ほかの端末の行も同じ取引の中で作るので、索引で断られると一緒に巻き戻って 0 行になる（本当のほかの端末の行は別の取引なので残る）
  puts r2 == :exists && StudioSetting.where(schema_type: t2).count == 0

  # 本人の設定でない範囲は、索引に断られたらそのまま上げる
  t3 = "rt_create_race_g_#{sfx}"; types << t3
  $ss_create_race = :raise
  raised = begin
    mk.(t3, 'global').create_with_history(admin)
    false
  rescue ActiveRecord::RecordNotUnique
    true
  end
  puts raised && StudioSetting.where(schema_type: t3).count == 0
ensure
  $ss_create_race = nil
  StudioSetting.where(schema_type: types).destroy_all
end
```

**期待結果:**
- `true` が 3 回（本人の設定は、検証・索引のどちらで断られても :exists。自分の行は作らない。global は上げて、行を作らない）

---

## 1D. 読める範囲（Runner テスト）

project スコープの設定の読める範囲（`readable_scope`・`readable_project_ids`）を確かめる。読めるのは admin・範囲のプロジェクトのメンバー・`all` ならログインしている人・`projects` なら選んだプロジェクトのメンバー。書けるのは admin と範囲のプロジェクトのメンバーだけ。global・本人の設定は今のまま。Redmine 5.x / 6.x / 7.x のそれぞれで流す。

[1-56] ～ [1-61] は、頭に下の「1D の用意」を置き、`begin`〜`ensure` の最後に `rs_cleanup.call` を流す（その場で作ったものを消す。1 つずつでも流せる）。

### 1D の用意

```ruby
# 見る人・プロジェクトを、その場で作る（終わったら rs_cleanup で消す）
admin = User.find_by_login('{Username}')
User.current = admin
rs_sfx = SecureRandom.hex(3)
t = "rt_readable_#{rs_sfx}"
rs_made = { projects: [], users: [], roles: [] }
rs_cleanup = -> {
  User.current = admin
  StudioSetting.where('schema_type LIKE ?', "#{t}%").destroy_all
  rs_made[:projects].reverse_each { |pr| Project.find_by(id: pr.id)&.destroy }
  rs_made[:users].each { |u| u.destroy if User.exists?(u.id) }
  rs_made[:roles].each { |r| r.destroy if Role.exists?(r.id) }
}
rs_user = ->(name) {
  u = User.new(login: "rs_#{name}_#{rs_sfx}", firstname: 'Rs', lastname: name, mail: "rs_#{name}_#{rs_sfx}@example.com")
  u.password = u.password_confirmation = 'password123'
  u.save!
  rs_made[:users] << u
  u
}
rs_project = ->(name, is_public) {
  pr = Project.new(name: "Rs_#{name}_#{rs_sfx}", identifier: "rs-#{name.downcase}-#{rs_sfx}", is_public: is_public)
  pr.save!
  rs_made[:projects] << pr
  pr
}
rs_role = Role.create!(name: "Rs_#{rs_sfx}", permissions: [:view_issues], users_visibility: 'all')
rs_made[:roles] << rs_role
# home：設定の範囲（非公開）。share：読める範囲に選ぶ（公開なので owner から見える）。
# secret：admin だけが見える（非公開・メンバーなし）。other：だれもメンバーでない（公開）
home = rs_project.call('Home', false)
share = rs_project.call('Share', true)
secret = rs_project.call('Secret', false)
other = rs_project.call('Other', true)
# owner：home のメンバー（書ける）。sharer：share のメンバー。outsider：どこのメンバーでもない
owner = rs_user.call('owner')
sharer = rs_user.call('sharer')
outsider = rs_user.call('outsider')
Member.create!(principal: owner, project: home, roles: [rs_role])
Member.create!(principal: sharer, project: share, roles: [rs_role])
[owner, sharer, outsider].each(&:reload)
# project の設定を作る（ids は読める範囲のプロジェクト。nil なら送らない。writer が書く）
# 中の変数は、試験で使う s などと重ならない名前にする（前の試験が外に s を作っていると、ラムダがそれを書き換えるため）
rs_setting = ->(readable_scope, ids = nil, writer = admin, scope_id = home.id) {
  rs_new = StudioSetting.new(name: "Rs_#{readable_scope}", schema_type: t, scope_type: 'project', scope_id: scope_id,
                             readable_scope: readable_scope, schema_version: 0, created_by: writer, updated_by: writer)
  rs_new.assign_readable_project_ids(ids, writer) unless ids.nil?
  raise rs_new.errors.full_messages.join(', ') unless rs_new.create_with_history(writer) == :created
  rs_new
}
rs_global = -> {
  StudioSetting.create!(name: 'Rs_global', schema_type: t, scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
}
# 読める範囲の表にある番号（見えるかを問わない）
rp_ids = ->(s) { s.readable_projects.reload.pluck(:project_id).sort }
```

### [1-55] 読める範囲の列・表・索引

用意は要らない。

**確認方法:**
```ruby
conn = ActiveRecord::Base.connection
c = StudioSetting.columns_hash['readable_scope']
puts c.present? && c.null == false && c.default == 'members'
puts conn.table_exists?(:studio_setting_readable_projects)
idx = conn.indexes(:studio_setting_readable_projects)
puts idx.any? { |i| i.columns == %w[setting_id project_id] && i.unique }
puts idx.any? { |i| i.columns == %w[project_id] }
h = StudioSettingHistory.columns_hash
puts h['readable_scope'].present? && h['readable_scope'].null && h['readable_project_ids'].present?
```

**期待結果:**
- `true` が 5 回（設定の `readable_scope` は空を許さず既定 `members`／読める範囲の表がある／（設定, プロジェクト）の一意索引とプロジェクトの索引／履歴に 2 列。履歴の `readable_scope` は空を許す）

### [1-56] 読めるか・直せるか（だれ×読める範囲の種類）

**確認方法:**（頭に「1D の用意」を置く）
```ruby
begin
  rows = {
    'members' => rs_setting.call('members'),
    'projects' => rs_setting.call('projects', [share.id]),
    'projects0' => rs_setting.call('projects', []),
    'all' => rs_setting.call('all'),
    'global' => rs_global.call
  }
  users = [admin, owner, sharer, outsider]
  rows.each do |label, s|
    # R＝読める、W＝書ける。visible スコープ（一覧）でも同じに絞られるか
    cells = users.map { |u| "#{s.visible?(u) ? 'R' : '-'}#{s.editable?(u) ? 'W' : '-'}" }
    same = users.all? { |u| StudioSetting.visible(u).where(id: s.id).exists? == s.visible?(u) }
    puts "#{label}: #{cells.join(' ')} #{same}"
  end
ensure
  rs_cleanup.call
end
```

**期待結果:**（admin・owner・sharer・outsider の順）
- `members: RW RW -- -- true`
- `projects: RW RW R- -- true`
- `projects0: RW RW -- -- true`（選んだプロジェクトが 0 件は members と同じ）
- `all: RW RW R- R- true`
- `global: RW RW RW RW true`（global は今のまま。だれでも読めて書ける）

### [1-57] プロジェクトで使える設定（usable_in_project）

**確認方法:**（頭に「1D の用意」を置く）
```ruby
begin
  g = rs_global.call
  s_m = rs_setting.call('members')
  s_p = rs_setting.call('projects', [share.id])
  s_a = rs_setting.call('all')
  s_o = rs_setting.call('members', nil, admin, other.id)
  mine = StudioSetting.create!(name: 'Rs_user', schema_type: t, scope_type: 'user', scope_id: admin.id, schema_version: 0, created_by: admin, updated_by: admin)
  usable = ->(project_id) { StudioSetting.where(schema_type: t).usable_in_project(project_id).order(:id).pluck(:id) }
  puts usable.call(home.id) == [g, s_m, s_p, s_a].map(&:id).sort
  puts usable.call(share.id) == [g, s_p, s_a].map(&:id).sort
  puts usable.call(other.id) == [g, s_a, s_o].map(&:id).sort
  # 読めるかは visible で別に絞る
  puts StudioSetting.visible(sharer).where(schema_type: t).usable_in_project(share.id).order(:id).pluck(:id) == [g, s_p, s_a].map(&:id).sort
  puts StudioSetting.visible(outsider).where(schema_type: t).usable_in_project(home.id).order(:id).pluck(:id) == [g, s_a].map(&:id).sort
  # 本人の設定は入らない
  puts !usable.call(home.id).include?(mine.id)
ensure
  rs_cleanup.call
end
```

**期待結果:**
- `true` が 6 回（global・範囲が N・`all`・`projects` で N を選んだもの が入る）

### [1-58] 読める範囲の書き込み（重複・範囲のプロジェクト・見えないプロジェクト・省いたとき・種類の変更・範囲の付け替え）

**確認方法:**（頭に「1D の用意」を置く）
```ruby
begin
  # 重複をまとめ、範囲のプロジェクト自身は外す
  s = rs_setting.call('projects', [share.id, share.id, home.id])
  puts rp_ids.call(s) == [share.id]
  # admin が、owner から見えない secret を足す。返すときは読む人から見えるものだけ
  puts s.update_with_history({}, admin, readable_project_ids: [share.id, secret.id]) == :saved && rp_ids.call(s) == [share.id, secret.id].sort
  puts s.visible_readable_project_refs(owner).map(&:id) == [share.id] && s.visible_readable_project_refs(admin).map(&:id) == [share.id, secret.id].sort
  # owner が見える分を空にして保存しても、見えない secret は残る
  puts s.update_with_history({}, owner, readable_project_ids: []) == :saved && rp_ids.call(s) == [secret.id]
  # 送らなければ変えない
  puts s.update_with_history({ 'name' => 'renamed' }, owner) == :saved && rp_ids.call(s) == [secret.id]
  # 今の一覧にある見えない secret でも、送れば断る（一覧にあるかを探れないように）。一覧も版も変わらない
  v0 = s.reload.version
  r0 = s.update_with_history({}, owner, readable_project_ids: [secret.id])
  m0 = I18n.with_locale(:en) { s.errors.full_messages }
  s.reload
  puts r0 == :invalid && m0 == ["Readable projects contains projects that do not exist: #{secret.id}"]
  puts rp_ids.call(s) == [secret.id] && s.version == v0

  # 見えない・無いプロジェクトを新しく足すと断る（同じメッセージ）。何も変わらない
  s2 = rs_setting.call('projects', [share.id])
  v = s2.reload.version
  r1 = s2.update_with_history({}, owner, readable_project_ids: [share.id, secret.id])
  m1 = I18n.with_locale(:en) { s2.errors.full_messages }
  s2.reload
  r2 = s2.update_with_history({}, owner, readable_project_ids: [share.id, 999_999])
  m2 = I18n.with_locale(:en) { s2.errors.full_messages }
  s2.reload
  puts r1 == :invalid && m1 == ["Readable projects contains projects that do not exist: #{secret.id}"]
  puts r2 == :invalid && m2 == ['Readable projects contains projects that do not exist: 999999']
  puts rp_ids.call(s2) == [share.id] && s2.version == v

  # projects 以外にすると、見えないものも含めて一覧を空にする。projects に戻しても戻らない
  puts s.reload.update_with_history({ 'readable_scope' => 'members' }, owner) == :saved && rp_ids.call(s) == []
  puts s.reload.update_with_history({ 'readable_scope' => 'projects' }, owner) == :saved && rp_ids.call(s) == []

  # admin が範囲を付け替えると、新しい範囲のプロジェクトを一覧から外す
  s3 = rs_setting.call('projects', [share.id, other.id])
  puts s3.update_with_history({ 'scope_id' => share.id }, admin) == :saved && rp_ids.call(s3) == [other.id]

  # アーカイブしたプロジェクトは、admin でも足せない（見えない・無いものと同じ 422）。一覧は変わらない
  s4 = rs_setting.call('projects', [share.id])
  other.archive
  r4 = s4.update_with_history({}, admin, readable_project_ids: [share.id, other.id])
  m4 = I18n.with_locale(:en) { s4.errors.full_messages }
  puts r4 == :invalid && m4 == ["Readable projects contains projects that do not exist: #{other.id}"] && rp_ids.call(s4.reload) == [share.id]
ensure
  rs_cleanup.call
end
```

**期待結果:**
- `true` が 14 回

### [1-59] 読める範囲の検証のメッセージ

**確認方法:**（頭に「1D の用意」を置く）
```ruby
begin
  attrs = { name: 'n', schema_type: t, scope_type: 'project', scope_id: home.id, schema_version: 0, created_by: admin, updated_by: admin }
  msgs = ->(s, locale = :en) { I18n.with_locale(locale) { s.valid?; s.errors.full_messages } }
  # 決まった値でない（大文字小文字も区別する）
  puts msgs.call(StudioSetting.new(attrs.merge(readable_scope: 'foo'))) == ['Readable scope is not included in the list']
  puts msgs.call(StudioSetting.new(attrs.merge(readable_scope: 'All'))) == ['Readable scope is not included in the list']
  # project 以外の範囲で members 以外
  g = StudioSetting.new(attrs.merge(scope_type: 'global', scope_id: nil, readable_scope: 'all'))
  puts msgs.call(g) == ['Readable scope must be members unless the setting is a project setting']
  puts msgs.call(g, :ja) == ['読める範囲 を members 以外にできるのはプロジェクトの設定だけです']
  u = StudioSetting.new(attrs.merge(scope_type: 'user', scope_id: admin.id, readable_scope: 'projects'))
  puts msgs.call(u) == ['Readable scope must be members unless the setting is a project setting']
  # projects でないのに一覧を送った（空の配列も）
  m = StudioSetting.new(attrs.merge(readable_scope: 'members'))
  m.assign_readable_project_ids([], admin)
  puts msgs.call(m) == ['Readable projects can be given only when the readable scope is projects']
  # 101 個以上（重複をまとめた後で数える）
  many = StudioSetting.new(attrs.merge(readable_scope: 'projects'))
  many.assign_readable_project_ids((1..101).map { |i| 900_000 + i }, admin)
  puts msgs.call(many) == ['Readable projects can have at most 100 projects']
  dup = StudioSetting.new(attrs.merge(readable_scope: 'projects'))
  dup.assign_readable_project_ids([share.id] * 101, admin)
  puts dup.valid?
  # ちょうど 100 個は、数では断らない（無いプロジェクトなので、無いという文だけが出る）
  fake = (1..100).map { |i| 900_000 + i }
  hundred = StudioSetting.new(attrs.merge(readable_scope: 'projects'))
  hundred.assign_readable_project_ids(fake, admin)
  puts msgs.call(hundred) == ["Readable projects contains projects that do not exist: #{fake.join(', ')}"]
  # 範囲のプロジェクト自身も、外す前の送った数に入る（ほかの 100 個＋home で 101 個）
  with_home = StudioSetting.new(attrs.merge(readable_scope: 'projects'))
  with_home.assign_readable_project_ids(fake + [home.id], admin)
  puts msgs.call(with_home) == ['Readable projects can have at most 100 projects']
ensure
  rs_cleanup.call
end
```

**期待結果:**
- `true` が 10 回

### [1-60] 履歴に写る・［復元］で戻らない

**確認方法:**（頭に「1D の用意」を置く）
```ruby
begin
  s = rs_setting.call('members')                                                    # 履歴 1
  s.update_with_history({ 'readable_scope' => 'projects', 'payload' => '{"v":2}' }, admin,
                        readable_project_ids: [share.id, secret.id])               # 履歴 2
  s.update_with_history({ 'readable_scope' => 'all', 'payload' => '{"v":3}' }, admin) # 履歴 3
  h = ->(v) { s.histories.find_by(version: v) }
  puts h.call(1).readable_scope_value == 'members' && JSON.parse(h.call(1).readable_project_ids) == []
  puts h.call(2).readable_scope_value == 'projects' && JSON.parse(h.call(2).readable_project_ids) == [share.id, secret.id].sort
  # 返すときは読む人から見えるものだけ（owner から secret は見えない）
  puts h.call(2).visible_readable_projects(owner).map(&:id) == [share.id] &&
       h.call(2).visible_readable_projects(admin).map(&:id) == [share.id, secret.id].sort
  # 版 2 に復元しても、読める範囲は all のまま（中身だけ戻る）。復元の履歴には今の読める範囲が写る
  puts s.reload.restore_from_version(2, admin) && s.reload.readable_scope == 'all' && rp_ids.call(s) == [] && s.payload == '{"v":2}'
  puts h.call(4).change_type == 'restore' && h.call(4).readable_scope_value == 'all'
  # 読める範囲を持つ前の履歴（readable_scope が空）は members と読む
  h.call(1).update_column(:readable_scope, nil)
  puts h.call(1).readable_scope_value == 'members' && h.call(1).visible_readable_projects(admin) == []
ensure
  rs_cleanup.call
end
```

**期待結果:**
- `true` が 6 回

### [1-61] プロジェクトを削除すると、ほかの設定の読める範囲から外れる

**確認方法:**（頭に「1D の用意」を置く）
```ruby
begin
  gone = rs_project.call('Gone', true)
  goner = rs_user.call('goner')
  Member.create!(principal: goner, project: gone, roles: [rs_role])
  s = rs_setting.call('projects', [share.id, gone.id])
  only = rs_setting.call('projects', [gone.id])
  before = only.visible?(goner.reload)
  gone.destroy
  puts !StudioSettingReadableProject.where(project_id: gone.id).exists?
  puts StudioSetting.exists?(s.id) && rp_ids.call(s) == [share.id] && s.reload.readable_scope == 'projects'
  # 選んだプロジェクトが 0 件になっても種類は書き換えない（members と同じ読める範囲）
  puts before && only.reload.readable_scope == 'projects' && rp_ids.call(only) == [] && !only.visible?(goner.reload)
  # 履歴に写した番号はそのまま残るが、返すときには出ない
  hist = s.histories.find_by(version: 1)
  puts JSON.parse(hist.readable_project_ids).include?(gone.id) && hist.visible_readable_projects(admin).map(&:id) == [share.id]
ensure
  rs_cleanup.call
end
```

**期待結果:**
- `true` が 4 回

### [1-62] 読める範囲と版のマイグレーションを戻して、また進める（down／up）

「1D の用意」は要らない。表の形を変えるので、バッチ 5 の最後に、ほかの試験と分けて流す。読める範囲の列と表（010）、版と持ち主の列（009）が消えて戻ること、前からある設定と履歴がそのまま残り `members` に戻ることを確かめる。依頼番号の表（011）も一緒に戻って作り直される（中身は消える）。

SQLite の Redmine では必ず流す。SQLite は列を消すときに表を作り直すので、履歴の外部キー（消したら一緒に消す）の扱いを誤ると、戻したときに履歴がすべて消える（MySQL・PostgreSQL では起きない）。

**確認方法:**

1. 戻す前に、確かめに使う設定を作る（Runner）:
   ```ruby
   admin = User.find_by_login('{Username}')
   s = StudioSetting.create!(name: 'rs_mig', schema_type: "rt_mig_#{SecureRandom.hex(3)}", scope_type: 'global', schema_version: 0, created_by: admin, updated_by: admin)
   s.create_history('create', admin)
   puts s.id
   ```
   出た番号を、下の `MIG_ID` に入れる。
2. 009 の前（008）まで戻す（bash）:
   ```bash
   docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rake redmine:plugins:migrate NAME=redmine_studio_plugin VERSION=8
   ```
3. 戻した後の形を確かめる（Runner）:
   ```ruby
   conn = ActiveRecord::Base.connection
   puts !conn.column_exists?(:studio_settings, :readable_scope)
   puts !conn.table_exists?(:studio_setting_readable_projects)
   puts !conn.column_exists?(:studio_setting_histories, :readable_scope) && !conn.column_exists?(:studio_setting_histories, :readable_project_ids)
   puts !conn.table_exists?(:bulk_write_requests)
   puts !conn.column_exists?(:studio_settings, :version) && !conn.column_exists?(:studio_settings, :owner_id)
   puts conn.select_value("SELECT COUNT(*) FROM studio_settings WHERE id = #{MIG_ID}").to_i == 1
   # 履歴が消えずに残り、外部キー（消したら一緒に消す）も付いたまま
   puts conn.select_value("SELECT COUNT(*) FROM studio_setting_histories WHERE studio_setting_id = #{MIG_ID}").to_i == 1
   puts conn.foreign_keys(:studio_setting_histories).any? { |fk| fk.to_table == 'studio_settings' && fk.column == 'studio_setting_id' && fk.on_delete == :cascade }
   ```
4. 最後まで進める（bash）:
   ```bash
   docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rake redmine:plugins:migrate NAME=redmine_studio_plugin
   ```
5. 進めた後を確かめ、作った設定を消す（Runner）:
   ```ruby
   conn = ActiveRecord::Base.connection
   puts conn.column_exists?(:studio_settings, :readable_scope) && conn.table_exists?(:studio_setting_readable_projects)
   puts conn.table_exists?(:bulk_write_requests)
   puts conn.column_exists?(:studio_settings, :version) && conn.column_exists?(:studio_settings, :owner_id)
   s = StudioSetting.find(MIG_ID)
   puts s.readable_scope == 'members' && s.readable_projects.empty?
   # 前からある履歴は、読める範囲が空（members と読む）
   h = s.histories.find_by(version: 1)
   puts !h.nil? && h.readable_scope.nil? && h.readable_scope_value == 'members'
   # 設定を消すと履歴も一緒に消える（外部キーが元のとおり働く。モデルの dependent: :destroy を通さないよう、SQL で消す）
   conn.execute("DELETE FROM studio_settings WHERE id = #{MIG_ID}")
   puts conn.select_value("SELECT COUNT(*) FROM studio_setting_histories WHERE studio_setting_id = #{MIG_ID}").to_i == 0
   ```
6. コンテナを再起動する（Puma が覚えている表の形を読み直させる。HTTP テストの前に要る）

**期待結果:**
- 3. で `true` が 8 回
- 5. で `true` が 6 回
- 2.・4. のマイグレーションがエラーなく終わる

---

## 2. HTTP テスト

**実行方法:**
PowerShell で、この章（2・2B・2C・2D・2E）の powershell のブロックを、**1 つの PowerShell の中で上から順にすべて流す**（各節の「事前準備」のブロックも含む）。2E は、2E の頭の「2E の用意」を Runner で 1 回流してから流す。前のブロックで入れた変数（`$ApiKey`・`$SettingId`・`$historyTestSettingId`・`$PersonalId` など）を後のブロックで使うので、順番を変えない。
流す前に「用意」を Runner で 1 回流し、最後の行の JSON の値を、各ブロックの `{ProjectId}`・`{MemberKey}` などに入れる。`{ApiKey}` は admin の API キー。流し終えたら「後片付け」を Runner で 1 回流す。
HTTP テストで作る物は、どれも `sshttp` で始まる名前（設定は schema_type、利用者は login、プロジェクトは identifier、ロールは名前）にしてあり、用意の頭と後片付けでまとめて消す。そのため、空の DB でも、前の残りがあっても、何度流しても同じ結果になる。

**用意（HTTP テストの前に 1 回）:**
前回の残りを消してから、次を作る。2B・2C では、用意で作るメンバー・非メンバー・limited・hidden・locked の利用者を、vis_member・vis_nonmember・vis_limited・vis_hidden・vis_locked と呼ぶ。

- プロジェクト：`{ProjectId}`（project スコープの設定を作る先）と、可視性を見る ProjA・ProjB
- 利用者：vis_member（ProjA のメンバー。ロールの「表示できるユーザー」はすべて）、vis_nonmember（どこのメンバーでもない）、vis_limited（「表示できるユーザー」を絞ったロールだけで ProjA に入る）、vis_hidden（どこのメンバーでもない。vis_limited からは見えない）、vis_locked（ロック中）、割り当ての相手に使う有効な利用者 `{OtherUserId}`。admin はどのプロジェクトのメンバーにもしない
- 設定：`SSHTTP_Vis_Global`（global）・`SSHTTP_Vis_ProjA`（ProjA）・`SSHTTP_Vis_ProjB`（ProjB）

```ruby
admin = User.find(1)
User.current = admin
# 前回の残りを消す
StudioSetting.where('schema_type LIKE ?', 'sshttp%').destroy_all
Project.where('identifier LIKE ?', 'sshttp-%').each(&:destroy)
User.where('login LIKE ?', 'sshttp%').each(&:destroy)
Role.where('name LIKE ?', 'SSHTTP_%').each(&:destroy)
sfx = SecureRandom.hex(3)
role = Role.create!(name: "SSHTTP_Member_#{sfx}", permissions: [:view_issues], users_visibility: 'all')
limited_role = Role.create!(name: "SSHTTP_Limited_#{sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
mk_user = ->(name, status = User::STATUS_ACTIVE) {
  u = User.new(login: "sshttp_#{name}_#{sfx}", firstname: 'SSHTTP', lastname: name, mail: "sshttp_#{name}_#{sfx}@example.com", status: status)
  u.password = u.password_confirmation = 'password123'
  u.save!
  u
}
member = mk_user.call('member')
nonmember = mk_user.call('nonmember')
limited = mk_user.call('limited')
hidden = mk_user.call('hidden')
locked = mk_user.call('locked', User::STATUS_LOCKED)
other = mk_user.call('other')
# 公開のプロジェクト（非メンバーのロールの「表示できるユーザー」が絞られていても、vis_nonmember から vis_member が見える）
mk_project = ->(name) { pr = Project.new(name: "SSHTTP_#{name}_#{sfx}", identifier: "sshttp-#{name}-#{sfx}", is_public: true); pr.save!; pr }
main = mk_project.call('main')
proj_a = mk_project.call('a')
proj_b = mk_project.call('b')
Member.create!(principal: member, project: proj_a, roles: [role])
Member.create!(principal: limited, project: proj_a, roles: [limited_role])
mk_setting = ->(name, scope_type, scope_id) {
  StudioSetting.create!(name: "SSHTTP_Vis_#{name}", schema_type: 'sshttp_work', scope_type: scope_type, scope_id: scope_id, schema_version: 0, created_by: admin, updated_by: admin)
}
mk_setting.call('Global', 'global', nil)
sa = mk_setting.call('ProjA', 'project', proj_a.id)
mk_setting.call('ProjB', 'project', proj_b.id)
key = ->(u) { Token.create!(user: u, action: 'api').value }
puts({ ProjectId: main.id, ProjA: proj_a.id, ProjB: proj_b.id, ProjASettingId: sa.id, MemberId: member.id, NonMemberUserId: nonmember.id,
       HiddenId: hidden.id, LockedId: locked.id, OtherUserId: other.id,
       MemberKey: key.call(member), NonMemberKey: key.call(nonmember), LimitedKey: key.call(limited) }.to_json)
```

**後片付け（HTTP テストのあとに 1 回）:**

```ruby
User.current = User.find(1)
StudioSetting.where('schema_type LIKE ?', 'sshttp%').destroy_all
Project.where('identifier LIKE ?', 'sshttp-%').each(&:destroy)
User.where('login LIKE ?', 'sshttp%').each(&:destroy)
Role.where('name LIKE ?', 'SSHTTP_%').each(&:destroy)
puts 'cleaned'
```

### 事前準備

```powershell
$ApiKey = '{ApiKey}'
```

---

### [2-1] 認証テスト

#### [2-1-1] API キーで認証 → 200

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method GET
$response.studio_settings
$response.total_count
```

**期待結果:**
- エラーなく完了
- `studio_settings` 配列が返る
- `total_count`, `offset`, `limit` が含まれる

---

### [2-2] 設定の CRUD テスト

#### [2-2-1] 設定作成（POST）

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        name = "StudioSettings_Test_Create"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$SettingId = $response.studio_setting.id   # [2-2-5] 以降で使う
$response.studio_setting
```

**期待結果:**
- `studio_setting` オブジェクトが返る
- `studio_setting.id` が返る（数値）
- `studio_setting.name` が `StudioSettings_Test_Create`
- `studio_setting.schema_type` が `sshttp_review`
- `studio_setting.scope_type` が `global`
- `studio_setting.schema_version` が `0`
- `studio_setting.created_by` が `{ id: N, name: "..." }` 形式
- `studio_setting.payload` が含まれる（null または空）

#### [2-2-2] 設定作成（payload あり）

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        name = "StudioSettings_Test_WithPayload"
        schema_type = "sshttp_review"
        scope_type = "project"
        scope_id = {ProjectId}
        schema_version = 1
        payload = '{"key":"value"}'
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$response
```

**期待結果:**
- `payload` が `{"key":"value"}`
- `scope_id` が `{ProjectId}`（用意で作ったプロジェクト）
- `schema_version` が `1`

#### [2-2-3] 設定作成（バリデーションエラー: name なし）

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json" -SkipHttpErrorCheck
$response.StatusCode
($response.Content | ConvertFrom-Json).errors
```

**期待結果:**
- ステータスコード 422
- errors が 1 件以上（name 未指定でバリデーションが発火。本文はロケールにより異なるため件数のみ確認。対象フィールドの属性名確認は Runner 側で実施）

#### [2-2-4] 設定作成（バリデーションエラー: scope_type なし）

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        name = "Test"
        schema_type = "sshttp_review"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json" -SkipHttpErrorCheck
$response.StatusCode
($response.Content | ConvertFrom-Json).errors
```

**期待結果:**
- ステータスコード 422
- errors が 1 件以上（scope_type 未指定でバリデーションが発火。本文はロケールにより異なるため件数のみ確認。対象フィールドの属性名確認は Runner 側で実施）

#### [2-2-4b] 設定作成（バリデーションエラー: schema_type なし）

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        name = "Test"
        scope_type = "global"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json" -SkipHttpErrorCheck
$response.StatusCode
($response.Content | ConvertFrom-Json).errors
```

**期待結果:**
- ステータスコード 422
- errors が 1 件以上（schema_type 未指定でバリデーションが発火。本文はロケールにより異なるため件数のみ確認。対象フィールドの属性名確認は Runner 側で実施）

#### [2-2-5] 設定取得（GET 単体）

**確認方法:**
```powershell
# [2-2-1] で作成した ID を使用
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$SettingId.json?key=$ApiKey" -Method GET
$response.studio_setting
```

**期待結果:**
- `studio_setting` オブジェクトが返る
- `studio_setting.id` が指定した ID と一致
- `studio_setting.payload` が含まれる（show は常に payload を含む）
- `studio_setting.created_by`, `studio_setting.updated_by` が `{ id, name }` 形式

#### [2-2-6] 設定取得（存在しない ID）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-2-7] 設定更新（PUT）

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        name = "StudioSettings_Test_Updated"
        payload = '{"updated":true}'
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$SettingId.json?key=$ApiKey" -Method PUT -Body $body -ContentType "application/json"
$response
```

**期待結果:**
- `name` が `StudioSettings_Test_Updated`
- `payload` が `{"updated":true}`
- `updated_on` が更新されている

#### [2-2-8] 設定削除（論理削除: DELETE）

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$SettingId.json?key=$ApiKey" -Method DELETE
$response.StatusCode

# 削除後に取得して確認
$check = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$SettingId.json?key=$ApiKey" -Method GET
$check.studio_setting.deleted_on
$check.studio_setting.deleted_by
```

**期待結果:**
- ステータスコード 204
- `studio_setting.deleted_on` が null でない（日時が設定されている）
- `studio_setting.deleted_by` が `{ id, name }` 形式

#### [2-2-9] 設定削除（物理削除: DELETE + force=1）

**確認方法:**
```powershell
# 新規作成
$body = @{
    studio_setting = @{
        name = "StudioSettings_Test_ForceDelete"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3
$created = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$deleteId = $created.studio_setting.id

# 物理削除
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$deleteId.json?key=$ApiKey&force=1" -Method DELETE
$response.StatusCode

# 削除後に取得 → 404
$check = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$deleteId.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$check.StatusCode
```

**期待結果:**
- 削除のステータスコード 204
- 取得のステータスコード 404（レコードが存在しない）

#### [2-2-10] 設定更新（存在しない ID）→ 404

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        name = "NonExistent"
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999.json?key=$ApiKey" -Method PUT -Body $body -ContentType "application/json" -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-2-11] 設定削除（存在しない ID）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999.json?key=$ApiKey" -Method DELETE -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-2-12] 設定作成（バリデーションエラー: schema_version 負の数）→ 422

**確認方法:**
```powershell
$body = @{
    studio_setting = @{
        name = "Test"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = -1
    }
} | ConvertTo-Json -Depth 3

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json" -SkipHttpErrorCheck
$response.StatusCode
($response.Content | ConvertFrom-Json).errors
```

**期待結果:**
- ステータスコード 422
- errors に schema_version のバリデーションエラーを含む

---

### [2-3] 設定一覧のフィルタテスト

#### [2-3-1] 一覧取得（フィルタなし）

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method GET
$response.studio_settings.GetType().Name  # Object[] であることを確認
$response.studio_settings.Count
$response.total_count
```

**期待結果:**
- `studio_settings` 配列が返る
- `total_count`, `offset`, `limit` が含まれる
- 論理削除されていないレコードのみ含まれる

#### [2-3-2] scope_type フィルタ

**確認方法:**
```powershell
# テストデータ作成
$body1 = @{ studio_setting = @{ name = "Filter_Global"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$body2 = @{ studio_setting = @{ name = "Filter_Project"; schema_type = "sshttp_review"; scope_type = "project"; scope_id = {ProjectId}; schema_version = 0 } } | ConvertTo-Json -Depth 3
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body1 -ContentType "application/json"
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body2 -ContentType "application/json"

# フィルタ
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&scope_type=global" -Method GET
$response.studio_settings | Where-Object { $_.scope_type -ne "global" }
```

**期待結果:**
- 全て `scope_type` が `global` のレコードのみ
- `project` のレコードは含まれない

#### [2-3-3] scope_id フィルタ

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&scope_type=project&scope_id={ProjectId}" -Method GET
$response.studio_settings | Where-Object { $_.scope_id -ne {ProjectId} }
```

**期待結果:**
- 全て `scope_id` が `{ProjectId}` のレコードのみ（何も出力されない）

#### [2-3-4] include_deleted フィルタ

**確認方法:**
```powershell
# 論理削除されたレコードがある状態で
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&include_deleted=1" -Method GET
$deleted = $response.studio_settings | Where-Object { $_.deleted_on -ne $null }
$deleted.Count
```

**期待結果:**
- 論理削除されたレコードも含まれる

#### [2-3-5] include=payload

**確認方法:**
```powershell
# payload なし
$withoutPayload = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method GET
$withoutPayload.studio_settings[0].PSObject.Properties.Name -contains "payload"

# payload あり
$withPayload = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&include=payload" -Method GET
$withPayload.studio_settings[0].PSObject.Properties.Name -contains "payload"
```

**期待結果:**
- `include=payload` なし: payload フィールドが含まれない
- `include=payload` あり: payload フィールドが含まれる

#### [2-3-6] schema_type フィルタ

**確認方法:**
```powershell
# テストデータ作成（異なる schema_type）
$body1 = @{ studio_setting = @{ name = "Filter_Review"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$body2 = @{ studio_setting = @{ name = "Filter_Workflow"; schema_type = "sshttp_workflow"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body1 -ContentType "application/json"
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body2 -ContentType "application/json"

# フィルタ
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&schema_type=sshttp_review" -Method GET
$response.studio_settings | Where-Object { $_.schema_type -ne "sshttp_review" }
```

**期待結果:**
- 全て `schema_type` が `sshttp_review` のレコードのみ
- `sshttp_workflow` のレコードは含まれない

#### [2-3-7] include=assignments（単体取得）

**確認方法:**
```powershell
# テスト用設定を作成し、ユーザーを割り当て
$body = @{ studio_setting = @{ name = "Include_Assignments_Test"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$settingId = $setting.studio_setting.id

# ユーザーを割り当て
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/1.json?key=$ApiKey" -Method POST

# include=assignments なし
$without = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId.json?key=$ApiKey" -Method GET
$without.studio_setting.PSObject.Properties.Name -contains "assignments"

# include=assignments あり
$with = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId.json?key=$ApiKey&include=assignments" -Method GET
$with.studio_setting.assignments.Count
```

**期待結果:**
- `include=assignments` なし: assignments フィールドが含まれない
- `include=assignments` あり: assignments 配列が含まれる（1件）

#### [2-3-8] ページネーション: offset

**確認方法:**
```powershell
# テストデータを3件作成
$body1 = @{ studio_setting = @{ name = "Pagination_1"; schema_type = "sshttp_pagination"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$body2 = @{ studio_setting = @{ name = "Pagination_2"; schema_type = "sshttp_pagination"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$body3 = @{ studio_setting = @{ name = "Pagination_3"; schema_type = "sshttp_pagination"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body1 -ContentType "application/json"
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body2 -ContentType "application/json"
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body3 -ContentType "application/json"

# offset=1 で取得（schema_type でフィルタして確認しやすくする）
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&schema_type=sshttp_pagination&offset=1" -Method GET
$response.studio_settings.Count
$response.offset
$response.total_count
```

**期待結果:**
- `offset` が 1
- `total_count` が 3（全件数）
- `studio_settings` の件数が 2（offset=1 で1件スキップ）

#### [2-3-9] ページネーション: limit

**確認方法:**
```powershell
# limit=2 で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&schema_type=sshttp_pagination&limit=2" -Method GET
$response.studio_settings.Count
$response.limit
$response.total_count
```

**期待結果:**
- `limit` が 2
- `studio_settings` の件数が 2
- `total_count` が 3（全件数、limit の影響を受けない）

#### [2-3-10] ページネーション: offset と limit の組み合わせ

**確認方法:**
```powershell
# offset=1, limit=1 で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&schema_type=sshttp_pagination&offset=1&limit=1" -Method GET
$response.studio_settings.Count
$response.offset
$response.limit
$response.total_count
```

**期待結果:**
- `offset` が 1
- `limit` が 1
- `studio_settings` の件数が 1
- `total_count` が 3

#### [2-3-11] ページネーション: limit 最大値（100）

**確認方法:**
```powershell
# limit=200（最大値を超える）で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&limit=200" -Method GET
$response.limit
```

**期待結果:**
- `limit` が 100（最大値に制限される）

#### [2-3-12] ページネーション: limit=0 の場合

**確認方法:**
```powershell
# limit=0 で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&limit=0" -Method GET
$response.limit
```

**期待結果:**
- `limit` が 25（デフォルト値にフォールバック）

#### [2-3-13] ページネーション: offset が総件数を超える場合

**確認方法:**
```powershell
# offset=1000（総件数より大きい）で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey&schema_type=sshttp_pagination&offset=1000" -Method GET
$response.studio_settings.Count
$response.total_count
```

**期待結果:**
- `studio_settings` が空配列
- `total_count` が 3（全件数は変わらない）

---

### [2-4] ユーザー割り当てテスト

#### [2-4-1] ユーザー一覧取得（GET）

**確認方法:**
```powershell
# テスト用設定を作成
$body = @{ studio_setting = @{ name = "UserAssignment_Test"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$settingId = $setting.studio_setting.id

$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method GET
$response.studio_setting_assignments.GetType().Name
$response.total_count
```

**期待結果:**
- `studio_setting_assignments` 配列が返る（空配列）
- `total_count`, `offset`, `limit` が含まれる

#### [2-4-2] ユーザー追加（POST）

**確認方法:**
```powershell
# admin ユーザーの ID を取得（通常 1）
$adminId = 1

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/$adminId.json?key=$ApiKey" -Method POST
$response.StatusCode
$assignment = ($response.Content | ConvertFrom-Json).studio_setting_assignment
$assignment
```

**期待結果:**
- ステータスコード 201
- `studio_setting_assignment` オブジェクトが返る
- `setting_id` が設定 ID と一致
- `user` が `{ id, name }` 形式
- `assigned_by` が `{ id, name }` 形式

#### [2-4-3] ユーザー追加（重複）

**確認方法:**
```powershell
# 同じユーザーを再度追加
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/$adminId.json?key=$ApiKey" -Method POST
$response.StatusCode
```

**期待結果:**
- ステータスコード 200（既存を返す）
- 新規作成されない（同じ ID が返る）

#### [2-4-4] ユーザー一覧（追加後）

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method GET
$response.studio_setting_assignments.Count
$response.total_count
```

**期待結果:**
- `studio_setting_assignments` に 1件のレコードが返る
- `total_count` が 1

#### [2-4-5] ユーザー削除（DELETE）

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/$adminId.json?key=$ApiKey" -Method DELETE
$response.StatusCode

# 確認
$check = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method GET
$check.studio_setting_assignments.Count
$check.total_count
```

**期待結果:**
- ステータスコード 204
- 削除後の `studio_setting_assignments` は空配列
- `total_count` が 0

#### [2-4-6] ユーザー削除（存在しない）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/99999.json?key=$ApiKey" -Method DELETE -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-4-7] ユーザー置換（PUT）

**確認方法:**
```powershell
# テスト用ユーザー作成
$user1Id = 1  # admin

$body = @{ user_ids = @(1) } | ConvertTo-Json -Depth 2

$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method PUT -Body $body -ContentType "application/json"
$response.studio_setting_assignments.Count
```

**期待結果:**
- `studio_setting_assignments` に指定したユーザーのみが割り当てられている
- `user_ids` に無い人の割り当ては削除されている

#### [2-4-8] ユーザー置換（空配列で全削除）

**確認方法:**
```powershell
$body = @{ user_ids = @() } | ConvertTo-Json -Depth 2

$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method PUT -Body $body -ContentType "application/json"
$response.studio_setting_assignments.Count

# 確認
$check = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method GET
$check.total_count
```

**期待結果:**
- `studio_setting_assignments` が空配列
- 全ての割り当てが削除されている

#### [2-4-9] ユーザー置換（複数ユーザー）

**確認方法:**
```powershell
# テスト用設定を作成
$body = @{ studio_setting = @{ name = "MultiUserTest"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$settingId = $setting.studio_setting.id

# 複数ユーザーを一括設定（admin と、用意で作った有効な利用者）
$body = @{ user_ids = @(1, {OtherUserId}) } | ConvertTo-Json -Depth 2

$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method PUT -Body $body -ContentType "application/json"
$response.studio_setting_assignments.Count

# 確認
$check = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method GET
$check.total_count
```

**期待結果:**
- `studio_setting_assignments` に 2件の割り当てが返る
- 指定した両方のユーザーが割り当てられている

#### [2-4-10] ユーザー追加（存在しないユーザー）→ 422

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/99999.json?key=$ApiKey" -Method POST -SkipHttpErrorCheck
$response.StatusCode
($response.Content | ConvertFrom-Json).errors
```

**期待結果:**
- ステータスコード 422
- errors にバリデーションエラーメッセージを含む

#### [2-4-11] 設定物理削除後の assignments 確認

**確認方法:**
```powershell
# テスト用設定を作成
$body = @{ studio_setting = @{ name = "DependentDestroyTest"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$settingId = $setting.studio_setting.id

# ユーザーを割り当て
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/1.json?key=$ApiKey" -Method POST

# 割り当て確認
$before = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method GET
$before.total_count  # 1

# 設定を物理削除
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId.json?key=$ApiKey&force=1" -Method DELETE

# 設定が削除されていることを確認
$check = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$check.StatusCode  # 404
```

**期待結果:**
- 設定削除前: `total_count` が 1
- 設定削除後: 設定が 404（assignments も連動して削除されている）

**備考:**
- `dependent: :destroy` により、親レコード削除時に子レコードも削除される
- HTTP API では直接 assignments の存在確認ができないため、Runner テスト [1-12] で詳細を確認

#### [2-4-12] ユーザー割り当て一覧のページネーション

**確認方法:**
```powershell
# テスト用設定を作成
$body = @{ studio_setting = @{ name = "AssignmentPaginationTest"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$settingId = $setting.studio_setting.id

# 複数ユーザーを割り当て（admin と、用意で作った有効な利用者）
$body = @{ user_ids = @(1, {OtherUserId}) } | ConvertTo-Json -Depth 2
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method PUT -Body $body -ContentType "application/json"

# limit=1 で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey&limit=1" -Method GET
$response.studio_setting_assignments.Count
$response.limit
$response.total_count

# offset=1, limit=1 で取得
$response2 = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey&offset=1&limit=1" -Method GET
$response2.studio_setting_assignments.Count
$response2.offset
```

**期待結果:**
- 1回目: `studio_setting_assignments` が 1件、`limit` が 1、`total_count` が 2
- 2回目: `studio_setting_assignments` が 1件、`offset` が 1

---

### [2-5] ユーザーの設定一覧テスト

#### [2-5-1] ユーザーの設定一覧取得

**確認方法:**
```powershell
# ユーザーに設定を割り当て
$body = @{ studio_setting = @{ name = "UserSettings_Test"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$settingId = $setting.studio_setting.id

Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users/1.json?key=$ApiKey" -Method POST

# 一覧取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/users/1/studio_settings.json?key=$ApiKey" -Method GET
$response.studio_setting_assignments.GetType().Name
$response.studio_setting_assignments | Where-Object { $_.setting_id -eq $settingId }
```

**期待結果:**
- `studio_setting_assignments` 配列が返る
- `total_count`, `offset`, `limit` が含まれる
- 割り当てた設定が含まれる

#### [2-5-2] ユーザーの設定一覧（論理削除された設定は除外）

**確認方法:**
```powershell
# 設定を論理削除
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId.json?key=$ApiKey" -Method DELETE

# 一覧取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/users/1/studio_settings.json?key=$ApiKey" -Method GET
$response.studio_setting_assignments | Where-Object { $_.setting_id -eq $settingId }
```

**期待結果:**
- 論理削除された設定は含まれない

#### [2-5-3] ユーザーの設定一覧（存在しないユーザー）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/users/99999/studio_settings.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-5-4] ユーザーの設定一覧のページネーション

**確認方法:**
```powershell
# テスト用設定を2件作成し、ユーザーに割り当て
$body1 = @{ studio_setting = @{ name = "UserSettingsPagination_1"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$body2 = @{ studio_setting = @{ name = "UserSettingsPagination_2"; schema_type = "sshttp_review"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
$setting1 = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body1 -ContentType "application/json"
$setting2 = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body2 -ContentType "application/json"

Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$($setting1.studio_setting.id)/users/1.json?key=$ApiKey" -Method POST
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$($setting2.studio_setting.id)/users/1.json?key=$ApiKey" -Method POST

# limit=1 で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/users/1/studio_settings.json?key=$ApiKey&limit=1" -Method GET
$response.studio_setting_assignments.Count
$response.limit
$response.total_count
```

**期待結果:**
- `studio_setting_assignments` が 1件
- `limit` が 1
- `total_count` が 2以上（他のテストで割り当てたものも含む可能性あり）

---

### [2-6] エラーハンドリングテスト

#### [2-6-1] 設定の users エンドポイント（存在しない設定）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999/users.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-6-2] ユーザー置換（存在しないユーザー ID）→ 422

**確認方法:**
```powershell
$body = @{ user_ids = @(99999) } | ConvertTo-Json -Depth 2

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$settingId/users.json?key=$ApiKey" -Method PUT -Body $body -ContentType "application/json" -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 422
- errors にバリデーションエラーメッセージを含む

---

### [2-7] XML 形式テスト

#### [2-7-1] 設定一覧取得（XML 形式）

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.xml?key=$ApiKey" -Method GET
$response.StatusCode
$response.Content.StartsWith("<?xml")
```

**期待結果:**
- ステータスコード 200
- レスポンスが XML 形式（`<?xml` で開始）

#### [2-7-2] 設定単体取得（XML 形式）

**確認方法:**
```powershell
# [2-2-1] で作成した ID を使用
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$SettingId.xml?key=$ApiKey" -Method GET
$response.StatusCode
$response.Content -match "<studio_setting>"
$response.Content -match "<version>"
```

**期待結果:**
- ステータスコード 200
- `<studio_setting>` 要素が含まれる
- `<version>` 要素が含まれる

#### [2-7-3] 存在しない ID（XML 形式）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999.xml?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-7-4] ユーザー割り当て一括置換（XML リクエストボディ）

XML 形式のリクエストボディが Rails の params として解析され、割り当てが作成されることを確認する。

**確認方法:**
```powershell
# テスト用の設定を作成
$body = @{ studio_setting = @{ name = "XML_Replace_Test"; schema_type = "sshttp_test"; scope_type = "global"; schema_version = 1; payload = "{}" } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$xmlTestId = $setting.studio_setting.id

# XML ボディで置換
$xmlBody = '<user_ids type="array"><user_id>1</user_id></user_ids>'
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$xmlTestId/users.xml?key=$ApiKey" -Method PUT -Body $xmlBody -ContentType "application/xml"
$response.StatusCode
$response.Content -match "<studio_setting_assignment>"

# 後片付け
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$xmlTestId.json?key=$ApiKey" -Method DELETE
```

**期待結果:**
- ステータスコード 200
- レスポンスに `<studio_setting_assignment>` 要素が含まれる（XML ボディの user_ids が解析され、割り当てが 1 件作成される）

#### [2-7-5] 割り当て込み単体取得（XML 形式）の要素名

include=assignments でネストされる割り当ての XML 要素名が、単体エンドポイントと同じ `studio_setting_assignment` であることを確認する（redmine-net-api の XmlRoot と一致させる）。

**確認方法:**
```powershell
# テスト用の設定を作成し、ユーザーを割り当てる
$body = @{ studio_setting = @{ name = "XML_Include_Test"; schema_type = "sshttp_test"; scope_type = "global"; schema_version = 1; payload = "{}" } } | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$xmlTestId = $setting.studio_setting.id
$replaceBody = @{ user_ids = @(1) } | ConvertTo-Json -Depth 2
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$xmlTestId/users.json?key=$ApiKey" -Method PUT -Body $replaceBody -ContentType "application/json"

# include=assignments 付きで XML 取得
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$xmlTestId.xml?key=$ApiKey&include=assignments" -Method GET
$response.StatusCode
$response.Content -match "<assignments type=`"array`"><studio_setting_assignment>"

# 後片付け
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$xmlTestId.json?key=$ApiKey" -Method DELETE
```

**期待結果:**
- ステータスコード 200
- ネストされた割り当ての要素名が `<studio_setting_assignment>`（`<assignment>` ではない）

---

### [2-8] 履歴 API テスト

#### 事前準備（履歴テスト用）

履歴テストを実行する前に、テスト用の設定と履歴を作成する:

```powershell
# 設定を作成
$body = @{
    studio_setting = @{
        name = "History_Test_Setting"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
        payload = '{"version": 1}'
    }
} | ConvertTo-Json -Depth 3

$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$historyTestSettingId = $setting.studio_setting.id

# 更新して履歴を増やす（version 2）
$body2 = @{
    studio_setting = @{
        payload = '{"version": 2}'
        schema_version = 1
    }
} | ConvertTo-Json -Depth 3
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId.json?key=$ApiKey" -Method PUT -Body $body2 -ContentType "application/json"

# さらに更新（version 3）
$body3 = @{
    studio_setting = @{
        payload = '{"version": 3}'
    }
} | ConvertTo-Json -Depth 3
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId.json?key=$ApiKey" -Method PUT -Body $body3 -ContentType "application/json"
```

#### [2-8-1] 履歴一覧取得

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$response.studio_setting_histories.GetType().Name
$response.studio_setting_histories.Count
$response.total_count
$response.offset
$response.limit
```

**期待結果:**
- `studio_setting_histories` 配列が返る
- 履歴が 3件（create, update, update）
- `total_count`, `offset`, `limit` が含まれる

#### [2-8-2] 履歴一覧のソート順（version DESC）

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$response.studio_setting_histories[0].version  # 最新
$response.studio_setting_histories[-1].version  # 最古
```

**期待結果:**
- 最初の要素が最新バージョン（version 3）
- 最後の要素が最古バージョン（version 1）

#### [2-8-3] 履歴一覧に含まれるフィールド確認

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$history = $response.studio_setting_histories[0]
$history.PSObject.Properties.Name -contains "id"
$history.PSObject.Properties.Name -contains "studio_setting_id"
$history.PSObject.Properties.Name -contains "version"
$history.PSObject.Properties.Name -contains "name"
$history.PSObject.Properties.Name -contains "schema_type"
$history.PSObject.Properties.Name -contains "change_type"
$history.PSObject.Properties.Name -contains "is_current"
$history.PSObject.Properties.Name -contains "changed_on"
$history.PSObject.Properties.Name -contains "changed_by"
$history.PSObject.Properties.Name -contains "payload"  # デフォルトでは含まれない
```

**期待結果:**
- `id`, `studio_setting_id`, `version`, `name`, `schema_type`, `change_type`, `is_current`, `changed_on`, `changed_by` が含まれる
- `payload` は含まれない（デフォルト）

#### [2-8-4] 履歴一覧（include=payload）

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey&include=payload" -Method GET
$response.studio_setting_histories[0].PSObject.Properties.Name -contains "payload"
$response.studio_setting_histories[0].payload
```

**期待結果:**
- `payload` フィールドが含まれる
- payload の内容が正しい

#### [2-8-5] 履歴一覧のページネーション

**確認方法:**
```powershell
# limit=2 で取得
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey&limit=2" -Method GET
$response.studio_setting_histories.Count
$response.limit
$response.total_count

# offset=1, limit=1 で取得
$response2 = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey&offset=1&limit=1" -Method GET
$response2.studio_setting_histories.Count
$response2.offset
```

**期待結果:**
- 1回目: `studio_setting_histories` が 2件、`limit` が 2、`total_count` が 3
- 2回目: `studio_setting_histories` が 1件、`offset` が 1

#### [2-8-6] 履歴詳細取得

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories/1.json?key=$ApiKey" -Method GET
$response.studio_setting_history
$response.studio_setting_history.version
$response.studio_setting_history.change_type
$response.studio_setting_history.PSObject.Properties.Name -contains "payload"
```

**期待結果:**
- `studio_setting_history` オブジェクトが返る
- `version` が 1
- `change_type` が `create`
- `payload` が含まれる（詳細は常に payload を含む）

#### [2-8-7] 履歴詳細取得（存在しないバージョン）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories/99999.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-8-8] 履歴一覧取得（存在しない設定）→ 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999/histories.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-8-9] change_type の確認（create）

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories/1.json?key=$ApiKey" -Method GET
$response.studio_setting_history.change_type
```

**期待結果:**
- `create` が返る

#### [2-8-10] change_type の確認（update）

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories/2.json?key=$ApiKey" -Method GET
$response.studio_setting_history.change_type
```

**期待結果:**
- `update` が返る

#### [2-8-11] is_current フラグの確認

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$currentCount = ($response.studio_setting_histories | Where-Object { $_.is_current -eq $true }).Count
$latestHistory = $response.studio_setting_histories | Where-Object { $_.is_current -eq $true }
$latestHistory.version
```

**期待結果:**
- `is_current: true` の履歴は 1件のみ
- 最新バージョン（version 3）が `is_current: true`

---

### [2-9] 履歴からの復元テスト

#### [2-9-1] 履歴からの復元（POST /restore）

**確認方法:**
```powershell
# version 1 に復元
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/restore.json?key=$ApiKey&version=1" -Method POST
$response.studio_setting
$response.studio_setting.schema_version  # 0 に戻る
```

**期待結果:**
- `studio_setting` オブジェクトが返る（更新後の設定）
- `schema_version` が 0（version 1 の値に復元）

#### [2-9-2] 復元後の履歴確認（change_type = restore）

**確認方法:**
```powershell
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$latestHistory = $response.studio_setting_histories[0]
$latestHistory.version
$latestHistory.change_type
$latestHistory.restored_from_version
```

**期待結果:**
- 最新履歴の `version` が 4
- `change_type` が `restore`
- `restored_from_version` が 1

#### [2-9-3] 復元でコメントを指定

**確認方法:**
```powershell
# version 2 に復元（コメント付き）
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/restore.json?key=$ApiKey&version=2&comment=Restore%20to%20v2" -Method POST

# 履歴を確認
$histories = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$histories.studio_setting_histories[0].comment
```

**期待結果:**
- 最新履歴の `comment` が `Restore to v2`

#### [2-9-4] 現在のバージョンに復元 → 422 エラー

**確認方法:**
```powershell
# 最新バージョンを取得
$histories = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$currentVersion = ($histories.studio_setting_histories | Where-Object { $_.is_current -eq $true }).version

# 現在のバージョンに復元を試みる
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/restore.json?key=$ApiKey&version=$currentVersion" -Method POST -SkipHttpErrorCheck
$response.StatusCode
($response.Content | ConvertFrom-Json).errors
```

**期待結果:**
- ステータスコード 422（Redmine 標準の `render_api_errors` を使用しているため。docs の記載とも一致）
- errors に "Cannot restore to the current version" を含む

#### [2-9-5] 存在しないバージョンに復元 → 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/restore.json?key=$ApiKey&version=99999" -Method POST -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-9-6] 存在しない設定に復元 → 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999/restore.json?key=$ApiKey&version=1" -Method POST -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

---

### [2-10] 論理削除と履歴テスト

#### [2-10-1] 論理削除時の履歴確認（change_type = delete）

**確認方法:**
```powershell
# 新しいテスト用設定を作成
$body = @{
    studio_setting = @{
        name = "Delete_History_Test"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
        payload = '{"test": true}'
    }
} | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$deleteTestId = $setting.studio_setting.id

# 論理削除
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$deleteTestId.json?key=$ApiKey" -Method DELETE

# 履歴を確認
$histories = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$deleteTestId/histories.json?key=$ApiKey" -Method GET
$deleteHistory = $histories.studio_setting_histories | Where-Object { $_.change_type -eq 'delete' }
$deleteHistory.version
$deleteHistory.change_type
```

**期待結果:**
- `change_type` が `delete` の履歴が存在
- version が 2（create の次）

#### [2-10-2] 論理削除された設定の履歴取得（可能）

**確認方法:**
```powershell
# 論理削除後も履歴を取得可能
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$deleteTestId/histories.json?key=$ApiKey" -Method GET
$response.studio_setting_histories.Count
$response.total_count
```

**期待結果:**
- 履歴が取得できる（2件: create, delete）
- `total_count` が 2

#### [2-10-3] 論理削除された設定からの復元（change_type = undelete）

**確認方法:**
```powershell
# version 1 に復元（削除状態から復活）
$response = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$deleteTestId/restore.json?key=$ApiKey&version=1" -Method POST
$response.studio_setting.deleted_on  # null になっているはず

# 履歴を確認
$histories = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$deleteTestId/histories.json?key=$ApiKey" -Method GET
$latestHistory = $histories.studio_setting_histories[0]
$latestHistory.change_type
$latestHistory.restored_from_version
```

**期待結果:**
- 設定の `deleted_on` が null（復活している）
- 最新履歴の `change_type` が `undelete`
- `restored_from_version` が 1

#### [2-10-4] 論理削除された設定の更新（deleted_on は更新 API で変更不可）

`deleted_on` は Strong Parameters（`studio_setting_params`）で受け付けないため、更新 API 経由での復活（undelete）はできない。
復活（undelete）は restore API に一本化されている（[2-10-3]。論理削除は payload を変更しないため、削除直前のバージョンに restore すれば内容そのままで復活できる）。

**確認方法:**
```powershell
# 新しいテスト用設定を作成して論理削除
$body = @{
    studio_setting = @{
        name = "Undelete_Update_Test"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$undeleteTestId = $setting.studio_setting.id

# 論理削除
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$undeleteTestId.json?key=$ApiKey" -Method DELETE

# deleted_on = null を指定して更新（無視されることを確認する）
$body2 = @{
    studio_setting = @{
        deleted_on = $null
        payload = '{"restored": true}'
    }
} | ConvertTo-Json -Depth 3
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$undeleteTestId.json?key=$ApiKey" -Method PUT -Body $body2 -ContentType "application/json"

# 設定と履歴を確認
$updated = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$undeleteTestId.json?key=$ApiKey" -Method GET
$updated.studio_setting.deleted_on  # null にならない（論理削除されたまま）
$histories = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$undeleteTestId/histories.json?key=$ApiKey" -Method GET
$latestHistory = $histories.studio_setting_histories[0]
$latestHistory.change_type
```

**期待結果:**
- `deleted_on` は null にならない（論理削除されたまま。deleted_on は更新 API で変更できない）
- 最新履歴の `change_type` が `update`（undelete にはならない）

---

### [2-11] 履歴削除テスト

#### [2-11-1] 過去バージョンの履歴削除

**確認方法:**
```powershell
# 削除前の履歴件数を確認
$before = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$beforeCount = $before.total_count

# version 1 の履歴を削除
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories/1.json?key=$ApiKey" -Method DELETE
$response.StatusCode

# 削除後の履歴件数を確認
$after = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$after.total_count
```

**期待結果:**
- ステータスコード 204
- 履歴件数が 1件減少

#### [2-11-2] 現在バージョンの履歴削除 → 422 エラー

**確認方法:**
```powershell
# 現在のバージョン（is_current: true）を取得
$histories = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories.json?key=$ApiKey" -Method GET
$currentVersion = ($histories.studio_setting_histories | Where-Object { $_.is_current -eq $true }).version

# 現在のバージョンを削除しようとする
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories/$currentVersion.json?key=$ApiKey" -Method DELETE -SkipHttpErrorCheck
$response.StatusCode
($response.Content | ConvertFrom-Json).errors
```

**期待結果:**
- ステータスコード 422（Redmine 標準の `render_api_errors` を使用しているため。docs の記載とも一致）
- errors に "Cannot delete the current version" を含む

#### [2-11-3] 存在しないバージョンの履歴削除 → 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$historyTestSettingId/histories/99999.json?key=$ApiKey" -Method DELETE -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

#### [2-11-4] 存在しない設定の履歴削除 → 404

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/99999/histories/1.json?key=$ApiKey" -Method DELETE -SkipHttpErrorCheck
$response.StatusCode
```

**期待結果:**
- ステータスコード 404

---

### [2-12] 物理削除と履歴の CASCADE 削除

#### [2-12-1] 物理削除時に履歴も削除される

**確認方法:**
```powershell
# 新しいテスト用設定を作成
$body = @{
    studio_setting = @{
        name = "Cascade_Delete_Test"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$cascadeTestId = $setting.studio_setting.id

# 履歴があることを確認
$histories = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$cascadeTestId/histories.json?key=$ApiKey" -Method GET
$histories.total_count  # 1

# 物理削除
Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$cascadeTestId.json?key=$ApiKey&force=1" -Method DELETE

# 設定が 404 になることを確認
$check = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$cascadeTestId.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$check.StatusCode

# 履歴も 404 になることを確認
$historyCheck = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$cascadeTestId/histories.json?key=$ApiKey" -Method GET -SkipHttpErrorCheck
$historyCheck.StatusCode
```

**期待結果:**
- 削除前: 履歴が 1件存在
- 物理削除後: 設定が 404
- 物理削除後: 履歴一覧も 404（設定が存在しないため）

---

### [2-13] 履歴 API の XML 形式テスト

#### [2-13-1] 履歴一覧取得（XML 形式）

**確認方法:**
```powershell
# テスト用設定を作成
$body = @{
    studio_setting = @{
        name = "XML_History_Test"
        schema_type = "sshttp_review"
        scope_type = "global"
        schema_version = 0
    }
} | ConvertTo-Json -Depth 3
$setting = Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$ApiKey" -Method POST -Body $body -ContentType "application/json"
$xmlTestId = $setting.studio_setting.id

$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$xmlTestId/histories.xml?key=$ApiKey" -Method GET
$response.StatusCode
$response.Content.StartsWith("<?xml")
```

**期待結果:**
- ステータスコード 200
- レスポンスが XML 形式

#### [2-13-2] 履歴詳細取得（XML 形式）

**確認方法:**
```powershell
$response = Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$xmlTestId/histories/1.xml?key=$ApiKey" -Method GET
$response.StatusCode
$response.Content -match "<studio_setting_history>"
```

**期待結果:**
- ステータスコード 200
- `<studio_setting_history>` 要素が含まれる

---

## 2B. 可視性（HTTP テスト）

コントローラの認可を、メンバー / 非メンバー / admin の各 API キーで検証する。前提データ（利用者・ProjA・ProjB・設定）は、この章の頭の「用意」で作ったものを使う（後片付けで消す）。

### 事前準備

```powershell
# 用意の JSON の値
$AdminKey = '{ApiKey}'
$MemberKey = '{MemberKey}'
$NonMemberKey = '{NonMemberKey}'
$ProjA = {ProjA}
$ProjB = {ProjB}
$MemberId = {MemberId}
$LimitedKey = '{LimitedKey}'
$HiddenId = {HiddenId}
$NonMemberUserId = {NonMemberUserId}
# ProjA スコープ設定（SSHTTP_Vis_ProjA）の ID
# （PowerShell の変数名は大文字小文字を区別しないので、$ProjA と重ならない名前にする）
$projASettingId = {ProjASettingId}
```

### [2-14] 一覧：非メンバーは global のみ（project 設定は除外）

**確認方法:**
```powershell
$names = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$NonMemberKey&schema_type=sshttp_work&limit=100" -Method GET).studio_settings.name
$names -contains 'SSHTTP_Vis_Global'
$names -contains 'SSHTTP_Vis_ProjA'
$names -contains 'SSHTTP_Vis_ProjB'
```

**期待結果:**
- `SSHTTP_Vis_Global` を含む（True）
- `SSHTTP_Vis_ProjA` を含まない（False）／`SSHTTP_Vis_ProjB` を含まない（False）

### [2-15] 一覧：メンバーは global＋所属 project（非所属は除外）

**確認方法:**
```powershell
$names = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$MemberKey&schema_type=sshttp_work&limit=100" -Method GET).studio_settings.name
$names -contains 'SSHTTP_Vis_Global'
$names -contains 'SSHTTP_Vis_ProjA'
$names -contains 'SSHTTP_Vis_ProjB'
```

**期待結果:**
- `SSHTTP_Vis_Global`（True）／`SSHTTP_Vis_ProjA`（True）／`SSHTTP_Vis_ProjB`（False）

### [2-16] 一覧：admin は全件

**確認方法:**
```powershell
$names = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$AdminKey&schema_type=sshttp_work&limit=100" -Method GET).studio_settings.name
$names -contains 'SSHTTP_Vis_ProjA'
$names -contains 'SSHTTP_Vis_ProjB'
```

**期待結果:**
- `SSHTTP_Vis_ProjA`（True）／`SSHTTP_Vis_ProjB`（True）

### [2-17] 単体取得：非メンバー → 403／メンバー → 200

**確認方法:**
```powershell
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId.json?key=$NonMemberKey" -Method GET -SkipHttpErrorCheck).StatusCode
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId.json?key=$MemberKey" -Method GET -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 非メンバー: 403／メンバー: 200

### [2-18] 更新：非メンバーが ProjA → 403

**確認方法:**
```powershell
$body = @{ studio_setting = @{ payload = '{"x":1}' } } | ConvertTo-Json -Depth 3
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId.json?key=$NonMemberKey" -Method PUT -Body $body -ContentType "application/json" -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 403（設定は変更されない）

### [2-19] 削除：非メンバーが ProjA → 403

**確認方法:**
```powershell
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId.json?key=$NonMemberKey" -Method DELETE -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 403（設定は削除されない）

### [2-20] 作成：project 非メンバー → 403／メンバー → 201／global は誰でも → 201

**確認方法:**
```powershell
# 非メンバーが ProjA の project 設定を作成 → 403
$bodyProj = @{ studio_setting = @{ name = "Vis_Create_NonMember"; schema_type = "sshttp_work"; scope_type = "project"; scope_id = $ProjA; schema_version = 0 } } | ConvertTo-Json -Depth 3
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json?key=$NonMemberKey" -Method POST -Body $bodyProj -ContentType "application/json" -SkipHttpErrorCheck).StatusCode

# メンバーが ProjA の project 設定を作成 → 201
$bodyProjM = @{ studio_setting = @{ name = "Vis_Create_Member"; schema_type = "sshttp_work"; scope_type = "project"; scope_id = $ProjA; schema_version = 0 } } | ConvertTo-Json -Depth 3
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json?key=$MemberKey" -Method POST -Body $bodyProjM -ContentType "application/json" -SkipHttpErrorCheck).StatusCode

# 非メンバーが global 設定を作成 → 201（global は誰でも可）
$bodyGlobal = @{ studio_setting = @{ name = "Vis_Create_Global"; schema_type = "sshttp_work"; scope_type = "global"; schema_version = 0 } } | ConvertTo-Json -Depth 3
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json?key=$NonMemberKey" -Method POST -Body $bodyGlobal -ContentType "application/json" -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 非メンバーの project 作成: 403／メンバーの project 作成: 201／非メンバーの global 作成: 201

### [2-21] 履歴・復元：非メンバーが ProjA → 403

**確認方法:**
```powershell
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId/histories.json?key=$NonMemberKey" -Method GET -SkipHttpErrorCheck).StatusCode
$body = @{ version = 1 } | ConvertTo-Json
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId/restore.json?key=$NonMemberKey" -Method POST -Body $body -ContentType "application/json" -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 履歴一覧: 403／復元: 403

### [2-22] 割り当て：非メンバーが ProjA → 403

**確認方法:**
```powershell
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId/users.json?key=$NonMemberKey" -Method GET -SkipHttpErrorCheck).StatusCode
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$projASettingId/users/$MemberId.json?key=$NonMemberKey" -Method POST -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 割り当て一覧: 403／割り当て追加: 403

### [2-22b] 割り当ての相手：見えない人は断り、使えなくなった割り当ては残すが本人の一覧に出さない

割り当てられるのは、割り当てる人から見える・有効な利用者だけ。見えない人は、いない人と同じ返事で断る。project の設定は、その設定を読める人にだけ割り当てる（読める範囲が members ならメンバー）。割り当ての一覧では、見る人から見えない人の名前を出さない。範囲が変わるなどで使えなくなった割り当ては消さないが、本人の設定一覧には出さない。置き換えでは、今いる人は確かめ直さずに残し、断ったときは何も変えない。

**確認方法:**
```powershell
foreach ($n in 'AdminKey', 'MemberKey', 'NonMemberKey', 'LimitedKey', 'MemberId', 'HiddenId', 'NonMemberUserId', 'ProjA', 'projASettingId') {
    if (-not (Get-Variable -Name $n -ValueOnly -ErrorAction SilentlyContinue)) { throw "事前準備の `$$n が入っていない" }
}
function New-SettingId($key, $s) { $b = @{ studio_setting = $s } | ConvertTo-Json -Depth 3; (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$key" -Method POST -Body $b -ContentType "application/json").studio_setting.id }
function Send-Users($key, $method, $path, $body) {
    $req = @{ Uri = "{BaseUrl}$path.json?key=$key&limit=100"; Method = $method; ContentType = 'application/json'; SkipHttpErrorCheck = $true }
    if ($null -ne $body) { $req.Body = $body | ConvertTo-Json -Depth 3 }
    $r = Invoke-WebRequest @req
    [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $(if ($r.Content) { $r.Content | ConvertFrom-Json } else { $null }) }
}
# 文の終わりの ID を外す（見えない人といない人の文を比べるため）
function Get-ErrorText($r) { "$($r.Json.errors)" -replace ': \d+$', '' }

# 1. 見えない人は、いない人と同じ返事で断る
$g = New-SettingId $LimitedKey @{ name = 'Vis_Assign_Global'; schema_type = 'sshttp_work'; scope_type = 'global'; schema_version = 0 }
$r1 = Send-Users $LimitedKey POST "/studio_settings/$g/users/$HiddenId"
$missing = Get-ErrorText (Send-Users $LimitedKey POST "/studio_settings/$g/users/999999")
"$($r1.Status) $((Get-ErrorText $r1) -eq $missing -and $missing -ne '')"

# 2. 見える人には割り当てられる
$r = Send-Users $LimitedKey POST "/studio_settings/$g/users/$MemberId"
$ma = $r.Json.studio_setting_assignment.id
$r.Status

# 3. 置き換えで足せない人がいると断り、外すはずだった人も元のまま残す。文は追加と同じ形（前置きが付かない）
$r = Send-Users $LimitedKey PUT "/studio_settings/$g/users" @{ user_ids = @($HiddenId) }
$list = Send-Users $LimitedKey GET "/studio_settings/$g/users"
"$($r.Status) $((Get-ErrorText $r) -eq $missing) $($list.Json.total_count) $($list.Json.studio_setting_assignments[0].id -eq $ma)"

# 4. project の設定は、その設定を読める人にだけ（読める範囲が members なのでメンバー。いない人とは違う文で断る）
$r = Send-Users $MemberKey POST "/studio_settings/$projASettingId/users/$NonMemberUserId"
$memberMissing = Get-ErrorText (Send-Users $MemberKey POST "/studio_settings/$projASettingId/users/999999")
"$($r.Status) $((Get-ErrorText $r) -ne $memberMissing -and "$($r.Json.errors)" -ne '')"

# 5. 割り当ての一覧では、見る人から見えない人の名前を出さない（admin には出る）
$add = (Send-Users $AdminKey POST "/studio_settings/$g/users/$HiddenId").Status
$rows = @((Send-Users $LimitedKey GET "/studio_settings/$g/users").Json.studio_setting_assignments)
$shown = @((Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$g.json?key=$LimitedKey&include=assignments").studio_setting.assignments)
$byAdmin = @((Send-Users $AdminKey GET "/studio_settings/$g/users").Json.studio_setting_assignments)
$hiddenName = { param($a) [bool](($a | Where-Object { $_.user.id -eq $HiddenId }).user.name) }
"$add $(& $hiddenName $rows) $([bool](($rows | Where-Object { $_.user.id -eq $MemberId }).user.name)) $(& $hiddenName $shown) $(& $hiddenName $byAdmin)"

# 6. 範囲が変わって使えなくなった割り当ては残すが、本人の一覧（本人・admin のどちらが見ても）には出さない。変える前は出ている
$s = New-SettingId $AdminKey @{ name = 'Vis_Assign_Moved'; schema_type = 'sshttp_work'; scope_type = 'global'; schema_version = 0 }
$old = (Send-Users $AdminKey POST "/studio_settings/$s/users/$NonMemberUserId").Json.studio_setting_assignment.id
if (-not $old) { throw '割り当てができていない' }
$before = Send-Users $NonMemberKey GET "/users/$NonMemberUserId/studio_settings"
$ver = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$s.json?key=$AdminKey").studio_setting.version
$b = @{ studio_setting = @{ scope_type = 'project'; scope_id = $ProjA }; expected_version = $ver } | ConvertTo-Json -Depth 3
Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$s.json?key=$AdminKey" -Method PUT -Body $b -ContentType "application/json" | Out-Null
$own = Send-Users $NonMemberKey GET "/users/$NonMemberUserId/studio_settings"
$adminView = Send-Users $AdminKey GET "/users/$NonMemberUserId/studio_settings"
"$($before.Status) $(@($before.Json.studio_setting_assignments.setting_id) -contains $s) $($own.Status) $(-not (@($own.Json.studio_setting_assignments.setting_id) -contains $s)) $(-not (@($adminView.Json.studio_setting_assignments.setting_id) -contains $s))"

# 7. 置き換えでは、今いる人（メンバーでなくなった人）は確かめ直さずに残し、新しい人だけを足す
$r = Send-Users $AdminKey PUT "/studio_settings/$s/users" @{ user_ids = @($NonMemberUserId, $MemberId) }
$a = @($r.Json.studio_setting_assignments)
"$($r.Status) $(($a | Where-Object { $_.user.id -eq $NonMemberUserId }).id -eq $old) $($a.Count)"

# 後片付け
"cleanup: " + (@($g, $s | ForEach-Object { (Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$_.json?key=$AdminKey&force=1" -Method DELETE -SkipHttpErrorCheck).StatusCode }) -join ',')
```

**期待結果:**
- `422 True`（見えない人の返事は、いない人と同じ）
- `201`
- `422 True 1 True`（置き換えは断り、文に前置きが無く、元の割り当ては同じもので 1 件のまま）
- `422 True`（メンバーでない人は、いない人とは違う文で断る）
- `201 False True False True`（見えない人の名前は、一覧にも `include=assignments` にも出ない。見える人と admin には出る）
- `200 True 200 True True`（変える前は本人の一覧に出ていて、変えた後は本人にも admin にも出ない）
- `200 True 2`（今いる人の割り当ては同じもの・新しい人が足され 2 件）
- `cleanup: 204,204`

### [2-22c] 利用者の欄（作った人・更新した人・消した人・履歴の変えた人・割り当てた人・相手）の名前も、見る人から見えなければ出さない

設定・履歴・割り当ての返事にある利用者の欄（`created_by`・`updated_by`・`deleted_by`・`changed_by`・`assigned_by`・`user`）は、どれも同じ扱いにする。
見る人から Redmine で見えない人は `id` だけを返し、`name` を省く。管理者には全員の名前を出す。
一時的な管理者が作って更新し、割り当て、消した設定を、その管理者が見えない vis_limited と、見える vis_member と、admin が読み比べる。
一時的な管理者はどのプロジェクトのメンバーにもしないので、環境の admin がどのプロジェクトに入っていても、vis_limited からは見えない。
ロック中の人は、管理者でない人からは見えない（Redmine で見えるのは有効な人だけ）。そこで、一時的な利用者に設定を作らせ、ロックする前と後で読み比べる。

**確認方法:**
```powershell
foreach ($n in 'AdminKey', 'MemberKey', 'LimitedKey', 'MemberId') {
    if (-not (Get-Variable -Name $n -ValueOnly -ErrorAction SilentlyContinue)) { throw "事前準備の `$$n が入っていない" }
}
function Send-As($key, $method, $path, $body = $null) {
    $req = @{ Uri = "{BaseUrl}$path$(if ($path.Contains('?')) { '&' } else { '?' })key=$key"; Method = $method; ContentType = 'application/json'; SkipHttpErrorCheck = $true }
    if ($null -ne $body) { $req.Body = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 5 -Compress)) }
    $r = Invoke-WebRequest @req
    [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $(if ($r.Content) { $r.Content | ConvertFrom-Json } else { $null }) }
}
# 利用者の欄が、その人の id で、名前があるか（name）・id だけか（id）・欄が無いか違う人か（missing）
function Get-Kind($ref, $uid) { if ($ref.id -ne $uid) { 'missing' } elseif ($ref.name) { 'name' } else { 'id' } }
$LimitedUserId = (Send-As $LimitedKey GET '/users/current.json').Json.user.id
# 一時的な管理者（どのプロジェクトのメンバーでもない）を作り、設定を操作する人にする
$al = "sshttp_actor_$(Get-Random)"
$ActorId = (Send-As $AdminKey POST '/users.json' @{ user = @{ login = $al; firstname = 'Actor'; lastname = 'Names'; mail = "$al@example.com"; password = "Pw-$(Get-Random)-x9"; admin = $true } }).Json.user.id
$ActorKey = (Send-As $AdminKey GET "/users/$ActorId.json").Json.user.api_key
# 前提：vis_limited から一時的な管理者は見えず、vis_member からは見える
"pre $((Send-As $LimitedKey GET "/users/$ActorId.json").Status) $((Send-As $MemberKey GET "/users/$ActorId.json").Status)"

# 一時的な管理者が作って更新し（履歴ができる）、vis_member と vis_limited を割り当てる。もう 1 つ作って論理削除する
$st = "sshttp_names_$(Get-Random)"
$new = { param($key, $name) (Send-As $key POST '/studio_settings.json' @{ studio_setting = @{ name = $name; schema_type = $st; scope_type = 'global'; payload = '{}'; schema_version = 0 } }).Json.studio_setting }
$g = & $new $ActorKey 'Names'
Send-As $ActorKey PUT "/studio_settings/$($g.id).json" @{ studio_setting = @{ payload = '{"a":1}' }; expected_version = $g.version } | Out-Null
foreach ($u in $MemberId, $LimitedUserId) { Send-As $ActorKey POST "/studio_settings/$($g.id)/users/$u.json" | Out-Null }
$hver = @((Send-As $ActorKey GET "/studio_settings/$($g.id)/histories.json").Json.studio_setting_histories)[0].version
$d = & $new $ActorKey 'Names_Deleted'
Send-As $ActorKey DELETE "/studio_settings/$($d.id).json" | Out-Null

# 返事の中の一時的な管理者の欄を、見る人ごとに並べる（追加・置き換えは、今ある割り当てをそのまま返す依頼にする）
function Get-ActorRefs($key) {
    $show = (Send-As $key GET "/studio_settings/$($g.id).json?include=assignments").Json.studio_setting
    $list = @((Send-As $key GET "/studio_settings.json?schema_type=$st&include=assignments").Json.studio_settings) | Where-Object id -eq $g.id
    $del = (Send-As $key GET "/studio_settings/$($d.id).json").Json.studio_setting
    $dlist = @((Send-As $key GET "/studio_settings.json?schema_type=$st&include_deleted=1").Json.studio_settings) | Where-Object id -eq $d.id
    $hist = @((Send-As $key GET "/studio_settings/$($g.id)/histories.json").Json.studio_setting_histories)[0]
    $hone = (Send-As $key GET "/studio_settings/$($g.id)/histories/$hver.json").Json.studio_setting_history
    $users = @((Send-As $key GET "/studio_settings/$($g.id)/users.json").Json.studio_setting_assignments)
    $add = (Send-As $key POST "/studio_settings/$($g.id)/users/$MemberId.json").Json.studio_setting_assignment
    $rep = @((Send-As $key PUT "/studio_settings/$($g.id)/users.json" @{ user_ids = @($MemberId, $LimitedUserId) }).Json.studio_setting_assignments)
    $refs = [ordered]@{
        'show.created_by' = $show.created_by; 'show.updated_by' = $show.updated_by
        'show.assigned_by' = $show.assignments[0].assigned_by
        'list.created_by' = $list.created_by; 'list.updated_by' = $list.updated_by
        'list.assigned_by' = $list.assignments[0].assigned_by
        'deleted.deleted_by' = $del.deleted_by; 'deleted_list.deleted_by' = $dlist.deleted_by
        'histories.changed_by' = $hist.changed_by; 'history.changed_by' = $hone.changed_by
        'users.assigned_by' = $users[0].assigned_by
        'add.assigned_by' = $add.assigned_by; 'replace.assigned_by' = $rep[0].assigned_by
    }
    ($refs.Keys | ForEach-Object { "$_=$(Get-Kind $refs[$_] $ActorId)" }) -join ' '
}
"limited: $(Get-ActorRefs $LimitedKey)"
"member: $(Get-ActorRefs $MemberKey)"
"admin: $(Get-ActorRefs $AdminKey)"
# 本人の割り当て一覧の assigned_by と、見える相手（user）の名前
$mine = @((Send-As $LimitedKey GET "/users/$LimitedUserId/studio_settings.json").Json.studio_setting_assignments) | Where-Object setting_id -eq $g.id
"mine assigned_by=$(Get-Kind $mine.assigned_by $ActorId) user=$(Get-Kind $mine.user $LimitedUserId)"

# ロック中の人：一時的な利用者に設定を作らせ、ロックする前と後で vis_member と admin が読む
$tl = "sshttp_tmp_$(Get-Random)"
$tu = (Send-As $AdminKey POST '/users.json' @{ user = @{ login = $tl; firstname = 'Tmp'; lastname = 'Names'; mail = "$tl@example.com"; password = "Pw-$(Get-Random)-x9" } }).Json.user
$tkey = (Send-As $AdminKey GET "/users/$($tu.id).json").Json.user.api_key
$l = & $new $tkey 'Names_Locked'
$before = Get-Kind (Send-As $MemberKey GET "/studio_settings/$($l.id).json").Json.studio_setting.created_by $tu.id
Send-As $AdminKey PUT "/users/$($tu.id).json" @{ user = @{ status = 3 } } | Out-Null
$after = Get-Kind (Send-As $MemberKey GET "/studio_settings/$($l.id).json").Json.studio_setting.created_by $tu.id
$byAdmin = Get-Kind (Send-As $AdminKey GET "/studio_settings/$($l.id).json").Json.studio_setting.created_by $tu.id
"locked before=$before after=$after admin=$byAdmin"

# 後片付け（設定は物理削除、一時的な利用者と一時的な管理者は削除）
"cleanup: " + ((@($g.id, $d.id, $l.id | ForEach-Object { (Send-As $AdminKey DELETE "/studio_settings/$_.json?force=1").Status }) + @($tu.id, $ActorId | ForEach-Object { (Send-As $AdminKey DELETE "/users/$_.json").Status })) -join ',')
```

**期待結果:**
- `pre 404 200`（vis_limited から一時的な管理者は見えず、vis_member からは見える）
- `limited:` の 13 項目がすべて `id`（名前を出さない）
- `member:`・`admin:` の 13 項目がすべて `name`
- `mine assigned_by=id user=name`（割り当てた一時的な管理者の名前は出さず、見える相手〔自分〕の名前は出す）
- `locked before=name after=id admin=name`（ロックされると、管理者でない人には名前を出さない。管理者には出す）
- `cleanup: 204,204,204,204,204`

### [2-23] /users/:id/studio_settings：自分 or admin のみ

**確認方法:**
```powershell
# 非メンバーが member の一覧を要求 → 403
(Invoke-WebRequest -Uri "{BaseUrl}/users/$MemberId/studio_settings.json?key=$NonMemberKey" -Method GET -SkipHttpErrorCheck).StatusCode
# member が自分の一覧を要求 → 200
(Invoke-WebRequest -Uri "{BaseUrl}/users/$MemberId/studio_settings.json?key=$MemberKey" -Method GET -SkipHttpErrorCheck).StatusCode
# admin が member の一覧を要求 → 200
(Invoke-WebRequest -Uri "{BaseUrl}/users/$MemberId/studio_settings.json?key=$AdminKey" -Method GET -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 非メンバー（他人分）: 403／本人: 200／admin: 200

### [2-23b] 更新：範囲を変えられるのは admin だけ → それ以外は 403

範囲（`scope_type`、project ならその `scope_id`）を変えると、前の範囲の版の中身が新しい範囲の人に見えるので、admin 以外は断る。今と同じ値を送るのは、変えたことにならない。

**確認方法:**
```powershell
if (-not $ProjB -or $ProjB -eq $ProjA) { throw '事前準備の $ProjB（用意の ProjB）が入っていない' }
function New-SettingId($key, $s) { $b = @{ studio_setting = $s } | ConvertTo-Json -Depth 3; (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$key" -Method POST -Body $b -ContentType "application/json").studio_setting.id }
function Put-Status($key, $id, $s) { $b = @{ studio_setting = $s } | ConvertTo-Json -Depth 3; (Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$id.json?key=$key" -Method PUT -Body $b -ContentType "application/json" -SkipHttpErrorCheck).StatusCode }
$rp = New-SettingId $MemberKey @{ name = 'Vis_Scope_Proj'; schema_type = 'sshttp_work'; scope_type = 'project'; scope_id = $ProjA; schema_version = 0 }
$rg = New-SettingId $MemberKey @{ name = 'Vis_Scope_Global'; schema_type = 'sshttp_work'; scope_type = 'global'; schema_version = 0 }

# メンバーが範囲を変える → 403（所属しないプロジェクト・いないプロジェクト・global へ・global から所属するプロジェクトへ・scope_id 無しで project へ）
Put-Status $MemberKey $rp @{ scope_id = $ProjB }
Put-Status $MemberKey $rp @{ scope_id = 999999 }
Put-Status $MemberKey $rp @{ scope_type = 'global' }
Put-Status $MemberKey $rg @{ scope_type = 'project'; scope_id = $ProjA }
Put-Status $MemberKey $rg @{ scope_type = 'project' }

# 断ったときは何も変わらない
$s1 = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$rp.json?key=$AdminKey").studio_setting
$s2 = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$rg.json?key=$AdminKey").studio_setting
"$($s1.scope_type)/$($s1.scope_id -eq $ProjA) v$($s1.version) $($s2.scope_type) v$($s2.version)"

# 今と同じ範囲を送る更新は通る。admin は範囲を変えられる
Put-Status $MemberKey $rp @{ scope_type = 'project'; scope_id = $ProjA; payload = '{"x":1}' }
Put-Status $AdminKey $rp @{ scope_id = $ProjB }
Put-Status $AdminKey $rg @{ scope_type = 'project'; scope_id = $ProjA }
$s1 = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$rp.json?key=$AdminKey").studio_setting
$s2 = (Invoke-RestMethod -Uri "{BaseUrl}/studio_settings/$rg.json?key=$AdminKey").studio_setting
"$($s1.scope_type)/$($s1.scope_id -eq $ProjB) $($s2.scope_type)/$($s2.scope_id -eq $ProjA)"

# 後片付け
"cleanup: " + (@($rp, $rg | ForEach-Object { (Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$_.json?key=$AdminKey&force=1" -Method DELETE -SkipHttpErrorCheck).StatusCode }) -join ',')
```

**期待結果:**
- `403` が 5 回
- `project/True v1 global v1`（範囲は変わっていない・版も進んでいない）
- `200` が 3 回
- `project/True project/True`（admin の付け替えは効いている）
- `cleanup: 204,204`

---

## 2C. 本人の設定と版（HTTP テスト）

本人の設定（user スコープ）の作成・更新・削除、版による衝突検出、`versions` エンドポイント、`ids` フィルタを確かめる。2B と同じ API キー（admin・vis_member・vis_nonmember・vis_limited）を使う。番号順に流す（前のテストで作った ID・版を後で使う）。

2B の変数（`$AdminKey`・`$MemberKey`・`$NonMemberKey`・`$MemberId`・`$LimitedKey`・`$HiddenId`・`$projASettingId`）をそのまま使う。2C だけを新しいシェルで流すときは、先に用意と 2B の事前準備を流す。

2C は、ほかの HTTP テストと違い、最後（[2-40]）に作った設定を消す（同じ schema_type での作り直しを何度でも確かめられるように）。

### 事前準備

```powershell
# 2B の変数が無ければ止める（空のまま流すと、見えない設定の項目が素通りする）
foreach ($n in 'AdminKey', 'MemberKey', 'NonMemberKey', 'MemberId', 'projASettingId') {
    if (-not (Get-Variable -Name $n -ValueOnly -ErrorAction SilentlyContinue)) { throw "2B の事前準備を先に流す（$n が空）" }
}
$AdminId = (Invoke-RestMethod -Uri "{BaseUrl}/users/current.json?key=$AdminKey").user.id
$T = "sshttp_personal_" + (Get-Random)   # 本人の設定の schema_type（実行ごとに変える）

# $args は PowerShell の自動変数なので使わない
function Send-Json($key, $method, $path, $body) {
    $req = @{ Uri = "{BaseUrl}$path"; Method = $method; Headers = @{ 'X-Redmine-API-Key' = $key }; ContentType = 'application/json'; SkipHttpErrorCheck = $true }
    if ($null -ne $body) { $req.Body = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Depth 5 -Compress)) }
    $r = Invoke-WebRequest @req
    [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $(if ($r.Content) { $r.Content | ConvertFrom-Json } else { $null }); Raw = $r.Content }
}
```

### [2-24] 本人の設定の作成（持ち主を省く）→ 201

**確認方法:**
```powershell
$r = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'p'; schema_type = $T; scope_type = 'user'; payload = '{"a":1}'; schema_version = 1 } }
$PersonalId = $r.Json.studio_setting.id
$r.Status; $r.Json.studio_setting.scope_id; $r.Json.studio_setting.version
```

**期待結果:**
- 201／`scope_id` が `$AdminId`（省くと自分）／`version` が 1

### [2-25] 同じ種類をもう 1 つ作る → 409（今ある設定を返す）

**確認方法:**
```powershell
$r = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'p2'; schema_type = $T; scope_type = 'user'; payload = '{"a":2}'; schema_version = 1 } }
$r.Status; $r.Json.studio_setting.id; $r.Json.studio_setting.version; $r.Json.studio_setting.payload
```

**期待結果:**
- 409／`id` が `$PersonalId`／`version` が 1／`payload` が `{"a":1}`（後から送った中身で上書きしない）

### [2-26] 更新：expected_version が無い・読めない → 422

**確認方法:**
```powershell
# 無い
$r = Send-Json $AdminKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ payload = '{"a":3}' } }
$r.Status; $r.Json.errors
# studio_setting の外に置いたものは見ない（無いのと同じ）
$r = Send-Json $AdminKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ payload = '{"a":3}' }; expected_version = 1 }
$r.Status; $r.Json.errors
# 数として読めない
foreach ($bad in @('1.0', 'abc', $true)) {
    $r = Send-Json $AdminKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ payload = '{"a":3}'; expected_version = $bad } }
    "$bad -> $($r.Status) $($r.Json.errors)"
}
(Send-Json $AdminKey GET "/studio_settings/$PersonalId.json" $null).Json.studio_setting.version
```

**期待結果:**
- 無い: 422・`expected_version is required`
- 外に置いた: 422・`expected_version is required`
- 読めない（`1.0`・`abc`・`True`）: いずれも 422・`expected_version must be an integer`
- 取り直した `version` は 1 のまま

### [2-27] 更新：今の版を添える → 200・版が進む

**確認方法:**
```powershell
$r = Send-Json $AdminKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ payload = '{"a":4}'; expected_version = 1 } }
$r.Status; $r.Json.studio_setting.version; $r.Json.studio_setting.payload
```

**期待結果:**
- 200／`version` が 2／`payload` が `{"a":4}`

### [2-28] 更新：古い版 → 409（今の設定を返し、書き込まない）

**確認方法:**
```powershell
$r = Send-Json $AdminKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ payload = '{"a":5}'; expected_version = 1 } }
$g = Send-Json $AdminKey GET "/studio_settings/$PersonalId.json" $null
$r.Status; $r.Json.studio_setting.version; $r.Json.studio_setting.payload; $g.Json.studio_setting.payload
```

**期待結果:**
- 409／返った `version` が 2・`payload` が `{"a":4}`（重ね直すための今の中身）／取り直しても `{"a":4}` のまま

### [2-29] 更新：持ち主・種類は送っても変わらない

**確認方法:**
```powershell
$r = Send-Json $AdminKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ payload = '{"a":6}'; scope_id = $MemberId; schema_type = "$T`_moved"; expected_version = 2 } }
$r.Status; $r.Json.studio_setting.version; $r.Json.studio_setting.scope_id; $r.Json.studio_setting.schema_type; $r.Json.studio_setting.payload
```

**期待結果:**
- 200／`version` が 3／`scope_id` は `$AdminId` のまま／`schema_type` は `$T` のまま／`payload` は `{"a":6}`（中身だけ書き換わる）

### [2-30] 本人の設定は履歴を残さない

**確認方法:**
```powershell
$r = Send-Json $AdminKey GET "/studio_settings/$PersonalId/histories.json" $null
$r.Status; $r.Json.total_count
```

**期待結果:**
- 200／`total_count` が 0

### [2-31] 持ち主を見られる他の利用者は、読めるが書けない

**確認方法:**
```powershell
# 前提：vis_member から admin が見える
(Send-Json $MemberKey GET "/users/$AdminId.json" $null).Status
(Send-Json $MemberKey GET "/studio_settings/$PersonalId.json" $null).Status
(Send-Json $MemberKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ payload = 'x'; expected_version = 3 } }).Status
(Send-Json $MemberKey DELETE "/studio_settings/$PersonalId.json" $null).Status
(Send-Json $MemberKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'x'; schema_type = "$T`_b"; scope_type = 'user'; scope_id = $AdminId; payload = '{}'; schema_version = 1 } }).Status
(Send-Json $AdminKey GET "/studio_settings/$PersonalId.json" $null).Json.studio_setting.version
```

**期待結果:**
- 前提（vis_member から admin が見える）: 200
- 取得: 200／更新: 403／削除: 403／他人（admin）の分の作成: 403
- admin で取り直した `version` は 3 のまま（書き込まれていない）

**備考:**
- vis_member から admin が見えるのは、vis_member のロールの「表示できるユーザー」が「すべてのアクティブなユーザー」のため（admin は ProjA のメンバーではない）。前提が 200 でなければ、用意で作ったロールを確かめる。持ち主を見られない人の場合は [2-31c]

### [2-31b] 本人の設定の履歴・割り当ての操作

本人の設定に履歴は無く、割り当ても付けない。操作できない人は 403、操作できる人（本人・admin）でも中身が無いので 404／422 になることを両側から確かめる。

**確認方法:**
```powershell
$ops = [ordered]@{
    'restore'      = @('POST',   "/studio_settings/$PersonalId/restore.json?version=1", $null)
    'history_del'  = @('DELETE', "/studio_settings/$PersonalId/histories/1.json", $null)
    'users_list'   = @('GET',    "/studio_settings/$PersonalId/users.json", $null)
    'users_put'    = @('PUT',    "/studio_settings/$PersonalId/users.json", @{ user_ids = @($MemberId) })
    'users_add'    = @('POST',   "/studio_settings/$PersonalId/users/$MemberId.json", $null)
    'users_remove' = @('DELETE', "/studio_settings/$PersonalId/users/$MemberId.json", $null)
}
foreach ($k in $ops.Keys) {
    $o = $ops[$k]
    $m = Send-Json $MemberKey $o[0] $o[1] $o[2]
    $a = Send-Json $AdminKey $o[0] $o[1] $o[2]
    "$k member=$($m.Status) admin=$($a.Status) $($a.Json.errors)"
}
(Send-Json $AdminKey GET "/studio_settings/$PersonalId/users.json" $null).Json.total_count
(Send-Json $AdminKey GET "/studio_settings/$PersonalId.json" $null).Json.studio_setting.version
```

**期待結果:**

| 操作 | member（持ち主でない） | admin |
|------|------|------|
| `restore` | 403 | 404（履歴が無い） |
| `history_del` | 403 | 404（履歴が無い） |
| `users_list` | 200 | 200 |
| `users_put` | 403 | 422・`A user setting cannot be assigned to users` |
| `users_add` | 403 | 422・`A user setting cannot be assigned to users` |
| `users_remove` | 403 | 404（割り当てが無い） |

- 割り当ての件数は 0／`version` は 3 のまま

### [2-31c] 持ち主を見られない人は、本人の設定を読めない

持ち主を見られる人には見え、見られない人（ロック中の持ち主を含む）には、取得・一覧・versions・履歴・割り当てのどこからも見えないことを、両側から確かめる。

**確認方法:**
```powershell
foreach ($n in 'LimitedKey', 'HiddenId', 'MemberId') {
    if (-not (Get-Variable -Name $n -ValueOnly -ErrorAction SilentlyContinue)) { throw "2B の事前準備を先に流す（$n が空）" }
}
# 前提：vis_limited から vis_member は見え（同じ ProjA のメンバー）、vis_hidden は見えない（用意の前提）
(Send-Json $LimitedKey GET "/users/$MemberId.json" $null).Status
(Send-Json $LimitedKey GET "/users/$HiddenId.json" $null).Status
$LockedId = {LockedId}   # 用意の vis_locked
$LimitedId = (Send-Json $LimitedKey GET '/users/current.json' $null).Json.user.id

# admin が 4 人の分を作る（ほかの項目と重ならない種類で）
$S = "$T`_c"
$P = [ordered]@{}
foreach ($o in ([ordered]@{ hidden = $HiddenId; locked = $LockedId; member = $MemberId; limited = $LimitedId }).GetEnumerator()) {
    $c = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = "vis_$($o.Key)"; schema_type = $S; scope_type = 'user'; scope_id = $o.Value; payload = '{}'; schema_version = 1 } }
    $P[$o.Key] = $c.Json.studio_setting.id
    "create $($o.Key)=$($c.Status)"
}

# vis_limited の 1 件取得
foreach ($k in $P.Keys) { "get $k=$((Send-Json $LimitedKey GET "/studio_settings/$($P[$k]).json" $null).Status)" }
# vis_limited の一覧・versions：見える 2 件（vis_member・自分）だけが出る
$l = Send-Json $LimitedKey GET "/studio_settings.json?schema_type=$S&limit=100" $null
"list $($l.Status) $((@($l.Json.studio_settings).id | Sort-Object) -join ',')"
$v = Send-Json $LimitedKey POST '/studio_settings/versions.json' @{ ids = @($P.Values) }
"versions $($v.Status) $((@($v.Json.studio_setting_versions.team).id | Sort-Object) -join ',')"
"expected $((@($P.member, $P.limited) | Sort-Object) -join ',')"
# 履歴・割り当ての一覧：vis_limited は見えない持ち主の分を読めず、admin は読める
"histories limited=$((Send-Json $LimitedKey GET "/studio_settings/$($P.hidden)/histories.json" $null).Status) admin=$((Send-Json $AdminKey GET "/studio_settings/$($P.hidden)/histories.json" $null).Status)"
"users limited=$((Send-Json $LimitedKey GET "/studio_settings/$($P.hidden)/users.json" $null).Status) admin=$((Send-Json $AdminKey GET "/studio_settings/$($P.hidden)/users.json" $null).Status)"
# admin は見えない持ち主・ロック中の持ち主の分も読める
"admin hidden=$((Send-Json $AdminKey GET "/studio_settings/$($P.hidden).json" $null).Status) locked=$((Send-Json $AdminKey GET "/studio_settings/$($P.locked).json" $null).Status)"
# 後片付け（本人の設定は物理削除）
foreach ($k in $P.Keys) { "delete $k=$((Send-Json $AdminKey DELETE "/studio_settings/$($P[$k]).json" $null).Status)" }
```

**期待結果:**
- 前提: vis_member は 200、vis_hidden は 404。`$LockedId` が取れている（空でない）
- 作成: 4 件とも 201
- vis_limited の取得: hidden 403／locked 403／member 200／limited（自分）200
- 一覧・versions: どちらも 200 で、出る id が `expected` と同じ（vis_member と自分の 2 件だけ）
- 履歴・割り当ての一覧: vis_limited 403／admin 200
- admin の取得: hidden 200／locked 200
- 後片付け: 4 件とも 204

### [2-32] 持ち主が違えば同じ種類を作れる・admin は他人の分も書ける

**確認方法:**
```powershell
$r = Send-Json $MemberKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'mine'; schema_type = $T; scope_type = 'user'; payload = '{"u":1}'; schema_version = 1 } }
$MemberPersonalId = $r.Json.studio_setting.id
$r.Status; $r.Json.studio_setting.scope_id
(Send-Json $AdminKey PUT "/studio_settings/$MemberPersonalId.json" @{ studio_setting = @{ payload = '{"u":"admin"}'; expected_version = 1 } }).Status
```

**期待結果:**
- 作成: 201・`scope_id` が `$MemberId`
- admin の更新: 200

### [2-32b] admin は他人の分を作れる・持ち主は実在の利用者

**確認方法:**
```powershell
$r = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'for member'; schema_type = "$T`_formember"; scope_type = 'user'; scope_id = $MemberId; payload = '{}'; schema_version = 1 } }
$ForMemberId = $r.Json.studio_setting.id
$r.Status; $r.Json.studio_setting.scope_id
# 作ってもらった本人は書ける
(Send-Json $MemberKey PUT "/studio_settings/$ForMemberId.json" @{ studio_setting = @{ payload = '{"m":1}'; expected_version = 1 } }).Status
# いない利用者の分は作れない
$r = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'ghost'; schema_type = "$T`_ghost"; scope_type = 'user'; scope_id = 999999; payload = '{}'; schema_version = 1 } }
$r.Status; @($r.Json.errors).Count
```

**期待結果:**
- admin が member の分を作る: 201・`scope_id` が `$MemberId`
- member の更新: 200
- いない利用者（999999）: 422・errors が 1 件以上（文言はロケールで変わるので件数で見る）

### [2-33] user 以外の設定の版（expected_version は任意）

**確認方法:**
```powershell
$r = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'team'; schema_type = "sshttp_team_$(Get-Random)"; scope_type = 'global'; payload = '{}'; schema_version = 1 } }
$TeamId = $r.Json.studio_setting.id
$r.Status; $r.Json.studio_setting.version
$r = Send-Json $AdminKey PUT "/studio_settings/$TeamId.json" @{ studio_setting = @{ payload = '{"t":1}' } }
$r.Status; $r.Json.studio_setting.version
(Send-Json $AdminKey PUT "/studio_settings/$TeamId.json" @{ studio_setting = @{ payload = '{"t":2}'; expected_version = 1 } }).Status
$r = Send-Json $AdminKey PUT "/studio_settings/$TeamId.json" @{ studio_setting = @{ payload = '{"t":3}'; expected_version = 'abc' } }
$r.Status; $r.Json.errors
(Send-Json $AdminKey GET "/studio_settings/$TeamId/histories.json" $null).Json.total_count
```

**期待結果:**
- 作成: 201・`version` 1
- 版なしの更新: 200・`version` 2（従来どおり版なしで書ける）
- 古い版を添えた更新: 409（添えたときは確かめる）
- 読めない版を添えた更新: 422・`expected_version must be an integer`（user 以外でも黙って上書きしない）
- 履歴の件数: 2（作成＋更新。409・422 の分は増えない）

### [2-34] スコープの付け替え：user への／からは 422、決まった値以外も 422

**確認方法:**
```powershell
# global → user（scope_id も付けて、持ち主の必須の検証ではなく付け替えの禁止で断られることを見る）
$r = Send-Json $AdminKey PUT "/studio_settings/$TeamId.json" @{ studio_setting = @{ scope_type = 'user'; scope_id = $AdminId } }
$r.Status; $r.Json.errors
# user → global
$r = Send-Json $AdminKey PUT "/studio_settings/$PersonalId.json" @{ studio_setting = @{ scope_type = 'global'; expected_version = 3 } }
$r.Status; $r.Json.errors
# 大文字の USER は決まった値でない
$r = Send-Json $AdminKey PUT "/studio_settings/$TeamId.json" @{ studio_setting = @{ scope_type = 'USER'; scope_id = $AdminId } }
$r.Status; @($r.Json.errors).Count
$tg = (Send-Json $AdminKey GET "/studio_settings/$TeamId.json" $null).Json.studio_setting
$pg = (Send-Json $AdminKey GET "/studio_settings/$PersonalId.json" $null).Json.studio_setting
$tg.scope_type; $tg.version; $pg.scope_type; $pg.version
```

**期待結果:**
- global → user: 422・`scope_type cannot be changed to or from user`
- user → global: 422・`scope_type cannot be changed to or from user`
- `USER`: 422・errors が 1 件以上（文言はロケールで変わるので件数で見る）
- 取り直すと、チームの設定は `global`・`version` 2 のまま、本人の設定は `user`・`version` 3 のまま

### [2-35] versions：本人の設定と、id で頼んだ設定の版だけを返す

**確認方法:**
```powershell
# 論理削除した設定（ids に入れても返らないことを見る）
$d = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'deleted'; schema_type = "sshttp_team_$(Get-Random)"; scope_type = 'global'; payload = '{}'; schema_version = 1 } }
$DeletedTeamId = $d.Json.studio_setting.id
(Send-Json $AdminKey DELETE "/studio_settings/$DeletedTeamId.json" $null).Status

$r = Send-Json $AdminKey POST '/studio_settings/versions.json' @{ own = @($T, 'no_such_type'); ids = @($TeamId, 999999, $MemberPersonalId, $DeletedTeamId) }
$own = @($r.Json.studio_setting_versions.own); $team = @($r.Json.studio_setting_versions.team)
$r.Status
$own.Count; $own[0].id; $own[0].schema_type; $own[0].version
$team.Count; ($team.id | Sort-Object) -join ','
($team | Where-Object id -eq $TeamId).version; ($team | Where-Object id -eq $MemberPersonalId).version
# 版と id だけを返す（変わったかどうかは版で見るので、更新の時刻は返さない）
($team | ForEach-Object { ($_.PSObject.Properties.Name | Sort-Object) -join ',' } | Sort-Object -Unique) -join ';'
$r.Raw -match 'updated_on'
$r.Raw -match 'payload'
```

**期待結果:**
- 論理削除: 204
- versions: 200
- `own` は 1 件（`$PersonalId`・`$T`・版 3）。無い種類・他人（member）の同じ種類は返らない
- `team` は 2 件（`$MemberPersonalId` と `$TeamId`。小さい順）。無い id・論理削除した id は返らない。本人の設定でも `ids` で頼めば返る
- `team` の版は `$TeamId` が 2、`$MemberPersonalId` が 2
- `team` の要素の項目は `id,version` だけ
- `updated_on` を含まない（False）
- `payload` を含まない（False）

### [2-35b] versions：読めない依頼は 422、明示の空は 200、包んでもよい

**確認方法:**
```powershell
$cases = [ordered]@{
    'empty_object'  = @{}
    'empty_arrays'  = @{ own = @(); ids = @() }
    'ids_string'    = @{ ids = "$TeamId,$MemberPersonalId" }
    'ids_not_int'   = @{ ids = @('abc') }
    'own_hash'      = @{ own = @{ schema_type = $T } }
}
foreach ($k in $cases.Keys) {
    $c = Send-Json $AdminKey POST '/studio_settings/versions.json' $cases[$k]
    "$k -> $($c.Status) own=$(@($c.Json.studio_setting_versions.own).Count) team=$(@($c.Json.studio_setting_versions.team).Count) $($c.Json.errors)"
}
# Content-Type を付けない（JSON として読まれない）
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/versions.json" -Method POST -Headers @{ 'X-Redmine-API-Key' = $AdminKey } -Body "{`"own`":[`"$T`"]}" -SkipHttpErrorCheck).StatusCode
# studio_setting_versions で包んだ JSON
$w = Send-Json $AdminKey POST '/studio_settings/versions.json' @{ studio_setting_versions = @{ own = @($T); ids = @($TeamId) } }
$w.Status; @($w.Json.studio_setting_versions.own).id; @($w.Json.studio_setting_versions.team).id
```

**期待結果:**
- `empty_object`: 422・`own or ids is required`
- `empty_arrays`: 200・`own` 0 件・`team` 0 件
- `ids_string`: 422・`ids must be an array of integers`
- `ids_not_int`: 422・`ids must be an array of integers`
- `own_hash`: 422・`own must be an array of schema_type`
- Content-Type なし: 422
- 包んだ JSON: 200・`own` が `$PersonalId`・`team` が `$TeamId`

### [2-36] versions：見えない設定は返さない・ログインが要る

**確認方法:**
```powershell
# 2B の ProjA 設定（$projASettingId）は非メンバーには見えない。本人の設定が見える人に絞られることは [2-31c]
$r = Send-Json $NonMemberKey POST '/studio_settings/versions.json' @{ ids = @($projASettingId, $TeamId) }
$r.Status; (@($r.Json.studio_setting_versions.team).id | Sort-Object) -join ','
(Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/versions.json" -Method POST -ContentType 'application/json' -Body '{"own":["x"]}' -SkipHttpErrorCheck).StatusCode
```

**期待結果:**
- 非メンバー: 200・`team` は `$TeamId` の 1 件（`$projASettingId` は返らない）
- API キーなし: 401

### [2-37] 一覧の ids フィルタ

**確認方法:**
```powershell
$r = Send-Json $AdminKey GET "/studio_settings.json?ids=$PersonalId,$TeamId&include=payload" $null
$r.Json.total_count
@($r.Json.studio_settings | Where-Object { $null -ne $_.payload }).Count
@($r.Json.studio_settings | Where-Object { $_.version -gt 0 }).Count
```

**期待結果:**
- `total_count` が 2／payload ありが 2 件／`version` ありが 2 件

### [2-38] XML：レスポンスとリクエストボディ

**確認方法:**
```powershell
$h = @{ 'X-Redmine-API-Key' = $AdminKey }
$TX = "sshttp_personal_xml_" + (Get-Random)
$TX2 = "$TX`_2"
function Send-Xml($method, $path, $body) {
    Invoke-WebRequest -Uri "{BaseUrl}$path" -Method $method -Headers $h -ContentType 'application/xml' -SkipHttpErrorCheck -Body $body
}

# 作成（XML 本文）。2 件作る
$c = Send-Xml POST '/studio_settings.xml' "<studio_setting><name>p</name><schema_type>$TX</schema_type><scope_type>user</scope_type><schema_version>1</schema_version><payload>{}</payload></studio_setting>"
$cx = [xml]$c.Content
$c.StatusCode; $cx.studio_setting.version
$xid = $cx.studio_setting.id
$c2 = Send-Xml POST '/studio_settings.xml' "<studio_setting><name>p2</name><schema_type>$TX2</schema_type><scope_type>user</scope_type><schema_version>1</schema_version><payload>{}</payload></studio_setting>"
$xid2 = ([xml]$c2.Content).studio_setting.id
$c2.StatusCode

# 更新（XML 本文・expected_version は studio_setting の中）
$u = Send-Xml PUT "/studio_settings/$xid.xml" "<studio_setting><payload>{`"x`":1}</payload><expected_version>1</expected_version></studio_setting>"
$u.StatusCode; ([xml]$u.Content).studio_setting.version

# 古い版（XML）→ 409・XML で今の設定
$u2 = Send-Xml PUT "/studio_settings/$xid.xml" "<studio_setting><payload>{`"x`":2}</payload><expected_version>1</expected_version></studio_setting>"
$u2.StatusCode; ([xml]$u2.Content).studio_setting.version

# versions（XML 本文。一番外側を studio_setting_versions で包む）。2 件ずつ
$v = Send-Xml POST '/studio_settings/versions.xml' ("<studio_setting_versions>" +
  "<own type=`"array`"><schema_type>$TX</schema_type><schema_type>$TX2</schema_type></own>" +
  "<ids type=`"array`"><id>$TeamId</id><id>$MemberPersonalId</id></ids></studio_setting_versions>")
$vx = [xml]$v.Content
$v.StatusCode
$vo = @($vx.studio_setting_versions.own.studio_setting); $vt = @($vx.studio_setting_versions.team.studio_setting)
$vo.Count; ($vo | Where-Object id -eq $xid).version
$vt.Count; ($vt.id | Sort-Object) -join ','

# type="array" なしは配列として読めないので 422
(Send-Xml POST '/studio_settings/versions.xml' "<studio_setting_versions><own><schema_type>$TX</schema_type><schema_type>$TX2</schema_type></own></studio_setting_versions>").StatusCode
(Send-Xml POST '/studio_settings/versions.xml' "<studio_setting_versions><ids><id>$TeamId</id></ids></studio_setting_versions>").StatusCode

"cleanup: " + ((Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$xid.xml" -Method DELETE -Headers $h -SkipHttpErrorCheck).StatusCode, (Invoke-WebRequest -Uri "{BaseUrl}/studio_settings/$xid2.xml" -Method DELETE -Headers $h -SkipHttpErrorCheck).StatusCode -join ',')
```

**期待結果:**
- 作成: 201・`<version>` が 1、2 件目も 201
- 更新: 200・`<version>` が 2
- 古い版: 409・`<version>` が 2
- versions: 200・ルート要素 `studio_setting_versions`、`own` の要素名 `studio_setting` が 2 件（`$xid` は版 2）、`team` の要素名 `studio_setting` が 2 件（`$MemberPersonalId` と `$TeamId`。小さい順）
- `type="array"` なしの `own`・`ids`: どちらも 422
- 後片付け: `204,204`

### [2-39] 端末が同時に初回保存 → 1 つだけ作られ、ほかは 409

6 本を同時に送り、3 回くり返す。

**確認方法:**
```powershell
foreach ($round in 1..3) {
    $TR = "sshttp_personal_race_" + (Get-Random)
    $body = @{ studio_setting = @{ name = 'p'; schema_type = $TR; scope_type = 'user'; payload = '{}'; schema_version = 1 } } | ConvertTo-Json -Depth 3
    $codes = 1..6 | ForEach-Object -Parallel {
        (Invoke-WebRequest -Uri "{BaseUrl}/studio_settings.json" -Method POST -Headers @{ 'X-Redmine-API-Key' = $using:AdminKey } -ContentType 'application/json' -Body $using:body -SkipHttpErrorCheck).StatusCode
    } -ThrottleLimit 6
    $list = (Send-Json $AdminKey GET "/studio_settings.json?schema_type=$TR&scope_type=user" $null).Json
    $n201 = @($codes | Where-Object { $_ -eq 201 }).Count
    $n409 = @($codes | Where-Object { $_ -eq 409 }).Count
    $n500 = @($codes | Where-Object { $_ -ge 500 }).Count
    "round $round : 201=$n201 409=$n409 5xx=$n500 rows=$($list.total_count)"
    foreach ($s in $list.studio_settings) { Send-Json $AdminKey DELETE "/studio_settings/$($s.id).json" $null | Out-Null }
}
```

**期待結果:**
- 3 回とも `201=1 409=5 5xx=0 rows=1`

**備考:**
- 同時に送っても、後の要求はたいてい作成前の確認で 409 になる。データベースの重複禁止で断られたときの救済の分岐（`RecordNotUnique` を 409 にする）を通ったかは、この項目では分からない。データベースが重複を断ることは [1-42] が受け持つ
- SQLite は書き込みを 1 本ずつしか通さないので、待ちきれずに 500（`SQLite3::BusyException`）になることがある。そのときは少し待って流し直す（MySQL・PostgreSQL では起きない見込み）

### [2-40] 本人の設定の削除は物理削除・作り直せる

**確認方法:**
```powershell
(Send-Json $AdminKey DELETE "/studio_settings/$PersonalId.json" $null).Status
# 単体取得は論理削除した設定も返す（200）ので、404 なら物理削除と分かる
(Send-Json $AdminKey GET "/studio_settings/$PersonalId.json" $null).Status
@((Send-Json $AdminKey POST '/studio_settings/versions.json' @{ own = @($T) }).Json.studio_setting_versions.own).Count
$r = Send-Json $AdminKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'p'; schema_type = $T; scope_type = 'user'; payload = '{}'; schema_version = 1 } }
$r.Status; $r.Json.studio_setting.version

# 後片付け（2C で作った分を消す）
"cleanup: " + (@(
    (Send-Json $AdminKey DELETE "/studio_settings/$($r.Json.studio_setting.id).json" $null).Status
    (Send-Json $MemberKey DELETE "/studio_settings/$MemberPersonalId.json" $null).Status
    (Send-Json $MemberKey DELETE "/studio_settings/$ForMemberId.json" $null).Status
    (Send-Json $AdminKey DELETE "/studio_settings/$TeamId.json?force=1" $null).Status
    (Send-Json $AdminKey DELETE "/studio_settings/$DeletedTeamId.json?force=1" $null).Status
) -join ',')
```

**期待結果:**
- 削除: 204／取得: 404／versions の `own`: 0 件
- 作り直し: 201・`version` 1
- 後片付け: `204,204,204,204,204`（本人の設定は持ち主の member が自分で消す）

---

## 2D. 送った値の形と長さ（HTTP テスト）

形の違う値・長すぎる値を、500 や黙った取りこぼしにせず、何が悪いかの分かる 422 で断ることを確かめる。admin の API キーだけを使う。2D だけで流せる（ほかの節の変数を使わない。用意の `{ProjectId}` は使う）。作った設定は最後（[2-47]）に消す。

コントローラーが返すメッセージ（`... must be a string` など）は常に英語なので、文言まで確かめる。モデルの検証のメッセージ（`Name is too long ...` など）は利用者の言語で返るので、ここでは 422 と件数だけを確かめ、文言は Runner の [1-49] で確かめる。

### 事前準備

```powershell
$AdminKey = '{ApiKey}'
$T = "sshttp_input_" + (Get-Random)   # この節で作る設定の schema_type（実行ごとに変える）
$ProjectId = {ProjectId}   # 用意で作ったプロジェクト

# 本文をそのまま送る（形の違う JSON・XML を送るため）。$args は PowerShell の自動変数なので使わない
function Send-Raw($method, $path, $body, $ct = 'application/json') {
    $req = @{ Uri = "{BaseUrl}$path"; Method = $method; Headers = @{ 'X-Redmine-API-Key' = $AdminKey }; ContentType = $ct; SkipHttpErrorCheck = $true }
    if ($null -ne $body) { $req.Body = [Text.Encoding]::UTF8.GetBytes($body) }
    $r = Invoke-WebRequest @req
    $json = $null
    if ($ct -eq 'application/json' -and $r.Content) { $json = $r.Content | ConvertFrom-Json }
    [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $json; Raw = [string]$r.Content }
}
function Send-Json($method, $path, $obj) { Send-Raw $method $path ($obj | ConvertTo-Json -Depth 5 -Compress) }
function Errs($r) { ($r.Json.errors) -join ' | ' }

# 更新・削除・復元に使う設定（版を 2 にして、履歴の 1 へ戻せるようにする）
$base = Send-Json POST '/studio_settings.json' @{ studio_setting = @{ name = 'n'; schema_type = $T; scope_type = 'global'; payload = '{}'; schema_version = 0 } }
$InputId = $base.Json.studio_setting.id
$Created = [Collections.Generic.List[int]]::new()   # この節で作った設定の id（[2-47] で消す）
$Created.Add($InputId)
(Send-Json PUT "/studio_settings/$InputId.json" @{ studio_setting = @{ name = 'n2' } }).Status
```

**期待結果:** `200`（`$InputId` が入っている）

### [2-41] studio_setting が無い・空・項目をまとめたものでない → 422

**確認方法:**
```powershell
Errs (Send-Raw POST '/studio_settings.json' '{"x":1}')
Errs (Send-Raw POST '/studio_settings.json' '{"studio_setting":{}}')
Errs (Send-Raw POST '/studio_settings.json' '{"studio_setting":"abc"}')
Errs (Send-Raw POST '/studio_settings.json' '{"studio_setting":[1,2]}')
Errs (Send-Raw PUT "/studio_settings/$InputId.json" '{"studio_setting":"abc"}')
(Send-Raw POST '/studio_settings.json' '{"studio_setting":"abc"}').Status
```

**期待結果:**
- `studio_setting is required` が 2 回
- `studio_setting must be an object` が 3 回
- `422`

### [2-42] 文字列で受ける項目が文字列でない → 422（悪い所をすべて返し、何も作らない）

**確認方法:**
```powershell
$r = Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":{"a":1},"schema_type":"' + $T + '_s","scope_type":"global","schema_version":0,"payload":{"a":1}}}')
$r.Status; Errs $r
Errs (Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":"n","schema_type":"' + $T + '_s","scope_type":"global","schema_version":0,"payload":5}}'))
Errs (Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":"n","schema_type":["' + $T + '"],"scope_type":true,"schema_version":0}}'))
@((Invoke-RestMethod -Uri "{BaseUrl}/studio_settings.json?key=$AdminKey&schema_type=${T}_s").studio_settings).Count
```

**期待結果:**
- `422` と `name must be a string | payload must be a string`
- `payload must be a string`
- `schema_type must be a string | scope_type must be a string`
- `0`（どれも作られていない。`payload` がオブジェクトでも、中身を捨てて作ることはしない）

### [2-43] 整数で受ける項目が整数として読めない・範囲の外 → 422

**確認方法:**
```powershell
Errs (Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":"n","schema_type":"' + $T + '_i","scope_type":"project","scope_id":"abc","schema_version":0}}'))
Errs (Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":"n","schema_type":"' + $T + '_i","scope_type":"global","schema_version":1.5}}'))
Errs (Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":"n","schema_type":"' + $T + '_i","scope_type":"global","schema_version":{"a":1}}}'))
Errs (Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":"n","schema_type":"' + $T + '_i","scope_type":"global","schema_version":99999999999}}'))
# 数の文字列・空は受ける（XML では数も文字列で届く）
$ok = Send-Raw POST '/studio_settings.json' ('{"studio_setting":{"name":"n","schema_type":"' + $T + '_i","scope_type":"global","scope_id":"","schema_version":"2"}}')
$ok.Status; $ok.Json.studio_setting.schema_version
$Created.Add($ok.Json.studio_setting.id)
```

**期待結果:**
- `scope_id must be an integer`
- `schema_version must be an integer` が 3 回（小数・オブジェクト・整数の列に入らない数）
- `201`・`2`

### [2-44] name・schema_type が 255 文字を超える → 422（255 文字までは作れる）

SQLite は列の長さを見ないので、DB に任せず検証で 422 にしていることを、どの DB でも確かめる。

**確認方法:**
```powershell
$long = 'x' * 256
$r = Send-Json POST '/studio_settings.json' @{ studio_setting = @{ name = $long; schema_type = $long; scope_type = 'global'; schema_version = 0 } }
$r.Status; @($r.Json.errors).Count
$r = Send-Json POST '/studio_settings.json' @{ studio_setting = @{ name = ('y' * 255); schema_type = "${T}_l".PadRight(255, 'z'); scope_type = 'global'; schema_version = 0 } }
$r.Status; "$($r.Json.studio_setting.name.Length) $($r.Json.studio_setting.schema_type.Length)"
$Created.Add($r.Json.studio_setting.id)
```

**期待結果:**
- `422`・`2`（name と schema_type の 2 件）
- `201`・`255 255`

### [2-45] comment・version の形と長さ（更新・削除・復元）→ 422

**確認方法:**
```powershell
Errs (Send-Json PUT "/studio_settings/$InputId.json" @{ studio_setting = @{ name = 'n3'; comment = @{ a = 1 } } })
Errs (Send-Json PUT "/studio_settings/$InputId.json" @{ studio_setting = @{ name = 'n3'; comment = ('c' * 256) } })
(Send-Json PUT "/studio_settings/$InputId.json" @{ studio_setting = @{ name = 'n3'; comment = ('c' * 255) } }).Status
Errs (Send-Raw DELETE "/studio_settings/$InputId.json?comment=$('c' * 256)" $null)
Errs (Send-Raw DELETE "/studio_settings/$InputId.json?comment[a]=1" $null)
Errs (Send-Raw POST "/studio_settings/$InputId/restore.json?version=3&comment[a]=1" $null)
Errs (Send-Raw POST "/studio_settings/$InputId/restore.json?version=1&comment=$('c' * 256)" $null)
Errs (Send-Raw POST "/studio_settings/$InputId/restore.json?version[a]=1" $null)
# 断ったときは何も変わらない（消えていない・版は 3 のまま）
$s = (Send-Raw GET "/studio_settings/$InputId.json" $null).Json.studio_setting
"$($null -eq $s.deleted_on) v$($s.version)"
```

**期待結果:**
- `comment must be a string`
- `comment is too long (maximum is 255 characters)`
- `200`
- `comment is too long (maximum is 255 characters)`
- `comment must be a string`
- `comment must be a string`（版 3 は今の版だが、今の版と同じかを確かめるより先に返す）
- `comment is too long (maximum is 255 characters)`
- `version must be an integer`
- `True v3`

### [2-46] project スコープは実在するプロジェクトに付ける → 422

**確認方法:**
```powershell
$p = @{ name = 'n'; scope_type = 'project'; schema_version = 0 }
$r1 = Send-Json POST '/studio_settings.json' @{ studio_setting = $p + @{ schema_type = "${T}_p1" } }
$r2 = Send-Json POST '/studio_settings.json' @{ studio_setting = $p + @{ schema_type = "${T}_p2"; scope_id = 0 } }
$r3 = Send-Json POST '/studio_settings.json' @{ studio_setting = $p + @{ schema_type = "${T}_p3"; scope_id = 999999 } }
"$($r1.Status)/$(@($r1.Json.errors).Count) $($r2.Status)/$(@($r2.Json.errors).Count) $($r3.Status)/$(@($r3.Json.errors).Count)"
$ok = Send-Json POST '/studio_settings.json' @{ studio_setting = $p + @{ schema_type = "${T}_p4"; scope_id = $ProjectId } }
$ok.Status
$ProjSettingId = $ok.Json.studio_setting.id
$Created.Add($ProjSettingId)
# いないプロジェクトへの付け替えも断る
$u = Send-Json PUT "/studio_settings/$ProjSettingId.json" @{ studio_setting = @{ scope_id = 999999 } }
"$($u.Status)/$(@($u.Json.errors).Count)"
# 範囲を project へ変えるときも、scope_id のプロジェクトを確かめる
$g = Send-Json POST '/studio_settings.json' @{ studio_setting = @{ name = 'n'; schema_type = "${T}_g"; scope_type = 'global'; scope_id = 999999; schema_version = 0 } }
$g.Status
$Created.Add($g.Json.studio_setting.id)
$u = Send-Json PUT "/studio_settings/$($g.Json.studio_setting.id).json" @{ studio_setting = @{ scope_type = 'project' } }
"$($u.Status)/$(@($u.Json.errors).Count)"
```

**期待結果:**
- `422/1 422/1 422/1`（`scope_id` が無い・0・いない ID）
- `201`
- `422/1`
- `201`
- `422/1`

### [2-47] XML でも同じに断る・後片付け

**確認方法:**
```powershell
$x = Send-Raw POST '/studio_settings.xml' "<studio_setting><name>n</name><schema_type>${T}_x</schema_type><scope_type>global</scope_type><schema_version>0</schema_version><payload><a>1</a></payload></studio_setting>" 'application/xml'
$x.Status; "$($x.Raw -match '<error>payload must be a string</error>') $([regex]::Matches($x.Raw, '<error>').Count)"

# 後片付け（この節で作った分を消す）
"cleanup: " + (@($Created | ForEach-Object { (Send-Raw DELETE "/studio_settings/$_.json?force=1" $null).Status }) -join ',')
```

**期待結果:**
- `422`・`True 1`
- 後片付け: `204` が 5 回（`$T`・`${T}_i`・`${T}_l`…・`${T}_p4`・`${T}_g`）

---

## 2E. 読める範囲（HTTP テスト）

project スコープの設定の読める範囲を、API の外から確かめる。だれ×読める範囲の種類の「読めるか・書けるか」、一覧の絞り込み（`usable_in_project_id`）、見えないプロジェクトを返さない・消さない、422、`force`、履歴・［復元］・409、割り当て・本人の一覧・版の問い合わせ、XML、global・本人の設定が今のままであること。Redmine 5.x / 6.x / 7.x のそれぞれで流す。プロジェクトの削除で外れることは、Runner の [1-61] で確かめる。

2E は、2E の用意で作る利用者・プロジェクトと admin の API キーだけを使う（ほかの節の変数を使わない）。[2-48] から [2-60] まで、上から順に流す（前の項目で作った設定と、その状態を後の項目で使う）。

**2E の用意（共通の用意の後、2E の前に Runner で 1 回）:**
共通の用意と同じく、作る物はどれも `sshttp` で始まる名前にしてあり、共通の後片付けでまとめて消える。最後の行の JSON の値を、2E の事前準備の `{RsHome}`・`{RsOwnerKey}` などに入れる。

- プロジェクト：RsHome（設定の範囲。非公開）、RsShare（読める範囲に選ぶ。公開）、RsSecret（admin だけが見える。非公開・メンバーなし）、RsOther（だれもメンバーでない。公開）。どれもモジュールは「チケットトラッキング」だけ
- 利用者：rs_owner（RsHome のメンバー。ロールはチケットの追加ができる）、rs_sharer（RsShare のメンバー。ロールはチケットの追加ができない）、rs_outsider（どこのメンバーでもない）。どちらのロールも「表示できるユーザー」はすべて
- [2-51] だけで使う物：RsNoTrk（非公開）と rs_notrk（RsNoTrk のメンバー。ロールはチケットの追加ができるが、追加できるトラッカーが 1 つも無い）

```ruby
admin = User.find(1)
User.current = admin
sfx = SecureRandom.hex(3)
editor = Role.create!(name: "SSHTTP_RsEditor_#{sfx}", permissions: [:view_issues, :add_issues], users_visibility: 'all')
reader = Role.create!(name: "SSHTTP_RsReader_#{sfx}", permissions: [:view_issues], users_visibility: 'all')
notrk_role = Role.create!(name: "SSHTTP_RsNoTrk_#{sfx}", permissions: [:view_issues, :add_issues], users_visibility: 'all',
                         permissions_all_trackers: { 'add_issues' => '0' }, permissions_tracker_ids: { 'add_issues' => [] })
mk_user = ->(name) {
  u = User.new(login: "sshttp_rs#{name}_#{sfx}", firstname: 'SSHTTP', lastname: "rs#{name}", mail: "sshttp_rs#{name}_#{sfx}@example.com")
  u.password = u.password_confirmation = 'password123'
  u.save!
  u
}
owner = mk_user.call('owner')
sharer = mk_user.call('sharer')
outsider = mk_user.call('outsider')
notrk = mk_user.call('notrk')
# チケットのモジュールを明示する（[2-51] の creatable が、DB の「新しいプロジェクトの既定のモジュール」で変わらないように）
mk_project = ->(name, is_public) {
  pr = Project.new(name: "SSHTTP_Rs#{name}_#{sfx}", identifier: "sshttp-rs#{name.downcase}-#{sfx}", is_public: is_public)
  pr.enabled_module_names = ['issue_tracking']
  pr.save!
  pr
}
home = mk_project.call('Home', false)
share = mk_project.call('Share', true)
secret = mk_project.call('Secret', false)
other = mk_project.call('Other', true)
notrk_project = mk_project.call('NoTrk', false)
Member.create!(principal: owner, project: home, roles: [editor])
Member.create!(principal: sharer, project: share, roles: [reader])
Member.create!(principal: notrk, project: notrk_project, roles: [notrk_role])
key = ->(u) { Token.create!(user: u, action: 'api').value }
puts({ RsHome: home.id, RsShare: share.id, RsSecret: secret.id, RsOther: other.id, RsNoTrk: notrk_project.id,
       RsSharerId: sharer.id, RsOutsiderId: outsider.id,
       RsOwnerKey: key.call(owner), RsSharerKey: key.call(sharer), RsOutsiderKey: key.call(outsider), RsNoTrkKey: key.call(notrk) }.to_json)
```

### 事前準備

```powershell
$AdminKey = '{ApiKey}'
$OwnerKey = '{RsOwnerKey}'
$SharerKey = '{RsSharerKey}'
$OutsiderKey = '{RsOutsiderKey}'
$NoTrkKey = '{RsNoTrkKey}'
$RsHome = {RsHome}
$RsShare = {RsShare}
$RsSecret = {RsSecret}
$RsOther = {RsOther}
$RsNoTrk = {RsNoTrk}
$RsSharerId = {RsSharerId}
$RsOutsiderId = {RsOutsiderId}
$RT = "sshttp_rs_" + (Get-Random)   # この節で作る設定の schema_type（実行ごとに変える）

# だれかの API キーで送る。$body は文字列ならそのまま、ほかは JSON にする
function Send-As($key, $method, $path, $body = $null, $ct = 'application/json') {
    $req = @{ Uri = "{BaseUrl}$path"; Method = $method; Headers = @{ 'X-Redmine-API-Key' = $key }; ContentType = $ct; SkipHttpErrorCheck = $true }
    if ($null -ne $body) {
        $text = if ($body -is [string]) { $body } else { $body | ConvertTo-Json -Depth 6 -Compress }
        $req.Body = [Text.Encoding]::UTF8.GetBytes($text)
    }
    $r = Invoke-WebRequest @req
    $json = $null
    if ($ct -eq 'application/json' -and $r.Content) { $json = $r.Content | ConvertFrom-Json }
    [pscustomobject]@{ Status = [int]$r.StatusCode; Json = $json; Raw = [string]$r.Content }
}
# 返事の readable_projects の id をカンマでつなぐ
function Get-RpIds($s) { (@($s.readable_projects) | ForEach-Object { $_.id }) -join ',' }
function Test-HasKey($obj, $name) { $obj.PSObject.Properties.Name -contains $name }
# owner が RsHome の project の設定を作る（$ids が $null なら readable_project_ids を送らない）
function New-RsSetting($label, $readableScope, $ids = $null) {
    $s = @{ name = "rs_$label"; schema_type = $RT; scope_type = 'project'; scope_id = $RsHome; payload = '{}'; schema_version = 0; readable_scope = $readableScope }
    if ($null -ne $ids) { $s.readable_project_ids = @($ids) }
    Send-As $OwnerKey POST '/studio_settings.json?include=readable_projects' @{ studio_setting = $s }
}
```

### [2-48] 作成：読める範囲を付けて作る・返事の項目

**確認方法:**
```powershell
# 重複をまとめ、範囲のプロジェクト自身（RsHome）は外す
$c = New-RsSetting 'p' 'projects' @($RsShare, $RsShare, $RsHome)
$SP = $c.Json.studio_setting.id
"$($c.Status) $($c.Json.studio_setting.readable_scope) [$(Get-RpIds $c.Json.studio_setting)] $($c.Json.studio_setting.editable)"
# readable_scope を省くと members。include が無ければ readable_projects を返さない
$m = Send-As $OwnerKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'rs_m'; schema_type = $RT; scope_type = 'project'; scope_id = $RsHome; payload = '{}'; schema_version = 0 } }
$SM = $m.Json.studio_setting.id
"$($m.Status) $($m.Json.studio_setting.readable_scope) $(Test-HasKey $m.Json.studio_setting 'readable_projects')"
$SA = (New-RsSetting 'a' 'all').Json.studio_setting.id
$SG = (Send-As $OwnerKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'rs_g'; schema_type = $RT; scope_type = 'global'; payload = '{}'; schema_version = 0 } }).Json.studio_setting.id
# members の設定に include を付けると、空の配列
$s = (Send-As $OwnerKey GET "/studio_settings/$SM.json?include=readable_projects").Json.studio_setting
"[$(Get-RpIds $s)] $(Test-HasKey $s 'readable_projects')"
```

**期待結果:**
- `201 projects [{RsShare}] True`
- `201 members False`
- `[] True`

### [2-49] 読めるか・書けるか（だれ×読める範囲の種類）

**確認方法:**
```powershell
$who = [ordered]@{ admin = $AdminKey; owner = $OwnerKey; sharer = $SharerKey; outsider = $OutsiderKey }
# 1 件取得：200 なら editable で W（書ける）／R（読むだけ）、ほかは状態コード
foreach ($row in @(@('members', $SM), @('projects', $SP), @('all', $SA), @('global', $SG))) {
    $cells = foreach ($k in $who.Keys) {
        $g = Send-As $who[$k] GET "/studio_settings/$($row[1]).json"
        $e = if ($g.Status -eq 200) { if ($g.Json.studio_setting.editable) { 'W' } else { 'R' } } else { $g.Status }
        "$k=$e"
    }
    "$($row[0]): $($cells -join ' ')"
}
# 一覧：見える設定の名前と W／R
foreach ($k in $who.Keys) {
    $l = (Send-As $who[$k] GET "/studio_settings.json?schema_type=$RT").Json.studio_settings
    "${k}: " + ((@($l) | ForEach-Object { "$($_.name)/$(if ($_.editable) { 'W' } else { 'R' })" }) -join ',')
}
# 範囲のプロジェクト（非公開の RsHome）が見えない人には、scope_id が null で返る（scope_type はそのまま）
function Format-ScopeId($v) { if ($null -eq $v) { 'null' } else { $v } }
foreach ($k in $who.Keys) {
    $s = (Send-As $who[$k] GET "/studio_settings/$SA.json").Json.studio_setting
    "${k}: $($s.scope_type) $(Format-ScopeId $s.scope_id)"
}
$l = (Send-As $OutsiderKey GET "/studio_settings.json?schema_type=$RT").Json.studio_settings
"list: " + ((@($l) | Where-Object { $_.id -eq $SA } | ForEach-Object { Format-ScopeId $_.scope_id }) -join ',')
$h = (Send-As $OutsiderKey GET "/studio_settings/$SA/histories.json").Json.studio_setting_histories
"histories: " + ((@($h) | ForEach-Object { Format-ScopeId $_.scope_id }) -join ',')
# scope_id で絞り込んでも、見えないプロジェクトの番号では project の設定は出ない（null にした番号を探れない）
foreach ($k in $who.Keys) {
    $l = (Send-As $who[$k] GET "/studio_settings.json?schema_type=$RT&scope_type=project&scope_id=$RsHome").Json.studio_settings
    "filter ${k}: " + ((@($l) | ForEach-Object { $_.name } | Sort-Object) -join ',')
}
# 一覧でも include=readable_projects で、選んだプロジェクトが付く
$l = (Send-As $SharerKey GET "/studio_settings.json?schema_type=$RT&include=readable_projects").Json.studio_settings
"list include: " + ((@($l) | Where-Object { $_.id -eq $SP } | ForEach-Object { Get-RpIds $_ }) -join ',')
```

**期待結果:**
- `members: admin=W owner=W sharer=403 outsider=403`
- `projects: admin=W owner=W sharer=R outsider=403`
- `all: admin=W owner=W sharer=R outsider=R`
- `global: admin=W owner=W sharer=W outsider=W`（global は今のまま）
- `admin: rs_p/W,rs_m/W,rs_a/W,rs_g/W`
- `owner: rs_p/W,rs_m/W,rs_a/W,rs_g/W`
- `sharer: rs_p/R,rs_a/R,rs_g/W`
- `outsider: rs_a/R,rs_g/W`
- `admin: project {RsHome}`
- `owner: project {RsHome}`
- `sharer: project null`
- `outsider: project null`
- `list: null`
- `histories: null`
- `filter admin: rs_a,rs_m,rs_p`
- `filter owner: rs_a,rs_m,rs_p`
- `filter sharer: `（RsHome が見えないので、読める rs_p・rs_a も出ない）
- `filter outsider: `
- `list include: {RsShare}`

### [2-50] 読むだけの人の書き込み → 403（読むことはできる）

**確認方法:**
```powershell
# sharer は $SP を読めるが、範囲のプロジェクト（RsHome）のメンバーではない
$ops = [ordered]@{
    'PUT'           = { Send-As $SharerKey PUT "/studio_settings/$SP.json" @{ studio_setting = @{ name = 'x' } } }
    'DELETE'        = { Send-As $SharerKey DELETE "/studio_settings/$SP.json" }
    'DELETE_force'  = { Send-As $SharerKey DELETE "/studio_settings/$SP.json?force=1" }
    'restore'       = { Send-As $SharerKey POST "/studio_settings/$SP/restore.json" @{ version = 1 } }
    'history_DEL'   = { Send-As $SharerKey DELETE "/studio_settings/$SP/histories/1.json" }
    'users_PUT'     = { Send-As $SharerKey PUT "/studio_settings/$SP/users.json" @{ user_ids = @() } }
    'users_POST'    = { Send-As $SharerKey POST "/studio_settings/$SP/users/$RsSharerId.json" }
    'users_DELETE'  = { Send-As $SharerKey DELETE "/studio_settings/$SP/users/$RsSharerId.json" }
    'histories_GET' = { Send-As $SharerKey GET "/studio_settings/$SP/histories.json" }
    'users_GET'     = { Send-As $SharerKey GET "/studio_settings/$SP/users.json" }
}
($ops.Keys | ForEach-Object { "$_=$((& $ops[$_]).Status)" }) -join ' '
# 作成も、範囲のプロジェクトのメンバーでなければ 403
(Send-As $SharerKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'x'; schema_type = $RT; scope_type = 'project'; scope_id = $RsHome; payload = '{}'; schema_version = 0 } }).Status
# 何も変わっていない
$s = (Send-As $AdminKey GET "/studio_settings/$SP.json").Json.studio_setting
"$($s.name) v$($s.version) $($null -eq $s.deleted_on)"
```

**期待結果:**
- `PUT=403 DELETE=403 DELETE_force=403 restore=403 history_DEL=403 users_PUT=403 users_POST=403 users_DELETE=403 histories_GET=200 users_GET=200`
- `403`
- `rs_p v1 True`

### [2-51] 一覧の絞り込み usable_in_project_id

**確認方法:**
```powershell
function Get-Usable($key, $projectId) {
    $r = Send-As $key GET "/studio_settings.json?schema_type=$RT&usable_in_project_id=$projectId"
    "$($r.Status) [$((@($r.Json.studio_settings) | ForEach-Object { $_.name }) -join ',')] total=$($r.Json.total_count) creatable=$($r.Json.creatable)"
}
Get-Usable $OwnerKey $RsHome
Get-Usable $SharerKey $RsShare
Get-Usable $OutsiderKey $RsOther
Get-Usable $OutsiderKey $RsSecret
Get-Usable $OutsiderKey 999999
Get-Usable $AdminKey $RsSecret
# チケットの追加はできるが、追加できるトラッカーが無い人は false（新しいチケットの項目 API とそろえる）
Get-Usable $NoTrkKey $RsNoTrk
# 整数でなければ 422。空の値は絞り込みなし（creatable も返さない）
$bad = Send-As $AdminKey GET "/studio_settings.json?usable_in_project_id=abc"
"$($bad.Status) $($bad.Json.errors -join ' | ')"
$none = Send-As $AdminKey GET "/studio_settings.json?schema_type=$RT&usable_in_project_id="
"$($none.Json.total_count) $(Test-HasKey $none.Json 'creatable')"
# nometa では、total_count などと同じく creatable も出ない
$nm = Send-As $OwnerKey GET "/studio_settings.json?schema_type=$RT&usable_in_project_id=$RsHome&nometa=1"
"$($nm.Status) $(Test-HasKey $nm.Json 'creatable') $(Test-HasKey $nm.Json 'total_count')"
```

**期待結果:**
- `200 [rs_p,rs_m,rs_a,rs_g] total=4 creatable=True`（範囲が RsHome・`projects`・`all`・global）
- `200 [rs_p,rs_a,rs_g] total=3 creatable=False`（rs_sharer のロールはチケットを追加できない）
- `200 [rs_a,rs_g] total=2 creatable=…`（`creatable` は DB の「非メンバー」ロールの権限で変わるので見ない）
- `200 [] total=0 creatable=False`（見えないプロジェクトは 0 件。global も返さない）
- `200 [] total=0 creatable=False`（無いプロジェクトも同じ）
- `200 [rs_a,rs_g] total=2 creatable=True`（admin には RsSecret が見える）
- `200 [rs_a,rs_g] total=2 creatable=False`（rs_notrk は追加できるトラッカーが無い）
- `422 usable_in_project_id must be an integer`
- `4 False`
- `200 False False`

### [2-52] 見えないプロジェクトを返さない・消さない・送ったものはすべて確かめる

**確認方法:**
```powershell
# admin が、rs_owner から見えない RsSecret を足す
$a = Send-As $AdminKey PUT "/studio_settings/$SP.json?include=readable_projects" @{ studio_setting = @{ readable_project_ids = @($RsShare, $RsSecret) } }
"$($a.Status) [$(Get-RpIds $a.Json.studio_setting)]"
# rs_owner には RsSecret が出ない
"[$(Get-RpIds (Send-As $OwnerKey GET "/studio_settings/$SP.json?include=readable_projects").Json.studio_setting)]"
# rs_owner が一覧を空にして保存しても、RsSecret は残る
$o = Send-As $OwnerKey PUT "/studio_settings/$SP.json?include=readable_projects" @{ studio_setting = @{ readable_project_ids = @() } }
"$($o.Status) [$(Get-RpIds $o.Json.studio_setting)]"
"[$(Get-RpIds (Send-As $AdminKey GET "/studio_settings/$SP.json?include=readable_projects").Json.studio_setting)]"
# 省けば変えない
$n = Send-As $OwnerKey PUT "/studio_settings/$SP.json" @{ studio_setting = @{ name = 'rs_p2' } }
"$($n.Status) [$(Get-RpIds (Send-As $AdminKey GET "/studio_settings/$SP.json?include=readable_projects").Json.studio_setting)]"
# 見えるプロジェクトは足せる。更新の返事にも editable が入る
$r = Send-As $OwnerKey PUT "/studio_settings/$SP.json?include=readable_projects" @{ studio_setting = @{ readable_project_ids = @($RsShare) } }
"$($r.Status) [$(Get-RpIds $r.Json.studio_setting)] $($r.Json.studio_setting.editable)"
# 今の一覧にある、rs_owner から見えない RsSecret を送っても 422（一覧にあるかを探れないように）。一覧も版も変わらない
$before = (Send-As $AdminKey GET "/studio_settings/$SP.json").Json.studio_setting.version
$y = Send-As $OwnerKey PUT "/studio_settings/$SP.json" @{ studio_setting = @{ readable_project_ids = @($RsShare, $RsSecret) } }
$s = (Send-As $AdminKey GET "/studio_settings/$SP.json?include=readable_projects").Json.studio_setting
"$($y.Status)/$(@($y.Json.errors).Count) [$(Get-RpIds $s)] $($s.version -eq $before)"
# 見えない・無いプロジェクトを新しく足すと 422（同じメッセージ）。何も変わらない
$SX = (New-RsSetting 'x' 'projects' @($RsShare)).Json.studio_setting.id
$x1 = Send-As $OwnerKey PUT "/studio_settings/$SX.json" @{ studio_setting = @{ readable_project_ids = @($RsShare, $RsSecret) } }
$x2 = Send-As $OwnerKey PUT "/studio_settings/$SX.json" @{ studio_setting = @{ readable_project_ids = @($RsShare, 999999) } }
"$($x1.Status)/$(@($x1.Json.errors).Count) $($x2.Status)/$(@($x2.Json.errors).Count) $(($x1.Json.errors[0] -replace '[\d, ]+$', '') -eq ($x2.Json.errors[0] -replace '[\d, ]+$', ''))"
$s = (Send-As $AdminKey GET "/studio_settings/$SX.json?include=readable_projects").Json.studio_setting
"v$($s.version) [$(Get-RpIds $s)]"
```

**期待結果:**
- `200 [{RsShare},{RsSecret}]`
- `[{RsShare}]`
- `200 []`
- `[{RsSecret}]`
- `200 [{RsSecret}]`
- `200 [{RsShare}] True`（rs_owner への返事。admin から見ると RsShare・RsSecret）
- `422/1 [{RsShare},{RsSecret}] True`
- `422/1 422/1 True`
- `v1 [{RsShare}]`

### [2-53] 読める範囲の書き込みの 422

モデルの検証のメッセージ（`Readable …`）は利用者の言語で返るので、422 と件数だけを見る（文言は Runner の [1-58]・[1-59]）。コントローラーのメッセージは文言まで見る。

**確認方法:**
```powershell
$p = @{ name = 'n'; schema_type = "${RT}_bad"; scope_type = 'project'; scope_id = $RsHome; payload = '{}'; schema_version = 0 }
function Merge-Attrs($extra) { $h = $p.Clone(); foreach ($k in $extra.Keys) { $h[$k] = $extra[$k] }; @{ studio_setting = $h } }
$cases = [ordered]@{
    bogus       = @{ readable_scope = 'everyone' }
    upper       = @{ readable_scope = 'ALL' }
    null        = @{ readable_scope = $null }
    global_all  = @{ scope_type = 'global'; scope_id = $null; readable_scope = 'all' }
    ids_all     = @{ readable_scope = 'all'; readable_project_ids = @($RsShare) }
    ids_members = @{ readable_project_ids = @() }
    ids_101     = @{ readable_scope = 'projects'; readable_project_ids = @(1..101 | ForEach-Object { 900000 + $_ }) }
}
($cases.Keys | ForEach-Object { $r = Send-As $AdminKey POST '/studio_settings.json' (Merge-Attrs $cases[$_]); "$_=$($r.Status)/$(@($r.Json.errors).Count)" }) -join ' '
# 形の誤り（コントローラーのメッセージ）
(Send-As $AdminKey POST '/studio_settings.json' (Merge-Attrs @{ readable_scope = 5 })).Json.errors -join ' | '
(Send-As $AdminKey POST '/studio_settings.json' (Merge-Attrs @{ readable_scope = 'projects'; readable_project_ids = 5 })).Json.errors -join ' | '
(Send-As $AdminKey POST '/studio_settings.json' (Merge-Attrs @{ readable_scope = 'projects'; readable_project_ids = @{ a = 1 } })).Json.errors -join ' | '
@((Send-As $AdminKey GET "/studio_settings.json?schema_type=${RT}_bad").Json.studio_settings).Count
# カンマ区切りの文字列も受ける。重複は、まとめた後で数える（同じ ID 101 個は 1 個）
$ok1 = Send-As $AdminKey POST '/studio_settings.json?include=readable_projects' @{ studio_setting = $p + @{ readable_scope = 'projects'; readable_project_ids = "$RsShare,$RsShare" } }
$ok2 = Send-As $AdminKey POST '/studio_settings.json?include=readable_projects' @{ studio_setting = $p + @{ readable_scope = 'projects'; readable_project_ids = @(@($RsShare) * 101) } }
"$($ok1.Status) [$(Get-RpIds $ok1.Json.studio_setting)] $($ok2.Status) [$(Get-RpIds $ok2.Json.studio_setting)]"
```

**期待結果:**
- `bogus=422/1 upper=422/1 null=422/1 global_all=422/1 ids_all=422/1 ids_members=422/1 ids_101=422/1`
- `readable_scope must be a string`
- `readable_project_ids must be an array of integers`
- `readable_project_ids must be an array of integers`
- `0`（どれも作られていない）
- `201 [{RsShare}] 201 [{RsShare}]`（この 2 件は `${RT}_bad` の名前で残る。共通の後片付けで消える）

### [2-54] projects 以外にすると一覧が空・範囲の付け替えで外れる

**確認方法:**
```powershell
# $SP は今 RsShare・RsSecret（[2-52]）。rs_owner が all にすると、見えない RsSecret も含めて空になる
$u = Send-As $OwnerKey PUT "/studio_settings/$SP.json?include=readable_projects" @{ studio_setting = @{ readable_scope = 'all' } }
"$($u.Status) $($u.Json.studio_setting.readable_scope) [$(Get-RpIds $u.Json.studio_setting)]"
# projects に戻しても、前の一覧は戻らない
$u = Send-As $OwnerKey PUT "/studio_settings/$SP.json" @{ studio_setting = @{ readable_scope = 'projects' } }
"$($u.Status) [$(Get-RpIds (Send-As $AdminKey GET "/studio_settings/$SP.json?include=readable_projects").Json.studio_setting)]"
# admin が範囲を RsShare へ付け替えると、RsShare は一覧から外れる
$SY = (New-RsSetting 'y' 'projects' @($RsShare, $RsOther)).Json.studio_setting.id
$u = Send-As $AdminKey PUT "/studio_settings/$SY.json?include=readable_projects" @{ studio_setting = @{ scope_id = $RsShare } }
"$($u.Status) [$(Get-RpIds $u.Json.studio_setting)]"
```

**期待結果:**
- `200 all []`
- `200 []`
- `200 [{RsOther}]`

### [2-55] force は project の範囲では admin だけ・論理削除した設定の履歴は消せない

**確認方法:**
```powershell
$SZ = (New-RsSetting 'z' 'members').Json.studio_setting.id
(Send-As $OwnerKey PUT "/studio_settings/$SZ.json" @{ studio_setting = @{ name = 'rs_z2' } }).Status
(Send-As $OwnerKey DELETE "/studio_settings/$SZ.json?force=1").Status    # メンバーの物理削除
(Send-As $OwnerKey DELETE "/studio_settings/$SZ.json").Status            # 論理削除はできる
$h = Send-As $OwnerKey DELETE "/studio_settings/$SZ/histories/1.json"
"$($h.Status) $($h.Json.errors -join ' | ')"
@((Send-As $OwnerKey GET "/studio_settings/$SZ/histories.json").Json.studio_setting_histories).Count
# global の force は今までどおり（書ける人ならだれでも）
$G2 = (Send-As $OwnerKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'rs_g2'; schema_type = $RT; scope_type = 'global'; payload = '{}'; schema_version = 0 } }).Json.studio_setting.id
(Send-As $OutsiderKey DELETE "/studio_settings/$G2.json?force=1").Status
(Send-As $AdminKey DELETE "/studio_settings/$SZ.json?force=1").Status
(Send-As $AdminKey GET "/studio_settings/$SZ.json").Status
```

**期待結果:**
- `200`
- `403`
- `204`
- `422 Cannot delete a version of a deleted setting`
- `3`（作成・更新・削除。消えていない）
- `204`
- `204`（admin は物理削除できる）
- `404`

### [2-56] 履歴に写る・［復元］で戻らない・409 にも入る

**確認方法:**
```powershell
$SH = (New-RsSetting 'h' 'members').Json.studio_setting.id                                                         # 履歴 1
(Send-As $OwnerKey PUT "/studio_settings/$SH.json" @{ studio_setting = @{ readable_scope = 'projects'; readable_project_ids = @($RsShare); payload = '{"v":2}' } }).Status   # 履歴 2
$r = Send-As $OwnerKey PUT "/studio_settings/$SH.json" @{ studio_setting = @{ readable_scope = 'all'; payload = '{"v":3}' } }                                              # 履歴 3
"$($r.Status) v$($r.Json.studio_setting.version)"
# 読める範囲の人（rs_sharer）も履歴を読める。各版の時点の読める範囲が写り、editable は入らない
$hs = (Send-As $SharerKey GET "/studio_settings/$SH/histories.json?include=readable_projects").Json.studio_setting_histories
(@($hs) | ForEach-Object { "$($_.version):$($_.readable_scope)[$(Get-RpIds $_)]$(Test-HasKey $_ 'editable')" }) -join ' '
$h2 = (Send-As $SharerKey GET "/studio_settings/$SH/histories/2.json?include=readable_projects").Json.studio_setting_history
"$($h2.readable_scope) [$(Get-RpIds $h2)]"
$h1 = (Send-As $SharerKey GET "/studio_settings/$SH/histories/1.json").Json.studio_setting_history
"$($h1.readable_scope) $(Test-HasKey $h1 'readable_projects')"
# 版 2 に復元しても、読める範囲は all のまま（中身だけ戻る）
$rs = Send-As $OwnerKey POST "/studio_settings/$SH/restore.json?include=readable_projects" @{ version = 2 }
"$($rs.Status) $($rs.Json.studio_setting.readable_scope) [$(Get-RpIds $rs.Json.studio_setting)] $($rs.Json.studio_setting.editable) $($rs.Json.studio_setting.payload)"
$h4 = (Send-As $OwnerKey GET "/studio_settings/$SH/histories/4.json").Json.studio_setting_history
"$($h4.change_type) $($h4.readable_scope)"
# 古い版で更新 → 409。本文にも readable_scope・editable・readable_projects が入る
$c = Send-As $OwnerKey PUT "/studio_settings/$SH.json?include=readable_projects" @{ studio_setting = @{ name = 'x'; expected_version = 1 } }
"$($c.Status) $($c.Json.studio_setting.readable_scope) $($c.Json.studio_setting.editable) $(Test-HasKey $c.Json.studio_setting 'readable_projects')"
```

**期待結果:**
- `200`
- `200 v3`
- `3:all[]False 2:projects[{RsShare}]False 1:members[]False`
- `projects [{RsShare}]`
- `members False`
- `200 all [] True {"v":2}`
- `restore all`
- `409 all True True`

### [2-57] 割り当て・本人の一覧・版の問い合わせも読める範囲で広がる

**確認方法:**
```powershell
# $SX は projects（RsShare）、$SM は members、$SA は all
$a1 = Send-As $OwnerKey POST "/studio_settings/$SX/users/$RsSharerId.json"
$a2 = Send-As $OwnerKey POST "/studio_settings/$SM/users/$RsSharerId.json"
$a3 = Send-As $OwnerKey POST "/studio_settings/$SA/users/$RsOutsiderId.json"
"$($a1.Status) $($a2.Status) $($a3.Status)"
# rs_sharer の本人の一覧に $SX が出る
$mine = (Send-As $SharerKey GET "/users/$RsSharerId/studio_settings.json").Json.studio_setting_assignments
(@($mine) | ForEach-Object { $_.setting_id }) -contains $SX
# 版の問い合わせ：読めるもの（$SX・$SA）だけが返る
$v = Send-As $SharerKey POST '/studio_settings/versions.json' @{ ids = @($SX, $SM, $SA) }
((@($v.Json.studio_setting_versions.team) | ForEach-Object { $_.id } | Sort-Object) -join ',') -eq ((@($SX, $SA) | Sort-Object) -join ',')
# 読める範囲から外すと、割り当ては残るが、本人の一覧・版の問い合わせに出ない
(Send-As $OwnerKey PUT "/studio_settings/$SX.json" @{ studio_setting = @{ readable_scope = 'members' } }).Status
$mine = (Send-As $SharerKey GET "/users/$RsSharerId/studio_settings.json").Json.studio_setting_assignments
(@($mine) | ForEach-Object { $_.setting_id }) -contains $SX
@((Send-As $SharerKey POST '/studio_settings/versions.json' @{ ids = @($SX) }).Json.studio_setting_versions.team).Count
(@((Send-As $AdminKey GET "/studio_settings/$SX/users.json").Json.studio_setting_assignments) | ForEach-Object { $_.user.id }) -contains $RsSharerId
```

**期待結果:**
- `201 422 201`（members の設定には、読めない rs_sharer を割り当てられない。all の設定には rs_outsider も割り当てられる）
- `True`
- `True`
- `200`
- `False`
- `0`
- `True`（割り当ては残る）

### [2-58] XML

**確認方法:**
```powershell
$xml = "<studio_setting><name>rs_xml</name><schema_type>$RT</schema_type><scope_type>project</scope_type><scope_id>$RsHome</scope_id><payload>{}</payload><schema_version>0</schema_version><readable_scope>projects</readable_scope><readable_project_ids type=`"array`"><id>$RsShare</id></readable_project_ids></studio_setting>"
$x = Send-As $OwnerKey POST '/studio_settings.xml?include=readable_projects' $xml 'application/xml'
"$($x.Status) $($x.Raw -match '<readable_scope>projects</readable_scope>') $($x.Raw -match ('<readable_projects type="array"><project id="' + $RsShare + '"')) $($x.Raw -match '<editable>true</editable>')"
$XId = ([xml]$x.Raw).studio_setting.id
# include が無ければ readable_projects の要素を出さない
$x2 = Send-As $OwnerKey GET "/studio_settings/$XId.xml" $null 'application/xml'
"$($x2.Raw -match '<readable_projects') $($x2.Raw -match '<readable_scope>projects</readable_scope>')"
# type="array" が無いと 422
$bad = ($xml -replace ' type="array"', '') -replace 'rs_xml', 'rs_xml2'
$b = Send-As $OwnerKey POST '/studio_settings.xml' $bad 'application/xml'
"$($b.Status) $($b.Raw -match '<error>readable_project_ids must be an array of integers</error>')"
# 一覧の creatable は、配列の要素の属性
$l = Send-As $OwnerKey GET "/studio_settings.xml?schema_type=$RT&usable_in_project_id=$RsHome" $null 'application/xml'
"$($l.Status) $($l.Raw -match '<studio_settings [^>]*creatable="true"')"
```

**期待結果:**
- `201 True True True`
- `False True`
- `422 True`
- `200 True`

### [2-59] global・本人の設定は今のまま

**確認方法:**
```powershell
# global は readable_scope が members で、だれでも読めて書ける
$g = (Send-As $OutsiderKey GET "/studio_settings/$SG.json").Json.studio_setting
"$($g.readable_scope) $($g.editable)"
# 本人の設定：readable_scope は members。members 以外は 422
$me = Send-As $SharerKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'rs_me'; schema_type = "${RT}_me"; scope_type = 'user'; payload = '{}'; schema_version = 0 } }
"$($me.Status) $($me.Json.studio_setting.readable_scope) $($me.Json.studio_setting.editable)"
$me2 = Send-As $SharerKey POST '/studio_settings.json' @{ studio_setting = @{ name = 'rs_me2'; schema_type = "${RT}_me2"; scope_type = 'user'; payload = '{}'; schema_version = 0; readable_scope = 'all' } }
"$($me2.Status)/$(@($me2.Json.errors).Count)"
# 持ち主を見られる rs_owner は読めるが書けない
(Send-As $OwnerKey GET "/studio_settings/$($me.Json.studio_setting.id).json").Json.studio_setting.editable
(Send-As $SharerKey DELETE "/studio_settings/$($me.Json.studio_setting.id).json").Status
```

**期待結果:**
- `members True`
- `201 members True`
- `422/1`
- `False`
- `204`

### [2-60] 後片付け

**確認方法:**
```powershell
$ids = @((Send-As $AdminKey GET "/studio_settings.json?schema_type=$RT&include_deleted=1&limit=100").Json.studio_settings | ForEach-Object { $_.id })
"cleanup: " + (@($ids | ForEach-Object { (Send-As $AdminKey DELETE "/studio_settings/$_.json?force=1").Status }) -join ',')
@((Send-As $AdminKey GET "/studio_settings.json?schema_type=$RT&include_deleted=1").Json.studio_settings).Count
```

**期待結果:**
- `cleanup: ` のあとに `204` が並ぶ（`rs_p2`〔[2-52] で `rs_p` から名前を変えた〕・`rs_m`・`rs_a`・`rs_g`・`rs_x`・`rs_y`・`rs_h`・`rs_xml`。割り当ても一緒に消える）
- `0`
- 利用者・プロジェクト・ロールと `${RT}_bad` の 2 件は、共通の後片付け（`sshttp` で始まる名前）で消える

---

## 3. ブラウザテスト

なし（API のみの機能のため）

---

## テスト実行方法

Claude が TEST_SPEC.md の仕様に基づいて以下の順序でテストを実行する:

1. フェーズ 0: Runner テストの流し方を確かめる（Puma は止めない）
2. フェーズ 1: Runner テスト実行
   - バッチ 1: [1-1]～[1-12] 基本機能（12件）
   - バッチ 2: [1-13]～[1-29] 履歴機能（17件）
   - バッチ 3: [1-30]～[1-35] 可視性（Runner）・属性名の翻訳
   - バッチ 4: [1-36]～[1-54] 本人の設定と版、削除の後片付け、入力の検証、割り当ての相手・重複（Runner）
   - バッチ 5: [1-55]～[1-61] 読める範囲（Runner）。[1-56]～[1-61] は、それぞれの頭に 1D の「1D の用意」を置く（各試験の最後の後片付けで、用意したものが消えるため）。[1-62]（マイグレーションの down／up）は、そのあとに手順どおり分けて流し、コンテナを再起動する
   - どの試験も要るデータをその場で作って消すので、順番は問わない（1 つずつでも流せる）
3. フェーズ 2: HTTP テスト実行（「2. HTTP テスト」の実行方法のとおり、用意 → 全ブロックを上から順に 1 つの PowerShell で → 後片付け）
   - [2-1]～[2-7]: 基本機能
   - [2-8]～[2-13]: 履歴機能
   - [2-14]～[2-23b]: 可視性（HTTP）。用意で作った利用者・プロジェクト・設定を使う
   - [2-24]～[2-40]: 本人の設定と版（HTTP）。2B の変数（`$projASettingId` を含む）をそのまま使うので、2B の続きで流す（2C の事前準備は、2B の変数が空なら止まる）
   - [2-41]～[2-47]: 送った値の形と長さ（HTTP）。admin の API キーと用意の `{ProjectId}` だけで、単独で流せる
   - [2-48]～[2-60]: 読める範囲（HTTP）。「2E の用意」を Runner で流し、出た値を 2E の事前準備に入れてから、上から順に流す（ほかの節の変数は使わない）

### Runner テスト実行時の注意事項

- バッチごとに 1 つのスクリプトにまとめ、各テストの結果を `[1-1] OK` / `[1-1] NG: <理由>` の形で出す。1 つのテストが例外で止まっても、後続のテストは流れるように、テストごとに `begin`〜`rescue` で囲む
- スクリプトはファイルにして渡す（フェーズ 0）。bash の引数に Ruby のコードを直接書くと、`!` が履歴展開されたり引用符がずれたりする
- SQLite のロックエラーが出たときは、少し待ってそのバッチを流し直す（フェーズ 0）
- 試験で作るユーザー・プロジェクト・ロール・設定は、試験の中で消す（`begin`〜`ensure`）。DB にもともとあるデータには頼らない

### HTTP テスト実行時の注意事項

- 用意を流し、全ブロックを上から順に 1 つの PowerShell で流し、後片付けを流す（順序依存：作成 → 取得 → 更新 → 削除）
- テストデータは後片付けでまとめて消す（`sshttp` で始まる名前）。2C は [2-40]、2D は [2-47]、2E は [2-60] でも作った分を消す
- 割り当てる相手の利用者は、admin（id=1）と用意で作った利用者を使う（DB にもともといる利用者に頼らない）
- PowerShell での型チェック: JSON の数値は `Int64` として解釈されるため、`-is [int]` は False になる。数値チェックには `-gt 0` や `-is [int64]` を使用する

### 履歴 API テスト実行時の注意事項

- [2-8] 以降の履歴テストは、[2-8] の事前準備を先に実行すること
- 履歴テストは順序依存性があるため、番号順に実行すること
- `$historyTestSettingId` 変数は履歴テスト全体で共有する
- 履歴削除テスト [2-11] は履歴を削除するため、他のテストの後に実行すること
- CASCADE 削除テスト [2-12] は新しい設定を作成するため、他のテストに影響しない

### レスポンス形式

- 一覧取得: `{ "<リソース名>": [...], "total_count": N, "offset": N, "limit": N }`
- 単体取得/作成/更新: `{ "<リソース名>": {...} }`
- 関連オブジェクト: `{ "id": N, "name": "..." }` 形式（ID のみではない）
- PUT /studio_settings/:id/users のリクエスト: `{ "user_ids": [1, 2, 3] }`
- 履歴一覧: `{ "studio_setting_histories": [...], "total_count": N, "offset": N, "limit": N }`
- 履歴詳細: `{ "studio_setting_history": {...} }` （payload を含む）
- restore 成功時: `{ "studio_setting": {...} }` （更新後の設定を返す）
- 履歴削除成功時: HTTP 204 No Content
