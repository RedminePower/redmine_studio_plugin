# Teams Button テスト仕様書

## 概要

redmine_studio_plugin の Teams Button 機能のテスト仕様。チケット画面のユーザー名に Teams ボタンを追加し、クリックで Teams チャットを起動する機能。

## 機能の内部実装

| 項目 | 値 |
|------|-----|
| プラグインID | `:redmine_studio_plugin` |
| コントローラ | `TeamsButtonController` |
| エンドポイント | `GET /teams_button/user_email/:id` |
| フッククラス | `RedmineStudioPlugin::TeamsButton::Hooks` |
| プロジェクトモジュール | `:teams_button` |
| 権限 | `:teams_button`（公開の権限。何も制限しない） |
| ビューパーシャル | `issues/teams_button/_teams_button.html.erb` |
| 競合プラグイン | `redmine_teams_button`（plugins/ 直下に init.rb があれば競合） |

---

## テスト実行フロー

### フェーズ 1: 事前処理（退避）

競合プラグインが存在する場合、テスト前に**すべて**退避する。
（redmine_studio_plugin は競合プラグインが1つでも存在すると警告が出るため）

**Windows PowerShell で実行:**
```powershell
$redmineRoot = "{RedmineRoot}"  # 実行環境から注入（test/README.md）
$pluginsDir = "$redmineRoot\plugins"
$backupDir = "$redmineRoot\test_backup"

# 競合プラグインリストを config/integrated_plugins.yml から取得
$configPath = "$pluginsDir\redmine_studio_plugin\config\integrated_plugins.yml"
$configContent = Get-Content $configPath -Raw
$conflictingPlugins = [regex]::Matches($configContent, '^\s+-\s+(.+)$', 'Multiline') | ForEach-Object { $_.Groups[1].Value.Trim() }

# バックアップフォルダ作成
if (-not (Test-Path $backupDir)) {
    New-Item -ItemType Directory -Path $backupDir | Out-Null
}

# 競合プラグインを退避
foreach ($plugin in $conflictingPlugins) {
    $pluginPath = "$pluginsDir\$plugin"
    $backupPath = "$backupDir\$plugin"
    if (Test-Path $pluginPath) {
        $items = Get-ChildItem -Path $pluginPath -Force
        if ($items.Count -gt 0) {
            Move-Item -Path $pluginPath -Destination $backupPath -Force
            Write-Host "Backed up: $plugin"
        }
    }
}
```

**注意:** 退避後はコンテナの再起動が必要（競合検出は Rails 起動時に行われるため）。

### フェーズ 2: Runner テスト

1. [1-1] ～ [1-6] を実行

### フェーズ 3: HTTP テスト

1. [2-1] ～ [2-4] を実行

### フェーズ 4: ブラウザテスト

1. セットアップスクリプトを実行
2. [3-1] ～ [3-5] を対話形式で実行

### フェーズ 5: 事後処理（復元）

**復元タイミング:**
- ブラウザテストが完了した時点
- ブラウザテストがキャンセルされた時点

**Windows PowerShell で実行:**
```powershell
$redmineRoot = "{RedmineRoot}"  # 実行環境から注入（test/README.md）
$pluginsDir = "$redmineRoot\plugins"
$backupDir = "$redmineRoot\test_backup"

# 競合プラグインリストを config/integrated_plugins.yml から取得
$configPath = "$pluginsDir\redmine_studio_plugin\config\integrated_plugins.yml"
$configContent = Get-Content $configPath -Raw
$conflictingPlugins = [regex]::Matches($configContent, '^\s+-\s+(.+)$', 'Multiline') | ForEach-Object { $_.Groups[1].Value.Trim() }

# 競合プラグインを復元
foreach ($plugin in $conflictingPlugins) {
    $pluginPath = "$pluginsDir\$plugin"
    $backupPath = "$backupDir\$plugin"
    if (Test-Path $backupPath) {
        if (Test-Path $pluginPath) {
            Remove-Item -Path $pluginPath -Recurse -Force
        }
        Move-Item -Path $backupPath -Destination $pluginPath -Force
        Write-Host "Restored: $plugin"
    }
}

# バックアップフォルダ削除
if (Test-Path $backupDir) {
    Remove-Item -Path $backupDir -Recurse -Force
}
```

---

## 1. Runner テスト

### [1-1] プロジェクトモジュール登録確認

**確認方法:**
```ruby
permissions = Redmine::AccessControl.permissions.select { |p| p.project_module == :teams_button }
puts permissions.any?
```

**期待結果:** `true` が出力される

### [1-2] ルーティング確認

**確認方法:**
```ruby
route = Rails.application.routes.recognize_path('/teams_button/user_email/1', method: :get)
puts route[:controller]
puts route[:action]
```

