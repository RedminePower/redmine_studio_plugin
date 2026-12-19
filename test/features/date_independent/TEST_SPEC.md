# Date Independent テスト仕様書

## 概要

redmine_studio_plugin の Date Independent 機能のテスト仕様。

親チケットの開始日・期日が子チケットから自動計算（derived）される動作を、プロジェクト単位・ステータス単位で制御する機能をテストする。

## 機能の内部実装

| 項目 | 値 |
|------|-----|
| プラグインID | `:redmine_studio_plugin` |
| コントローラ | `DateIndependentsController` |
| エンドポイント | `/date_independents` (RESTful) |
| モデル | `DateIndependent` |
| DBテーブル | `date_independents` |
| Issue パッチ | `RedmineStudioPlugin::DateIndependent::IssuePatch` |
| 管理メニュー | `:date_independents` |

---

## 設定項目一覧

| カテゴリ | 項目 | 設定値 |
|----------|------|--------|
| **基本** | タイトル | 任意テキスト（必須） |
| | 有効 | ON/OFF |
| **対象** | 対象プロジェクト | 複数選択可（必須） |
| | 適用しないステータス | 複数選択可 / 未指定 |

---

## テスト実行フロー

### フェーズ 0: Runner テストの流し方

Puma は止めずに、動かしたまま Runner テストを流す。公式 Docker イメージでは Puma がコンテナの PID 1 なので、止めるとコンテナごと止まり、`docker exec` が使えなくなる。

各バッチの Ruby スクリプトはファイルにしてコンテナにコピーし、`redmine` 利用者で実行する。`bash -c "... rails runner '...'"` の形でコードを直接渡すと、`!` や引用符の扱いで壊れやすい。

```bash
docker cp batch1.rb {Container}:/tmp/date_independent_batch1.rb
docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rails runner /tmp/date_independent_batch1.rb
```

- `bash` のブロックは bash で流す（Windows では Git Bash で、`MSYS_NO_PATHCONV=1` を付ける。付けないと `/usr/src/redmine` や `/tmp/...` が Windows のパスに書き換わる）
- `-u redmine` を付けずに root で動かすと、ログや `files` の中に root の持ち物のファイルができ、あとで Redmine から書けなくなることがある。root が要る手順だけ `-u` を付けずに行う
- `SQLite3::BusyException`（database is locked）が出たときは、少し待ってそのバッチを流し直す

### フェーズ 1: 登録確認テスト（バッチ 1）

プラグインの登録状態を確認する。

- バッチ 1: [1-1] 〜 [1-6] を1つのスクリプトにまとめて実行

### フェーズ 2: 機能テスト（バッチ 2〜3）

日付独立機能の動作を確認する。「2. 機能テスト」の「テストデータ」のセットアップを流し、出た JSON の値を各テストの `{ParentNewId}` などに入れてから、以下のバッチ単位で実行する。バッチ 3 のあとに後片付けを流す。

**バッチ 2: needs_derived メソッドテスト（[2-A] 〜 [2-B]）**
- [2-A] 基本動作テスト
- [2-B] ステータス条件テスト

**バッチ 3: エッジケーステスト（[2-C]）**
- [2-C] エッジケーステスト

### フェーズ 3: HTTP テスト

「3. HTTP テスト」の用意を流し、出た JSON の値を [3-1] の `{RuleId}` に入れてから [3-1] を実行し、最後に後片付けを流す。コンテナの再起動は要らない。Runner テストで変えるのは DB の中身（ルールと `Setting.parent_issue_dates`）だけで、Puma はリクエストのたびに DB を読む。

---

## 1. 登録確認テスト

### [1-1] 管理メニュー登録確認

**確認方法:**
```ruby
menu_items = Redmine::MenuManager.items(:admin_menu).map(&:name)
puts menu_items.include?(:date_independents)
```

**期待結果:** `true` が出力される

### [1-2] ルーティング確認

