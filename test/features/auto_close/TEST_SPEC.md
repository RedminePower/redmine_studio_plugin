# Auto Close テスト仕様書

## 概要

redmine_studio_plugin の Auto Close 機能のテスト仕様。以下の2つのトリガーをサポート:

1. **全子チケット終了時**: 全ての子チケットがクローズされた時に、親チケットを自動的にクローズ（またはステータス変更/担当者変更/コメント追加）する機能。
2. **期限切れ時**: 期限日を過ぎたチケットを自動的に処理する機能（rake タスクによる定期実行）。

## 機能の内部実装

| 項目 | 値 |
|------|-----|
| プラグインID | `:redmine_studio_plugin` |
| コントローラ | `AutoClosesController` |
| エンドポイント | `/auto_closes` (RESTful) |
| モデル | `AutoClose` |
| DBテーブル | `auto_closes` |
| Issue パッチ | `RedmineStudioPlugin::AutoClose::IssuePatch` |
| サービス | `RedmineStudioPlugin::AutoClose::AutoCloseService` |
| 管理メニュー | `:auto_closes` |

---

## 設定項目一覧

| カテゴリ | 項目 | 設定値 |
|----------|------|--------|
| **基本** | タイトル | 任意テキスト（必須） |
| | 有効 | ON/OFF |
| | プロジェクト | 複数選択可 / 未指定 |
| **トリガー** | トリガー種類 | 全子チケット終了時 / 期限切れ時 |
| | トラッカー | 指定 / 未指定 |
| | 題名のパターン | 正規表現 / 未指定 |
| | ステータス | 指定 / 未指定 |
| | カスタムフィールド | 真偽値CF / 未指定 |
| | 値 | true / false |
| | 一度に処理する最大件数 | 数値（期限切れ時のみ、デフォルト: 50） |
| **アクション** | 実行ユーザー | 担当者/作成者/親担当者/固定ユーザー（期限切れ時のみ必須） |
| | ステータスを変更 | 指定 / 未指定 |
| | 担当者を変更 | ユーザー指定 / 未指定 |
| | カスタムフィールドで指定 | ユーザー型CF / 未指定 |
| | コメントを追加 | テキスト / 未指定 |
| | 親チケットにも追加 | ON / OFF |

---

## テスト実行フロー

### フェーズ 0: Runner テストの流し方

Puma は止めずに、動かしたまま Runner テストを流す。公式 Docker イメージでは Puma がコンテナの PID 1 なので、止めるとコンテナごと止まり、`docker exec` が使えなくなる。

各バッチの Ruby スクリプトはファイルにしてコンテナにコピーし、`redmine` 利用者で実行する。`bash -c "... rails runner '...'"` の形でコードを直接渡すと、`!` や引用符の扱いで壊れやすい。

```bash
docker cp batch2.rb {Container}:/tmp/auto_close_batch2.rb
docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rails runner /tmp/auto_close_batch2.rb
```

- `bash` のブロックは bash で流す（Windows では Git Bash で、`MSYS_NO_PATHCONV=1` を付ける。付けないと `/usr/src/redmine` や `/tmp/...` が Windows のパスに書き換わる）
- `-u redmine` を付けずに root で動かすと、ログや `files` の中に root の持ち物のファイルができ、あとで Redmine や cron から書けなくなることがある。root が要る手順（`/etc/cron.d` を書く・cron を動かす）だけ `-u` を付けずに行う
- `SQLite3::BusyException`（database is locked）が出たときは、少し待ってそのバッチを流し直す

### フェーズ 1: 登録確認テスト（バッチ 1）

プラグインの登録状態を確認する。

- バッチ 1: [1-1] ～ [1-6] を1つのスクリプトにまとめて実行

### フェーズ 2: 機能テスト（バッチ 2～4）

自動クローズ機能の動作を確認する。「2. 機能テスト」の「テストデータ」のセットアップを流してから、以下のバッチ単位で実行する。バッチ 3 のあと（バッチ 4 より前）に後片付けを流す。

**バッチ 2: 全子チケット終了時（[2-A] ～ [2-D]）**
- [2-A] 基本動作テスト
- [2-B] トリガー条件テスト
- [2-C] アクションテスト
- [2-D] エッジケーステスト

**バッチ 3: 期限切れ時（[2-E] ～ [2-H]）**
- [2-E] 基本動作テスト
- [2-F] トリガー条件テスト
- [2-G] アクションテスト
- [2-H] エッジケーステスト

**バッチ 4: rake タスク（[2-I]）**
- [2-I] rake タスク（install / uninstall。[2-I-1b]・[2-I-1e]・[2-I-1c] は crontab が入っている環境、[2-I-1d] は入っていない環境で行う）
- reenable/invoke が必要なため別バッチで実行

### フェーズ 3: コンテナ再起動

HTTP テスト・ブラウザテストに備え、コンテナを再起動する。バッチ 4 の install / uninstall で変わった DB を Puma に読み直させ、cron のプロセスの残骸（[2-I] の「cron が動いているかの確かめ方」）も片づける。crontab の中身は残るが、再起動したあとの cron は動いていない。

```bash
docker restart {Container}
```

---

## 1. 登録確認テスト

### [1-1] プラグイン登録確認

**確認方法:**
```ruby
plugin = Redmine::Plugin.find(:redmine_studio_plugin)
puts plugin.name
puts plugin.version
```

**期待結果:**
- name: `Redmine Studio plugin`
- version: 非空の版番号が取得できる（版番号は更新されるため固定値では検証しない）

### [1-2] 管理メニュー登録確認

**確認方法:**
```ruby
menu_items = Redmine::MenuManager.items(:admin_menu).map(&:name)
puts menu_items.include?(:auto_closes)
```

**期待結果:** `true` が出力される

### [1-3] ルーティング確認

**確認方法:**
```ruby
routes = [
  { path: '/auto_closes', method: :get, expected: { controller: 'auto_closes', action: 'index' } },
  { path: '/auto_closes/new', method: :get, expected: { controller: 'auto_closes', action: 'new' } },
  { path: '/auto_closes', method: :post, expected: { controller: 'auto_closes', action: 'create' } },
  { path: '/auto_closes/1', method: :get, expected: { controller: 'auto_closes', action: 'show', id: '1' } },
  { path: '/auto_closes/1/edit', method: :get, expected: { controller: 'auto_closes', action: 'edit', id: '1' } },
  { path: '/auto_closes/1', method: :patch, expected: { controller: 'auto_closes', action: 'update', id: '1' } },
  { path: '/auto_closes/1', method: :delete, expected: { controller: 'auto_closes', action: 'destroy', id: '1' } },
]

results = routes.map do |r|
  recognized = Rails.application.routes.recognize_path(r[:path], method: r[:method])
  r[:expected].all? { |k, v| recognized[k].to_s == v.to_s }
end

puts results.all?
```

