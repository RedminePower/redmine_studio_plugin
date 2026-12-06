# Wiki Lists テスト仕様書

## 概要

redmine_studio_plugin の Wiki Lists 機能のテスト仕様。

本機能は以下の3つのWikiマクロを提供する:

| マクロ | 機能 |
|--------|------|
| `{{wiki_list}}` | Wikiページ一覧を表形式で表示 |
| `{{issue_name_link}}` | チケット題名でリンクを作成 |
| `{{ref_issues}}` | 条件に合うチケット一覧を表示 |

## 機能の内部実装

| 項目 | 値 |
|------|-----|
| プラグインID | `:redmine_studio_plugin` |
| wiki_list 実装 | `lib/redmine_studio_plugin/wiki_lists/wiki_list.rb` |
| issue_name_link 実装 | `lib/redmine_studio_plugin/wiki_lists/issue_name_link.rb` |
| ref_issues 実装 | `lib/redmine_studio_plugin/wiki_lists/ref_issues.rb` |
| ref_issues パーサー | `lib/redmine_studio_plugin/wiki_lists/ref_issues/parser.rb` |
| マクロ登録 | `Redmine::WikiFormatting::Macros.register` |

---

## テスト実行フロー

### フェーズ 0: Runner テストの流し方

Puma は止めずに、動かしたまま Runner テストを流す。公式 Docker イメージでは Puma がコンテナの PID 1 なので、止めるとコンテナごと止まり、`docker exec` が使えなくなる。

各バッチの Ruby スクリプトはファイルにしてコンテナにコピーし、`redmine` 利用者で実行する。`bash -c "... rails runner '...'"` の形でコードを直接渡すと、`!` や引用符の扱いで壊れやすい。

```bash
docker cp batch1.rb {Container}:/tmp/wiki_lists_batch1.rb
docker exec -u redmine -w /usr/src/redmine {Container} bundle exec rails runner /tmp/wiki_lists_batch1.rb
```

- `bash` のブロックは bash で流す（Windows では Git Bash で、`MSYS_NO_PATHCONV=1` を付ける。付けないと `/usr/src/redmine` や `/tmp/...` が Windows のパスに書き換わる）
- `-u redmine` を付けずに root で動かすと、ログや `files` の中に root の持ち物のファイルができ、あとで Redmine から書けなくなることがある。root が要る手順だけ `-u` を付けずに行う
- `SQLite3::BusyException`（database is locked）が出たときは、少し待ってそのバッチを流し直す

### フェーズ 1: Runner テスト

バッチ 1: [1-1] 〜 [1-9] を1つのスクリプトにまとめて実行

[1-8]・[1-9] は、使うプロジェクトを試験の中で作り、最後に消す（プロジェクトが 1 件も無い Redmine でも流せる）。

### フェーズ 2: HTTP テスト

各マクロのオプション動作を確認する。コンテナの再起動は要らない（Runner テストは Puma とは別の処理で動くので、[1-8] の差し替えは Puma に及ばない。作ったものは、その試験の中で消す）。

[2-W-*]〜[4-R-*] のデータは、2 章の頭の用意でその場で作る（後片付けで消す）。[5-V-1] は、試験用のプロジェクト・利用者・ロール・カスタムフィールドを作って最後に消す（ほかの HTTP テストのデータには触らない）。

---

## セットアップデータ

2 章の頭の用意で作る。`<印>` は `SecureRandom.hex(3)` の 6 桁（JSON の `Sfx`）。

### プロジェクト

| 識別子 | 名前 |
|--------|------|
| wl-spec-<印> | WL_Spec_<印> |
| wl-spec-x-<印> | WL_Spec_<u>X</u>_<印>（[2-W-14] 用。名前に HTML を入れる） |
| wl-spec-o-<印> | WL_Spec_O_<印>（[4-R-68] 用。ほかのプロジェクトのチケットを置く） |

### ユーザー

| ログインID | 名前 |
|-----------|------|
| wl_spec_<印> | Wiki List User<印> |
| wl_spec_v_<印> | Wiki List Viewer<印>（[4-R-65] でページを見る。JSON の `ViewerKey` が API キー） |
| （viewer の id の数字） | Wiki List WLSpecNum<印>（[4-R-64] 用。ログイン名が wl_spec_v_<印> の id と同じ） |

admin（id が 1 の管理者。ログイン名は JSON の `AdminLogin`）・wl_spec_<印>・wl_spec_v_<印> を、用意で作るロール（`WL_Spec_Role_<印>`。プライベートコメントを見る権限は無い）で wl-spec-<印> のメンバーにする。admin は wl-spec-x-<印>・wl-spec-o-<印> のメンバーにもする。

### トラッカー・ステータス

既存のトラッカーの並び順で先頭の 2 つ（以下 T1・T2）と、既存のステータス（新規＝並び順の先頭・進行中＝未完了の 2 つ目・終了＝完了の先頭）を使う。名前は JSON で渡す。

### Wikiページ

| ページ名 | 親ページ | 内容 |
|---------|---------|------|
| WikiListTest | - | `担当: 山田太郎`<br>`期間: 2024/01/01`<br>`〜 2024/12/31` |
| WikiListChild1 | WikiListTest | `担当: 佐藤花子`<br>`ステータス: 進行中` |
| WikiListChild2 | WikiListTest | `担当: 鈴木一郎`<br>`ステータス: 完了` |

| WLXss（wl-spec-x-<印>） | - | `WLK: <script>x</script><b onclick="y">k</b>` |

リダイレクト（別名）:

- `WLT`・`WLT2` → `WikiListTest`（[2-W-2] 用。別名が 2 つ）
- `RefIssuesTest3_<印>` → `RefIssuesTest1_<印>`（[4-R-1] 用。同じ Wiki の別名）
- `<u>wla` → `WLXss`（wl-spec-x-<印>）
- `RefIssuesTest2_<印>` → `RefIssuesTest1_<印>`（wl-spec-x-<印>。[4-R-1] 用。ほかの Wiki の別名）

マクロは各試験で `WLMacro` ページ（無ければ作られる）に書く。

### チケット

| 題名 | トラッカー | 担当者 | ステータス | 説明 |
|------|-----------|--------|-----------|------|
| IssueNameLinkTest_<印> | T1 | admin | 新規 | |
| RefIssuesTest1_<印> | T1 | admin | 新規 | |
| RefIssuesTest2_<印> | T1 | wl_spec_<印> | 進行中 | `説明に IssueNameLinkTest_<印> を含む` |
| RefIssuesTest3_<印> | T2 | admin | 終了 | `WLPct 100%` |
| WLOther_<印>（wl-spec-o-<印>） | T1 | admin | 新規 | |

作成者はすべて admin。履歴: RefIssuesTest1 に wl_spec_<印> のコメント、RefIssuesTest2 に wl_spec_<印> のプライベートコメント、RefIssuesTest3 に数字のログイン名のユーザーのコメント。

バージョン `WLVer_<印>`（RefIssuesTest1 の対象バージョン）・`WLVer2_<印>`（RefIssuesTest3 の対象バージョン）と、カテゴリ `WLCat_<印>`（RefIssuesTest2 のカテゴリ）・`WLCat2_<印>`（RefIssuesTest3 のカテゴリ）を wl-spec-<印> に作る。

### カスタムクエリ

| 名前 | 公開 | 条件 |
|------|------|------|
| WikiListTestQuery_<印> | はい | ステータス = 新規 |

---

## 1. Runner テスト

### [1-1] プラグイン登録確認

**確認方法:**
```ruby
plugin = Redmine::Plugin.find(:redmine_studio_plugin)
raise "FAIL" unless plugin
puts "[1-1] PASS"
```

**期待結果:** プラグインが登録されている

### [1-2] wiki_list マクロ登録確認

**確認方法:**
```ruby
macro = Redmine::WikiFormatting::Macros.available_macros[:wiki_list]
raise "FAIL" unless macro
puts "[1-2] PASS"
```

**期待結果:** マクロが登録されている

### [1-3] issue_name_link マクロ登録確認

**確認方法:**
```ruby
macro = Redmine::WikiFormatting::Macros.available_macros[:issue_name_link]
raise "FAIL" unless macro
puts "[1-3] PASS"
```

**期待結果:** マクロが登録されている

### [1-4] ref_issues マクロ登録確認

**確認方法:**
```ruby
macro = Redmine::WikiFormatting::Macros.available_macros[:ref_issues]
raise "FAIL" unless macro
puts "[1-4] PASS"
```

**期待結果:** マクロが登録されている

### [1-5] モジュール存在確認

**確認方法:**
```ruby
raise "FAIL" unless defined?(RedmineStudioPlugin::WikiLists::WikiList)
raise "FAIL" unless defined?(RedmineStudioPlugin::WikiLists::IssueNameLink)
raise "FAIL" unless defined?(RedmineStudioPlugin::WikiLists::RefIssues)
raise "FAIL" unless defined?(RedmineStudioPlugin::WikiLists::RefIssues::Parser)
puts "[1-5] PASS"
```

**期待結果:** 全モジュールが定義されている

### [1-6] ref_issues デフォルト表示件数確認

**確認方法:**
```ruby
raise "FAIL" unless RedmineStudioPlugin::WikiLists::RefIssues::Parser::DEFAULT_DISPLAY_LIMIT == 100
puts "[1-6] PASS"
```

**期待結果:** デフォルト表示件数が100

### [1-7] ref_issues 最大表示件数確認

**確認方法:**
```ruby
raise "FAIL" unless RedmineStudioPlugin::WikiLists::RefIssues::Parser::MAX_DISPLAY_LIMIT == 1000
puts "[1-7] PASS"
```

**期待結果:** 最大表示件数が1000

### [1-8] 思わぬエラーは、文だけを出してログに残す

マクロの中で思わぬエラー（書き方の誤りではないエラー）が起きたとき、エラー文だけを出し、`parameter error` の頭も使い方も付けず、どこで起きたか（ファイルの場所）は出さないこと、ログに残すことを確かめる。
3 つのマクロで、中で使う処理を一時的にエラーにして描画する（`Thread.current[:wl_spec_boom]` が立っている間だけエラーにする）。

**確認方法:**
```ruby
require 'stringio'
User.current = User.find(1)
sfx = SecureRandom.hex(3)
project = Project.create!(name: "WL_Spec_E_#{sfx}", identifier: "wl-spec-e-#{sfx}", is_public: false)
begin
  controller = WikiController.new
  controller.request = ActionDispatch::TestRequest.create
  controller.instance_variable_set(:@project, project)
  view = controller.view_context
  boom = Module.new do
    def new(*args)
      Thread.current[:wl_spec_boom] ? raise('wl_spec_boom') : super
    end

    def project_by_name(*args)
      Thread.current[:wl_spec_boom] ? raise('wl_spec_boom') : super
    end

    def project_by_identifier_or_name(*args)
      Thread.current[:wl_spec_boom] ? raise('wl_spec_boom') : super
    end
  end
  RedmineStudioPlugin::WikiLists::RefIssues::Parser.singleton_class.prepend(boom)
  RedmineStudioPlugin::WikiLists::VisibleLookup.singleton_class.prepend(boom)
  {'ref_issues' => '{{ref_issues(-p)}}', 'wiki_list' => '{{wiki_list(-p=x)}}', 'issue_name_link' => '{{issue_name_link(x:y)}}'}.each do |name, text|
    log = StringIO.new
    original_logger = Rails.logger
    Rails.logger = Logger.new(log)
    Thread.current[:wl_spec_boom] = true
    begin
      html = view.textilizable(text, project: project)
    ensure
      Thread.current[:wl_spec_boom] = nil
      Rails.logger = original_logger
    end
    raise "FAIL #{name}: #{html}" unless html.include?('flash error') && html.include?('wl_spec_boom')
    raise "FAIL #{name}: #{html}" if html =~ /parameter error|usage:|\.rb:\d+/
    raise "FAIL #{name} log: #{log.string}" unless log.string.include?("#{name} macro: RuntimeError: wl_spec_boom") && log.string =~ /\.rb:\d+/
  end
  puts "[1-8] PASS"
ensure
  project.destroy
end
```

**期待結果:** 3 つのマクロで、エラー文（wl_spec_boom）だけが出て、ログにエラーとファイルの場所が残る

### [1-9] 通知メール（画面のセッションが無い文脈）でも一覧を出す