**確認方法:**
```ruby
routes = [
  { path: '/date_independents', method: :get, expected: { controller: 'date_independents', action: 'index' } },
  { path: '/date_independents/new', method: :get, expected: { controller: 'date_independents', action: 'new' } },
  { path: '/date_independents', method: :post, expected: { controller: 'date_independents', action: 'create' } },
  { path: '/date_independents/1', method: :get, expected: { controller: 'date_independents', action: 'show', id: '1' } },
  { path: '/date_independents/1/edit', method: :get, expected: { controller: 'date_independents', action: 'edit', id: '1' } },
  { path: '/date_independents/1', method: :patch, expected: { controller: 'date_independents', action: 'update', id: '1' } },
  { path: '/date_independents/1', method: :delete, expected: { controller: 'date_independents', action: 'destroy', id: '1' } },
]

results = routes.map do |r|
  recognized = Rails.application.routes.recognize_path(r[:path], method: r[:method])
  r[:expected].all? { |k, v| recognized[k].to_s == v.to_s }
end

puts results.all?
```

**期待結果:** `true` が出力される

### [1-3] コントローラ確認

**確認方法:**
```ruby
puts defined?(DateIndependentsController)
puts DateIndependentsController.ancestors.include?(ApplicationController)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-4] Issue パッチ適用確認

**確認方法:**
```ruby
puts Issue.ancestors.include?(RedmineStudioPlugin::DateIndependent::IssuePatch)
```

**期待結果:** `true` が出力される

### [1-5] DateIndependent モデル確認

**確認方法:**
```ruby
puts defined?(DateIndependent)
puts DateIndependent.ancestors.include?(ActiveRecord::Base)

# デフォルト値の確認
di = DateIndependent.new
puts di.is_enabled == true
```

**期待結果:**
- `constant` が出力される
- `true` が出力される（2回）

### [1-6] 属性名の翻訳確認

バリデーションエラーメッセージの属性名は `DateIndependent.human_attribute_name` で解決される
（フォームラベルは `:label => l(:di_field_*)` 明示のため対象外）。
モデルは `ActiveRecord::Base` 直接継承のため Redmine の `field_*` 探索（Redmine 6.x では `ApplicationRecord` にある）を通らず、
Rails 標準の `activerecord.attributes.date_independent.*` キーで翻訳する（locale: `date_independent_ja.yml` / `date_independent_en.yml` / `date_independent_fr.yml` / `date_independent_de.yml`）。
本テストはロケールを明示して翻訳値を確認する（意図が翻訳確認のため、ロケール固定は正当）。

**確認方法:**
```ruby
ja_expected = {
  title: 'タイトル', is_enabled: '有効', project_ids: '対象プロジェクト',
  calculate_status_ids: '適用しないステータス',
  project_pattern: 'プロジェクトパターン',
  calculate_status_pattern: '適用しないステータスのパターン',
}
ja_ok = I18n.with_locale(:ja) do
  ja_expected.all? { |attr, label| DateIndependent.human_attribute_name(attr) == label }
end
en_ok = I18n.with_locale(:en) do
  DateIndependent.human_attribute_name(:project_ids) == 'Projects' &&
    DateIndependent.human_attribute_name(:calculate_status_ids) == 'Excluded statuses'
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
- date-independent-test-1（テスト用プロジェクト1）
- date-independent-test-2（テスト用プロジェクト2）

**トラッカー:**
- 既存のトラッカーを使用

**チケット:**（プロジェクトを消すと一緒に消える）
- date-independent-test-1 に、子チケットを 1 つ持つ親チケットを 3 つ（ステータス「新規」「進行中」「終了」）と、子チケットのないチケットを 1 つ
- date-independent-test-2 に、子チケットを 1 つ持つ親チケットを 1 つ（ステータス「新規」）
- 親チケットは「新規」で作り、子チケットを付けてから、親のステータスを変える（終了扱いの親には、終了していない子を付けられない）
- 各テストの `{ParentNewId}` などは、下のセットアップが出す JSON の値（`{ParentNewId}` は date-independent-test-1 の「新規」の親チケット）

**ステータス:**
- 既存のステータスを使う。英語で作った環境でも同じに流せるように、名前では探さず、並び順で選ぶ。この仕様書の「新規」「進行中」「終了」は、次の 3 つを指す（判定はステータスの ID だけを見るので、名前が違っても結果は同じ）

```ruby
status_new = IssueStatus.where(is_closed: false).sorted.first          # 「新規」: 終了扱いでないものの 1 番目
status_in_progress = IssueStatus.where(is_closed: false).sorted.second # 「進行中」: 終了扱いでないものの 2 番目
status_closed = IssueStatus.where(is_closed: true).sorted.first        # 「終了」: 終了扱いのものの 1 番目
```