**期待結果:** `true` が出力される

### [1-4] コントローラ確認

**確認方法:**
```ruby
puts defined?(AutoClosesController)
puts AutoClosesController.ancestors.include?(ApplicationController)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-5] Issue パッチ適用確認

**確認方法:**
```ruby
puts Issue.included_modules.include?(RedmineStudioPlugin::AutoClose::IssuePatch)
```

**期待結果:** `true` が出力される

### [1-6] AutoClose モデル確認

**確認方法:**
```ruby
puts defined?(AutoClose)
puts AutoClose.ancestors.include?(ActiveRecord::Base)

# デフォルト値の確認
ac = AutoClose.new
puts ac.trigger_type == 'children closed'
puts ac.action_user == 'assignee'
puts ac.max_issues_per_run == 50
```

**期待結果:**
- `constant` が出力される
- `true` が出力される（4回）

### [1-7] 属性名の翻訳確認

設定画面のフォームラベルとバリデーションエラーメッセージの属性名は `AutoClose.human_attribute_name` で解決される。
モデルは `ActiveRecord::Base` 直接継承のため Redmine の `field_*` 探索（Redmine 6.x では `ApplicationRecord` にある）を通らず、
Rails 標準の `activerecord.attributes.auto_close.*` キーで翻訳する（locale: `auto_close_ja.yml` / `auto_close_en.yml` / `auto_close_fr.yml` / `auto_close_de.yml`）。
本テストはロケールを明示して翻訳値を確認する（意図が翻訳確認のため、ロケール固定は正当）。

**確認方法:**
```ruby
ja_expected = {
  title: 'タイトル', is_enabled: '有効', project_ids: 'プロジェクト',
  trigger_type: 'トリガー種類', trigger_tracker: 'トラッカー',
  trigger_subject_pattern: '題名のパターン', trigger_status: 'ステータス',
  trigger_custom_field: 'カスタムフィールド', trigger_custom_field_boolean: '値',
  action_user: '実行ユーザー', action_status: 'ステータスを変更',
  action_assigned_to: '担当者を変更', action_assigned_to_custom_field: 'カスタムフィールドで指定',
  action_comment: 'コメントを追加', is_action_comment_parent: '親チケットにも追加',
  max_issues_per_run: '一度に処理する最大件数', project_pattern: 'プロジェクトパターン',
}
ja_ok = I18n.with_locale(:ja) do
  ja_expected.all? { |attr, label| AutoClose.human_attribute_name(attr) == label }
end
en_ok = I18n.with_locale(:en) do
  AutoClose.human_attribute_name(:trigger_type) == 'Trigger type' &&
    AutoClose.human_attribute_name(:project_ids) == 'Projects'
end
puts ja_ok
puts en_ok
```

**期待結果:** `true` が 2 回出力される

---

## 2. 機能テスト

### テストデータ

テスト実行時に以下のデータを自動作成する:

**プロジェクト:**
- auto-close-test-1（テスト用プロジェクト1）
- auto-close-test-2（テスト用プロジェクト2）

**ユーザー:**
- autoclose-testuser1（担当者変更テスト用）
- autoclose-testuser2（担当者変更テスト用）
- autoclose-testuser3（保存の失敗のテスト用。どのテスト用プロジェクトのメンバーにもしない）

**カスタムフィールド:**
- AutoClose_BoolField（真偽値型、トリガー条件用）
- AutoClose_UserField（ユーザー型、担当者指定用）

**トラッカー:**
- 既存のトラッカーを使用

**ステータス・トラッカーの選び方:**
- 既存のものを使う。英語で作った環境でも同じに流せるように、名前では探さず、並び順で選ぶ。この仕様書の「新規」「進行中」「終了」「バグ」「機能」は、次のものを指す

```ruby
status_new = IssueStatus.where(is_closed: false).sorted.first          # 「新規」
status_in_progress = IssueStatus.where(is_closed: false).sorted.second # 「進行中」
status_closed = IssueStatus.where(is_closed: true).sorted.first        # 「終了」
bug = Tracker.sorted.first                                             # 「バグ」
feature = Tracker.sorted.second                                        # 「機能」
```

**ルールの作り方:**
- テストで作るルールのタイトルは `AC-Test` で始める（後片付けで消すため）。1 つのテストが終わったら、そのテストで作ったルールを消す（`begin`〜`ensure`）。ルールは全体に効くので、残すと次のテストの結果が変わる
- ほかのデータ（同じ環境のほかのプロジェクトのチケット）に当たらないように、プロジェクトを条件にしないルールにも、テスト用プロジェクトを `project_ids` に入れる。プロジェクトを試すテスト（[2-B-1]〜[2-B-3]・[2-F-1]・[2-F-2]）は書いてある `project_ids` のまま作り、[2-B-3]（未指定）は、題名のパターンでそのテストのチケットだけに当てる
- 期限切れの「処理される／されない」は、`check_expired` を実行して、チケットが変わったか（または `find_expired_issues` に入るか）で見る

**セットアップ（バッチ 2 の前に 1 回）:**

前回の残りを消してから作る。最後の行に、作った物の番号を JSON で出す。

```ruby
admin = User.find(1)
User.current = admin
projects = %w[auto-close-test-1 auto-close-test-2]
logins = %w[autoclose-testuser1 autoclose-testuser2 autoclose-testuser3]
fields = %w[AutoClose_BoolField AutoClose_UserField]
# 前回の残りを消す
AutoClose.where('title LIKE ?', 'AC-Test%').destroy_all
Project.where(identifier: projects).order(lft: :desc).each(&:destroy)
User.where(login: logins).each(&:destroy)
IssueCustomField.where(name: fields).each(&:destroy)
Role.where('name LIKE ?', 'AutoClose-Test-%').each(&:destroy)

trackers = Tracker.sorted.to_a
# 担当者にできるロール（名前で探さず、ここで作る）
role = Role.create!(name: "AutoClose-Test-#{SecureRandom.hex(3)}", assignable: true,
                    permissions: %i[view_issues add_issues edit_issues add_issue_notes])