ref_issues は本体 SortHelper や `issues/list` を使うため、画面のセッション・request が前提になる。通知メール（`self` が Mailer）ではそれらが無く、本体 SortHelper が `session` を触って落ち、一覧の代わりにエラーの枠が出ていた。メールの文脈では、request/session・view ヘルパに依らない簡易一覧（表・件数・リンク）を出し、不正なマクロも同じ体裁のエラー枠になることを確かめる。

**確認方法:**
```ruby
require 'action_mailer'
User.current = User.find(1)
sfx = SecureRandom.hex(3)
tracker = Tracker.first
proj = Project.create!(name: "WL_Spec_M_#{sfx}", identifier: "wl-spec-m-#{sfx}", is_public: false, tracker_ids: [tracker.id])
tok = "WLMAILSPEC#{rand(1_000_000)}"
begin
  tgt = Issue.create!(project: proj, tracker: tracker, author: User.current,
                      subject: "#{tok} target", status: IssueStatus.first, priority: IssuePriority.first)
  region = lambda do |issue, macro|
    j = Journal.new(journalized: issue, user: User.current, notes: "BR #{macro} ER")
    j.id = 2_000_000_019
    j.created_on = Time.now
    m = Mailer.issue_edit(User.current, j)
    body = m.html_part ? m.html_part.body.to_s : m.body.to_s
    i = body.index('BR '); k = body.index(' ER')
    body[(i + 3)...k]
  end
  # 一覧：エラー枠でなく、表＋対象チケットへのリンクが出る（session で落ちない）
  list = region.call(tgt, "{{ref_issues(-s=#{tok})}}")
  raise "FAIL error box: #{list[0, 200]}" if list.include?('flash error') || list.include?('undefined method')
  raise "FAIL no list table: #{list[0, 120]}" unless list.start_with?('<table class="list issues">')
  raise "FAIL no link to target" unless list.include?(%(/issues/#{tgt.id}">))
  # 件数：数字だけ
  cnt = region.call(tgt, "{{ref_issues(-s=#{tok}, -c)}}")
  raise "FAIL count not 1: #{cnt.inspect}" unless cnt.strip == '1'
  # 不正マクロでも、メールで同じ体裁のエラー枠（view ヘルパ非対応でも組める）
  err = region.call(tgt, "{{ref_issues(-i=99999999)}}")
  raise "FAIL err not styled: #{err[0, 160]}" unless err.include?('class="flash error"')
  raise "FAIL err leaked undefined: #{err[0, 160]}" if err.include?('undefined method')
  puts "[1-9] PASS"
ensure
  proj.destroy # 作ったチケットも一緒に消える
end
```

**期待結果:** 通知メールの本文で、ref_issues がエラーの枠でなく一覧（表・リンク・件数）を出し、不正なマクロは同じ体裁のエラー枠になる（`session` で落ちない）

---

## 2. HTTP テスト - wiki_list

**実行方法:** [2-W-*]・[3-I-*]・[4-R-*] は、下の用意で作ったプロジェクトの Wiki ページ（`WLMacro` など）にマクロを書き込み（`PUT /projects/{ProjectIdent}/wiki/<ページ>.json`）、そのページの HTML を管理者の API キーで取って確かめる。用意の JSON の名前（`{ProjectIdent}`・`{Sfx}` など）を各試験のブロックに入れて流す。

**用意（HTTP テストの前に 1 回）:** 「セットアップデータ」のプロジェクト・ユーザー・Wiki ページ・チケット・カスタムクエリを作る（前回の残りは先に消す）。最後の行に JSON を出す。

```ruby
# 前回の残りを消す
Project.where('identifier LIKE ?', 'wl-spec-%').order(id: :desc).each(&:destroy)
User.where('login LIKE ?', 'wl_spec_%').each(&:destroy)
User.where('lastname LIKE ?', 'WLSpecNum%').each(&:destroy)
Role.where('name LIKE ?', 'WL_Spec_%').each(&:destroy)
sfx = SecureRandom.hex(3)
admin = User.find(1)
user = User.new(login: "wl_spec_#{sfx}", firstname: 'Wiki List', lastname: "User#{sfx}", mail: "wl_spec_#{sfx}@example.com", status: User::STATUS_ACTIVE)
user.password = user.password_confirmation = "Pw-#{sfx}-x9Z"
user.save!
# [4-R-65] 用: 管理者でないメンバー（プライベートコメントを見られない）。API キーでページを見る
viewer = User.new(login: "wl_spec_v_#{sfx}", firstname: 'Wiki List', lastname: "Viewer#{sfx}", mail: "wl_spec_v_#{sfx}@example.com", status: User::STATUS_ACTIVE)
viewer.password = viewer.password_confirmation = "Pw-#{sfx}-x9Z"
viewer.save!
# [4-R-64] 用: ログイン名が viewer の id と同じ数字のユーザー（数字はログイン名を先に探すことを確かめる）
num = User.new(login: viewer.id.to_s, firstname: 'Wiki List', lastname: "WLSpecNum#{sfx}", mail: "wl_spec_n_#{sfx}@example.com", status: User::STATUS_ACTIVE)
num.password = num.password_confirmation = "Pw-#{sfx}-x9Z"
num.save!
t1, t2 = Tracker.sorted.first(2)
st_new = IssueStatus.sorted.first
st_prog = IssueStatus.sorted.where(is_closed: false).where.not(id: st_new.id).first
st_closed = IssueStatus.sorted.where(is_closed: true).first
prj = Project.create!(name: "WL_Spec_#{sfx}", identifier: "wl-spec-#{sfx}", is_public: false, tracker_ids: [t1.id, t2.id])
prj.enabled_module_names = %w[issue_tracking wiki]
prj.save!
role = Role.create!(name: "WL_Spec_Role_#{sfx}", permissions: [:view_issues, :view_wiki_pages], assignable: true)
[admin, user, viewer].each { |u| Member.create!(principal: u, project: prj, roles: [role]) }
wiki = prj.wiki || Wiki.create!(project: prj, start_page: 'Wiki')
mk_page = ->(title, text, parent = nil) {
  page = WikiPage.new(wiki: wiki, title: title, parent: parent)
  page.content = WikiContent.new(page: page, text: text, author: admin)
  page.save!
  page
}
top = mk_page.call('WikiListTest', "担当: 山田太郎\n期間: 2024/01/01\n〜 2024/12/31")
mk_page.call('WikiListChild1', "担当: 佐藤花子\nステータス: 進行中", top)
mk_page.call('WikiListChild2', "担当: 鈴木一郎\nステータス: 完了", top)
WikiRedirect.create!(wiki: wiki, title: 'WLT', redirects_to: 'WikiListTest')
WikiRedirect.create!(wiki: wiki, title: 'WLT2', redirects_to: 'WikiListTest')
# [4-R-1] 用: 同じ Wiki の別名（[4-R-1] のページの既定の検索語に入る）
WikiRedirect.create!(wiki: wiki, title: "RefIssuesTest3_#{sfx}", redirects_to: "RefIssuesTest1_#{sfx}")
mk_issue = ->(subject, tracker, assignee, status, desc = '') {
  Issue.create!(project: prj, tracker: tracker, subject: "#{subject}_#{sfx}", author: admin, assigned_to: assignee, status: status, description: desc)
}
inl = mk_issue.call('IssueNameLinkTest', t1, admin, st_new)
r1 = mk_issue.call('RefIssuesTest1', t1, admin, st_new)
r2 = mk_issue.call('RefIssuesTest2', t1, user, st_prog, "説明に IssueNameLinkTest_#{sfx} を含む")
r3 = mk_issue.call('RefIssuesTest3', t2, admin, st_closed, 'WLPct 100%')
# [4-R-52]〜 用: wl_spec_<印>（作成者ではない）が RefIssuesTest1 に履歴を、RefIssuesTest2 にプライベートコメントを書く
Journal.create!(journalized: r1, user: user, notes: 'treated note')
Journal.create!(journalized: r2, user: user, notes: 'treated private note', private_notes: true)
# [4-R-64] 用: 数字のログイン名のユーザーが RefIssuesTest3 に履歴を書く
Journal.create!(journalized: r3, user: num, notes: 'treated by number')
# [4-R-69]・[4-R-70]・[4-R-79]・[4-R-80] 用: バージョンとカテゴリ（RefIssuesTest1 にバージョン、RefIssuesTest2 にカテゴリ、RefIssuesTest3 に 2 つ目の両方）
ver = Version.create!(project: prj, name: "WLVer_#{sfx}")
ver2 = Version.create!(project: prj, name: "WLVer2_#{sfx}")
cat = IssueCategory.create!(project: prj, name: "WLCat_#{sfx}")
cat2 = IssueCategory.create!(project: prj, name: "WLCat2_#{sfx}")
r1.reload.update!(fixed_version: ver)
r2.reload.update!(category: cat)
r3.reload.update!(fixed_version: ver2, category: cat2)
q = IssueQuery.new(name: "WikiListTestQuery_#{sfx}", project: prj, visibility: Query::VISIBILITY_PUBLIC, user: admin)
q.filters = { 'status_id' => { operator: '=', values: [st_new.id.to_s] } }
q.save!
# [2-W-14] 用: 名前と別名に HTML を入れたプロジェクト
xprj = Project.create!(name: "WL_Spec_<u>X</u>_#{sfx}", identifier: "wl-spec-x-#{sfx}", is_public: false)
xprj.enabled_module_names = %w[wiki]
xprj.save!
Member.create!(principal: admin, project: xprj, roles: [role])
xwiki = xprj.wiki || Wiki.create!(project: xprj, start_page: 'Wiki')
xpage = WikiPage.new(wiki: xwiki, title: 'WLXss')
xpage.content = WikiContent.new(page: xpage, text: 'WLK: <script>x</script><b onclick="y">k</b>', author: admin)
xpage.save!
WikiRedirect.create!(wiki: xwiki, title: '<u>wla', redirects_to: 'WLXss')
# [4-R-1] 用: ほかの Wiki の、同じ題名のページへの別名（[4-R-1] のページの既定の検索語に混ざらないこと）
WikiRedirect.create!(wiki: xwiki, title: "RefIssuesTest2_#{sfx}", redirects_to: "RefIssuesTest1_#{sfx}")
# [4-R-68] 用: ほかのプロジェクトのチケット
oprj = Project.create!(name: "WL_Spec_O_#{sfx}", identifier: "wl-spec-o-#{sfx}", is_public: false, tracker_ids: [t1.id])
oprj.enabled_module_names = %w[issue_tracking]
oprj.save!
Member.create!(principal: admin, project: oprj, roles: [role])
Issue.create!(project: oprj, tracker: t1, subject: "WLOther_#{sfx}", author: admin, status: st_new)
puts({ Sfx: sfx, ProjectIdent: prj.identifier, ProjectName: prj.name, UserLogin: user.login, UserId: user.id, UserName: user.name, AdminLogin: admin.login,
       QueryId: q.id, QueryName: q.name, Tracker1: t1.name, Tracker2: t2.name,
       StatusNewId: st_new.id, StatusNew: st_new.name, StatusClosedId: st_closed.id, AdminName: admin.name,
       InlId: inl.id, R1Id: r1.id, R2Id: r2.id, R3Id: r3.id, XssProjectIdent: xprj.identifier,
       ViewerId: viewer.id, ViewerKey: viewer.api_key }.to_json)
```

**後片付け（HTTP テストのあとに 1 回）:**

```ruby
Project.where('identifier LIKE ?', 'wl-spec-%').order(id: :desc).each(&:destroy)
User.where('login LIKE ?', 'wl_spec_%').each(&:destroy)
User.where('lastname LIKE ?', 'WLSpecNum%').each(&:destroy)
Role.where('name LIKE ?', 'WL_Spec_%').each(&:destroy)
puts 'cleanup: ok'
```

### [2-W-1] +title カラム

**マクロ:** `{{wiki_list(-p, +title)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-1] " + $(if ($c.Contains('/projects/{ProjectIdent}/wiki/WikiListTest">WikiListTest</a>') -and $c.Contains('/projects/{ProjectIdent}/wiki/WikiListChild1">WikiListChild1</a>') -and $c.Contains('/projects/{ProjectIdent}/wiki/WikiListChild2">WikiListChild2</a>')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-1] PASS`（ページタイトル（WikiListTest・WikiListChild1・WikiListChild2）がページへのリンクとして表示される）