**前提条件:**
- Redmine の初期データ（既定の設定）を読み込み済みであること（言語は問わない）
- Redmine の設定「子チケットの値から算出」は、各テストで `Setting.parent_issue_dates` を変えて決める（セットアップで今の値を控え、後片付けで戻す）

**セットアップ（バッチ 2 の前に 1 回）:**

前回の残りを消してから作る。最後の行の JSON の値を、各テストの `{Project1Id}`・`{ParentNewId}` などに入れる。

```ruby
admin = User.find(1)
User.current = admin
identifiers = %w[date-independent-test-1 date-independent-test-2]
# 前回の残り（テスト用プロジェクトを対象にしたルールとプロジェクト）を消す
old_ids = Project.where(identifier: identifiers).pluck(:id)
DateIndependent.all.select { |r| (r.project_ids & old_ids).any? }.each(&:destroy)
Project.where(id: old_ids).order(lft: :desc).each(&:destroy)

status_new = IssueStatus.where(is_closed: false).sorted.first
status_in_progress = IssueStatus.where(is_closed: false).sorted.second
status_closed = IssueStatus.where(is_closed: true).sorted.first
tracker = Tracker.sorted.first
priority = IssuePriority.default || IssuePriority.active.first
mk_project = ->(identifier) {
  pr = Project.new(name: identifier, identifier: identifier, is_public: false)
  pr.enabled_module_names = %w[issue_tracking]
  pr.trackers = [tracker]
  pr.save!
  pr
}
mk_issue = ->(pr, subject, parent = nil) {
  Issue.create!(project: pr, tracker: tracker, subject: subject, author: admin, status: status_new,
                priority: priority, parent_issue_id: parent&.id)
}
# 親を「新規」で作り、子を付けてから、親のステータスを変える
mk_parent = ->(pr, subject, status) {
  parent = mk_issue.call(pr, subject)
  mk_issue.call(pr, "#{subject} の子", parent)
  parent.reload
  if status != status_new
    parent.status = status
    parent.save!
  end
  parent
}
p1 = mk_project.call(identifiers[0])
p2 = mk_project.call(identifiers[1])
parent_new = mk_parent.call(p1, '親（新規）', status_new)
parent_in_progress = mk_parent.call(p1, '親（進行中）', status_in_progress)
parent_closed = mk_parent.call(p1, '親（終了）', status_closed)
leaf = mk_issue.call(p1, '子チケットなし')
p2_parent = mk_parent.call(p2, '親（新規）', status_new)
puts({ Project1Id: p1.id, Project2Id: p2.id, ParentNewId: parent_new.id, ParentInProgressId: parent_in_progress.id,
       ParentClosedId: parent_closed.id, LeafId: leaf.id, Project2ParentId: p2_parent.id,
       ParentIssueDates: Setting.parent_issue_dates }.to_json)
```

**後片付け（バッチ 3 のあとに 1 回）:**

テスト用プロジェクトを対象にしたルールとプロジェクト（チケットも一緒に消える）を消し、`Setting.parent_issue_dates` をセットアップの前の値（JSON の `{ParentIssueDates}`）に戻す。

```ruby
User.current = User.find(1)
ids = Project.where(identifier: %w[date-independent-test-1 date-independent-test-2]).pluck(:id)
DateIndependent.all.select { |r| (r.project_ids & ids).any? }.each(&:destroy)
Project.where(id: ids).order(lft: :desc).each(&:destroy)
Setting.parent_issue_dates = '{ParentIssueDates}'
puts Project.where(id: ids).none? && Setting.parent_issue_dates == '{ParentIssueDates}'
```

**期待結果:** `true` が出力される

---

### [2-A] 基本動作テスト

#### [2-A-1] 全体設定が derived でない場合 → 常に連動しない

**条件:**
- `Setting.parent_issue_dates = 'independent'`
- ルールの有無に関わらず

**確認方法:**
```ruby
Setting.parent_issue_dates = 'independent'
issue = Issue.find({ParentNewId})
puts issue.send(:needs_derived)
```

**期待結果:**
- `false` が出力される（連動しない）

