# redmine_studio_plugin

**English:** [Read this in English](README-en.md)

## 概要

[Redmine Studio](https://www.redmine-power.com/)（Redmine Power が提供する Windows クライアントアプリ）で必要な機能を提供するプラグインです。

## 機能

- **Reply Button** - チケットに「返答」ボタンを追加
- **Teams Button** - ユーザー名にチャットを開始する「Teams」ボタンを追加
- **Auto Close** - 条件に基づいてチケットを自動クローズ
- **Date Independent** - 親チケットの日付を子チケットから独立させる
- **Wiki Lists** - Wikiページやチケットの一覧を表示するマクロ
- **Subtask List Accordion** - 子チケット一覧にアコーディオン機能を追加
- **Journals List** - チケット一覧にコメント履歴を表示
- **Reply Count** - チケット一覧に担当者の切り替え回数（返答回数）を表示
- **Children Count** - チケット一覧に直下の子チケット数を表示
- **Status Background** - チケットの詳細画面の背景を、ステータスに合わせた色にできる（終了したチケットを薄いグレーに）
- **API** - Redmine Studio が内部で使用する API 群
  - **Plugin API** - プラグイン情報を取得
  - **Info API** - Redmine 環境情報を取得
  - **OAuth Client API** - ブラウザサインイン用の client_id / scopes を取得（唯一の匿名アクセス可）
  - **Studio Settings API** - 汎用設定を管理
  - **Activity Info API** - 活動履歴を取得
  - **Cache Bundle API** - Redmine Studio のキャッシュ更新を 1 リクエストで完結させる
  - **Issues Bulk Write API** - 複数チケットの作成/更新を 1 リクエストで完結させる
  - **New Issue Fields API** - 新しいチケットの、トラッカー・ステータスごとの必須/読み取り専用の項目を返す
  - **Issues With Extras API** - Issue 取得に Redmine Studio 用の追加フィールドを含めて返す
  - **Time Entry Summaries API** - 作業時間を「人×作業日×プロジェクト」ごとに要約し、変わった区切りを見分けられるようにする
  - **Server Logs API** - Redmine のログのファイルの一覧と、ファイルの範囲のバイトを返す（システム管理者だけ）
  - **Wiki Preview API** - Wiki テキストを HTML に変換

## 対応 Redmine

- V5.x (V5.0.14 + Ruby 2.5 / 2.6、V5.1.11 + Ruby 3.2 にて動作確認済み)
- V6.x (V6.1.1 + Ruby 3.4 にて動作確認済み)
- V7.x (V7.0.1 + Ruby 4.0 にて動作確認済み)

## インストール

Redmine のインストール先はお使いの環境によって異なります。
以下の説明では `/var/lib/redmine` を使用しています。
お使いの環境に合わせて変更してください。

| 環境 | Redmine パス |
|------|-------------|
| apt (Debian/Ubuntu) | `/var/lib/redmine` |
| Docker (公式イメージ) | `/usr/src/redmine` |
| Bitnami | `/opt/bitnami/redmine` |

### 1. プラグインの配置

Redmine のプラグインフォルダにて、以下を実行します。

```bash
cd /var/lib/redmine/plugins
git clone https://github.com/RedminePower/redmine_studio_plugin.git
```

### 2. インストール

以下のコマンドを実行します。
このコマンドは旧プラグインの削除、DB マイグレーション、cron 登録を一括で行います。
必ず Redmine のインストール先のフォルダで実行してください。

```bash
cd /var/lib/redmine
bundle exec rake redmine_studio_plugin:install RAILS_ENV=production
```

#### 定期実行（cron）の登録について

期限切れ時の自動クローズは、cron で毎日 3:00 に動きます。このコマンドは、**実行した利用者の crontab** にその行を登録します。

- Redmine を動かしている利用者（`www-data`・`apache` など）で実行してください。例: `sudo -u www-data bundle exec rake redmine_studio_plugin:install RAILS_ENV=production`
- 登録した行が cron の中でも動くかを、最後に試します。動かないときは `WARNING` が出ます
- `/etc/crontab` や `/etc/cron.d` に、この Redmine の自動クローズの行を自分で書いている場合は、二重にならないように登録しません（実行した利用者の crontab にある行は外します）
- 前に別の利用者で実行した場合は、その利用者の crontab に残った行を外してください（`sudo crontab -u <利用者> -l` で確かめられます）

動いているかは、次の日に `log/auto_close.log` を見て確かめます。実行のたびに `Completed` を含む行が 1 行増えます。

登録する行には、cron の中でも Ruby のコマンドと gem が見つかるように、PATH と gem の置き場所の設定（`GEM_HOME` など、設定されているものだけ）を書きます。install を実行したときに環境変数 `TZ` が設定されていれば、期限切れの判定に使う日付の時間帯として `TZ` も書きます（cron は環境変数を引き継がないため）。Redmine を動かしているときの `TZ` と同じ値になっているかを確かめてください。

crontab の無い環境（Redmine 公式の Docker イメージなど）では、install は `WARNING` を出し、登録するはずだった行を表示して先へ進みます。期限切れ時の自動クローズを使うときは、その行を自分で毎日動かしてください。Docker の場合は、ホスト側の cron から `docker exec` で動かせます。

```bash
# ホスト側の crontab に書く例（<コンテナ名> と '...' は、表示された行の「0 3 * * *」より後ろに置き換える）
0 3 * * * docker exec -u redmine <コンテナ名> sh -c '...'
```

### 3. Redmine の再起動

Redmine を再起動して変更を反映してください。

## アップデート

### 1. 最新版の取得

```bash
cd /var/lib/redmine/plugins/redmine_studio_plugin
git pull
```

### 2. アップデート

既に適用済みの処理はスキップされるため、
新規インストールと同じコマンドでアップデートできます。
インストールのときと同じ利用者で実行してください。
古い版で登録された定期実行の行は、新しい形に置き換わります（時刻を変えていれば、その時刻のまま）。

```bash
cd /var/lib/redmine
bundle exec rake redmine_studio_plugin:install RAILS_ENV=production
```

### 3. Redmine の再起動

Redmine を再起動して変更を反映してください。

## Reply Button

チケットに「返答」ボタンを追加する機能です。

<img src="docs/images/reply_button_01.png" width="600">

- 「返答」ボタンをクリックすると、最終コメント投稿者が担当者に自動設定される
- コメントがない場合は、チケット作成者が担当者に設定される
- メールで返信する要領でチケット上でやり取りができ、チケット駆動型の開発に便利

詳細は [docs/reply_button.md](docs/reply_button.md) をご覧ください。

## Teams Button

ユーザー名の横に「Teams」ボタンを追加し、ワンクリックでチャットを開始できる機能です。

<img src="docs/images/teams_button_01.png" width="600">

- 「Teams」ボタンをクリックすると、そのユーザーとの Teams チャットが開く
- チャットにはチケット情報（タイトル、URL、チケット番号）が自動入力される

詳細は [docs/teams_button.md](docs/teams_button.md) をご覧ください。

## Auto Close

条件に基づいてチケットを自動的にクローズ（ステータス変更・担当者変更・コメント追加）する機能です。

- 全子チケット終了時に親チケットを自動クローズ
- 期限切れチケットを定期的に自動クローズ（cron で毎日 3:00 に実行）
- プロジェクト、トラッカー、ステータス、カスタムフィールドなど柔軟な条件設定が可能

詳細は [docs/auto_close.md](docs/auto_close.md) をご覧ください。

## Date Independent

親チケットの開始日・期日を子チケットから独立させる機能です。

Redmine の「子チケットの値から算出」設定はシステム全体に適用されるため、プロジェクトごとに挙動を変えることができません。
本機能を使うことで、特定のプロジェクトやステータスに応じて連動を制御できます。

- 特定のプロジェクトで親チケットの日付を独立させる
- 特定のステータス（例：終了）の場合は連動を維持する

詳細は [docs/date_independent.md](docs/date_independent.md) をご覧ください。

## Wiki Lists

Wikiページにチケットやページの一覧を表示するマクロを提供します。

<img src="docs/images/wiki_lists_03.png" width="600">

- `{{wiki_list}}` - Wikiページの一覧を表形式で表示
- `{{issue_name_link}}` - チケットの件名からリンクを生成
- `{{ref_issues}}` - 条件に合うチケットの一覧を表示（並び順・グループも指定可能）

詳細は [docs/wiki_lists.md](docs/wiki_lists.md) をご覧ください。

## Subtask List Accordion

Redmine の子チケット一覧は、階層が深くなると全体を把握しにくくなります。
この機能は、子チケット一覧を折りたたみ/展開できるアコーディオン形式に変換し、複雑なチケット構造でも必要な部分だけを表示して作業できるようにします。

<img src="docs/images/subtask_list_accordion_01.png" width="600">

- 子チケット一覧の各階層を折りたたみ/展開可能
- 子チケット一覧の上部に「すべて展開」「すべて収縮」リンクを追加
- 右クリックメニューから「このツリーを展開」「このツリーを収縮」「この階層をすべて展開」を選択可能

詳細は [docs/subtask_list_accordion.md](docs/subtask_list_accordion.md) をご覧ください。

## Journals List

チケット一覧の表示オプションに「コメント履歴」を追加する機能です。有効にすると、各チケットの行の下にコメント一覧が表示され、レビューのやり取りを一覧で俯瞰できます。

- チケット一覧と `ref_issues` マクロの両方で使用可能
- 各コメント時点のステータスと担当者を表示
- 各コメントの折りたたみ/展開（Wiki レンダリング対応）
- カラムヘッダーによるソート、ダブルクリック、右クリックメニューによる操作

詳細は [docs/journals_list.md](docs/journals_list.md) をご覧ください。

## Reply Count

チケット一覧に「返答回数」（担当者の切り替え回数）を表示する機能です。返答回数が多いチケットは、要件の認識齟齬やレビュー指摘の多さを示唆する指標として活用できます。

- 返答回数でソート可能
- カーソルを合わせると担当者の変更履歴をツールチップで表示

詳細は [docs/reply_count.md](docs/reply_count.md) をご覧ください。

## Children Count

チケット一覧に「子チケット数」（直下の子チケット数）を表示する機能です。レビュー指摘やサブタスクの多いチケットを一覧で素早く把握できます。

- 子チケット数でソート可能
- カウントをクリックすると、当該チケットを親に持つチケット一覧画面に遷移
- カーソルを合わせると子チケットの ID と件名をツールチップで表示

詳細は [docs/children_count.md](docs/children_count.md) をご覧ください。

## Status Background

チケットの詳細画面で、説明などの枠の背景を、ステータスに合わせた色にする機能です。標準では終了したチケットも進行中と同じ黄色のままですが、有効にすると終了扱いのステータス（完了・却下など）は薄いグレーになるので、開いたときに「もう終わった話」とすぐ分かります。

<img src="docs/images/status_background_01.png" width="800">

左が進行中のチケット（いつもの黄色）、右が終了したチケット（薄いグレー）です。

- 初期値は無効。入れただけでは見た目は変わらない
- 管理 → プラグイン → Redmine Studio plugin の設定で有効にする。色を選ばなければ、終了扱いのステータスだけ薄いグレー
- ステータスごとに色を選ぶことも可能
- 文字の色は変えないので、終了したチケットのコメントも読みやすいまま

詳細は [docs/status_background.md](docs/status_background.md) をご覧ください。

## API

Redmine Studio が内部で使用する API 群です。各 API の詳細はリンク先を参照してください。

**認証:** 以下の API は、**OAuth Client API を除き**、Redmine 本体の「認証が必要」設定に関わらず、**ログイン（認証）が必須**です。未認証のアクセスは拒否されます（401）。返される内容は各利用者の Redmine 上の権限・可視性に従います。OAuth Client API のみ、サインインを開始する前段で必要なため匿名アクセスを許可します（返す情報は client_id と scopes に限定）。

| API | 説明 | 詳細 |
|-----|------|------|
| Plugin API | プラグイン情報を取得 | [docs/plugin_api.md](docs/plugin_api.md) |
| Info API | Redmine 環境情報を取得 | [docs/info_api.md](docs/info_api.md) |
| OAuth Client API | ブラウザサインイン用の client_id / scopes を取得（匿名アクセス可） | [docs/oauth_client_api.md](docs/oauth_client_api.md) |
| Studio Settings API | 汎用設定を管理 | [docs/studio_settings_api.md](docs/studio_settings_api.md) |
| Activity Info API | 活動履歴を取得 | [docs/activity_info_api.md](docs/activity_info_api.md) |
| Cache Bundle API | キャッシュバンドルを取得 | [docs/cache_bundle_api.md](docs/cache_bundle_api.md) |
| Issues Bulk Write API | 複数チケットの作成/更新を 1 リクエストで実行 | [docs/issues_bulk_write_api.md](docs/issues_bulk_write_api.md) |
| New Issue Fields API | 新しいチケットの、トラッカーごとの作れるか・初めのステータス・ステータスごとの必須/読み取り専用・出す項目を返す | [docs/new_issue_fields_api.md](docs/new_issue_fields_api.md) |
| Issues With Extras API | Issue 取得に Redmine Studio 用の追加フィールドを含めて返す | [docs/issues_with_extras_api.md](docs/issues_with_extras_api.md) |
| Time Entry Summaries API | 作業時間を「人×作業日×プロジェクト」ごとに要約して返す | [docs/time_entry_summaries_api.md](docs/time_entry_summaries_api.md) |
| Server Logs API | ログのファイルの一覧と、ファイルの範囲のバイトを返す（システム管理者だけ） | [docs/server_logs_api.md](docs/server_logs_api.md) |
| Wiki Preview API | Wiki テキストを HTML に変換 | [docs/wiki_preview_api.md](docs/wiki_preview_api.md) |

## アンインストール

### 1. アンインストールコマンドの実行

cron 解除と DB ロールバックを行います。
インストールのときと同じ利用者で実行してください。外すのは、その利用者の crontab にある、この Redmine の行だけです。`/etc/cron.d` などに自分で書いた行は、場所が表示されるので手で外してください。

```bash
cd /var/lib/redmine
bundle exec rake redmine_studio_plugin:uninstall RAILS_ENV=production
```

### 2. プラグインの削除

プラグインのフォルダを削除してください。

```bash
cd /var/lib/redmine/plugins
rm -rf redmine_studio_plugin
```

## ライセンス

GPL v2 License