users = logins.map do |login|
  u = User.new(firstname: 'AutoClose', lastname: login, mail: "#{login}@example.com")
  u.login = login
  u.password = u.password_confirmation = "#{SecureRandom.hex(12)}Aa1!"
  u.save!
  u
end
# testuser1・2 は両方のプロジェクトのメンバー。testuser3 はどこのメンバーにもしない
prs = projects.map do |identifier|
  pr = Project.new(name: identifier, identifier: identifier, is_public: false)
  pr.enabled_module_names = %w[issue_tracking]
  pr.trackers = trackers
  pr.save!
  users[0, 2].each { |u| Member.create!(project: pr, principal: u, roles: [role]) }
  pr
end
# カスタムフィールドはテスト用プロジェクトだけで使う
bool_cf = IssueCustomField.create!(name: fields[0], field_format: 'bool', is_for_all: false,
                                   trackers: trackers, projects: prs)
user_cf = IssueCustomField.create!(name: fields[1], field_format: 'user', is_for_all: false,
                                   trackers: trackers, projects: prs)
puts({ Project1Id: prs[0].id, Project2Id: prs[1].id, User1Id: users[0].id, User2Id: users[1].id,
       User3Id: users[2].id, BoolFieldId: bool_cf.id, UserFieldId: user_cf.id }.to_json)
```

**後片付け（バッチ 3 のあとに 1 回）:**

```ruby
User.current = User.find(1)
AutoClose.where('title LIKE ?', 'AC-Test%').destroy_all
Project.where(identifier: %w[auto-close-test-1 auto-close-test-2]).order(lft: :desc).each(&:destroy)
User.where(login: %w[autoclose-testuser1 autoclose-testuser2 autoclose-testuser3]).each(&:destroy)
IssueCustomField.where(name: %w[AutoClose_BoolField AutoClose_UserField]).each(&:destroy)
Role.where('name LIKE ?', 'AutoClose-Test-%').each(&:destroy)
puts [AutoClose.where('title LIKE ?', 'AC-Test%'), Project.where('identifier LIKE ?', 'auto-close-test-%'),
      User.where('login LIKE ?', 'autoclose-testuser%'), IssueCustomField.where(name: %w[AutoClose_BoolField AutoClose_UserField]),
      Role.where('name LIKE ?', 'AutoClose-Test-%')].all?(&:none?)
```

**期待結果:** `true` が出力される

---

### [2-A] 基本動作テスト

#### [2-A-1] 最小構成で動作

**条件:**
- ルール: ステータス変更のみ設定
- 親チケット1件、子チケット2件

**手順:**
1. ルールを作成（action_status=終了）
2. 親チケットと子チケット2件を作成
3. 子チケット1をクローズ
4. 親チケットのステータスを確認（変化なし）
5. 子チケット2をクローズ
6. 親チケットのステータスを確認

**期待結果:**
- 全子チケットクローズ後、親チケットのステータスが「終了」になる

#### [2-A-2] ルール無効時は動作しない

**条件:**
- ルール: is_enabled=false

**手順:**
1. 無効なルールを作成
2. 親チケットと子チケットを作成
3. 子チケットを全てクローズ
4. 親チケットのステータスを確認

**期待結果:**
- 親チケットのステータスは変化しない

#### [2-A-3] アクションのバリデーション（1つ以上必須）

**手順:**
```ruby
cf = IssueCustomField.find_by(name: 'AutoClose_UserField')

# アクションなし
ac = AutoClose.new(title: 'Test')
puts ac.valid? # false
puts ac.errors[:base] == [I18n.t(:error_set_one_or_more_actions)] # true
puts((ac.errors.attribute_names - [:base]).empty?) # true
puts ac.errors.full_messages.size # 1

# 「親チケットにも追加」だけ
ac = AutoClose.new(title: 'Test', is_action_comment_parent: true)
puts ac.valid? # false

# 「カスタムフィールドで指定」だけ
ac = AutoClose.new(title: 'Test', action_assigned_to_custom_field: cf.id)
puts ac.valid? # true