#### [2-A-2] ルールなし → 連動する（デフォルト動作）

**条件:**
- `Setting.parent_issue_dates = 'derived'`
- 該当プロジェクトにルールが存在しない

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
issue = Issue.find({ParentNewId})
puts issue.send(:needs_derived)
```

**期待結果:**
- `true` が出力される（連動する）

#### [2-A-3] ルールあり（適用しないステータス未設定）→ 連動しない

**条件:**
- `Setting.parent_issue_dates = 'derived'`
- 該当プロジェクトに有効なルールが存在
- `calculate_status_ids` が空

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project = Project.find_by(identifier: 'date-independent-test-1')
rule = DateIndependent.create(
  title: 'Test Rule',
  is_enabled: true,
  project_ids: [project.id],
  calculate_status_ids: []
)
issue = Issue.find({ParentNewId})  # project = date-independent-test-1
puts issue.send(:needs_derived)
```

**期待結果:**
- `false` が出力される（連動しない = 独立）

#### [2-A-4] ルール無効 → 連動する

**条件:**
- `Setting.parent_issue_dates = 'derived'`
- 該当プロジェクトにルールが存在するが `is_enabled = false`

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project = Project.find_by(identifier: 'date-independent-test-1')
rule = DateIndependent.create(
  title: 'Disabled Rule',
  is_enabled: false,
  project_ids: [project.id],
  calculate_status_ids: []
)
issue = Issue.find({ParentNewId})
puts issue.send(:needs_derived)
```

**期待結果:**
- `true` が出力される（無効ルールは無視され、連動する）

#### [2-A-5] 対象外プロジェクト → 連動する

**条件:**
- `Setting.parent_issue_dates = 'derived'`
- ルールが存在するが、チケットのプロジェクトが対象外

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project1 = Project.find_by(identifier: 'date-independent-test-1')
project2 = Project.find_by(identifier: 'date-independent-test-2')
rule = DateIndependent.create(
  title: 'Project 1 Only',
  is_enabled: true,
  project_ids: [project1.id],  # プロジェクト1のみ
  calculate_status_ids: []
)
issue = Issue.find({Project2ParentId})  # project = date-independent-test-2
puts issue.send(:needs_derived)
```

**期待結果:**
- `true` が出力される（対象外プロジェクトなので連動する）

#### [2-A-6] 複数プロジェクト選択 → いずれかに該当すれば適用

**条件:**
- ルールに複数プロジェクトを設定
- チケットがいずれかのプロジェクトに所属

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project1 = Project.find_by(identifier: 'date-independent-test-1')
project2 = Project.find_by(identifier: 'date-independent-test-2')
rule = DateIndependent.create(
  title: 'Multiple Projects',
  is_enabled: true,
  project_ids: [project1.id, project2.id],  # 両方のプロジェクト
  calculate_status_ids: []
)
issue1 = Issue.find({ParentNewId})
issue2 = Issue.find({Project2ParentId})
puts issue1.send(:needs_derived)
puts issue2.send(:needs_derived)
```

**期待結果:**
- 両方とも `false` が出力される（両プロジェクトでルールが適用され、連動しない）

---

### [2-B] ステータス条件テスト

#### [2-B-1] 適用しないステータスに該当 → 連動する

**条件:**
- ルールあり、`calculate_status_ids` に親チケットのステータスが含まれる

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project = Project.find_by(identifier: 'date-independent-test-1')
status_new = IssueStatus.where(is_closed: false).sorted.first
rule = DateIndependent.create(
  title: 'Allow New Status',
  is_enabled: true,
  project_ids: [project.id],
  calculate_status_ids: [status_new.id]
)
issue = Issue.find({ParentNewId})  # status = 新規
puts issue.send(:needs_derived)
```

**期待結果:**
- `true` が出力される（ステータスが「適用しない」リストに含まれるので連動する）

#### [2-B-2] 適用しないステータスに非該当 → 連動しない