**期待結果:**
- controller: `teams_button`
- action: `user_email`

### [1-3] コントローラ確認

**確認方法:**
```ruby
puts defined?(TeamsButtonController)
puts TeamsButtonController.ancestors.include?(ApplicationController)
```

**期待結果:**
- `constant` が出力される
- `true` が出力される

### [1-4] フック登録確認

**確認方法:**
```ruby
hooks = Redmine::Hook.hook_listeners(:view_issues_edit_notes_bottom)
puts hooks.any? { |h| h.is_a?(RedmineStudioPlugin::TeamsButton::Hooks) }
```

**期待結果:** `true` が出力される


### [1-5] モジュール名・権限名が 4 つの言語で出る

プロジェクトの設定に出るモジュール名と、権限名（6.1 以降は OAuth のアプリの画面に、チェック済み・変えられない形で出る）を、本体と同じ探し方（`l_or_humanize`）で、言語ごとに読む。
権限は何も制限しない置き物なので、名前はモジュールと同じにする。

**確認方法:**
```ruby
# Object 全体に include すると、同じ実行の中の画面の描き方（l）まで変わるので、この試験の中だけで使う
i18n = Object.new.extend(Redmine::I18n)
expected = { ja: 'Teams ボタン', en: 'Teams button', de: 'Teams-Schaltfläche', fr: 'Bouton Teams' }
ok = expected.all? do |loc, name|
  I18n.with_locale(loc) do
    i18n.l_or_humanize('teams_button', prefix: 'project_module_') == name &&
      i18n.l_or_humanize('teams_button', prefix: 'permission_') == name
  end
end
puts ok
```

**期待結果:** `true` が出力される（モジュール名・権限名とも、ja「Teams ボタン」・en「Teams button」・de「Teams-Schaltfläche」・fr「Bouton Teams」）

---

### [1-6] 権限がロールの画面に出ない

権限は何も制限しない置き物なので、本体の「公開の権限」にして、ロールの権限の画面に出さない。
ボタンの出方はモジュールの有効・無効だけで決まるので、モジュールはプロジェクトの設定に残る。

**確認方法:**
```ruby
perms = Redmine::AccessControl.permissions.select { |p| p.project_module == :teams_button }
ok = perms.any? && perms.all?(&:public?) &&
  (Role.new.setable_permissions & perms).empty? &&
  Redmine::AccessControl.available_project_modules.include?(:teams_button)
puts ok
```

**期待結果:** `true` が出力される（Teams ボタンの権限が公開の権限で、ロールに付けられる権限に入らず、モジュールは残る）

---

## 2. HTTP テスト

### [2-1] メールアドレス取得（正常系）

**確認方法:**
```powershell
$BaseUrl = "{BaseUrl}"
$session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$loginPage = Invoke-WebRequest -Uri "$BaseUrl/login" -SessionVariable session -UseBasicParsing
$csrfMatch = [regex]::Match($loginPage.Content, 'name="authenticity_token" value="([^"]+)"')
$csrfToken = $csrfMatch.Groups[1].Value
$body = "authenticity_token=$([System.Web.HttpUtility]::UrlEncode($csrfToken))&username={Username}&password={Password}"
Invoke-WebRequest -Uri "$BaseUrl/login" -Method Post -Body $body -WebSession $session -UseBasicParsing -ContentType "application/x-www-form-urlencoded" | Out-Null
$response = Invoke-RestMethod -Uri "$BaseUrl/teams_button/user_email/1" -WebSession $session
$response.email
```

**期待結果:** admin ユーザーのメールアドレスが返される

**備考:**
- このエンドポイントは API キー認証に対応していないため、セッション認証が必須

### [2-2] 存在しないユーザー

**確認方法:**
```powershell
# [2-1] と同じ手順でログインする（試験は 1 つずつでも流せるように）
$BaseUrl = "{BaseUrl}"
$session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
$loginPage = Invoke-WebRequest -Uri "$BaseUrl/login" -SessionVariable session -UseBasicParsing
$csrfToken = [regex]::Match($loginPage.Content, 'name="authenticity_token" value="([^"]+)"').Groups[1].Value
$body = "authenticity_token=$([System.Web.HttpUtility]::UrlEncode($csrfToken))&username={Username}&password={Password}"
Invoke-WebRequest -Uri "$BaseUrl/login" -Method Post -Body $body -WebSession $session -UseBasicParsing -ContentType "application/x-www-form-urlencoded" | Out-Null
$response = Invoke-RestMethod -Uri "$BaseUrl/teams_button/user_email/99999" -WebSession $session
$response.email -eq $null
```

**期待結果:** `True`（email が null）

### [2-3] 未ログイン状態でのアクセス