# 「コメントを追加」だけ
ac = AutoClose.new(title: 'Test', action_comment: 'test')
puts ac.valid? # true
```

**期待結果:**
- アクションなし・「親チケットにも追加」だけの場合はバリデーションエラー（「いずれか一つ以上のアクションを設定してください。」）
- アクションなしの場合、エラーはルール全体（`:base`）に 1 つだけ付き、アクションの各欄には付かない（画面のエラーは 1 行だけ出る）
- 「カスタムフィールドで指定」だけ・「コメントを追加」だけの場合は有効

---

### [2-B] トリガー条件テスト

#### [2-B-1] プロジェクト指定あり → 対象プロジェクトで発動

**条件:**
- ルール: project_ids=[プロジェクト1のID]
- チケット: プロジェクト1に作成

**期待結果:**
- 自動クローズが発動する

#### [2-B-2] プロジェクト指定あり → 対象外プロジェクトで発動しない

**条件:**
- ルール: project_ids=[プロジェクト1のID]
- チケット: プロジェクト2に作成

**期待結果:**
- 自動クローズが発動しない

#### [2-B-3] プロジェクト未指定 → 全プロジェクトで発動

**条件:**
- ルール: project_ids=[]（未指定）
- チケット: プロジェクト2に作成

**期待結果:**
- 自動クローズが発動する

#### [2-B-4] トラッカー指定あり → 対象トラッカーで発動

**条件:**
- ルール: trigger_tracker=バグ
- 親チケット: トラッカー=バグ

**期待結果:**
- 自動クローズが発動する

#### [2-B-5] トラッカー指定あり → 対象外トラッカーで発動しない

**条件:**
- ルール: trigger_tracker=バグ
- 親チケット: トラッカー=機能

**期待結果:**
- 自動クローズが発動しない

#### [2-B-6] 題名パターン一致 → 発動

**条件:**
- ルール: trigger_subject_pattern=`テスト.*`
- 親チケット: subject=`テスト親チケット`

**期待結果:**
- 自動クローズが発動する

#### [2-B-7] 題名パターン不一致 → 発動しない

**条件:**
- ルール: trigger_subject_pattern=`テスト.*`
- 親チケット: subject=`本番親チケット`

**期待結果:**
- 自動クローズが発動しない

#### [2-B-8] ステータス指定あり → 対象ステータスで発動

**条件:**
- ルール: trigger_status=新規
- 親チケット: status=新規

**期待結果:**
- 自動クローズが発動する

#### [2-B-9] ステータス指定あり → 対象外ステータスで発動しない

**条件:**
- ルール: trigger_status=新規
- 親チケット: status=進行中

**期待結果:**
- 自動クローズが発動しない

#### [2-B-10] カスタムフィールド条件一致 → 発動

> **注記:** カスタムフィールドを使用するテストでは StaleObjectError が発生することがあります。
> その場合、`RedmineStudioPlugin::AutoClose::AutoCloseService.matches?(project, parent, rule)` を直接呼び出してトリガー条件のマッチングを検証してください。

**条件:**
- ルール: trigger_custom_field=AutoClose_BoolField, trigger_custom_field_boolean=true
- 親チケット: AutoClose_BoolField=true

**期待結果:**
- 自動クローズが発動する（`matches?` が `true` を返す）

#### [2-B-11] カスタムフィールド条件不一致 → 発動しない

**条件:**
- ルール: trigger_custom_field=AutoClose_BoolField, trigger_custom_field_boolean=true
- 親チケット: AutoClose_BoolField=false

**期待結果:**
- 自動クローズが発動しない（`matches?` が `false` を返す）

---

### [2-C] アクションテスト

> **注記:** カスタムフィールドを使用するテスト（[2-C-3], [2-C-4] など）では、子チケットのクローズ時に auto_close コールバックが親チケットを更新するため、楽観的ロック（StaleObjectError）が発生することがあります。
> この場合、`RedmineStudioPlugin::AutoClose::AutoCloseService.apply_rule(rule, parent)` を直接呼び出してアクションのロジックを検証してください。

#### [2-C-1] ステータス変更

**条件:**
- ルール: action_status=終了

**期待結果:**
- 親チケットのステータスが「終了」になる

#### [2-C-2] 担当者変更（直接指定）

**条件:**
- ルール: action_assigned_to=autoclose-testuser1

**期待結果:**
- 親チケットの担当者が autoclose-testuser1 になる

#### [2-C-3] 担当者変更（カスタムフィールドで指定）

**条件:**
- ルール: action_assigned_to_custom_field=AutoClose_UserField
- 親チケット: AutoClose_UserField=autoclose-testuser2

**期待結果:**
- 親チケットの担当者が autoclose-testuser2 になる

#### [2-C-4] 担当者変更（両方指定 → 直接指定が優先）

**条件:**
- ルール: action_assigned_to=autoclose-testuser1, action_assigned_to_custom_field=AutoClose_UserField
- 親チケット: AutoClose_UserField=autoclose-testuser2

**期待結果:**
- 親チケットの担当者が autoclose-testuser1 になる（直接指定が優先）

#### [2-C-5] コメント追加

**条件:**
- ルール: action_comment=`自動クローズしました`

**期待結果:**
- 親チケットに「自動クローズしました」コメントが追加される

#### [2-C-6] コメント追加 + 親チケットにも追加

**条件:**
- ルール: action_comment=`自動クローズしました`, is_action_comment_parent=true
- チケット構造: 祖父 → 親 → 子

**期待結果:**
- 親チケットにコメントが追加される
- 祖父チケットにもコメントが追加される

#### [2-C-7] 複合アクション

**条件:**
- ルール: action_status=終了, action_assigned_to=autoclose-testuser1, action_comment=`完了`

**期待結果:**
- 親チケットのステータスが「終了」になる
- 親チケットの担当者が autoclose-testuser1 になる
- 親チケットに「完了」コメントが追加される

---

### [2-D] エッジケーステスト

#### [2-D-1] 子チケットが1つだけ

**条件:**
- 親チケット1件、子チケット1件

**期待結果:**
- 子チケットをクローズすると、親チケットも自動クローズされる

#### [2-D-2] 子チケットが多数

**条件:**
- 親チケット1件、子チケット10件

**期待結果:**
- 全ての子チケットをクローズすると、親チケットも自動クローズされる
- 9件クローズ時点では親チケットは変化しない

#### [2-D-3] 孫チケットがある場合

**条件:**
- チケット構造: 親 → 子 → 孫

**期待結果:**
- 孫チケットをクローズ → 子チケットが自動クローズ
- 子チケットが自動クローズ → 親チケットも自動クローズ

#### [2-D-4] 複数ルールがマッチ → 最初のルールのみ適用

**条件:**
- ルール1: action_status=終了, action_comment=`ルール1`
- ルール2: action_status=終了, action_comment=`ルール2`

**期待結果:**
- 親チケットのコメントは「ルール1」（ID が小さい方が優先）

#### [2-D-5] 親チケットを保存できない場合

**条件:**
- ルール: action_status=終了, action_assigned_to=autoclose-testuser3（プロジェクトのメンバーでないので、親チケットの保存が「担当者が無効」で失敗する）
- 親チケット1件、子チケット1件

**期待結果:**
- 子チケットは終了になる（子チケットの保存は失敗しない）
- 親チケットは変わらない（ステータス・担当者とも元のまま、履歴も増えない）
- Redmine のログ（`log/<環境>.log`）に `[redmine_studio_plugin:auto_close] Error: Failed to process issue #<親チケット>: ` と、保存できなかった理由が出力される

---

### [2-E] 期限切れトリガーテスト

#### [2-E-1] 期限切れトリガーのバリデーション（条件必須）

**条件:**
- ルール: trigger_type=expired, 条件なし

**手順:**
1. 期限切れトリガーのルールを条件なしで作成しようとする

**期待結果:**
- バリデーションエラーが発生する
- 「期限切れトリガーでは、少なくとも1つの条件（プロジェクト、トラッカー、ステータス、題名パターン、カスタムフィールド）を設定してください。」エラーメッセージ（訳のキー `error_expired_requires_condition`）

#### [2-E-2] 期限切れトリガーのバリデーション（action_user 必須）

**条件:**
- ルール: trigger_type=expired, trigger_tracker=バグ, action_user なし

**手順:**
```ruby
# 作るときに action_user を渡さなくても、after_initialize で assignee が入る
# そのため、作ったあとに値を消して確かめる
ac = AutoClose.new(title: 'Test', trigger_type: 'expired', trigger_tracker: Tracker.sorted.first.id, action_status: IssueStatus.where(is_closed: true).sorted.first.id, action_user: nil)
puts ac.action_user # assignee
puts ac.valid? # true

# nil の場合
ac.action_user = nil
puts ac.valid? # false
puts ac.errors[:action_user].any? # true
puts ac.errors.added?(:action_user, :blank) # true（未入力の文。「不正な値」ではない）

# 空文字の場合
ac.action_user = ''
puts ac.valid? # false
puts ac.errors[:action_user].any? # true
puts ac.errors.added?(:action_user, :blank) # true
```