### [2-W-2] +alias カラム

**マクロ:** `{{wiki_list(-p, +title, +alias)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title, +alias)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-2] " + $(if ($c -match '>WikiListTest</a></td><td>WLT<br\s*/?>WLT2</td>') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-2] PASS`（WikiListTest の行に別名 WLT と WLT2 が、改行で分けて表示される）

### [2-W-3] +project カラム

**マクロ:** `{{wiki_list(-p, +title, +project)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title, +project)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-3] " + $(if ($c.Contains('>WikiListTest</a></td><td>{ProjectName}</td>')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-3] PASS`（プロジェクト名が表示される）

### [2-W-4] -c オプション（子ページのみ）

**マクロ:** WikiListTest ページの最後に `{{wiki_list(-c, +title)}}` を足す（元の本文は残す）

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WikiListTest'
$body = @{ wiki_page = @{ text = "担当: 山田太郎`n期間: 2024/01/01`n〜 2024/12/31`n`n{{wiki_list(-c, +title)}}" } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-4] " + $(if ($c.Contains('/projects/{ProjectIdent}/wiki/WikiListChild1">WikiListChild1</a>') -and $c.Contains('/projects/{ProjectIdent}/wiki/WikiListChild2">WikiListChild2</a>') -and -not $c.Contains('>WikiListTest</a>') -and -not $c.Contains('>WLMacro</a>')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-4] PASS`（WikiListChild1, WikiListChild2 のみ表示。WikiListTest は除外）

### [2-W-5] -p オプション（現在のプロジェクト）

**マクロ:** `{{wiki_list(-p, +title)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-5] " + $(if ($c.Contains('>WikiListTest</a>') -and ([regex]::Matches($c, 'href="[^"]*/wiki/')).Count -eq ([regex]::Matches($c, 'href="[^"]*/projects/{ProjectIdent}/wiki/')).Count) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-5] PASS`（現在のプロジェクトの Wiki ページだけが表示される（ページへのリンクがすべて現在のプロジェクトのもの））

### [2-W-6] -p=PROJECT オプション

**マクロ:** `{{wiki_list(-p={ProjectName}, +title)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p={ProjectName}, +title)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-6] " + $(if ($c.Contains('>WikiListTest</a>') -and ([regex]::Matches($c, 'href="[^"]*/wiki/')).Count -eq ([regex]::Matches($c, 'href="[^"]*/projects/{ProjectIdent}/wiki/')).Count) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-6] PASS`（指定プロジェクトの Wiki ページだけが表示される）

### [2-W-7] -w=WIDTH オプション

**マクロ:** `{{wiki_list(-p, -w=80%, +title)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, -w=80%, +title)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-7] " + $(if ($c.Contains('<table width="80%">')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-7] PASS`（`<table width="80%">` が出力される）

### [2-W-8] キーワード抽出（行末まで）

**マクロ:** `{{wiki_list(-p, +title, 担当:)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title, 担当:)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-8] " + $(if ($c.Contains('<th>担当:</th>') -and $c.Contains('山田太郎') -and $c.Contains('佐藤花子') -and $c.Contains('鈴木一郎')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-8] PASS`（「担当:」の後のテキスト（山田太郎・佐藤花子・鈴木一郎）が表示される）

### [2-W-9] キーワード抽出（終端文字まで）

**マクロ:** `{{wiki_list(-p, +title, 期間:\〜)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title, 期間:\〜)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-9] " + $(if ($c.Contains('2024/01/01') -and -not $c.Contains('2024/12/31')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-9] PASS`（「期間:」から「〜」までのテキスト（2024/01/01）が表示され、「〜」の後（2024/12/31）は表示されない）

### [2-W-10] カラム名カスタマイズ

**マクロ:** `{{wiki_list(-p, +title, 担当:|責任者)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title, 担当:|責任者)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-10] " + $(if ($c.Contains('<th>責任者</th>') -and $c.Contains('山田太郎')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-10] PASS`（カラムヘッダーが「責任者」）

### [2-W-11] カラム名と幅のカスタマイズ

**マクロ:** `{{wiki_list(-p, +title, 担当:|責任者|150px)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, +title, 担当:|責任者|150px)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-11] " + $(if ($c.Contains('<th width="150px">責任者</th>')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-11] PASS`（ヘッダー「責任者」、幅 150px）

### [2-W-12] エラー: パラメータなし

**マクロ:** `{{wiki_list()}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list()}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-12] " + $(if ($c -match 'flash error' -and $c.Contains('no parameters') -and $c.Contains('usage:')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-12] PASS`（エラーメッセージ（usage）が表示）

### [2-W-13] エラー: 不明なオプション

**マクロ:** `{{wiki_list(-x, +title)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-x, +title)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-13] " + $(if ($c -match 'flash error' -and $c.Contains('unknown option: -x')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-13] PASS`（`unknown option: -x` エラー）

### [2-W-14] 書いた文字・付けた名前は HTML として働かない

**マクロ:** `{{wiki_list(-p, -w=1" onclick="x, +title, +project|<u>prj</u>, +alias|<u>col</u>|1" onclick="x, WLK:)}}`（用意の、名前と別名に HTML を入れたプロジェクトの Wiki に書く）