**確認方法:**
```powershell
# リダイレクトを止めると例外になる版がある（PowerShell 7）ので、例外のときは例外から状態コードを読む
try { (Invoke-WebRequest -Uri "{BaseUrl}/teams_button/user_email/1" -MaximumRedirection 0 -ErrorAction Stop).StatusCode } catch { [int]$_.Exception.Response.StatusCode }
```

**期待結果:** 302（ログインページへリダイレクト）

### [2-4] 返すのは頼んだ人から見える有効な利用者だけ・隠している人は管理者にだけ返す

頼んだ人から見えない人・ロック中の人・いない人は、同じ返事（`email` が null）にする。
メールアドレスを隠している人は、本体の利用者の API と同じく管理者にだけ返し、ほかの人には `reason: "hidden"` を付けて返さない。

用意（`rails runner`）：同じ非公開プロジェクトのメンバー（viewer・shown・hidden〔隠している〕・locked〔ロック中〕）と、どのプロジェクトにもいない outsider、管理者 tbadmin を作る。
viewer のロールは「メンバーのみ見える」（`members_of_visible_projects`）。最後の行に、作った利用者の id・ログイン名・メールアドレスとパスワードを JSON で出す。

```ruby
sfx = SecureRandom.hex(3)
pw = "Pw-#{sfx}-x9Z"
mk_user = ->(name, admin: false, hide: false) {
  u = User.new(login: "tb_#{name}_#{sfx}", firstname: 'TB', lastname: name, mail: "tb_#{name}_#{sfx}@example.com", status: User::STATUS_ACTIVE)
  u.admin = admin
  u.password = u.password_confirmation = pw
  u.pref.hide_mail = hide
  u.save!
  u.pref.save!
  u
}
project = Project.create!(name: "TB_#{sfx}", identifier: "tb-#{sfx}", is_public: false)
role = Role.create!(name: "TB_Role_#{sfx}", permissions: [:view_issues], users_visibility: 'members_of_visible_projects')
users = { viewer: mk_user.call('viewer'), shown: mk_user.call('shown'), hidden: mk_user.call('hidden', hide: true),
          locked: mk_user.call('locked'), outsider: mk_user.call('outsider'), tbadmin: mk_user.call('tbadmin', admin: true) }
users.values_at(:viewer, :shown, :hidden, :locked).each { |u| Member.create!(principal: u, project: project, roles: [role]) }
users[:locked].update_column(:status, User::STATUS_LOCKED)
puts({ suffix: sfx, password: pw }.merge(users.transform_values { |u| { id: u.id, login: u.login, mail: u.mail } }).to_json)
```

**確認方法:**（確かめが途中で落ちても、`finally` で必ず後片付けをする）
```powershell
$BaseUrl = "{BaseUrl}"
$Container = '{Container}'
$d = '<用意の最後の行の JSON>' | ConvertFrom-Json
function Login($login) {
    $s = $null
    $page = Invoke-WebRequest -Uri "$BaseUrl/login" -SessionVariable s -UseBasicParsing
    $token = [regex]::Match($page.Content, 'name="authenticity_token" value="([^"]+)"').Groups[1].Value
    $body = "authenticity_token=$([uri]::EscapeDataString([Net.WebUtility]::HtmlDecode($token)))&username=$login&password=$([uri]::EscapeDataString($d.password))"
    Invoke-WebRequest -Uri "$BaseUrl/login" -Method Post -Body $body -WebSession $s -UseBasicParsing -ContentType 'application/x-www-form-urlencoded' | Out-Null
    $s
}
# 返事を、hidden（隠している）・nil（email が null）・メールアドレスのどれかにする
function Ask($s, $id) {
    $r = Invoke-RestMethod -Uri "$BaseUrl/teams_button/user_email/$id" -WebSession $s
    if ($r.reason -eq 'hidden') { 'hidden' } elseif ($null -eq $r.email) { 'nil' } else { $r.email }
}
# 生の返事（JSON の文字そのまま）
function Raw($s, $id) { (Invoke-WebRequest -Uri "$BaseUrl/teams_button/user_email/$id" -WebSession $s -UseBasicParsing).Content }
try {
    $v = Login $d.viewer.login
    $a = Login $d.tbadmin.login
    "viewer: shown=$((Ask $v $d.shown.id) -eq $d.shown.mail) hidden=$(Ask $v $d.hidden.id) locked=$(Ask $v $d.locked.id) outsider=$(Ask $v $d.outsider.id) none=$(Ask $v 999999)"
    "admin: hidden=$((Ask $a $d.hidden.id) -eq $d.hidden.mail) outsider=$((Ask $a $d.outsider.id) -eq $d.outsider.mail) locked=$(Ask $a $d.locked.id)"
    "raw: locked=$(Raw $v $d.locked.id) outsider=$(Raw $v $d.outsider.id) none=$(Raw $v 999999)"
} finally {
    # 後片付け。suffix が 6 桁の 16 進でなければ止める（空のまま LIKE で探すと、ほかの利用者に当たる）
    if ($d.suffix -notmatch '^[0-9a-f]{6}$') { throw "suffix が正しくない: '$($d.suffix)'" }
    $cleanup = "sfx = '$($d.suffix)'; User.where('login LIKE ?', ""tb_%_#{sfx}"").each(&:destroy); Project.where(identifier: ""tb-#{sfx}"").each(&:destroy); Role.where(name: ""TB_Role_#{sfx}"").each(&:destroy); puts 'cleaned'"
    docker exec -u redmine -w /usr/src/redmine $Container bundle exec rails runner $cleanup 2>$null | Select-Object -Last 1
}
```