**期待結果:**
- 作った直後は action_user が assignee になり、有効
- action_user を nil・空文字にすると、action_user に未入力のエラー（`:blank`。日本語なら「実行ユーザー を入力してください」）が発生する

#### [2-E-2a] max_issues_per_run のバリデーション

**条件:**
- ルール: max_issues_per_run に不正な値を設定

**手順:**
```ruby
# nil の場合（after_initialize で 50 にデフォルト設定されるため有効）
# 期限切れのルールは条件が 1 つは要るので、trigger_tracker を付ける
ac = AutoClose.new(title: 'Test', trigger_type: 'expired', trigger_tracker: Tracker.sorted.first.id, action_status: IssueStatus.where(is_closed: true).sorted.first.id, action_user: 'author', max_issues_per_run: nil)
puts ac.valid? # true（max_issues_per_run は 50 になる）

# 0の場合
ac.max_issues_per_run = 0
puts ac.valid? # false

# 負の数の場合
ac.max_issues_per_run = -1
puts ac.valid? # false

# 小数の場合
ac.max_issues_per_run = 1.5
puts ac.valid? # false

# 小数の場合の文が、どの言語でもその言語の文になる（英語が混ざらない）
# 訳の確認が目的なので、言語を決めて確かめる
expected = {
  ja: '一度に処理する最大件数 は整数で入力してください',
  en: 'Max issues per run must be an integer',
  de: 'Höchstzahl der Tickets pro Durchlauf muss ganzzahlig sein',
  fr: 'Nombre maximal de demandes par exécution doit être un nombre entier',
}
puts(expected.all? { |l, m| I18n.with_locale(l) { ac.valid?; ac.errors.full_messages == [m] } }) # true

# 正の整数の場合
ac.max_issues_per_run = 1
puts ac.valid? # true
```

**期待結果:**
- nil の場合はデフォルト値（50）が適用され有効
- 0、負の数、小数の場合はバリデーションエラー
- 小数の場合の文は、4 言語ともその言語の文になる（`true`）
- 正の整数の場合は有効

#### [2-E-3] 期限切れチケットの検出

**条件:**
- ルール: trigger_type=expired, trigger_tracker=バグ, action_status=終了, action_user=assignee
- チケット1: due_date=昨日, tracker=バグ, status=新規
- チケット2: due_date=明日, tracker=バグ, status=新規
- チケット3: due_date=昨日, tracker=機能, status=新規

**手順:**
1. ルールと各チケットを作成
2. `find_expired_issues` を実行

**期待結果:**
- チケット1のみが検出される

#### [2-E-4] 既に対象ステータスのチケットは除外

**条件:**
- ルール: trigger_type=expired, trigger_tracker=バグ, action_status=終了
- チケット1: due_date=昨日, status=新規
- チケット2: due_date=昨日, status=終了

**期待結果:**
- チケット1のみが検出される（チケット2は既に終了ステータス）

#### [2-E-5] 閾値超過時は処理スキップ

**条件:**
- ルール: trigger_type=expired, max_issues_per_run=2
- 期限切れチケット: 5件

**期待結果:**
- 処理がスキップされる（1件もクローズされない）
- ログに警告が出力される

#### [2-E-6] action_user の解決（対象チケットの担当者）

**条件:**
- ルール: action_user=assignee
- チケット: assigned_to=autoclose-testuser1

**期待結果:**
- autoclose-testuser1 が実行ユーザーとして使用される

#### [2-E-7] action_user の解決（対象チケットの作成者）

**条件:**
- ルール: action_user=author
- チケット: author=autoclose-testuser2

**期待結果:**
- autoclose-testuser2 が実行ユーザーとして使用される

#### [2-E-8] action_user の解決（親チケットの担当者）

**条件:**
- ルール: action_user=parent_assignee
- 親チケット: assigned_to=autoclose-testuser1
- 子チケット: 期限切れ

**期待結果:**
- autoclose-testuser1 が実行ユーザーとして使用される

#### [2-E-9] action_user の解決（固定ユーザー）

**条件:**
- ルール: action_user=<ユーザーID>

**期待結果:**
- 指定されたユーザーが実行ユーザーとして使用される

#### [2-E-10] check_expired の統合テスト

**概要:**
rake タスク `check_expired` を実行し、期限切れチケットの検出からアクション適用までの一連の処理が正常に動作することを確認する。

**条件:**
- 有効な期限切れルールが存在
- 期限切れチケットが存在

**手順:**
1. `bundle exec rake redmine_studio_plugin:auto_close:check_expired` を実行

**期待結果:**
- 期限切れチケットのステータスが変更される
- ログにサマリーが出力される

---

### [2-F] 期限切れトリガー条件テスト

#### [2-F-1] プロジェクト指定あり → 対象プロジェクトで発動

**条件:**
- ルール: trigger_type=expired, project_ids=[プロジェクト1のID], action_user=author
- チケット: プロジェクト1に作成、期限切れ

**期待結果:**
- チケットが処理される

#### [2-F-2] プロジェクト指定あり → 対象外プロジェクトで発動しない

**条件:**
- ルール: trigger_type=expired, project_ids=[プロジェクト1のID], action_user=author
- チケット: プロジェクト2に作成、期限切れ

**期待結果:**
- チケットが処理されない

#### [2-F-2a] トラッカー指定あり → 対象トラッカーで発動

**条件:**
- ルール: trigger_type=expired, trigger_tracker=バグ, action_user=author
- チケット: tracker=バグ、期限切れ

**期待結果:**
- チケットが処理される

#### [2-F-2b] トラッカー指定あり → 対象外トラッカーで発動しない

**条件:**
- ルール: trigger_type=expired, trigger_tracker=バグ, action_user=author
- チケット: tracker=機能、期限切れ

**期待結果:**
- チケットが処理されない

#### [2-F-3] ステータス指定あり → 対象ステータスで発動

**条件:**
- ルール: trigger_type=expired, trigger_status=新規, action_user=author
- チケット: status=新規、期限切れ

**期待結果:**
- チケットが処理される

#### [2-F-4] ステータス指定あり → 対象外ステータスで発動しない

**条件:**
- ルール: trigger_type=expired, trigger_status=新規, action_user=author
- チケット: status=進行中、期限切れ

**期待結果:**
- チケットが処理されない

#### [2-F-5] 題名パターン一致 → 発動