表示名・列の幅・表の横幅（マクロを書いた人が書く）と、プロジェクトの名前・ページの別名・ページから抜き出した文字（ほかの人が書く）が、HTML として働かずに出ることを確かめる。

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{XssProjectIdent}/wiki/WLMacro'
$macro = '{{wiki_list(-p, -w=1" onclick="x, +title, +project|<u>prj</u>, +alias|<u>col</u>|1" onclick="x, WLK:)}}'
$body = @{ wiki_page = @{ text = $macro } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$checks = [ordered]@{
  no_tag      = -not ($c -match '<u>|<script|onclick="x|onclick="y')
  table_width = $c.Contains('<table width="1&quot; onclick=&quot;x">')
  col_name    = $c.Contains('<th>&lt;u&gt;prj&lt;/u&gt;</th>')
  col_width   = $c.Contains('<th width="1&quot; onclick=&quot;x">&lt;u&gt;col&lt;/u&gt;</th>')
  project     = $c.Contains('WL_Spec_&lt;u&gt;X&lt;/u&gt;_{Sfx}')
  alias       = $c.Contains('&lt;u&gt;wla')
  keyword     = $c.Contains('&lt;script&gt;x')
}
"[2-W-14] " + $(if (-not ($checks.Values -contains $false)) { 'PASS' } else { "FAIL: $(($checks.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ') $c" })
```

**期待結果:** `[2-W-14] PASS`（`<u>` や `onclick` が HTML として働かず、`&lt;u&gt;` などのエスケープした文字で出る）

### [2-W-15] 抜き出した文字の中の wiki_list は動かない

**マクロ:** `WLNest` ページに `WLN: {{wiki_list(-p={ProjectName}, +title, WLN:)}}` を書き、`WLMacro` に `{{wiki_list(-p, +title, WLN:)}}`

抜き出した文字の中の wiki_list が自分を呼び続けず、ページが開けることを確かめる（試験の最後に WLNest を消す）。

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $base = '{BaseUrl}/projects/{ProjectIdent}/wiki'
$put = { param($page, $text) $b = @{ wiki_page = @{ text = $text } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri "$base/$page.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null }
& $put 'WLNest' 'WLN: {{wiki_list(-p={ProjectName}, +title, WLN:)}}'
& $put 'WLMacro' '{{wiki_list(-p, +title, WLN:)}}'
try {
  $c = (((Invoke-WebRequest -Uri "$base/WLMacro" -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
  "[2-W-15] " + $(if ($c.Contains('/wiki/WLNest">WLNest</a>') -and -not ($c -match 'flash error') -and [regex]::Matches($c, '<table').Count -eq 1) { 'PASS' } else { "FAIL: $c" })
} catch { "[2-W-15] FAIL: $($_.Exception.Message)" }
finally { Invoke-RestMethod -Method Delete -Uri "$base/WLNest.json" -Headers $h | Out-Null }
```

**期待結果:** `[2-W-15] PASS`（ページが開け、WLNest の行が出る。抜き出した文字の中の wiki_list は何も出さない（表は 1 つだけ））

### [2-W-16] 1 ページの中にキーワードが 2 つあると 2 行になる

**マクロ:** `WLMulti` ページに `WLM: a1` と `WLM: b2` の 2 行を書き、`WLMacro` に `{{wiki_list(-p, +title, WLM:)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $base = '{BaseUrl}/projects/{ProjectIdent}/wiki'
$put = { param($page, $text) $b = @{ wiki_page = @{ text = $text } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri "$base/$page.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null }
& $put 'WLMulti' "WLM: a1`nWLM: b2"
& $put 'WLMacro' '{{wiki_list(-p, +title, WLM:)}}'
try {
  $c = (((Invoke-WebRequest -Uri "$base/WLMacro" -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
  $rows = [regex]::Matches($c, '/wiki/WLMulti">WLMulti</a></td><td>(?:<p>)?(\w+)') | ForEach-Object { $_.Groups[1].Value }
  "[2-W-16] " + $(if (($rows -join ',') -eq 'a1,b2') { 'PASS' } else { "FAIL: $c" })
} catch { "[2-W-16] FAIL: $($_.Exception.Message)" }
finally { Invoke-RestMethod -Method Delete -Uri "$base/WLMulti.json" -Headers $h | Out-Null }
```

**期待結果:** `[2-W-16] PASS`（WLMulti の行が 2 つ（a1 と b2）出る）

### [2-W-17] エラー: 同じオプションを 2 回書く

**マクロ:** `{{wiki_list(-p, -p={ProjectName}, +title)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(-p, -p={ProjectName}, +title)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[2-W-17] " + $(if ($c -match 'flash error' -and $c.Contains('parameter error: - the same option is specified more than once: -p')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[2-W-17] PASS`（`the same option is specified more than once: -p` エラー）

### [2-W-18] -p・-c 省略時は、閲覧できるプロジェクトの Wiki に限定する

**マクロ:** `{{wiki_list(+title)}}`（対象を絞るオプションを付けない）

`-p`（プロジェクト）も `-c`（子ページ）も付けないと、閲覧できるすべてのプロジェクトの Wiki を対象にする。別プロジェクトのページも出るが、見られないプロジェクトのページは出ない（本体のページ単位の可視判定と同じ範囲）。管理者（`{ApiKey}`）は別プロジェクト wl-spec-x のページ WLXss も見え、wl-spec のメンバーだが wl-spec-x のメンバーではない閲覧者（`{ViewerKey}`）は WLXss が見えないことを確かめる。

```powershell
$ha = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $hv = @{ 'X-Redmine-API-Key' = '{ViewerKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{wiki_list(+title)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $ha -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$ca = (((Invoke-WebRequest -Uri $u -Headers $ha).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$cv = (((Invoke-WebRequest -Uri $u -Headers $hv).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$checks = [ordered]@{
  admin_sees_own     = $ca.Contains('>WikiListTest</a>')
  admin_sees_other   = $ca.Contains('>WLXss</a>')
  viewer_sees_own    = $cv.Contains('>WikiListTest</a>')
  viewer_hides_other = -not $cv.Contains('>WLXss</a>')
}
"[2-W-18] " + $(if (-not ($checks.Values -contains $false)) { 'PASS' } else { "FAIL: $(($checks.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')" })
```

**期待結果:** `[2-W-18] PASS`（管理者は別プロジェクトの WLXss も表示、閲覧者は WLXss 非表示。どちらも WikiListTest は表示）

---

## 3. HTTP テスト - issue_name_link

### [3-I-1] 基本的な使用

**マクロ:** `{{issue_name_link(IssueNameLinkTest_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link(IssueNameLinkTest_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-1] " + $(if ($c -match '/issues/{InlId}">IssueNameLinkTest_{Sfx}</a>') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-1] PASS`（チケットへのリンクが生成、表示テキストは題名）

### [3-I-2] 表示テキスト指定

**マクロ:** `{{issue_name_link(IssueNameLinkTest_{Sfx}|テストリンク)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link(IssueNameLinkTest_{Sfx}|テストリンク)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-2] " + $(if ($c -match '/issues/{InlId}">テストリンク</a>') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-2] PASS`（リンクテキストが「テストリンク」）

### [3-I-3] プロジェクト指定

**マクロ:** `{{issue_name_link({ProjectIdent}:IssueNameLinkTest_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link({ProjectIdent}:IssueNameLinkTest_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-3] " + $(if ($c -match '/issues/{InlId}">IssueNameLinkTest_{Sfx}</a>') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-3] PASS`（指定プロジェクトのチケットへのリンク）

### [3-I-4] プロジェクトと表示テキスト両方

**マクロ:** `{{issue_name_link({ProjectIdent}:IssueNameLinkTest_{Sfx}|リンク)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link({ProjectIdent}:IssueNameLinkTest_{Sfx}|リンク)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-4] " + $(if ($c -match '/issues/{InlId}">リンク</a>') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-4] PASS`（プロジェクト指定＋カスタム表示テキスト）

### [3-I-5] エラー: パラメータなし

**マクロ:** `{{issue_name_link()}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link()}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-5] " + $(if ($c -match 'flash error' -and $c.Contains('parameter error: - no parameters') -and $c.Contains('usage: {{issue_name_link(')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-5] PASS`（`parameter error: - no parameters` エラーと使い方）

### [3-I-6] エラー: パラメータ過多

**マクロ:** `{{issue_name_link(a, b)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link(a, b)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-6] " + $(if ($c -match 'flash error' -and $c.Contains('too many parameters')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-6] PASS`（`too many parameters` エラー）

### [3-I-7] エラー: チケットが見つからない

**マクロ:** `{{issue_name_link(NonExistentIssue)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link(NonExistentIssue)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-7] " + $(if ($c -match 'flash error' -and $c.Contains('issue:NonExistentIssue is not found')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-7] PASS`（`issue:NonExistentIssue is not found` エラー）

### [3-I-8] エラー: プロジェクトが見つからない

**マクロ:** `{{issue_name_link(nonexistent:SomeIssue)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{issue_name_link(nonexistent:SomeIssue)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[3-I-8] " + $(if ($c -match 'flash error' -and $c.Contains('project:nonexistent is not found')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[3-I-8] PASS`（`project:nonexistent is not found` エラー）

---

## 4. HTTP テスト - ref_issues

### 基本機能

#### [4-R-1] デフォルト動作

**マクロ:** Wikiページ「RefIssuesTest1_{Sfx}」に `{{ref_issues()}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/RefIssuesTest1_{Sfx}'
$body = @{ wiki_page = @{ text = '{{ref_issues()}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-1] " + $(if ($set -eq 'RefIssuesTest1,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-1] PASS`（ページ名（RefIssuesTest1_…）と、同じ Wiki の別名（RefIssuesTest3_…）を含むチケットが一覧表示。ほかの Wiki にある同じ題名への別名（RefIssuesTest2_…）は検索語に混ざらない）

#### [4-R-2] -i オプション（クエリID）

**マクロ:** `{{ref_issues(-i={QueryId})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-i={QueryId})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-2] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-2] PASS`（指定クエリ（新規のみ）の結果が表示）

#### [4-R-3] -q オプション（クエリ名）

**マクロ:** `{{ref_issues(-q={QueryName})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-q={QueryName})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-3] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-3] PASS`（「WikiListTestQuery_…」（新規のみ）の結果が表示）

### プロジェクト制限

#### [4-R-4] -p オプション

**マクロ:** `{{ref_issues(-p)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$rows = ([regex]::Matches($c, '<tr id="issue-')).Count
"[4-R-4] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and $rows -eq 4) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-4] PASS`（現在のプロジェクトのチケット 4 件のみ）

#### [4-R-5] -p=identifier オプション

**マクロ:** `{{ref_issues(-p={ProjectIdent})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p={ProjectIdent})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$rows = ([regex]::Matches($c, '<tr id="issue-')).Count
"[4-R-5] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and $rows -eq 4) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-5] PASS`（指定プロジェクトのチケット 4 件のみ）

### 検索キーワード

#### [4-R-6] -s オプション（題名検索）

**マクロ:** `{{ref_issues(-s=RefIssuesTest1_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-s=RefIssuesTest1_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-6] " + $(if ($set -eq 'RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-6] PASS`（題名に「RefIssuesTest1_…」を含むチケット）

#### [4-R-7] -d オプション（説明検索）

**マクロ:** `{{ref_issues(-d=IssueNameLinkTest_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-d=IssueNameLinkTest_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-7] " + $(if ($set -eq 'RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-7] PASS`（説明にキーワードを含むチケット（RefIssuesTest2）だけ。題名に含む IssueNameLinkTest は出ない）

#### [4-R-8] -w オプション（題名＋説明）

**マクロ:** `{{ref_issues(-w=IssueNameLinkTest_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-w=IssueNameLinkTest_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-8] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-8] PASS`（題名に含む IssueNameLinkTest と、説明に含む RefIssuesTest2）

#### [4-R-9] 複数キーワード（OR）

**マクロ:** `{{ref_issues(-s=RefIssuesTest1_{Sfx}|RefIssuesTest2_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-s=RefIssuesTest1_{Sfx}|RefIssuesTest2_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-9] " + $(if ($set -eq 'RefIssuesTest1,RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-9] PASS`（どちらかを含むチケット）

#### [4-R-71] -s の % と _ は文字として探す

**マクロ:** `{{ref_issues(-p, -s=%|RefIssuesTest_, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -s=%|RefIssuesTest_, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-71] " + $(if ($txt -eq '0') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-71] PASS`（件数が 0（% と _ を文字として探すので、どの題名にも当たらない。本体の「含む」と同じ））

#### [4-R-72] -s で _ を含む語

**マクロ:** `{{ref_issues(-p, -s=RefIssuesTest1_, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -s=RefIssuesTest1_, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-72] " + $(if ($txt -eq '1') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-72] PASS`（件数が 1（RefIssuesTest1_… だけ））


### フィルタ

#### [4-R-10] -f オプション（=演算子）

**マクロ:** `{{ref_issues(-f:status_id={StatusNewId})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:status_id={StatusNewId})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-10] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-10] PASS`（用意したチケットのうち、ステータスが新規のもの）

#### [4-R-11] -f:tracker（名前指定）

**マクロ:** `{{ref_issues(-f:tracker={Tracker1})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:tracker={Tracker1})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-11] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-11] PASS`（用意したチケットのうち、1 つ目のトラッカーのもの）

#### [4-R-12] -f:status（名前指定）

**マクロ:** `{{ref_issues(-f:status={StatusNew})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:status={StatusNew})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-12] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-12] PASS`（用意したチケットのうち、ステータスが新規のもの）

#### [4-R-13] -f:assigned_to（名前指定）

**マクロ:** `{{ref_issues(-f:assigned_to={AdminLogin})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:assigned_to={AdminLogin})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-13] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-13] PASS`（用意したチケットのうち、担当者が admin（`{AdminLogin}`）のもの）

#### [4-R-14] 複数フィルタ

**マクロ:** `{{ref_issues(-f:tracker={Tracker1}, -f:status={StatusNew})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:tracker={Tracker1}, -f:status={StatusNew})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-14] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-14] PASS`（両方の条件を満たすチケット）

#### [4-R-15] 演算子指定

**マクロ:** `{{ref_issues(-f:status_id ! {StatusClosedId})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:status_id ! {StatusClosedId})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-15] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-15] PASS`（終了（RefIssuesTest3 のステータス）でないチケット）

#### [4-R-52] -f:treated（ログイン名・履歴を書いた人）

**マクロ:** `{{ref_issues(-p, -f:treated {UserLogin} [1days_ago]|[-1days_ago])}}`

期間は昨日〜明日（`[-1days_ago]` は明日）。用意で作ったチケット・履歴は今日なので、時刻の境目に左右されない。

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {UserLogin} [1days_ago]|[-1days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-52] " + $(if ($set -eq 'RefIssuesTest1,RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-52] PASS`（wl_spec_<印> が履歴を書いた RefIssuesTest1 と、プライベートコメントを書いた RefIssuesTest2（作成者ではない。管理者はプライベートコメントを見られる））

#### [4-R-53] -f:treated（ユーザーの ID）

**マクロ:** `{{ref_issues(-p, -f:treated {UserId} [1days_ago]|[-1days_ago])}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {UserId} [1days_ago]|[-1days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-53] " + $(if ($set -eq 'RefIssuesTest1,RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-53] PASS`（[4-R-52] と同じ結果）

#### [4-R-54] -f:treated（作成した人）

**マクロ:** `{{ref_issues(-p, -f:treated {AdminLogin} [1days_ago]|[-1days_ago])}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {AdminLogin} [1days_ago]|[-1days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-54] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-54] PASS`（用意したチケットはすべて admin が作成）

#### [4-R-63] -f:treated（[current_user]）

**マクロ:** `{{ref_issues(-p, -f:treated [current_user] [1days_ago]|[-1days_ago])}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated [current_user] [1days_ago]|[-1days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-63] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-63] PASS`（見ている admin で、[4-R-54] と同じ結果）

#### [4-R-55] -f:treated（作成した人・期間の外）

**マクロ:** `{{ref_issues(-p, -f:treated {AdminLogin} 2000-01-01|2000-12-31)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {AdminLogin} 2000-01-01|2000-12-31)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-55] " + $(if ($set -eq '' -and $c -notmatch 'flash error') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-55] PASS`（エラーにならず、1 件も出ない）

#### [4-R-60] -f:treated（履歴を書いた人・期間の外）

**マクロ:** `{{ref_issues(-p, -f:treated {UserLogin} 2000-01-01|2000-12-31)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {UserLogin} 2000-01-01|2000-12-31)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-60] " + $(if ($set -eq '' -and $c -notmatch 'flash error') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-60] PASS`（エラーにならず、1 件も出ない（履歴の日付でも期間を見る））

#### [4-R-61] -f:treated（作成した人・先の期間）

**マクロ:** `{{ref_issues(-p, -f:treated {AdminLogin} 2999-01-01|2999-12-31)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {AdminLogin} 2999-01-01|2999-12-31)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-61] " + $(if ($set -eq '' -and $c -notmatch 'flash error') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-61] PASS`（エラーにならず、1 件も出ない）

#### [4-R-62] -f:treated（履歴を書いた人・先の期間）

**マクロ:** `{{ref_issues(-p, -f:treated {UserLogin} 2999-01-01|2999-12-31)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {UserLogin} 2999-01-01|2999-12-31)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-62] " + $(if ($set -eq '' -and $c -notmatch 'flash error') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-62] PASS`（エラーにならず、1 件も出ない）

#### [4-R-64] -f:treated（数字だけのログイン名）

**マクロ:** `{{ref_issues(-p, -f:treated {ViewerId} [1days_ago]|[-1days_ago])}}`

数字だけのときは、同じログイン名のユーザーを先に探す。

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {ViewerId} [1days_ago]|[-1days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-64] " + $(if ($set -eq 'RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-64] PASS`（ログイン名が `{ViewerId}` のユーザーが履歴を書いた RefIssuesTest3 だけ（id が `{ViewerId}` の wl_spec_v_<印> は何もしていない））

#### [4-R-65] -f:treated（プライベートコメントを見られない人が見る）

**マクロ:** `{{ref_issues(-p, -f:treated {UserLogin} [1days_ago]|[-1days_ago])}}`

マクロは管理者が書き、ページは wl_spec_v_<印>（`{ViewerKey}`）で見る。

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {UserLogin} [1days_ago]|[-1days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers @{ 'X-Redmine-API-Key' = '{ViewerKey}' }).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-65] " + $(if ($set -eq 'RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-65] PASS`（RefIssuesTest1 だけ（RefIssuesTest2 の履歴はプライベートコメントなので数えない））

#### [4-R-67] -f:author（ログイン名）

**マクロ:** `{{ref_issues(-p, -f:author={AdminLogin})}}` と `{{ref_issues(-p, -f:author={UserLogin}, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$render = { param($text) $b = @{ wiki_page = @{ text = $text } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null; (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0] }
$set = { param($c) (@([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d|WLOther)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }) | Sort-Object -Unique) -join ',' }
$count = { param($c) ($c -replace '<[^>]+>', '').Trim() }
$a = & $render '{{ref_issues(-p, -f:author={AdminLogin})}}'
$b = & $render '{{ref_issues(-p, -f:author={UserLogin}, -c)}}'
"[4-R-67] " + $(if ((& $set $a) -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and (& $count $b) -eq '0') { 'PASS' } else { "FAIL: $a / $b" })
```

**期待結果:** `[4-R-67] PASS`（admin が作成者のチケットは用意した 4 件。wl_spec_<印> が作成者のチケットは 0 件）

#### [4-R-68] -f:project（プロジェクトの名前）

**マクロ:** `{{ref_issues(-f:project={ProjectName})}}` と `{{ref_issues(-f:project=WL_Spec_O_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$render = { param($text) $b = @{ wiki_page = @{ text = $text } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null; (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0] }
$set = { param($c) (@([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d|WLOther)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }) | Sort-Object -Unique) -join ',' }
$count = { param($c) ($c -replace '<[^>]+>', '').Trim() }
$a = & $render '{{ref_issues(-f:project={ProjectName})}}'
$b = & $render '{{ref_issues(-f:project=WL_Spec_O_{Sfx})}}'
"[4-R-68] " + $(if ((& $set $a) -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and (& $set $b) -eq 'WLOther') { 'PASS' } else { "FAIL: $a / $b" })
```

**期待結果:** `[4-R-68] PASS`（用意したプロジェクトのチケット（4 件）だけが出て、ほかのプロジェクトのチケット（WLOther_…）は出ない。ほかのプロジェクトの名前では WLOther_… だけが出る）

#### [4-R-69] -f:version（バージョンの名前）

**マクロ:** `{{ref_issues(-p, -f:version=WLVer_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:version=WLVer_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-69] " + $(if ($set -eq 'RefIssuesTest1') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-69] PASS`（RefIssuesTest1 だけ）

#### [4-R-70] -f:category（カテゴリの名前）

**マクロ:** `{{ref_issues(-p, -f:category=WLCat_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:category=WLCat_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-70] " + $(if ($set -eq 'RefIssuesTest2') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-70] PASS`（RefIssuesTest2 だけ）


### 表示形式

#### [4-R-16] -t オプション

**マクロ:** `{{ref_issues(-p, -t)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -t)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-16] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and -not $c.Contains('<a ')) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-16] PASS`（題名がプレーンテキストで表示（リンクなし））

#### [4-R-17] -t=column オプション

**マクロ:** `{{ref_issues(-p, -t=id)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -t=id)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-17] " + $(if ($c.Contains('<p>{InlId}</p>') -and $c.Contains('<p>{R3Id}</p>') -and -not $c.Contains('<a ')) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-17] PASS`（ID がテキストで表示（リンクなし））

#### [4-R-18] -l オプション

**マクロ:** `{{ref_issues(-p, -l)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -l)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-18] " + $(if ($c -match '/issues/{R1Id}">RefIssuesTest1_{Sfx}</a>' -and $set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and -not $c.Contains('<table')) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-18] PASS`（題名がリンクとして表示（表は出ない））

#### [4-R-19] -l=column オプション

**マクロ:** `{{ref_issues(-p, -l=id)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -l=id)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-19] " + $(if ($c -match '/issues/{R1Id}">{R1Id}</a>' -and $c -match '/issues/{R3Id}">{R3Id}</a>') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-19] PASS`（ID がリンクとして表示）

#### [4-R-20] -c オプション（件数）

**マクロ:** `{{ref_issues(-p, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-20] " + $(if ($txt -eq '4') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-20] PASS`（件数（4）のみが数字で表示）

#### [4-R-21] -0 オプション（0件非表示）

**マクロ:** `{{ref_issues(-f:subject ~ 存在しない_{Sfx}, -0)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:subject ~ 存在しない_{Sfx}, -0)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-21] " + $(if ($txt -eq '' -and -not $c.Contains('<table')) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-21] PASS`（0 件なので何も表示されない）

#### [4-R-22] -n オプション

**マクロ:** `{{ref_issues(-p, -n=2)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -n=2)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$rows = ([regex]::Matches($c, '<tr id="issue-')).Count
"[4-R-22] " + $(if ($rows -eq 2) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-22] PASS`（最大 2 件のみ表示）

### カラム指定

#### [4-R-23] 単一カラム

**マクロ:** `{{ref_issues(-p, subject)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, subject)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$cols = ([regex]::Matches($c, '<th class="([a-z_]+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -ne 'buttons' }) -join ','
"[4-R-23] " + $(if ($cols -eq 'id,subject') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-23] PASS`（題名カラムのみ（# の列はいつも付く））

#### [4-R-24] 複数カラム

**マクロ:** `{{ref_issues(-p, id, subject, status)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, id, subject, status)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$cols = ([regex]::Matches($c, '<th class="([a-z_]+)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -ne 'buttons' }) -join ','
"[4-R-24] " + $(if ($cols -eq 'id,subject,status') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-24] PASS`（指定 3 カラムが順番に表示）

### 特殊変数

#### [4-R-25] [current_user]

**マクロ:** `{{ref_issues(-f:assigned_to=[current_user])}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:assigned_to=[current_user])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-25] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-25] PASS`（用意したチケットのうち、現在のユーザー（admin）が担当のもの）

#### [4-R-26] [current_project_id]

**マクロ:** `{{ref_issues(-f:project_id=[current_project_id])}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:project_id=[current_project_id])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$rows = ([regex]::Matches($c, '<tr id="issue-')).Count
"[4-R-26] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and $rows -eq 4) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-26] PASS`（現在のプロジェクトのチケット 4 件）

#### [4-R-27] [Ndays_ago]

**マクロ:** `{{ref_issues(-f:created_on >= [7days_ago])}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:created_on >= [7days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-27] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-27] PASS`（過去 7 日以内に作成されたチケット（用意した 4 件を含む））

### 並び順・グループ

#### [4-R-36] -o オプション（昇順）

**マクロ:** `{{ref_issues(-p, -o=subject, subject)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o=subject, subject)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-36] " + $(if ($o -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-36] PASS`（IssueNameLinkTest、RefIssuesTest1、RefIssuesTest2、RefIssuesTest3 の順に表示）

#### [4-R-37] -o オプション（降順）

**マクロ:** `{{ref_issues(-p, -o=subject:desc, subject)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o=subject:desc, subject)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-37] " + $(if ($o -eq 'RefIssuesTest3,RefIssuesTest2,RefIssuesTest1,IssueNameLinkTest') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-37] PASS`（RefIssuesTest3、RefIssuesTest2、RefIssuesTest1、IssueNameLinkTest の順に表示）

#### [4-R-38] -o オプション（複数カラム）

**マクロ:** `{{ref_issues(-p, -o=tracker|subject:desc, tracker, subject)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o=tracker|subject:desc, tracker, subject)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-38] " + $(if ($o -eq 'RefIssuesTest2,RefIssuesTest1,IssueNameLinkTest,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-38] PASS`（トラッカーの順（管理画面のトラッカーの並び順）に並び、同じトラッカーの中は題名の降順（RefIssuesTest2、RefIssuesTest1、IssueNameLinkTest、RefIssuesTest3））

#### [4-R-39] -g オプション

**マクロ:** `{{ref_issues(-p, -g=tracker, -o=subject)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -g=tracker, -o=subject)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$g = ([regex]::Matches($c, '(?s)<span class="name">(.*?)</span>\s*<span class="[^"]*count[^"]*">(\d+)</span>') | ForEach-Object { ($_.Groups[1].Value -replace '<[^>]+>', '').Trim() + ':' + $_.Groups[2].Value }) -join ','
"[4-R-39] " + $(if ($g -eq '{Tracker1}:3,{Tracker2}:1' -and $o -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-39] PASS`（トラッカーごとの見出しが表示される（1 つ目のトラッカー: 3件、2 つ目: 1件）。各グループの中は題名の昇順）

#### [4-R-40] -g オプション（担当者）

**マクロ:** `{{ref_issues(-p, -g=assigned_to)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -g=assigned_to)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$g = ([regex]::Matches($c, '(?s)<span class="name">(.*?)</span>\s*<span class="[^"]*count[^"]*">(\d+)</span>') | ForEach-Object { ($_.Groups[1].Value -replace '<[^>]+>', '').Trim() + ':' + $_.Groups[2].Value }) -join ','
"[4-R-40] " + $(if (((($g -split ',') | Sort-Object) -join ',') -eq ((@('{AdminName}:3', '{UserName}:1') | Sort-Object) -join ',')) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-40] PASS`（担当者ごとの見出しが表示される（admin: 3件、用意したユーザー: 1件））

#### [4-R-41] -o・-g とカスタムクエリ

**マクロ:** `{{ref_issues(-q={QueryName}, -o=subject:desc, -g=tracker)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-q={QueryName}, -o=subject:desc, -g=tracker)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$g = ([regex]::Matches($c, '(?s)<span class="name">(.*?)</span>\s*<span class="[^"]*count[^"]*">(\d+)</span>') | ForEach-Object { ($_.Groups[1].Value -replace '<[^>]+>', '').Trim() + ':' + $_.Groups[2].Value }) -join ','
"[4-R-41] " + $(if ($g -eq '{Tracker1}:2' -and $o -eq 'RefIssuesTest1,IssueNameLinkTest') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-41] PASS`（クエリの条件（新規のみ）で絞り込まれたまま、トラッカーごとの見出しで分かれ、各グループの中は題名の降順）

#### [4-R-42] -o と -n

**マクロ:** `{{ref_issues(-p, -o=subject:desc, -n=2)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o=subject:desc, -n=2)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-42] " + $(if ($o -eq 'RefIssuesTest3,RefIssuesTest2') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-42] PASS`（RefIssuesTest3、RefIssuesTest2 の2件のみ表示（並べた順の上から2件））

#### [4-R-43] -g と -n

**マクロ:** `{{ref_issues(-p, -g=tracker, -o=subject, -n=2)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -g=tracker, -o=subject, -n=2)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$g = ([regex]::Matches($c, '(?s)<span class="name">(.*?)</span>\s*<span class="[^"]*count[^"]*">(\d+)</span>') | ForEach-Object { ($_.Groups[1].Value -replace '<[^>]+>', '').Trim() + ':' + $_.Groups[2].Value }) -join ','
"[4-R-43] " + $(if ($g -eq '{Tracker1}:3' -and $o -eq 'IssueNameLinkTest,RefIssuesTest1') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-43] PASS`（1 つ目のトラッカーの見出しと IssueNameLinkTest、RefIssuesTest1 の2行のみ表示。見出しの件数はグループ全体の 3）

#### [4-R-44] -g と -c

**マクロ:** `{{ref_issues(-p, -g=tracker, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -g=tracker, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-44] " + $(if ($txt -eq '4') { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-44] PASS`（件数（4）のみが数字で表示（-g は使われない））

#### [4-R-45] -g と -l

**マクロ:** `{{ref_issues(-p, -g=tracker, -l)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -g=tracker, -l)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
"[4-R-45] " + $(if ($set -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2,RefIssuesTest3' -and $c -match '/issues/{R1Id}">RefIssuesTest1_{Sfx}</a>' -and -not $c.Contains('<span class="name">') -and -not $c.Contains('<table')) { 'PASS' } else { "FAIL: $o" })
```

**期待結果:** `[4-R-45] PASS`（題名がリンクとして横並びで表示され、見出しは表示されない）

### エラーケース

#### [4-R-28] 存在しないクエリID

**マクロ:** `{{ref_issues(-i=99999)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-i=99999)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-28] " + $(if ($c -match 'flash error' -and $c.Contains('can not find CustomQuery ID')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-28] PASS`（`can not find CustomQuery ID` エラー）

#### [4-R-29] 存在しないクエリ名

**マクロ:** `{{ref_issues(-q=NonExistent)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-q=NonExistent)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-29] " + $(if ($c -match 'flash error' -and $c.Contains('can not find CustomQuery Name')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-29] PASS`（`can not find CustomQuery Name` エラー）

#### [4-R-30] 不明なオプション

**マクロ:** `{{ref_issues(-x)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-x)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-30] " + $(if ($c -match 'flash error' -and $c.Contains('unknown option:-x') -and -not ($c -match '\.rb:\d+')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-30] PASS`（`unknown option:-x` エラー。サーバーの中のファイルの場所は出ない）

#### [4-R-31] 不正な表示件数

**マクロ:** `{{ref_issues(-n=abc)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-n=abc)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-31] " + $(if ($c -match 'flash error' -and $c.Contains('display limit must be a positive integer')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-31] PASS`（`display limit must be a positive integer` エラー）

#### [4-R-32] 表示件数上限超過

**マクロ:** `{{ref_issues(-n=2000)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-n=2000)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-32] " + $(if ($c -match 'flash error' -and $c.Contains('exceeds maximum (1000)')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-32] PASS`（`exceeds maximum (1000)` エラー）

#### [4-R-33] 不明なカラム

**マクロ:** `{{ref_issues(-p, unknown_column)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, unknown_column)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-33] " + $(if ($c -match 'flash error' -and $c.Contains('unknown column')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-33] PASS`（`unknown column` エラー）

#### [4-R-34] 不正な演算子

**マクロ:** `{{ref_issues(-f:status_id ?? 1)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:status_id ?? 1)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-34] " + $(if ($c -match 'flash error' -and $c.Contains('invalid operator')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-34] PASS`（`invalid operator` エラー）

#### [4-R-35] 存在しないフィルタ値

**マクロ:** `{{ref_issues(-f:tracker=存在しない)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-f:tracker=存在しない)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-35] " + $(if ($c -match 'flash error' -and $c.Contains('can not resolve')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-35] PASS`（`can not resolve` エラー）

#### [4-R-46] 並べ替えできないカラム

**マクロ:** `{{ref_issues(-p, -o=unknown)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o=unknown)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-46] " + $(if ($c -match 'flash error' -and $c -match '(?s)can not sort by (&#39;|'')unknown(&#39;|'').*\[SORT\]') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-46] PASS`（`can not sort by 'unknown'` エラー。`[SORT]` の後に使えるカラムの一覧が表示される）

#### [4-R-47] 不正な並び順の向き

**マクロ:** `{{ref_issues(-p, -o=subject:up)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o=subject:up)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-47] " + $(if ($c -match 'flash error' -and $c -match '(?s)sort order must be (&#39;|'')asc(&#39;|'') or (&#39;|'')desc(&#39;|'')') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-47] PASS`（`sort order must be 'asc' or 'desc'` エラー）

#### [4-R-48] 並び順のカラム数超過

**マクロ:** `{{ref_issues(-p, -o=id|subject|tracker|status)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o=id|subject|tracker|status)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-48] " + $(if ($c -match 'flash error' -and $c.Contains('too many sort columns (max 3)')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-48] PASS`（`too many sort columns (max 3)` エラー）

#### [4-R-49] 並び順の指定なし

**マクロ:** `{{ref_issues(-p, -o)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -o)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-49] " + $(if ($c -match 'flash error' -and $c.Contains('no sort order specified')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-49] PASS`（`no sort order specified` エラー）

#### [4-R-50] グループにできないカラム

**マクロ:** `{{ref_issues(-p, -g=subject)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -g=subject)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-50] " + $(if ($c -match 'flash error' -and $c -match '(?s)can not group by (&#39;|'')subject(&#39;|'').*\[GROUP\]') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-50] PASS`（`can not group by 'subject'` エラー。`[GROUP]` の後に使えるカラムの一覧が表示される）

#### [4-R-51] グループの指定なし

**マクロ:** `{{ref_issues(-p, -g)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -g)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-51] " + $(if ($c -match 'flash error' -and $c.Contains('no group column specified')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-51] PASS`（`no group column specified` エラー）

#### [4-R-56] -f:treated: 日付として読めない

**マクロ:** `{{ref_issues(-p, -f:treated {AdminLogin} 2024-13-01|2024-12-31)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {AdminLogin} 2024-13-01|2024-12-31)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-56] " + $(if ($c -match 'flash error' -and $c.Contains('invalid date for treated: 2024-13-01')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-56] PASS`（`invalid date for treated` エラー）

#### [4-R-57] -f:treated: 日付に問い合わせの文を書く

**マクロ:** `{{ref_issues(-p, -f:treated {AdminLogin} 2024-01-01' OR '1'='1|2024-12-31)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {AdminLogin} 2024-01-01'' OR ''1''=''1|2024-12-31)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-57] " + $(if ($c -match 'flash error' -and $c.Contains('invalid date for treated') -and -not ($c -match 'RefIssuesTest\d_{Sfx}')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-57] PASS`（`invalid date for treated` エラーで、チケットは 1 件も出ない）

#### [4-R-58] -f:treated: ユーザーが見つからない

**マクロ:** `{{ref_issues(-p, -f:treated wl_no_such_user_{Sfx} [1days_ago]|[-1days_ago])}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated wl_no_such_user_{Sfx} [1days_ago]|[-1days_ago])}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-58] " + $(if ($c -match 'flash error' -and $c.Contains('can not find user')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-58] PASS`（`can not find user` エラー）

#### [4-R-59] -f:treated: 日付が 1 つだけ

**マクロ:** `{{ref_issues(-p, -f:treated {AdminLogin} 2024-01-01)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {AdminLogin} 2024-01-01)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-59] " + $(if ($c -match 'flash error' -and $c.Contains('too few values for treated')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-59] PASS`（`too few values for treated` エラー）

#### [4-R-66] -f:treated: 日付が 3 つ

**マクロ:** `{{ref_issues(-p, -f:treated {AdminLogin} 2024-01-01|2024-06-30|2024-12-31)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:treated {AdminLogin} 2024-01-01|2024-06-30|2024-12-31)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
"[4-R-66] " + $(if ($c -match 'flash error' -and $c.Contains('too many values for treated')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-66] PASS`（`too many values for treated` エラー）

#### [4-R-73] 確かめに落ちる値

**マクロ:** `{{ref_issues(-p, -f:id=abc)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:id=abc)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-73] " + $(if ($c -match 'flash error' -and $c.Contains('invalid filter') -and $hit.Count -eq 0) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-73] PASS`（`invalid filter` エラー。チケットは出ない（絞り込みが外れて全部のチケットが出ることはない））

#### [4-R-74] 同じ項目の -f: を 2 回書く

**マクロ:** `{{ref_issues(-p, -f:status={StatusNew}, -f:status_id={StatusClosedId})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:status={StatusNew}, -f:status_id={StatusClosedId})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-74] " + $(if ($c -match 'flash error' -and $c.Contains('the same filter is specified more than once: -f:status_id')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-74] PASS`（`the same filter is specified more than once` エラー（status と status_id は同じ項目））

#### [4-R-75] -s を 2 回書く

**マクロ:** `{{ref_issues(-p, -s=RefIssuesTest1, -s=RefIssuesTest2)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -s=RefIssuesTest1, -s=RefIssuesTest2)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-75] " + $(if ($c -match 'flash error' -and $c.Contains('the same filter is specified more than once: -s')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-75] PASS`（`the same filter is specified more than once: -s` エラー）

#### [4-R-76] -s= に語を書かない

**マクロ:** `{{ref_issues(-p, -s=, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -s=, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-76] " + $(if ($txt -eq '4') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-76] PASS`（件数が 4（語が 1 つも無い検索は条件にしない。エラーにならない））

#### [4-R-77] カスタムクエリの条件をマクロで上書きする

**マクロ:** `{{ref_issues(-i={QueryId}, -f:status_id={StatusClosedId})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-i={QueryId}, -f:status_id={StatusClosedId})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-77] " + $(if ($set -eq 'RefIssuesTest3') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-77] PASS`（クエリの「ステータス = 新規」を、マクロの「ステータス = 終了」で上書きし、RefIssuesTest3 だけが出る）

#### [4-R-78] 値の要らない演算子

**マクロ:** `{{ref_issues(-p, -f:status_id o)}}` と `{{ref_issues(-p, -f:assigned_to_id !*, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$render = { param($text) $b = @{ wiki_page = @{ text = $text } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null; (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0] }
$set = { param($c) (@([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d|WLOther)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }) | Sort-Object -Unique) -join ',' }
$count = { param($c) ($c -replace '<[^>]+>', '').Trim() }
$a = & $render '{{ref_issues(-p, -f:status_id o)}}'
$b = & $render '{{ref_issues(-p, -f:assigned_to_id !*, -c)}}'
"[4-R-78] " + $(if ((& $set $a) -eq 'IssueNameLinkTest,RefIssuesTest1,RefIssuesTest2' -and (& $count $b) -eq '0') { 'PASS' } else { "FAIL: $a / $b" })
```

**期待結果:** `[4-R-78] PASS`（未完了のチケットが 3 件出る。担当者のいないチケットは 0 件。どちらもエラーにならない）

#### [4-R-79] -f:version に 2 つの値

**マクロ:** `{{ref_issues(-p, -f:version=WLVer_{Sfx}|WLVer2_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:version=WLVer_{Sfx}|WLVer2_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-79] " + $(if ($set -eq 'RefIssuesTest1,RefIssuesTest3') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-79] PASS`（RefIssuesTest1 と RefIssuesTest3（2 つ目の値も効く））

#### [4-R-80] -f:category に 2 つの値

**マクロ:** `{{ref_issues(-p, -f:category=WLCat_{Sfx}|WLCat2_{Sfx})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:category=WLCat_{Sfx}|WLCat2_{Sfx})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-80] " + $(if ($set -eq 'RefIssuesTest2,RefIssuesTest3') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-80] PASS`（RefIssuesTest2 と RefIssuesTest3（2 つ目の値も効く））

#### [4-R-81] -f:id に 2 つの値

**マクロ:** `{{ref_issues(-p, -f:id={R1Id}|{R3Id})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:id={R1Id}|{R3Id})}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-81] " + $(if ($set -eq 'RefIssuesTest1,RefIssuesTest3') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-81] PASS`（RefIssuesTest1 と RefIssuesTest3（2 つ目の値も効く））

#### [4-R-82] -f:parent_id

**マクロ:** `{{ref_issues(-p, -f:parent_id={R1Id}|{R3Id}, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:parent_id={R1Id}|{R3Id}, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-82] " + $(if ($txt -eq '0' -and -not ($c -match 'flash error')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-82] PASS`（件数が 0（子チケットは無い。エラーにならない））

#### [4-R-83] -f:fixed_version.status（バージョンのステータス）

**マクロ:** `{{ref_issues(-p, -f:fixed_version.status=open)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:fixed_version.status=open)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-83] " + $(if ($set -eq 'RefIssuesTest1,RefIssuesTest3') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-83] PASS`（バージョンが未完了のチケット（RefIssuesTest1 と RefIssuesTest3））

#### [4-R-84] -f:start_date（日付の項目）に 2 つの値

**マクロ:** `{{ref_issues(-p, -f:start_date=2024-01-01|2024-01-02)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:start_date=2024-01-01|2024-01-02)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-84] " + $(if ($c -match 'flash error' -and $c.Contains('parameter error: - too many values for -f:start_date') -and $hit.Count -eq 0) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-84] PASS`（`too many values` エラー（日付の項目は値を 1 つしか読めない））

#### [4-R-85] -f:subjectdescription に「含む」以外の演算子

**マクロ:** `{{ref_issues(-p, -f:subjectdescription=abc)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -f:subjectdescription=abc)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-85] " + $(if ($c -match 'flash error' -and $c.Contains('subjectdescription can be used only with') -and -not ($c -match 'SQL|SELECT')) { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-85] PASS`（`subjectdescription can be used only with` エラー。問い合わせの文は出ない）

#### [4-R-86] 同じオプションを 2 回書く

**マクロ:** `{{ref_issues(-p, -p={ProjectIdent})}}` と `{{ref_issues(-i={QueryId}, -q={QueryName})}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$render = { param($text) $b = @{ wiki_page = @{ text = $text } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null; (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0] }
$set = { param($c) (@([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d|WLOther)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }) | Sort-Object -Unique) -join ',' }
$count = { param($c) ($c -replace '<[^>]+>', '').Trim() }
$a = & $render '{{ref_issues(-p, -p={ProjectIdent})}}'
$b = & $render '{{ref_issues(-i={QueryId}, -q={QueryName})}}'
"[4-R-86] " + $(if ($a.Contains('parameter error: - the same option is specified more than once: -p') -and $b.Contains('the same option is specified more than once: -i/-q')) { 'PASS' } else { "FAIL: $a / $b" })
```

**期待結果:** `[4-R-86] PASS`（どちらも `the same option is specified more than once` エラー（`-i` と `-q` は同じ指定））

#### [4-R-87] -s の語の間に空の語

**マクロ:** `{{ref_issues(-p, -s=RefIssuesTest1_{Sfx}||RefIssuesTest2_{Sfx}, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -s=RefIssuesTest1_{Sfx}||RefIssuesTest2_{Sfx}, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-87] " + $(if ($txt -eq '2') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-87] PASS`（件数が 2（空の語は捨てる。空の語で全部のチケットに当たらない））

#### [4-R-88] -d で % を含む語

**マクロ:** `{{ref_issues(-p, -d=100%, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -d=100%, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-88] " + $(if ($txt -eq '1') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-88] PASS`（件数が 1（説明に「100%」を含む RefIssuesTest3_… だけ））

#### [4-R-89] -s は大文字・小文字を区別しない

**マクロ:** `{{ref_issues(-p, -s=refissuestest1_{Sfx}, -c)}}`

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$body = @{ wiki_page = @{ text = '{{ref_issues(-p, -s=refissuestest1_{Sfx}, -c)}}' } } | ConvertTo-Json -Compress
Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body)) | Out-Null
$c = (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0]
$hit = @([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }); $o = $hit -join ','; $set = ($hit | Sort-Object -Unique) -join ','
$txt = ($c -replace '<[^>]+>', '').Trim()
"[4-R-89] " + $(if ($txt -eq '1') { 'PASS' } else { "FAIL: $c" })
```

**期待結果:** `[4-R-89] PASS`（件数が 1（RefIssuesTest1_…））

#### [4-R-90] 一覧の説明の中の ref_issues は動かない

**マクロ:** RefIssuesTest2 の説明を `WLNEST {{ref_issues(-p, -c)}}` にし、`WLMacro` に `{{ref_issues(-p, -s=RefIssuesTest2_{Sfx}, subject, description)}}`

一覧の説明の列の中の ref_issues は何も表示しないことを確かめる（試験の最後に説明を元に戻す）。

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }; $u = '{BaseUrl}/projects/{ProjectIdent}/wiki/WLMacro'
$render = { param($text) $b = @{ wiki_page = @{ text = $text } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri "$u.json" -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null; (((Invoke-WebRequest -Uri $u -Headers $h).Content -split '<div class="wiki wiki-page">', 2)[1] -split '<fieldset', 2)[0] }
$set = { param($c) (@([regex]::Matches($c, '(IssueNameLinkTest|RefIssuesTest\d|WLOther)_{Sfx}') | ForEach-Object { $_.Groups[1].Value }) | Sort-Object -Unique) -join ',' }
$count = { param($c) ($c -replace '<[^>]+>', '').Trim() }
$issue = { param($desc) $b = @{ issue = @{ description = $desc } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri '{BaseUrl}/issues/{R2Id}.json' -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null }
& $issue 'WLNEST {{ref_issues(-p, -c)}}'
try {
  $c = & $render '{{ref_issues(-p, -s=RefIssuesTest2_{Sfx}, subject, description)}}'
  $desc = [regex]::Match($c, '(?s)<td[^>]*class="description[^"]*"[^>]*>(.*?)</td>').Groups[1].Value
  "[4-R-90] " + $(if ($desc.Contains('WLNEST') -and ($desc -replace '<[^>]+>', '').Trim() -eq 'WLNEST' -and -not ($c -match 'flash error')) { 'PASS' } else { "FAIL: $c" })
} catch { "[4-R-90] FAIL: $($_.Exception.Message)" }
finally { & $issue '説明に IssueNameLinkTest_{Sfx} を含む' }
```

**期待結果:** `[4-R-90] PASS`（説明の列には「WLNEST」だけが出る。説明の中の ref_issues は何も出さない）

#### [4-R-91] 一覧画面の説明列で動いても、画面の「今のクエリ」を書き換えない

チケット一覧（issues#index）の「説明」列の中で ref_issues が動くと、本体と共有の「表示中のクエリ」（絞り込み・列・並び順）を書き換えて自分の一覧を作る。描画のあとに元へ戻すので、同じ画面の CSV 出力フォームが、マクロのクエリではなくホストのクエリ（絞り込み・列）を指すことを確かめる（試験の最後に説明を元に戻す）。

```powershell
$h = @{ 'X-Redmine-API-Key' = '{ApiKey}' }
# RefIssuesTest1 の説明にマクロを仕込む。一覧の「説明」列で描画される。
# マクロの絞り込みは subject（RefIssuesTest にマッチ）で、ホストの status_id とは別物にしておく。
$issue = { param($desc) $b = @{ issue = @{ description = $desc } } | ConvertTo-Json -Compress; Invoke-RestMethod -Method Put -Uri '{BaseUrl}/issues/{R1Id}.json' -Headers $h -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($b)) | Out-Null }
& $issue '{{ref_issues(-s=RefIssuesTest)}}'
try {
  # ホストのクエリ: status_id の絞り込み・説明列・題名の並び
  $u = '{BaseUrl}/projects/{ProjectIdent}/issues?set_filter=1&f[]=status_id&op[status_id]=o&c[]=subject&c[]=description&sort=subject'
  $c = (Invoke-WebRequest -Uri $u -Headers $h).Content
  $form = [regex]::Match($c, 'id="csv-export-form"[\s\S]*?</form>').Value
  $hostFilter = $form.Contains('name="f[]" value="status_id"')
  $hostColumn = $form.Contains('name="c[]" value="description"')
  $notMacroFilter = -not ($form -match 'name="f\[\]" value="subject"')
  "[4-R-91] " + $(if ($hostFilter -and $hostColumn -and $notMacroFilter) { 'PASS' } else { "FAIL: $form" })
} catch { "[4-R-91] FAIL: $($_.Exception.Message)" }
finally { & $issue '' }
```

**期待結果:** `[4-R-91] PASS`（一覧の CSV 出力フォームがホストのクエリ（status_id の絞り込み・description 列）を指し、マクロの絞り込み（subject）に書き換わっていない）

---

## 5. HTTP テスト - 見られる範囲

### [5-V-1] 見られないプロジェクト・チケット・ユーザーなどは、無い物と同じ表示になる

マクロに名前で書いたものは、ページを見ている人が見られる範囲だけで探す。
見られない物を書いたときの表示が、無い物を書いたときと（名前のところを除いて）同じで、期待するエラー文であることを確かめる。
見られる物（ほかのプロジェクトから共有された版を含む）とロック中のメンバーは使えることも確かめる。
エラー文の改行が改行として出ること（改行の印が文字のまま出ないこと）と、マクロに書いた文字が文字のまま出ることも確かめる。

マクロは、プラグインの Wiki プレビュー（`POST /wiki_preview.json`）を viewer の API キーで呼んで描画する。

用意（`rails runner`。下のスクリプトを `wm_setup.rb` として保存する）：非公開の Pub と Secret を作る。
viewer は Pub だけのメンバー、secretonly は Secret だけのメンバー、locked は Pub のメンバーでロック中にする。
Pub の中に、viewer から見えない非公開チケット（insider が作成）と、locked が担当のチケットを置く。
Secret には、共有しないバージョン・system で共有するバージョンとカテゴリを置く。Pub にもバージョンとカテゴリを置く。
カスタムフィールドを 2 つ（viewer のロールに見せない hidden と、だれにでも見せる shown）と、hidden だけを見せるロールを作り、Pub のチケットに値を入れる。
説明に `[cf_N]` を使う ref_issues を書いたチケット（cf_issue）と、カスタムフィールドを使わないトラッカーのチケットも Pub に置く。
最後の行に、viewer の API キーなどを JSON で出す（管理者の API キーは、HTTP テストと同じ `{ApiKey}` を使う）。

```ruby
sfx = SecureRandom.hex(3)
mk_user = ->(name) {
  u = User.new(login: "wm_#{name}_#{sfx}", firstname: 'WM', lastname: name, mail: "wm_#{name}_#{sfx}@example.com", status: User::STATUS_ACTIVE)
  u.password = u.password_confirmation = "Pw-#{sfx}-x9Z"
  u.save!
  u
}
role = Role.create!(name: "WM_Role_#{sfx}", permissions: [:view_issues, :view_wiki_pages], users_visibility: 'members_of_visible_projects', issues_visibility: 'default', assignable: true)
tracker = Tracker.first
# カスタムフィールドを使わないトラッカー（そのチケットはカスタムフィールドの値を持たない）
no_cf_tracker = Tracker.where.not(id: tracker.id).first
pub = Project.create!(name: "WM_Pub_#{sfx}", identifier: "wm-pub-#{sfx}", is_public: false, tracker_ids: [tracker.id, no_cf_tracker.id])
secret = Project.create!(name: "WM_Secret_#{sfx}", identifier: "wm-secret-#{sfx}", is_public: false, tracker_ids: [tracker.id])
[pub, secret].each { |p| p.enabled_module_names = %w[issue_tracking wiki]; p.save! }
viewer = mk_user.call('viewer')
insider = mk_user.call('insider')
Member.create!(principal: viewer, project: pub, roles: [role])
Member.create!(principal: insider, project: secret, roles: [role])
Member.create!(principal: insider, project: pub, roles: [role])
locked = mk_user.call('locked')
Member.create!(principal: locked, project: pub, roles: [role])
secret_only = mk_user.call('secretonly')
Member.create!(principal: secret_only, project: secret, roles: [role])
admin = User.find(1)
pub_issue = Issue.create!(project: pub, tracker: tracker, subject: "WM_PubIssue_#{sfx}", author: admin)
Issue.create!(project: secret, tracker: tracker, subject: "WM_SecretIssue_#{sfx}", author: admin)
# Pub の中の、viewer から見えない非公開のチケット（ほかの人が書いた private）
Issue.create!(project: pub, tracker: tracker, subject: "WM_PrivateIssue_#{sfx}", author: insider, is_private: true)
# locked が担当のチケット（担当にしてからロックする）
Issue.create!(project: pub, tracker: tracker, subject: "WM_LockedIssue_#{sfx}", author: admin, assigned_to: locked)
locked.update_column(:status, User::STATUS_LOCKED)
Version.create!(project: secret, name: "WM_SecretVer_#{sfx}")
Version.create!(project: secret, name: "WM_SharedVer_#{sfx}", sharing: 'system')
Version.create!(project: pub, name: "WM_PubVer_#{sfx}")
IssueCategory.create!(project: secret, name: "WM_SecretCat_#{sfx}")
IssueCategory.create!(project: pub, name: "WM_PubCat_#{sfx}")
# カスタムフィールド: hidden は viewer のロールに見せない（WM_CFRole だけに見せる）、shown はだれにでも見せる。
# hidden の値は WM_PubIssue の題名にする（[cf_N] で題名を探したとき、値が読めたかどうかが件数で分かるように）
cf_role = Role.create!(name: "WM_CFRole_#{sfx}", permissions: [:view_issues])
hidden_cf = IssueCustomField.create!(name: "WM_HiddenCF_#{sfx}", field_format: 'string', visible: false, role_ids: [cf_role.id], is_for_all: false, project_ids: [pub.id], tracker_ids: [tracker.id])
shown_cf = IssueCustomField.create!(name: "WM_ShownCF_#{sfx}", field_format: 'string', visible: true, is_for_all: false, project_ids: [pub.id], tracker_ids: [tracker.id])
pub_issue.reload
pub_issue.custom_field_values = { hidden_cf.id.to_s => "WM_PubIssue_#{sfx}", shown_cf.id.to_s => "WM_ShownVal_#{sfx}" }
pub_issue.save!
# 説明に [cf_N] を使う ref_issues を書いたチケット（チケットのページを開いたときに動く）
cf_issue = Issue.create!(project: pub, tracker: tracker, subject: "WM_CFIssue_#{sfx}", author: admin,
                         description: "{{ref_issues(-p=#{pub.identifier},-s=[cf_#{hidden_cf.id}],-c)}}")
cf_issue.reload
cf_issue.custom_field_values = { hidden_cf.id.to_s => "WM_PubIssue_#{sfx}" }
cf_issue.save!
Issue.create!(project: pub, tracker: no_cf_tracker, subject: "WM_NoCFIssue_#{sfx}", author: admin)
api_key = viewer.api_key
puts({ suffix: sfx, key: api_key, pub_id: pub.id, pub_ident: pub.identifier, pub_name: pub.name, pub_issue: pub_issue.id,
       secret_id: secret.id, secret_ident: secret.identifier, secret_name: secret.name, secret_only: secret_only.login,
       secret_only_id: secret_only.id, locked: locked.login, locked_id: locked.id, tracker: tracker.name,
       hidden_cf: hidden_cf.id, shown_cf: shown_cf.id, cf_issue: cf_issue.id }.to_json)
```

実行（PowerShell 7）：

```powershell
$Container = '{Container}'; $BaseUrl = '{BaseUrl}'; $AdminKey = '{ApiKey}'
docker cp "wm_setup.rb" "${Container}:/tmp/wm_setup.rb" | Out-Null
$d = docker exec -u redmine -w /usr/src/redmine $Container bundle exec rails runner /tmp/wm_setup.rb 2>$null | Select-Object -Last 1 | ConvertFrom-Json
try {
    $s = $d.suffix
    function Render($text) {
        $body = @{ text = $text; project_id = $d.pub_id } | ConvertTo-Json -Compress
        $r = Invoke-RestMethod -Uri "$BaseUrl/wiki_preview.json" -Method Post -Headers @{ 'X-Redmine-API-Key' = $d.key } -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($body))
        $r.wiki_preview.html
    }
    # 見られない物（hidden）と無い物（missing）で、名前のところをそろえた表示が同じで、期待するエラー文（$expect）か
    function Same($hiddenText, $missingText, $hiddenKey, $missingKey, $expect) {
        $h = (Render $hiddenText).Replace($hiddenKey, 'KEY')
        $m = (Render $missingText).Replace($missingKey, 'KEY')
        if ($h -ne $m) { "DIFF`n  hidden=$h`n  missing=$m" }
        elseif (-not $m.Contains($expect)) { "UNEXPECTED`n  missing=$m" }
        else { 'same' }
    }
    # エラーの枠が出ていないか（見られる物を書いたときに使う）
    function Works($text) { $html = Render $text; if ($html -match 'flash error') { "ERROR`n  $html" } else { 'works' } }
    $none = "wm-none-$s"
    "issue_name_link project: " + (Same "{{issue_name_link($($d.secret_ident):x)}}" "{{issue_name_link(${none}:x)}}" $d.secret_ident $none 'project:KEY is not found.')
    "issue_name_link issue: " + (Same "{{issue_name_link($($d.pub_ident):WM_PrivateIssue_$s)}}" "{{issue_name_link($($d.pub_ident):WM_NoIssue_$s)}}" "WM_PrivateIssue_$s" "WM_NoIssue_$s" 'issue:KEY is not found in prj:')
    "wiki_list -p: " + (Same "{{wiki_list(-p=$($d.secret_name))}}" "{{wiki_list(-p=WM_None_$s)}}" $d.secret_name "WM_None_$s" 'project:KEY is not found.')
    "ref_issues -p: " + (Same "{{ref_issues(-p=$($d.secret_ident))}}" "{{ref_issues(-p=$none)}}" $d.secret_ident $none 'project:KEY is not found.')
    "ref_issues -p id: " + (Same "{{ref_issues(-p=$($d.secret_id))}}" "{{ref_issues(-p=999999)}}" "$($d.secret_id)" '999999' 'project:KEY is not found.')
    "ref_issues -f:assigned_to: " + (Same "{{ref_issues(-f:assigned_to=$($d.secret_only))}}" "{{ref_issues(-f:assigned_to=wm_nobody_$s)}}" $d.secret_only "wm_nobody_$s" 'can not resolve &#39;KEY&#39;')
    "ref_issues -f:treated: " + (Same "{{ref_issues(-f:treated $($d.secret_only) [1days_ago]|[-1days_ago])}}" "{{ref_issues(-f:treated wm_nobody_$s [1days_ago]|[-1days_ago])}}" $d.secret_only "wm_nobody_$s" 'can not find user &lt;KEY&gt;')
    "ref_issues -f:treated id: " + (Same "{{ref_issues(-f:treated $($d.secret_only_id) [1days_ago]|[-1days_ago])}}" "{{ref_issues(-f:treated 999999 [1days_ago]|[-1days_ago])}}" "$($d.secret_only_id)" '999999' 'can not find user &lt;KEY&gt;')
    "ref_issues -f:project: " + (Same "{{ref_issues(-f:project=$($d.secret_name))}}" "{{ref_issues(-f:project=WM_None_$s)}}" $d.secret_name "WM_None_$s" 'can not resolve &#39;KEY&#39;')
    "ref_issues -f:version: " + (Same "{{ref_issues(-f:version=WM_SecretVer_$s)}}" "{{ref_issues(-f:version=WM_NoVer_$s)}}" "WM_SecretVer_$s" "WM_NoVer_$s" 'can not resolve &#39;KEY&#39;')
    "ref_issues -f:category: " + (Same "{{ref_issues(-f:category=WM_SecretCat_$s)}}" "{{ref_issues(-f:category=WM_NoCat_$s)}}" "WM_SecretCat_$s" "WM_NoCat_$s" 'can not resolve &#39;KEY&#39;')
    # 見られないカスタムフィールドは、無いカスタムフィールドと同じ（値が出ない）
    $one = "-p=$($d.pub_ident),-f:id=$($d.pub_issue)"
    "ref_issues -t=cf_N: " + (Same "{{ref_issues($one,-t=cf_$($d.hidden_cf))}}" "{{ref_issues($one,-t=cf_999999)}}" "cf_$($d.hidden_cf)" 'cf_999999' 'unknown attribute: &#39;KEY&#39;')
    "ref_issues -t=CF name: " + (Same "{{ref_issues($one,-t=WM_HiddenCF_$s)}}" "{{ref_issues($one,-t=WM_NoCF_$s)}}" "WM_HiddenCF_$s" "WM_NoCF_$s" 'unknown attribute: &#39;KEY&#39;')
    "ref_issues -l=cf_N: " + (Same "{{ref_issues($one,-l=cf_$($d.hidden_cf))}}" "{{ref_issues($one,-l=cf_999999)}}" "cf_$($d.hidden_cf)" 'cf_999999' 'unknown attribute: &#39;KEY&#39;')
    # 見られる物は使える
    "visible issue_name_link: " + ((Render "{{issue_name_link($($d.pub_ident):WM_PubIssue_$s)}}") -match "issues/$($d.pub_issue)")
    "visible ref_issues -p: " + (Works "{{ref_issues(-p=$($d.pub_ident),-c)}}")
    "visible ref_issues -p id: " + (Works "{{ref_issues(-p=$($d.pub_id),-c)}}")
    "visible -f:version: " + (Works "{{ref_issues(-f:version=WM_PubVer_$s,-c)}}")
    # 共有された版は、本体と同じく、プロジェクトを決めたとき（-p）にそのプロジェクトで使える版として探す
    "visible -f:version shared: " + (Works "{{ref_issues(-p=$($d.pub_ident),-f:version=WM_SharedVer_$s,-c)}}")
    "visible -f:category: " + (Works "{{ref_issues(-f:category=WM_PubCat_$s,-c)}}")
    "visible -f:project: " + (Works "{{ref_issues(-f:project=$($d.pub_name),-c)}}")
    "visible -f:tracker: " + (Works "{{ref_issues(-f:tracker=$($d.tracker),-c)}}")
    # ロック中のメンバーは -f:treated でも使える（ログイン名・id）
    "visible -f:treated locked: " + (Works "{{ref_issues(-f:treated $($d.locked) [1days_ago]|[-1days_ago],-c)}}")
    "visible -f:treated locked id: " + (Works "{{ref_issues(-f:treated $($d.locked_id) [1days_ago]|[-1days_ago],-c)}}")
    # 見られるカスタムフィールドの値は出る
    "visible -t=cf_N: " + (Render "{{ref_issues($one,-t=cf_$($d.shown_cf))}}").Contains("WM_ShownVal_$s")
    "visible -t=CF name: " + (Render "{{ref_issues($one,-t=WM_ShownCF_$s)}}").Contains("WM_ShownVal_$s")
    "visible -l=cf_N: " + (Render "{{ref_issues($one,-l=cf_$($d.shown_cf))}}").Contains(">WM_ShownVal_$s</a>")
    # 値の無いチケット（カスタムフィールドを使うが値が空・使わないトラッカー）が混ざっても、エラーにならず、
    # 値のあるチケットだけに値が出る（ほかのチケットの値を引き継がない）
    $all = Render "{{ref_issues(-p=$($d.pub_ident),-t=cf_$($d.shown_cf))}}"
    "visible -t=cf_N mixed: " + ((-not ($all -match 'flash error')) -and ([regex]::Matches($all, "WM_ShownVal_$s").Count -eq 1))
    # 一覧の列にしたときも、見られるカスタムフィールドの値が出る
    "visible cf column: " + (Render "{{ref_issues($one,subject,cf_$($d.shown_cf))}}").Contains("WM_ShownVal_$s")
    # チケットの説明の [cf_N]：見られない人には値が読めない（0 件）。見られる管理者には読める（1 件）
    $descCount = {
        param($key)
        $page = (Invoke-WebRequest -Uri "$BaseUrl/issues/$($d.cf_issue)" -Headers @{ 'X-Redmine-API-Key' = $key }).Content
        ([regex]::Match($page, '(?s)<div class="description".*?<div [^>]*class="wiki"[^>]*>(.*?)</div>').Groups[1].Value -replace '<[^>]+>', '').Trim()
    }
    "[cf_N] in description viewer/admin: " + (& $descCount $d.key) + '/' + (& $descCount $AdminKey)
    # ロック中のメンバーが担当のチケットが 1 件だけ数えられる
    $lockedCount = Render "{{ref_issues(-f:assigned_to=$($d.locked),-c)}}"
    "locked member count: " + ($lockedCount -replace '<[^>]+>', '').Trim()
    # エラー文の改行は改行として出る（改行の印が文字にならない）。マクロに書いた文字は文字のまま出る
    $usage = Render "{{wiki_list(-x)}}"
    "error line break: " + (($usage -match '<br\s*/?>') -and -not ($usage -match '&lt;br'))
    $tagged = Render "{{issue_name_link(<b>wm</b>:x)}}"
    "error text escaped: " + (-not ($tagged -match '<b>wm</b>'))
} finally {
    # 後片付け。suffix が 6 桁の 16 進でなければ止める（空のまま LIKE で探すと、ほかのプロジェクト・ユーザーに当たる）
    if ($d.suffix -notmatch '^[0-9a-f]{6}$') { throw "suffix が正しくない: '$($d.suffix)'" }
    $cleanup = "sfx = '$($d.suffix)'; Project.where('identifier LIKE ?', ""wm-%-#{sfx}"").each(&:destroy); User.where('login LIKE ?', ""wm_%_#{sfx}"").each(&:destroy); IssueCustomField.where('name LIKE ?', ""WM_%CF_#{sfx}"").each(&:destroy); Role.where(name: [""WM_Role_#{sfx}"", ""WM_CFRole_#{sfx}""]).each(&:destroy); puts 'cleanup: ok'"
    docker exec -u redmine -w /usr/src/redmine $Container bundle exec rails runner $cleanup 2>$null | Select-Object -Last 1
}
```

**期待結果:**

- 14 の組み合わせ（issue_name_link のプロジェクト・チケット、wiki_list の `-p=`、ref_issues の `-p=`〔識別子・数字の id〕・`-f:assigned_to`・`-f:treated`〔ログイン名・id〕・`-f:project`・`-f:version`・`-f:category`・`-t=`〔cf_N・カスタムフィールドの名前〕・`-l=`）がすべて `same`（見られない物と無い物で同じ表示で、期待するエラー文）
- `visible issue_name_link`・`visible -t=cf_N`・`visible -t=CF name`・`visible -l=cf_N`・`visible -t=cf_N mixed`・`visible cf column` が `True`、`visible ...` の 9 つがすべて `works`（ほかのプロジェクトから system で共有された版も、`-p` で決めたプロジェクトで使える。ロック中のメンバーは `-f:treated` でも使える）
- `[cf_N] in description viewer/admin: 0/1`（チケットの説明の `[cf_N]` は、見られないカスタムフィールドの値を読まない。管理者は読める）
- `locked member count: 1`（ロック中のメンバーが担当のチケットを数えられる）
- `error line break: True`・`error text escaped: True`
- `cleanup: ok`
---

## 6. ブラウザテスト

該当なし（HTTP テストで網羅可能）