**条件:**
- ルールあり、`calculate_status_ids` に親チケットのステータスが含まれない

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project = Project.find_by(identifier: 'date-independent-test-1')
status_new = IssueStatus.where(is_closed: false).sorted.first
status_in_progress = IssueStatus.where(is_closed: false).sorted.second
rule = DateIndependent.create(
  title: 'Allow New Status Only',
  is_enabled: true,
  project_ids: [project.id],
  calculate_status_ids: [status_new.id]  # 新規のみ
)
issue = Issue.find({ParentInProgressId})  # status = 進行中
puts issue.send(:needs_derived)
```

**期待結果:**
- `false` が出力される（ステータスが「適用しない」リストに含まれないので連動しない）

#### [2-B-3] 複数ルールがある場合 → いずれかにマッチすれば連動

**条件:**
- 複数のルールが同じプロジェクトに設定
- 1つのルールの `calculate_status_ids` にマッチ

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project = Project.find_by(identifier: 'date-independent-test-1')
status_new = IssueStatus.where(is_closed: false).sorted.first
status_in_progress = IssueStatus.where(is_closed: false).sorted.second

rule1 = DateIndependent.create(
  title: 'Rule 1',
  is_enabled: true,
  project_ids: [project.id],
  calculate_status_ids: [status_new.id]
)
rule2 = DateIndependent.create(
  title: 'Rule 2',
  is_enabled: true,
  project_ids: [project.id],
  calculate_status_ids: [status_in_progress.id]
)
issue = Issue.find({ParentInProgressId})  # status = 進行中
puts issue.send(:needs_derived)
```

**期待結果:**
- `true` が出力される（rule2 の `calculate_status_ids` にマッチ）

#### [2-B-4] 複数ステータス選択 → いずれかに該当すれば連動

**条件:**
- ルールに複数ステータスを設定
- チケットがいずれかのステータス

**確認方法:**
```ruby
Setting.parent_issue_dates = 'derived'
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
project = Project.find_by(identifier: 'date-independent-test-1')
status_new = IssueStatus.where(is_closed: false).sorted.first
status_in_progress = IssueStatus.where(is_closed: false).sorted.second
status_closed = IssueStatus.where(is_closed: true).sorted.first

rule = DateIndependent.create(
  title: 'Multiple Statuses',
  is_enabled: true,
  project_ids: [project.id],
  calculate_status_ids: [status_new.id, status_in_progress.id]  # 新規と進行中
)

issue_new = Issue.find({ParentNewId})
issue_in_progress = Issue.find({ParentInProgressId})
issue_closed = Issue.find({ParentClosedId})

puts issue_new.send(:needs_derived)
puts issue_in_progress.send(:needs_derived)
puts issue_closed.send(:needs_derived)
```

**期待結果:**
- `issue_new`: `true`（新規は適用しないリストに含まれる → 連動する）
- `issue_in_progress`: `true`（進行中は適用しないリストに含まれる → 連動する）
- `issue_closed`: `false`（終了は適用しないリストに含まれない → 連動しない）

---

### [2-C] エッジケーステスト

#### [2-C-1] dates_derived? はリーフチケットで常に false

**条件:**
- 子チケットを持たないチケット

**確認方法:**
```ruby
leaf_issue = Issue.find({LeafId})
puts leaf_issue.leaf?
puts leaf_issue.dates_derived?
```

**期待結果:**
- `true` が出力される（リーフである）
- `false` が出力される（リーフは常に dates_derived? = false）

#### [2-C-2] dates_derived? は非リーフで needs_derived を参照

**条件:**
- 子チケットを持つチケット

**確認方法:**
```ruby
DateIndependent.all.select { |r| (r.project_ids & [{Project1Id}, {Project2Id}]).any? }.each(&:destroy)  # 前のテストのルールを消す
parent_issue = Issue.find({ParentNewId})
puts parent_issue.leaf?
puts parent_issue.dates_derived?
puts parent_issue.send(:needs_derived)
# dates_derived? == needs_derived であることを確認
puts parent_issue.dates_derived? == parent_issue.send(:needs_derived)
```

**期待結果:**
- `false` が出力される（リーフではない）
- `dates_derived?` と `needs_derived` が同じ値を返す
- 最後の比較で `true` が出力される

#### [2-C-3] バリデーション - タイトル必須

**確認方法:**
```ruby
di = DateIndependent.new(title: nil, project_ids: [{Project1Id}])
puts di.valid?
puts di.errors[:title].present?
```

**期待結果:**
- `false` が出力される（無効）
- `true` が出力される（タイトルエラーあり）

#### [2-C-4] バリデーション - プロジェクト必須