**条件:**
- ルール: trigger_type=expired, trigger_subject_pattern=`テスト.*`, action_user=author
- チケット: subject=`テスト期限切れ`、期限切れ

**期待結果:**
- チケットが処理される

#### [2-F-6] 題名パターン不一致 → 発動しない

**条件:**
- ルール: trigger_type=expired, trigger_subject_pattern=`テスト.*`, action_user=author
- チケット: subject=`本番期限切れ`、期限切れ

**期待結果:**
- チケットが処理されない

#### [2-F-7] カスタムフィールド条件一致 → 発動

**条件:**
- ルール: trigger_type=expired, trigger_custom_field=AutoClose_BoolField, trigger_custom_field_boolean=true, action_user=author
- チケット: AutoClose_BoolField=true、期限切れ

**期待結果:**
- チケットが処理される

#### [2-F-8] カスタムフィールド条件不一致 → 発動しない

**条件:**
- ルール: trigger_type=expired, trigger_custom_field=AutoClose_BoolField, trigger_custom_field_boolean=true, action_user=author
- チケット: AutoClose_BoolField=false、期限切れ

**期待結果:**
- チケットが処理されない

---

### [2-G] 期限切れトリガーアクションテスト

#### [2-G-1] ステータス変更

**条件:**
- ルール: trigger_type=expired, action_status=終了, action_user=author

**期待結果:**
- チケットのステータスが「終了」になる
- ジャーナルにステータス変更が記録される

#### [2-G-2] 担当者変更（直接指定）

**条件:**
- ルール: trigger_type=expired, action_assigned_to=autoclose-testuser1, action_user=author

**期待結果:**
- チケットの担当者が autoclose-testuser1 になる

#### [2-G-3] 担当者変更（カスタムフィールドで指定）

**条件:**
- ルール: trigger_type=expired, action_assigned_to_custom_field=AutoClose_UserField, action_user=author
- チケット: AutoClose_UserField=autoclose-testuser2

**期待結果:**
- チケットの担当者が autoclose-testuser2 になる

#### [2-G-4] コメント追加

**条件:**
- ルール: trigger_type=expired, action_comment=`期限切れのため自動クローズ`, action_user=author

**期待結果:**
- チケットに「期限切れのため自動クローズ」コメントが追加される
- コメントの作成者は action_user で指定したユーザー

#### [2-G-5] コメント追加 + 親チケットにも追加

**条件:**
- ルール: trigger_type=expired, action_comment=`期限切れ`, is_action_comment_parent=true, action_user=author
- チケット構造: 親 → 子（子が期限切れ）

**期待結果:**
- 子チケットにコメントが追加される
- 親チケットにもコメントが追加される

#### [2-G-6] 複合アクション

**条件:**
- ルール: trigger_type=expired, action_status=終了, action_assigned_to=autoclose-testuser1, action_comment=`完了`, action_user=author

**期待結果:**
- チケットのステータスが「終了」になる
- チケットの担当者が autoclose-testuser1 になる
- チケットに「完了」コメントが追加される

---

### [2-H] 期限切れトリガーエッジケーステスト

#### [2-H-1] action_user が解決できない場合（担当者未設定）

**条件:**
- ルール: trigger_type=expired, action_user=assignee
- チケット: assigned_to=nil（担当者未設定）、期限切れ

**期待結果:**
- チケットは処理されない（スキップ）
- ログにエラーが出力される
- 後続のチケットは正常に処理される

#### [2-H-2] action_user が解決できない場合（親チケットなし）

**条件:**
- ルール: trigger_type=expired, action_user=parent_assignee
- チケット: parent_id=nil（親チケットなし）、期限切れ

**期待結果:**
- チケットは処理されない（スキップ）
- ログにエラーが出力される

#### [2-H-3] 複数ルールがマッチ → 最初のルールのみ適用

**条件:**
- ルール1: trigger_type=expired, action_comment=`ルール1`, action_user=author
- ルール2: trigger_type=expired, action_comment=`ルール2`, action_user=author
- 両ルールの条件に一致するチケット

**期待結果:**
- チケットのコメントは「ルール1」のみ（ID が小さい方が優先）
- チケットは1回のみ処理される
- ログに「Issue #XX already processed by rule #1, skipping rule #2」が出力される
- サマリーに「skipped (already processed)」が含まれる

#### [2-H-4] 処理中にエラーが発生しても後続は継続

**条件:**
- ルール: trigger_type=expired, action_user=assignee
- チケット1: assigned_to=nil（エラー発生）
- チケット2: assigned_to=autoclose-testuser1（正常）

**期待結果:**
- チケット1はスキップ（エラーログ出力）
- チケット2は正常に処理される
- サマリーに processed: 1, failed: 1 と出力

#### [2-H-5] チケットを保存できない場合は failed に数える

**条件:**
- ルール1: trigger_type=expired, trigger_subject_pattern=チケット1 だけに当たる形, action_user=author, action_assigned_to=autoclose-testuser3, action_comment=`ルール1`, is_action_comment_parent=true（プロジェクトのメンバーでないので、チケットの保存が「担当者が無効」で失敗する）
- ルール2: trigger_type=expired, trigger_subject_pattern=チケット1・チケット2 の両方に当たる形, action_user=author, action_status=終了
- チケット1: 期限切れ、親チケットあり（ルール1・ルール2 の両方に当たる）
- チケット2: 期限切れ（ルール2 だけに当たる）

**手順:**
1. `check_expired` を実行する

**期待結果:**
- チケット1 はルール1 では変わらず、親チケットにも「ルール1」のコメントが付かない
- チケット1 はルール2 で終了になる（ルール1 で失敗したチケットは「処理済み」にならない）
- チケット2 は終了になる
- サマリーは processed: 2, failed: 1（`processed: #<チケット1>, #<チケット2>`・`failed: #<チケット1>`。チケット1 はルール1 の失敗とルール2 の処理の両方に数える）
- Redmine のログ（`log/<環境>.log`）に `[redmine_studio_plugin:auto_close] Error: Failed to process issue #<チケット1>: ` と、保存できなかった理由が出力される

---

## [2-I] rake タスク（install / uninstall）

プラグインのインストール・アンインストール用 rake タスクのテスト。
install / uninstall はプラグイン全体のタスク（`redmine_studio_plugin:install` / `redmine_studio_plugin:uninstall`）。