**期待結果:**
- `viewer: shown=True hidden=hidden locked=nil outsider=nil none=nil`（見えない人・ロック中の人・いない人は同じ返事）
- `admin: hidden=True outsider=True locked=nil`（管理者には、隠している人・プロジェクトの外の人も返す。ロック中の人は返さない）
- `raw: locked={"email":null} outsider={"email":null} none={"email":null}`（見えない人・ロック中の人・いない人の返事が、文字まで同じ）
- 最後に `cleaned`

---

## 3. ブラウザテスト

### 実行フロー

ブラウザテストは以下の流れで実行する：

1. **一括環境セットアップ**（待ち時間はここで発生）
   - Claude が TEST_SPEC.md の仕様を読み、セットアップスクリプトを生成
   - 生成したスクリプトを `rails runner` で実行
   - 各テスト用チケットの URL を取得

2. **対話形式でテスト実行**（待ち時間なし）
   - Claude が各テストの URL と手順を提示
   - ユーザーがブラウザで確認
   - ユーザーが結果（PASS/FAIL）を回答
   - 次のテストへ進む

3. **テスト終了時に復元**
   - すべてのテストが完了、またはキャンセルされた時点で競合プラグインを復元

### セットアップデータ

**プロジェクト:**

| 識別子 | 名前 | Teams ボタン モジュール |
|--------|------|------------------------|
| teams-test | Teams Button テスト | 有効 |
| teams-disabled | Teams Button 無効 | 無効 |

**グループ:**

| 名前 |
|------|
| TestGroup |

**ユーザー:**

| login | firstname | lastname | パスワード |
|-------|-----------|----------|-----------|
| testuser | Test | User | password123 |
| teamsviewer | Teams | Viewer | password123 |

teamsviewer は teams-test のメンバー（管理者でない。[3-5] で使う）。

**チケット:**

| テストID | プロジェクト | subject | 担当者 |
|----------|-------------|---------|--------|
| [3-1], [3-3] | teams-test | Teams有効テスト | testuser |
| [3-2] | teams-disabled | Teams無効テスト | testuser |
| [3-4] | teams-test | グループ担当テスト | TestGroup |

### [3-1] モジュール有効時の表示

**手順:**
1. admin でログイン
2. 「Teams有効テスト」チケットを開く

**確認:** ユーザー名の横に Teams アイコンが表示される

### [3-2] モジュール無効時の表示

**手順:**
1. admin でログイン
2. 「Teams無効テスト」チケットを開く

**確認:** Teams アイコンが表示されない

### [3-3] Teams URL の生成

**手順:**
1. admin でログイン
2. 「Teams有効テスト」チケットを開く
3. Teams アイコンをクリック

**確認:** 新しいウィンドウ/タブが開き、URL に以下が含まれる:
- `teams.microsoft.com`
- `users=` にメールアドレス
- `message=` にチケット情報

### [3-4] グループ担当者の場合

**手順:**
1. admin でログイン
2. 「グループ担当テスト」チケットを開く

**確認:** グループ名の横に Teams アイコンが表示されない

### [3-5] メールアドレスを隠している人のボタンを押したとき

**前提:** testuser の個人設定で「メールアドレスを隠す」をオンにしておく（終わったらオフに戻す）。

**手順:**
1. teamsviewer でログイン
2. 「Teams有効テスト」チケットを開く
3. testuser の横の Teams アイコンをクリック

**確認:** 「このユーザーはメールアドレスを公開していないため、Teams チャットを開けません。」と知らせが出て、Teams は開かない（admin でログインした場合は、今までどおり Teams が開く）

---

## テスト実行方法

Claude が TEST_SPEC.md の仕様に基づいて以下の順序でテストを実行する:

1. フェーズ 1: 競合プラグインを退避 → コンテナ再起動
2. フェーズ 2: Runner テスト実行
3. フェーズ 3: HTTP テスト実行
4. フェーズ 4: ブラウザテスト実行
5. フェーズ 5: 競合プラグインを復元（ブラウザテスト完了またはキャンセル時）