**確認方法:**
```ruby
di = DateIndependent.new(title: 'Test', project_ids: [])
puts di.valid?
puts di.errors[:base] == [I18n.t(:di_error_select_one_or_more_projects)]
puts di.errors[:project_ids].empty?
puts di.errors.full_messages.size
```

**期待結果:**
- `false` が出力される（無効）
- `true` が出力される（ルール全体のエラーとして「対象プロジェクトを1つ以上選択してください。」が 1 つだけ付く）
- `true` が出力される（「不正な値」の欄のエラーは付かない）
- `1` が出力される（画面のエラーは 1 行だけ）

---

## 3. HTTP テスト

> **注記:** 標準的な CRUD 操作のテストは実施しない（標準的な Rails の実装であり、プラグイン固有のロジックには影響しないため）。
> コントローラ独自の整形処理に関わる [3-1] のみ実施する。

**実行方法:** 用意を流し、[3-1] を実行し、後片付けを流す。

**用意（HTTP テストの前に 1 回）:**

テスト用のプロジェクトと、それを対象にした有効なルールを作る（前回の残りがあれば先に消す）。最後の行の値を [3-1] の `{RuleId}` に入れる。

```ruby
admin = User.find(1)
User.current = admin
# 前回の残りを消す
DateIndependent.where('title LIKE ?', 'DI-HTTP-%').each(&:destroy)
Project.where('identifier LIKE ?', 'di-http-%').order(lft: :desc).each(&:destroy)
sfx = SecureRandom.hex(3)
pr = Project.new(name: "DI-HTTP-#{sfx}", identifier: "di-http-#{sfx}", is_public: false)
pr.enabled_module_names = %w[issue_tracking]
pr.save!
rule = DateIndependent.create!(title: "DI-HTTP-#{sfx}", is_enabled: true, project_ids: [pr.id], calculate_status_ids: [])
puts({ RuleId: rule.id }.to_json)
```

**後片付け（HTTP テストのあとに 1 回）:**

```ruby
User.current = User.find(1)
# [3-1] の update は失敗するのでタイトルは変わらないが、念のため対象プロジェクトでも探す
ids = Project.where('identifier LIKE ?', 'di-http-%').pluck(:id)
DateIndependent.all.select { |r| r.title.to_s.start_with?('DI-HTTP-') || (r.project_ids & ids).any? }.each(&:destroy)
Project.where(id: ids).order(lft: :desc).each(&:destroy)
puts DateIndependent.where('title LIKE ?', 'DI-HTTP-%').none? && Project.where('identifier LIKE ?', 'di-http-%').none?
```

### [3-1] 配列パラメータ欠落時に 500 にならない

コントローラの create / update は `project_ids` / `calculate_status_ids` の配列パラメータを整形してモデルに渡す。
ブラウザのフォームは常に空の hidden フィールドを送るためパラメータは欠落しないが、
直接 POST / PUT では欠落し得る。欠落時は空配列として扱い、500 にせず通常のバリデーションエラー表示を返すこと。

**確認方法:**

admin でログインしたセッションで、`authenticity_token` のみ付与し配列パラメータを含まないボディを送る。

```powershell
$s = $null
$page = Invoke-WebRequest -Uri '{BaseUrl}/login' -SessionVariable s -UseBasicParsing
$t = [Net.WebUtility]::HtmlDecode([regex]::Match($page.Content, 'name="authenticity_token" value="([^"]+)"').Groups[1].Value)
Invoke-WebRequest -Uri '{BaseUrl}/login' -Method Post -WebSession $s -UseBasicParsing `
  -Body @{ authenticity_token = $t; username = '{Username}'; password = '{Password}' } | Out-Null
$page = Invoke-WebRequest -Uri '{BaseUrl}/date_independents/new' -WebSession $s -UseBasicParsing
$token = [Net.WebUtility]::HtmlDecode([regex]::Match($page.Content, 'name="csrf-token" content="([^"]+)"').Groups[1].Value)