この章の手順に書いたコマンド（rake・`crontab`・`env -i ...` など）は、コンテナの中で、フェーズ 0 と同じく `redmine` 利用者で実行する（cron の行は、実行した利用者の crontab に入る）。ホストから流すときは、パイプ・`$HOME`・`TZ=...` の前置きがコンテナの中で効くように、`sh -c` に包んで渡す:

```bash
docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rake redmine_studio_plugin:install
docker exec -i -u redmine -w /usr/src/redmine {Container} sh -c '<手順に書いたコマンド>'
```

- root が要るのは、`/etc/cron.d` を書く・消すときと、cron を入れる・動かすときだけ（`-u` を付けない）
- 「crontab が入っている環境」は、root で `apt-get update && apt-get install -y cron` を実行して作る
- 実行した利用者の crontab は、この章の最初に `crontab -l` で中身を控え、この章の最後に戻す（もともと無かったら `crontab -r`）。この章で足した `/etc/cron.d` のファイルも消す。[2-I-1b] で毎分の行を入れるので、cron が動いている環境で残すと、毎分 `check_expired` が動く
- コンテナに `TZ` が設定されていると（`docker exec {Container} printenv TZ` で出る）、install はその値を行に付ける。「`TZ` を付けずに」と書いた手順は、`env -u TZ` を前に付けて実行する
- install は統合済みの旧プラグインのフォルダを消すので、`plugins` の中を `redmine` 利用者が書き換えられない環境では権限のエラーになる。そのときは `plugins` の持ち主を確かめる

**cron が動いているかの確かめ方:**

手順の多くは登録した行を `env -i ...` で手で流すので、cron が動いていなくても確かめられる。cron に実際に動かさせて確かめるときは、root で `docker exec {Container} cron` を実行して cron を動かす。

公式 Docker イメージでは、止めた cron のプロセスが PID 1 の Puma に片づけられず、`[cron] <defunct>`（状態 `Z`）として残る。`pgrep cron` はこれも数えるので、動いていなくても見つかる。状態を見て、`Z` でないものがあるかで確かめる:

```bash
docker exec {Container} ps -o pid,stat,comm -C cron
```

### [2-I-1] install タスクの実行

**手順:**
1. `bundle exec rake redmine_studio_plugin:install` を実行
2. `crontab -l` で cron 登録を確認

**期待結果:**
- エラーなく完了する
- ログに「Install completed」が出力される
- `redmine_studio_plugin:auto_close:check_expired` を含む cron エントリが存在する
- 実行時刻が `0 3 * * *`（毎日3時）である
- エントリに `PATH=` が含まれ、その中に Ruby のフォルダー（公式 Docker イメージなら `/usr/local/bin`）がある
- 公式 Docker イメージでは、エントリに `GEM_HOME=/usr/local/bundle` と `BUNDLE_APP_CONFIG=/usr/local/bundle` も含まれる
- install を実行した環境に `TZ` が設定されていれば、エントリに `TZ=<その値>` も含まれる。設定されていなければ含まれない
- ログに「Registered in the crontab of user '<実行した利用者>'」か「Already registered in the crontab of user ...」が出力される
- ログに「Checked: rake can be started under cron.」が出力される

**備考:**
- install タスクは旧プラグイン削除、DB マイグレーション、cron 登録を一括で行う
- 登録した cron エントリは、この章の最後に、章の最初の crontab に戻す

### [2-I-1d] crontab が入っていない環境（公式 Docker イメージのまま）

**手順:**
1. `bundle exec rake redmine_studio_plugin:install` を実行
2. `bundle exec rake redmine_studio_plugin:uninstall` を実行（そのあと install で元に戻す）

**期待結果:**
- install: 「WARNING: The crontab command was not found, so the cron job was not registered.」と、登録するはずだった行・「Checked: the line above can start rake.」が出たうえで、「Install completed」まで進む。終了コードは 0
- uninstall: 「The crontab command was not found, so removing the cron job was skipped.」と、自分で用意した定期実行を外す案内が出て、DB を元に戻し、「Uninstall completed」まで進む。「WARNING: A cron job for this Redmine may remain」は出ない

### [2-I-1b] 古い形の行の置き換えと、cron と同じ条件での実行

**条件:**
- crontab が入っている環境

**手順:**
1. 古い版が登録していた形の行を、時刻を毎分にして登録する:
   ```bash
   echo "* * * * * cd /usr/src/redmine && bundle exec rake redmine_studio_plugin:auto_close:check_expired RAILS_ENV=production >> log/auto_close.log 2>&1" | crontab -
   ```
2. `TZ` を付けずに `bundle exec rake redmine_studio_plugin:install` を実行
3. `crontab -l` で cron の内容を確認
4. 登録された行の時刻より後ろを、cron と同じ条件で実行する:
   ```bash
   env -i PATH=/usr/bin:/bin HOME=$HOME sh -c '<登録された行の時刻より後ろ>'
   ```
5. `log/auto_close.log` を確認

**期待結果:**
- ログに「Removed: <古い行>」と「Registered in the crontab of user ...: <新しい行>」が出力される
- 行が 1 本だけで、時刻が `* * * * *` のまま、`PATH=` を含む形に置き換わっている
- `log/auto_close.log` に「Completed」を含む行が出る
- もう一度 install を実行すると「Already registered」になり、crontab は変わらない

### [2-I-1e] 時間帯（TZ）を行に付ける

**条件:**
- [2-I-1b] の後（実行した利用者の crontab に、この Redmine の行がある）
- OS の時間帯の設定（`/etc/localtime`）が UTC
- 日本時間の 0:00〜9:00 以外に行うときは、下の `Asia/Tokyo` と「日本時間」を、そのとき UTC と日付が違う時間帯（例: UTC の 0:00〜5:00 なら `America/New_York`）に読み替える

**手順:**
1. `TZ=Asia/Tokyo bundle exec rake redmine_studio_plugin:install` を実行し、`crontab -l` で確認
2. もう一度、同じコマンドを実行
3. 期日が「日本時間の昨日」のチケットと「日本時間の今日」のチケットを、期限切れのルールの対象にして用意する
4. 登録された行の時刻より後ろを、cron と同じ条件で実行する（[2-I-1b] の手順 4 と同じ）。日本時間と UTC で日付が違う時間帯（日本時間の 0:00〜9:00）に行う
5. `TZ` を付けずに `bundle exec rake redmine_studio_plugin:install` を実行し、`crontab -l` で確認
6. 3 で用意したチケットとルールを消す

**期待結果:**
- 1: ログに「Removed: <TZ の無い行>」と「Registered in the crontab of user ...: <新しい行>」が出力され、行に `TZ=Asia/Tokyo` が含まれる
- 2: 「Already registered」になり、crontab は変わらない
- 4: 「日本時間の昨日」が期日のチケットは処理され、「日本時間の今日」が期日のチケットは処理されない
- 5: 行から `TZ=` が外れる

### [2-I-1c] /etc/cron.d に登録がある場合（二重にしない）

**条件:**
- [2-I-1b] の後（実行した利用者の crontab に、この Redmine の行がある）

**手順:**
1. root で、`/etc/cron.d/redmine_studio_plugin_test` に、この Redmine の行（利用者の欄つき）を書く（もとからあるファイルを上書きしないように、テスト用の名前にする）
2. 実行した利用者の crontab に、別の Redmine の行を足す（例: `cd /other/redmine && bundle exec rake redmine_studio_plugin:auto_close:check_expired`）
3. `bundle exec rake redmine_studio_plugin:install` を実行
4. `crontab -l` で cron の内容を確認

**期待結果:**
- ログに「Removed: <この Redmine の行>」「Already registered in /etc/cron.d/redmine_studio_plugin_test: ...」「Not added to the crontab of user ...」が出力される
- crontab には別の Redmine の行だけが残っている

**後片づけ:**
- `/etc/cron.d/redmine_studio_plugin_test` と、足した別の Redmine の行を消し、[2-I-1] の状態に戻す（install を再実行）

### [2-I-1a] install タスクによる旧 cron エントリの削除

**条件:**
- 旧プラグイン（redmine_auto_close）の cron エントリが登録されている

**手順:**
1. 旧 cron エントリを手動で登録する:
   ```bash
   echo "0 3 * * * cd /usr/src/redmine && bundle exec rake redmine_auto_close:check_expired RAILS_ENV=production >> log/auto_close.log 2>&1" | crontab -
   ```
2. `bundle exec rake redmine_studio_plugin:install` を実行
3. `crontab -l` で cron の内容を確認

**期待結果:**
- ログに「Removed: <旧エントリ>」が出力される
- 旧エントリ（`redmine_auto_close:check_expired`）が削除されている
- 新エントリ（`redmine_studio_plugin:auto_close:check_expired`）が登録されている

### [2-I-2] uninstall タスクの動作確認

**手順:**
1. `bundle exec rake redmine_studio_plugin:uninstall` を実行
2. `crontab -l` で cron が解除されていることを確認
3. プラグインのテーブル（`auto_closes` など）が削除されていることを確認

**期待結果:**
- エラーなく完了する
- ログに「Uninstall completed」が出力される
- ログに「Removed: <この Redmine の行>」が出力され、cron エントリが削除されている
- 別の Redmine の行・コメントにした行は残っている
- 実行した利用者の crontab に行が無いときは「No cron job in the crontab of user ...」が出力される
- プラグインのテーブル（`db/migrate` で作るものすべて。`auto_closes` のほか、ほかの機能のテーブルも）が存在しない

**備考:**
- uninstall は cron 解除と、プラグインのマイグレーションを最初（`VERSION=0`）まで戻す処理を行う。自動クローズ以外の機能のテーブルとデータも消える。uninstall のあとは必ず install し直し、ほかの機能のテストはそのあとに流す
- Redmine 本体・他プラグインのテーブルには影響しない
- 通常のテストでは実行しない（プラグイン削除時のみ使用）
- 実行後はプラグインが動作しなくなるため、再度 `install` が必要

---

## 3. HTTP テスト

> **注記:** 現時点では HTTP テストは実施しない。
> 理由: 管理画面の CRUD 操作は標準的な Rails の実装であり、今回のリファクタリング（モデル・サービス・パッチの変更）では影響を受けない。
> 将来、コントローラのロジックを変更した場合や、redmine_studio_plugin に統合する際に追加を検討する。

### 確認可能な項目（参考）

| ID | 確認内容 |
|----|----------|
| [3-1] | 管理画面一覧（管理者） → 200 |
| [3-2] | 管理画面一覧（非管理者） → 302（リダイレクト） |
| [3-3] | ルール作成（POST） |
| [3-4] | ルール詳細表示（GET） |
| [3-5] | ルール更新（PATCH） |
| [3-6] | ルール削除（DELETE） |

---

## 4. ブラウザテスト

> **注記:** 現時点ではブラウザテストは実施しない。
> 理由: 今回のリファクタリングはバックエンドのロジック変更のみであり、UI には影響しない。
> 将来、UI を変更した場合や、JavaScript の動作確認が必要な場合に追加を検討する。

### 確認可能な項目（参考）

| ID | 確認内容 |
|----|----------|
| [4-1] | 管理画面でルール一覧表示 |
| [4-2] | ルール作成フォームの表示・入力・保存 |
| [4-3] | トリガー種類による表示切り替え（JavaScript） |
| [4-4] | バリデーションエラー時のメッセージ表示 |

---

## テスト実行方法

Claude が TEST_SPEC.md の仕様に基づいて以下の順序でテストを実行する:

1. フェーズ 0: Runner テストの流し方を確かめる（Puma は止めない）
2. フェーズ 1: 登録確認テスト実行（バッチ 1）
3. フェーズ 2: 機能テスト実行（セットアップ → バッチ 2～4）
4. フェーズ 3: コンテナ再起動（HTTP テスト・ブラウザテストに備える）
5. HTTP テスト実行
6. ブラウザテスト実行

### テストデータの管理

- テストデータ（「2. 機能テスト」の「テストデータ」に挙げたプロジェクト・ユーザー・カスタムフィールド・ロールと、テストで作ったルール）は、セットアップの最初に前回の残りを消してから作り、バッチ 3 のあと（バッチ 4 の uninstall より前）の後片付けで消す。何度流しても同じ結果になるようにするため
- もとからあるルール・プロジェクト・チケットは使わず、変えない
- 既存のトラッカー・ステータスは使うだけで、変えない

### Runner テスト実行時の注意事項

- バッチごとに 1 つのスクリプトにまとめ、各テストの結果を `[2-A-1] OK` / `[2-A-1] NG: <理由>` の形で出す。1 つのテストが例外で止まっても、後続のテストは流れるように、テストごとに `begin`〜`rescue` で囲む
- スクリプトはファイルにして渡す（フェーズ 0）。bash の引数に Ruby のコードを直接書くと、`!` が履歴展開されたり引用符がずれたりする
- SQLite のロックエラーが出たときは、少し待ってそのバッチを流し直す（フェーズ 0）