# create（title 空・project_ids / calculate_status_ids 無し）
$c = Invoke-WebRequest -Uri '{BaseUrl}/date_independents' -Method Post -WebSession $s -SkipHttpErrorCheck -UseBasicParsing `
  -Body @{ authenticity_token = $token; 'date_independent[title]' = '' }

# update（既存ルールに対し title のみ送信）
$u = Invoke-WebRequest -Uri '{BaseUrl}/date_independents/{RuleId}' -Method Post -WebSession $s -SkipHttpErrorCheck -UseBasicParsing `
  -Body @{ authenticity_token = $token; '_method' = 'patch'; 'date_independent[title]' = 'updated' }

$err = { param($r) ([regex]::Match($r.Content, "(?s)<div id=[`"']errorExplanation[`"']>(.*?)</div>").Groups[1].Value -replace '<[^>]+>', ' ' -replace '\s+', ' ').Trim() }
"create: $($c.StatusCode) $(& $err $c)"
"update: $($u.StatusCode) $(& $err $u)"
```

**期待結果:**
- どちらもステータス 200（500 にならない）
- レスポンスにバリデーションエラー（create はタイトル必須と対象プロジェクト必須、update は対象プロジェクト必須）が表示される。対象プロジェクト必須は「対象プロジェクトを1つ以上選択してください。」（訳のキー `di_error_select_one_or_more_projects`。admin の表示の言語の文）

### 確認可能な項目（参考・未実施）

| ID | 確認内容 |
|----|----------|
| [3-2] | 管理画面一覧（管理者） → 200 |
| [3-3] | 管理画面一覧（非管理者） → 302（リダイレクト） |
| [3-4] | ルール作成（POST） |
| [3-5] | ルール詳細表示（GET） |
| [3-6] | ルール更新（PATCH） |
| [3-7] | ルール削除（DELETE） |

---

## 4. ブラウザテスト

> **注記:** 現時点ではブラウザテストは実施しない。
> 理由: 管理画面は標準的な Rails フォームであり、複雑な JavaScript 動作もない。
> 将来、UI を変更した場合や、JavaScript の動作確認が必要な場合に追加を検討する。

### 確認可能な項目（参考）

| ID | 確認内容 |
|----|----------|
| [4-1] | 管理画面でルール一覧表示 |
| [4-2] | ルール作成フォームの表示・入力・保存 |
| [4-3] | ルール編集 |
| [4-4] | ルール削除 |

---

## テスト実行方法

Claude が TEST_SPEC.md の仕様に基づいて以下の順序でテストを実行する:

1. フェーズ 0: Runner テストの流し方を確かめる（Puma は止めない）
2. フェーズ 1: 登録確認テスト実行（バッチ 1）
3. フェーズ 2: 機能テスト実行（セットアップ → バッチ 2〜3）
4. フェーズ 3: HTTP テスト実行（[3-1]）

### テストデータの管理

- テストデータ（「2. 機能テスト」の「テストデータ」に挙げたプロジェクトとチケット）は、セットアップの最初に前回の残りを消してから作り、バッチ 3 のあとの後片付けで消す。HTTP テストのデータは、HTTP テストの用意で作り、後片付けで消す。何度流しても同じ結果になるようにするため
- ルールは、[2-A-2] 以降の各テストの最初と後片付けで、テスト用プロジェクトを対象にしたものだけを消す。前のテストのルールが残っていると、結果が変わる（たとえば [2-A-3] のルールが残ると [2-A-4] が `false` になる）。判定はチケットのプロジェクトを対象にしたルールだけを見るので、もとからあるルールは結果に関わらず、消さない
- `Setting.parent_issue_dates` は、セットアップで前の値を控え（JSON の `ParentIssueDates`）、後片付けで戻す（[2-A-1] で `independent` に、[2-A-2] 以降で `derived` に変える）。全体の設定なので、途中で止めたときも後片付けは必ず流す
- 既存のトラッカー・ステータスは使うだけで、変えない

### Runner テスト実行時の注意事項

- バッチごとに 1 つのスクリプトにまとめ、各テストの結果を `[2-A-1] OK` / `[2-A-1] NG: <理由>` の形で出す。1 つのテストが例外で止まっても、後続のテストは流れるように、テストごとに `begin`〜`rescue` で囲む
- スクリプトはファイルにして渡す（フェーズ 0）。bash の引数に Ruby のコードを直接書くと、`!` が履歴展開されたり引用符がずれたりする
- SQLite のロックエラーが出たときは、少し待ってそのバッチを流し直す（フェーズ 0）
