# Studio Settings API

Redmine Studio の汎用設定を管理する API。

## エンドポイント一覧

| エンドポイント | 説明 |
|---------------|------|
| `GET /studio_settings.json` | 設定一覧の取得 |
| `GET /studio_settings/:id.json` | 設定詳細の取得 |
| `POST /studio_settings.json` | 設定の作成 |
| `POST /studio_settings/versions.json` | 版だけをまとめて取得 |
| `PUT /studio_settings/:id.json` | 設定の更新 |
| `DELETE /studio_settings/:id.json` | 設定の削除 |
| `GET /studio_settings/:id/users.json` | ユーザー割り当て一覧 |
| `PUT /studio_settings/:id/users.json` | ユーザー割り当て置換 |
| `POST /studio_settings/:id/users/:user_id.json` | ユーザー割り当て追加 |
| `DELETE /studio_settings/:id/users/:user_id.json` | ユーザー割り当て削除 |
| `GET /users/:id/studio_settings.json` | ユーザーの設定一覧 |
| `GET /studio_settings/:id/histories.json` | 履歴一覧の取得 |
| `GET /studio_settings/:id/histories/:version.json` | 履歴詳細の取得 |
| `DELETE /studio_settings/:id/histories/:version.json` | 履歴の削除 |
| `POST /studio_settings/:id/restore.json` | 履歴からの復元 |

## レスポンス形式

API は JSON と XML の両方をサポートする。

| 拡張子 | Content-Type |
|--------|--------------|
| `.json` | application/json |
| `.xml` | application/xml |

例:
```
GET /studio_settings.json   → JSON 形式で返却
GET /studio_settings.xml    → XML 形式で返却
```

---

## アクセス制御（可視性）

`scope_type` により可視性が決まる。全エンドポイントでログインが必須。`scope_type` は `global`・`project`・`user` のいずれか（それ以外の値は 422。大文字小文字も区別する）。

| scope_type | 読めるユーザー | 書けるユーザー（更新・削除・割り当て・履歴の操作） |
|-----------|---------------|-----------------------------------------------|
| `global` | 全ログインユーザー | 全ログインユーザー |
| `project` | そのプロジェクトのメンバーと、読める範囲（下記「読める範囲」）に入る人 | そのプロジェクトのメンバー（読める範囲は見ない） |
| `user` | 持ち主を見られるユーザー（持ち主本人を含む） | 持ち主（`scope_id` のユーザー）本人 |
| （管理者） | すべての設定（scope を問わない） | すべての設定（scope を問わない） |

- 「メンバー」は、そのプロジェクトのメンバーとして登録された人（ロールは問わない）。公開プロジェクトを非メンバーのロールで見られるだけの人は含まない。
- `GET /studio_settings`（一覧）は可視な設定のみを返す（`project` スコープで、メンバーでなく読める範囲にも入らない人のものは含まれない）。`user` スコープの設定は、持ち主を見られる（Redmine のロールの「表示できるユーザー」に従う）ユーザーだけに見え、見られない持ち主の設定は一覧に出ない（1 件取得は 403）。持ち主を見られる人は、一覧でまとめて読める。ロック中・未有効化の持ち主の設定は、管理者だけが読める（Redmine では有効なユーザーしか見られないため）。`user` スコープの payload には、他の人に見られて困る値（パスワード・トークンなど）を入れないこと。
- 個別の設定・履歴・ユーザー割り当てへの操作（取得・作成・更新・削除・復元）で、読めない・書けない設定にアクセスした場合は **403 Forbidden** を返す。
- `project` スコープの設定を作成できるのは、そのプロジェクトのメンバー（または管理者）のみ（読める範囲に入るだけの人は作れない）。範囲（`scope_type`、`project` ならその `scope_id`）を更新で変えられるのは管理者だけ（それ以外は 403。変えると、前の範囲の版の中身が新しい範囲の人に見えるため）。範囲を変えたいときは、新しい範囲で作り直す。`scope_id` は実在するプロジェクトの ID が必須（無い・いない ID は、管理者なら 422、管理者でなければ 403）。`global` は全ログインユーザーが作成できる。`user` スコープは下記「本人の設定（user スコープ）」を参照。
- `GET /users/:id/studio_settings` は、`:id` が自分自身か管理者の場合のみ許可（それ以外は 403）。
- ユーザーを割り当てられるのは、割り当てる人から見える（Redmine のロールの「表示できるユーザー」に従う）有効なユーザーだけ（グループ・匿名・ロック中・未承認は不可）。割り当てる人が管理者なら、有効なユーザーはだれでも割り当てられる。見えないユーザーは、いないユーザーと同じ 422 で断る。`project` スコープの設定は、その設定を読める人（そのプロジェクトのメンバーと、読める範囲に入る人）にだけ割り当てられる（それ以外は 422。管理者はどの設定も開けるので、メンバーでなくても割り当てられる）。
- 返事の `editable` は、問い合わせた人がその設定を書けるか（更新・削除・割り当て・履歴の操作ができるか）。設定の 1 件・一覧・作成・更新・復元と 409 の返事に入る（履歴には入らない）。
- 返事にある利用者の欄（割り当ての `user`・`assigned_by`、設定の `created_by`・`updated_by`・`deleted_by`、履歴の `changed_by`）は、見る人から見えないユーザーなら `id` だけを返し、`name` を省く（設定・履歴・割り当ての返事と一覧、`include=assignments`、`GET /users/:id/studio_settings` のすべて）。管理者には全員の名前を返す。

### 本人の設定（user スコープ）

ユーザーごとに 1 つずつ持つ設定。`scope_id` が持ち主のユーザー ID。

| 操作 | 振る舞い |
|------|----------|
| 作成 | `scope_id` を省くと自分の設定になる。他のユーザーの分を作れるのは管理者だけ（それ以外は 403）。持ち主は実在するユーザーであること（いなければ 422）。同じ持ち主・同じ `schema_type` の設定が既にあれば、作らずに **409 Conflict** で今ある設定を返す |
| 更新 | `expected_version` が必須（下記「版」）。`scope_type` を `user` から／へ変えることはできない（422）。`scope_id` と `schema_type` は送っても無視する（ただし形が違えば 422） |
| 削除 | 常に物理削除（`force` を問わない）。削除後は同じ `schema_type` で作り直せる |
| 履歴 | 残さない（履歴一覧は常に 0 件） |
| ユーザー割り当て | 割り当てない。置換・追加は 422 |
| 持ち主の削除 | Redmine でユーザーを削除すると、そのユーザーの本人の設定も物理削除される |

### 読める範囲（project スコープ）

`project` スコープの設定は、範囲のプロジェクト（`scope_id`）のメンバーのほかに、だれが読めるかを `readable_scope` で広げられる。書けるのは今までどおり範囲のプロジェクトのメンバー（と管理者）だけで、読める範囲に入る人は読むだけ（書こうとすると 403）。

| readable_scope | 読める人（範囲のプロジェクトのメンバーと管理者に加えて） |
|----------------|----------------------------------------------------|
| `members`（既定） | なし（今までと同じ） |
| `projects` | `readable_project_ids` で選んだプロジェクトのどれかのメンバー |
| `all` | すべてのログインユーザー |

- `members` 以外を持てるのは `project` スコープだけ。`global`・`user` スコープは `members` のまま（ほかの値は 422）。`global`・`user` スコープの読める人・書ける人は上の表のまま変わらない
- `projects` で選んだプロジェクトが 0 件のときは、`members` と同じ（だれも加わらない）
- 読める範囲に入る人は、設定の 1 件・一覧・履歴・割り当ての一覧を読める。`POST /studio_settings/versions` の `ids`・`GET /users/:id/studio_settings` にも出る。ユーザー割り当ての相手にもなれる
- 読める範囲を変えるのも更新と同じ（`version` が 1 進み、履歴が 1 件増える）。読める範囲を広げられるのは書ける人（範囲のプロジェクトのメンバー）
- Redmine でプロジェクトを削除すると、ほかの設定の `readable_project_ids` からも外れる（`readable_scope` は書き換えない。選んだプロジェクトが 0 件になれば `members` と同じ）
- 返事の `readable_projects` には、読む人から見えるプロジェクトだけが入る（見えないプロジェクトは、選ばれていても番号も名前も出ない）
- 範囲のプロジェクトが読む人から見えないとき（非公開のプロジェクトの設定を、読める範囲に入る人が読むとき）は、設定と履歴の返事の `scope_id` を `null` にする（`scope_type` は `project` のまま）。設定の 1 件・一覧・作成と更新の返事・履歴の 1 件と一覧のすべてで同じ。管理者には番号を返す
- 書くときも、書く人から見えないプロジェクトは、送らなくても一覧から消えない（下記「読める範囲の書き込み」）

**読める範囲の書き込み**（`POST`・`PUT /studio_settings` の `studio_setting` の中）:

| 項目 | 説明 |
|------|------|
| `readable_scope` | `members`・`projects`・`all` のどれか（大文字小文字も区別する。文字列でなければ 422）。省けば変えない（作成では `members`） |
| `readable_project_ids` | プロジェクト ID の配列（`"3,5"` のようなカンマ区切りの文字列も受ける）。`readable_scope` が `projects` のときだけ送れる。省けば（`null` も）変えない |

- `readable_project_ids` の重複はまとめる。範囲のプロジェクト自身（`scope_id`）は、もともと読めるので一覧から外す。0 以上の整数として読めない要素は無視する
- 一度に送れるのは 100 個まで（重複をまとめた後で数える。範囲のプロジェクト自身も、外す前の送った数に入る。101 個以上は 422）
- 一覧は「送った一覧」で置き換えるが、**書く人から見えないプロジェクトは、送らなくても残す**（ほかの人が選んだ、自分からは見えないプロジェクトを、自分の［保存］で消さないため）
- 送ったプロジェクトは、すべて書く人から見えるかを確かめる。見えない・無いプロジェクトを送ると 422（見えないものも「無い」と同じメッセージ）。今の一覧に既にあるものでも同じ（一覧にあるかどうかで答えを変えると、見えないプロジェクトが選ばれているかを探れてしまうため）。このとき一覧は変わらない
- `readable_scope` を `projects` 以外に変えると、一覧を空にする（書く人から見えないプロジェクトも含めて消える）。後で `projects` に戻しても、前の一覧は戻らない
- 管理者が範囲（`scope_id`）を付け替えると、新しい範囲のプロジェクトを一覧から外す
- 復元（`POST /studio_settings/:id/restore`）では、読める範囲は戻らない（今の読める範囲のまま）

**限界:**

- 書ける人は、自分から見えないプロジェクトが読める範囲に選ばれていても、それを知ることも外すこともできない（管理者はすべて見られ、外せる）。見えないプロジェクトを送ると、選ばれていても 422 になる
- 読める範囲に入る人は、今の版だけでなく過去の版（履歴）も読める。読める範囲を広げる前の内容も読まれてよい設定にだけ使う

**古いプラグインへの送り方:** 読める範囲を持たない版のプラグインは、`readable_scope`・`readable_project_ids` を送っても**エラーにせず黙って捨てる**（設定は `members` と同じに読まれるまま）。クライアントは、プラグインの版（`GET /plugins/:id.json`）を見て、対応している版のときだけ送る。対応している版は、設定の返事に必ず `readable_scope` を入れる。

### 版（version）

すべての設定は `version` を持つ。作成時に 1 で、書き込み（更新・論理削除・復元）が成功するたびに 1 進む（中身が変わらない更新でも進む）。履歴の `version`（履歴の通し番号）とは別の値。

`PUT /studio_settings/:id` で `studio_setting` の中に `expected_version` を添えると、今の `version` と比べ、違えば書き込まずに **409 Conflict** で今の設定を返す。`user` スコープでは `expected_version` が必須、それ以外のスコープでは任意（添えなければ比べずに書き込む）。

---

## 設定

### GET /studio_settings

設定の一覧を取得。

クエリパラメータ:

| パラメータ | 説明 |
|-----------|------|
| `ids` | ID でフィルタ（カンマ区切り。例: `ids=1,2,3`） |
| `schema_type` | スキーマタイプでフィルタ |
| `scope_type` | スコープタイプでフィルタ |
| `scope_id` | スコープ ID でフィルタ。読む人から見えないプロジェクトの番号では、`project` の設定は返さない（`null` にした番号を絞り込みで探れないように。管理者は除く） |
| `usable_in_project_id` | プロジェクト ID。そのプロジェクトで使える設定に絞る（下記） |
| `include_deleted` | `1` で論理削除された設定も含める |
| `include` | `payload` で payload フィールドを含める、`assignments` で割り当てを含める、`readable_projects` で読める範囲のプロジェクトを含める（カンマ区切りで複数指定可） |
| `offset` | 取得開始位置 |
| `limit` | 取得件数（デフォルト: 25、最大: 100） |

レスポンス:

```json
{
  "studio_settings": [
    {
      "id": 1,
      "name": "設定1",
      "schema_type": "review",
      "scope_type": "global",
      "scope_id": null,
      "readable_scope": "members",
      "schema_version": 0,
      "version": 1,
      "created_on": "2026-02-19T...",
      "created_by": { "id": 1, "name": "Admin" },
      "updated_on": "2026-02-19T...",
      "updated_by": { "id": 1, "name": "Admin" },
      "deleted_on": null,
      "editable": true
    }
  ],
  "total_count": 1,
  "offset": 0,
  "limit": 25
}
```

**注意:** `created_by`, `updated_by`, `deleted_by` は nullable なネストオブジェクト。nil の場合はプロパティ自体が省略される。

**`usable_in_project_id=N`:** 読める設定のうち、プロジェクト N で使えるものに絞る。ほかの絞り込みと組み合わせられる。

- 入るもの: `global` の設定・範囲のプロジェクトが N の設定・`readable_scope` が `all` の設定・`projects` で N を選んだ設定（`user` スコープの設定は入らない）
- N が無い、または読む人から見えないプロジェクトなら 0 件（`global` の設定も返さない）
- N が 0 以上の整数でなければ 422（`usable_in_project_id must be an integer`）。空の値は絞り込みなしと同じ
- 一覧の外側に `creatable`（読む人が N にチケットを作れるか。チケットを作る権限（`add_issues`）があり、かつ作れるトラッカーが 1 つ以上あるとき `true`。新しいチケットの項目 API で、どれかのトラッカーが `creatable: true` になる条件と同じ。N が見えないとき・終了したプロジェクトは `false`）が入る。XML では `<studio_settings type="array" ... creatable="true">` のように、配列の要素の属性になる
- `nometa`（クエリの `nometa=1`、または `X-Redmine-Nometa` ヘッダー）を付けると、`total_count` などと同じく `creatable` も出ない

```json
{
  "studio_settings": [ ... ],
  "total_count": 3,
  "offset": 0,
  "limit": 25,
  "creatable": true
}
```

---

### GET /studio_settings/:id

設定の詳細を取得。payload を常に含む。

クエリパラメータ:

| パラメータ | 説明 |
|-----------|------|
| `include` | `assignments` で割り当てを含める、`readable_projects` で読める範囲のプロジェクトを含める（カンマ区切りで複数指定可） |

レスポンス:

```json
{
  "studio_setting": {
    "id": 1,
    "name": "設定1",
    "schema_type": "review",
    "scope_type": "global",
    "scope_id": null,
    "readable_scope": "members",
    "schema_version": 0,
    "version": 1,
    "payload": "{\"key\":\"value\"}",
    "created_on": "2026-02-19T...",
    "created_by": { "id": 1, "name": "Admin" },
    "updated_on": "2026-02-19T...",
    "updated_by": { "id": 1, "name": "Admin" },
    "deleted_on": null,
    "editable": true
  }
}
```

| 項目 | 説明 |
|------|------|
| `readable_scope` | 読める範囲（`members`・`projects`・`all`）。いつも返す |
| `editable` | 問い合わせた人がこの設定を書けるか。いつも返す |
| `readable_projects` | `include=readable_projects` のときだけ返す。読める範囲で選んだプロジェクトのうち、読む人から見えるものの `{id, name}` の配列（ID の順）。`readable_scope` が `projects` 以外なら空の配列 |

`include=readable_projects` を指定した場合（XML では `<readable_projects type="array"><project id="3" name="開発"/></readable_projects>`）:

```json
{
  "studio_setting": {
    "id": 1,
    "scope_type": "project",
    "scope_id": 2,
    "readable_scope": "projects",
    "readable_projects": [{ "id": 3, "name": "開発" }],
    "editable": true
  }
}
```

`include=assignments` を指定した場合:

```json
{
  "studio_setting": {
    "id": 1,
    "name": "設定1",
    "payload": "{\"key\":\"value\"}",
    "assignments": [
      {
        "id": 1,
        "setting_id": 1,
        "user": { "id": 2, "name": "John Doe" },
        "assigned_on": "2026-02-19T...",
        "assigned_by": { "id": 1, "name": "Admin" }
      }
    ]
  }
}
```

---

### POST /studio_settings

設定を作成。

リクエスト:

```json
{
  "studio_setting": {
    "name": "新規設定",
    "schema_type": "review",
    "scope_type": "global",
    "schema_version": 0,
    "payload": "{\"key\":\"value\"}"
  }
}
```

読める範囲を付けて作る場合（`project` スコープだけ。項目は上記「読める範囲の書き込み」）:

```json
{
  "studio_setting": {
    "name": "共有の設定",
    "schema_type": "ticket_catalog",
    "scope_type": "project",
    "scope_id": 2,
    "schema_version": 0,
    "payload": "{}",
    "readable_scope": "projects",
    "readable_project_ids": [3, 5]
  }
}
```

XML では `<readable_project_ids type="array"><id>3</id><id>5</id></readable_project_ids>` のように `type="array"` を付ける（無いと 422）。

レスポンス (201 Created):

```json
{
  "studio_setting": {
    "id": 1,
    "name": "新規設定",
    "schema_type": "review",
    "scope_type": "global",
    "scope_id": null,
    "readable_scope": "members",
    "schema_version": 0,
    "version": 1,
    "payload": "{\"key\":\"value\"}",
    "created_on": "2026-02-19T...",
    "created_by": { "id": 1, "name": "Admin" },
    "updated_on": "2026-02-19T...",
    "updated_by": { "id": 1, "name": "Admin" },
    "deleted_on": null,
    "editable": true
  }
}
```

作成・更新でも `?include=readable_projects` を付ければ、返事に `readable_projects` が入る。

`user` スコープで、同じ持ち主・同じ `schema_type` の設定が既にある場合は 409 Conflict。本文は今ある設定（`GET /studio_settings/:id` と同じ形・payload 込み）。

---

### PUT /studio_settings/:id

設定を更新。

リクエスト:

```json
{
  "studio_setting": {
    "name": "更新後の設定名",
    "payload": "{\"updated\":true}",
    "expected_version": 3
  }
}
```

| パラメータ | 必須 | 説明 |
|-----------|------|------|
| `expected_version` | `user` スコープでは ○ | 最後に読んだ `version`。`studio_setting` の中に置く（外に置いたものは見ない）。整数でない値は 422 |

- 範囲（`scope_type`、`project` ならその `scope_id`）を変えられるのは管理者だけ（それ以外は 403）。今と同じ値を送るのは、変えたことにならない（読んだ設定を丸ごと送り返してよい）
- `expected_version` が今の `version` と違う場合は 409 Conflict。本文は今の設定（`GET /studio_settings/:id` と同じ形・payload 込み）。受け取った側は、その内容に変更を重ね直して、その `version` を添えて送り直す
- 409 の本文は他のエラー（`{ "errors": [...] }`）と形が違う。途中の中継サーバーなどで本文が読めない形に差し替わった場合は、`GET /studio_settings/:id` で取り直す
- 409 の本文にも `readable_scope`・`editable` が入る（`?include=readable_projects` を付けていれば `readable_projects` も）。重ね直すときは、今の読める範囲も見て送り直す
- 読める範囲（`readable_scope`・`readable_project_ids`）は、省けば変わらない。書けるのは範囲のプロジェクトのメンバーと管理者だけ（読める範囲に入るだけの人は 403）

レスポンス:

```json
{
  "studio_setting": {
    "id": 1,
    "name": "更新後の設定名",
    "schema_type": "review",
    "scope_type": "global",
    "scope_id": null,
    "readable_scope": "members",
    "schema_version": 0,
    "version": 4,
    "payload": "{\"updated\":true}",
    "created_on": "2026-02-19T...",
    "created_by": { "id": 1, "name": "Admin" },
    "updated_on": "2026-02-19T...",
    "updated_by": { "id": 1, "name": "Admin" },
    "deleted_on": null,
    "editable": true
  }
}
```

---

### DELETE /studio_settings/:id

設定を削除。

クエリパラメータ:

| パラメータ | 説明 |
|-----------|------|
| `force` | `1` で物理削除（デフォルトは論理削除） |

`user` スコープの設定は、`force` を問わず物理削除。

`project` スコープの設定を `force=1` で物理削除できるのは管理者だけ（メンバーでも 403。物理削除すると履歴ごと消え、戻せないため）。メンバーは論理削除ならできる。`global` スコープの `force=1` は今までどおり、書ける人ならだれでもできる。

この API を使わなくても、次のときは設定が物理削除される（論理削除したものも含む）:

- Redmine でユーザーを削除したとき: そのユーザーの `user` スコープの設定
- Redmine でプロジェクトを削除したとき: そのプロジェクトの `project` スコープの設定（子プロジェクトが一緒に消えるときは、その分も）。ほかの設定の読める範囲からも、そのプロジェクトが外れる（設定は消えない）

レスポンス: 204 No Content

---

### POST /studio_settings/versions

自分の本人の設定（`own`）と、ID で指定した設定（`ids`）の `version` だけをまとめて返す。payload は返さない。変わった設定だけを `GET /studio_settings/:id` で読み直すために使う。

リクエスト:

```json
{
  "own": ["work_settings"],
  "ids": [12, 34]
}
```

| パラメータ | 説明 |
|-----------|------|
| `own` | `schema_type` の配列。自分の `user` スコープの設定のうち、削除済みでないものを返す |
| `ids` | 設定 ID（整数）の配列。読める・削除済みでない設定を返す（スコープは問わない） |

- `own`・`ids` は配列で送る。どちらか一方だけでもよい。空の配列は 200（空の結果）
- `own` も `ids` も無い・配列でない・`ids` に整数でない値がある場合は 422
- 求めたのに返らないものは「無い（削除された・読めない）」と読んでよい
- リクエストは `studio_setting_versions` で包んでもよい（`{ "studio_setting_versions": { "own": [...], "ids": [...] } }`）。XML は一番外側の要素が 1 つ要るので包んで送り、配列には `type="array"` を付ける（無いと 422）

```xml
<studio_setting_versions>
  <own type="array"><schema_type>work_settings</schema_type></own>
  <ids type="array"><id>12</id><id>34</id></ids>
</studio_setting_versions>
```

レスポンス:

```json
{
  "studio_setting_versions": {
    "own": [
      { "id": 5, "schema_type": "work_settings", "version": 3 }
    ],
    "team": [
      { "id": 12, "version": 7 }
    ]
  }
}
```

---

## ユーザー割り当て

### GET /studio_settings/:id/users

設定に割り当てられたユーザーの一覧を取得。

クエリパラメータ:

| パラメータ | 説明 |
|-----------|------|
| `offset` | 取得開始位置 |
| `limit` | 取得件数（デフォルト: 25、最大: 100） |

レスポンス:

```json
{
  "studio_setting_assignments": [
    {
      "id": 101,
      "setting_id": 10,
      "user": { "id": 1, "name": "Admin" },
      "assigned_on": "2026-02-19T...",
      "assigned_by": { "id": 5, "name": "Manager" }
    }
  ],
  "total_count": 1,
  "offset": 0,
  "limit": 25
}
```

---

### PUT /studio_settings/:id/users

ユーザー割り当てを置換（`user_ids` に無いユーザーの割り当てを削除し、新しいユーザーの割り当てを作成）。`user_ids` に入っている、既に割り当て済みのユーザーは、そのまま残す（割り当てられる相手かを確かめ直さない。ロック中になった人などを含む今の一覧を、そのまま送り返せる）。残った割り当ての `id`・`assigned_on`・`assigned_by` は前のまま。新しいユーザーに割り当てられない人がいれば、何も変えずに 422（理由は最初に断られた 1 人分だけ返る）。`user` スコープの設定には割り当てられない（422）。ほかの依頼と同時に届いて書き込みがぶつかったときは、読み直して 1 度だけやり直す。それでもぶつかったときは、何も変えずに 409（本文は `{ "errors": [...] }`）を返すので、送り直す。

リクエスト:

```json
{
  "user_ids": [1, 2, 3]
}
```

レスポンス:

```json
{
  "studio_setting_assignments": [
    {
      "id": 101,
      "setting_id": 10,
      "user": { "id": 1, "name": "Admin" },
      "assigned_on": "2026-02-19T...",
      "assigned_by": { "id": 5, "name": "Manager" }
    },
    {
      "id": 102,
      "setting_id": 10,
      "user": { "id": 2, "name": "User2" },
      "assigned_on": "2026-02-19T...",
      "assigned_by": { "id": 5, "name": "Manager" }
    }
  ]
}
```

---

### POST /studio_settings/:id/users/:user_id

ユーザーを割り当てに追加（201）。既に割り当て済みなら、何もせず今ある割り当てを返す（200。同じ依頼がほぼ同時に届いた場合も、先に書かれた割り当てを 200 で返す）。割り当てられない相手（見えない・いない・有効でない、`project` スコープでその設定を読めない）は 422。`user` スコープの設定には割り当てられない（422）。

レスポンス (201 Created):

```json
{
  "studio_setting_assignment": {
    "id": 104,
    "setting_id": 10,
    "user": { "id": 4, "name": "User4" },
    "assigned_on": "2026-02-19T...",
    "assigned_by": { "id": 5, "name": "Manager" }
  }
}
```

---

### DELETE /studio_settings/:id/users/:user_id

ユーザーの割り当てを削除。

レスポンス: 204 No Content

---

## ユーザーの設定一覧

### GET /users/:id/studio_settings

指定したユーザーに割り当てられた設定の一覧を取得。論理削除された設定と、そのユーザーが読めない設定（割り当てた後にプロジェクトから外れた・設定の範囲や読める範囲が変わったなど）は除外。

クエリパラメータ:

| パラメータ | 説明 |
|-----------|------|
| `offset` | 取得開始位置 |
| `limit` | 取得件数（デフォルト: 25、最大: 100） |

レスポンス:

```json
{
  "studio_setting_assignments": [
    {
      "id": 101,
      "setting_id": 10,
      "user": { "id": 1, "name": "Admin" },
      "assigned_on": "2026-02-19T...",
      "assigned_by": { "id": 5, "name": "Manager" }
    }
  ],
  "total_count": 1,
  "offset": 0,
  "limit": 25
}
```

---

## 履歴

設定の変更履歴を管理する。設定の作成・更新・削除時に自動的に履歴が作成される（`user` スコープの設定は履歴を残さない）。履歴の `version` は履歴の通し番号で、設定の `version` とは別の値。

### change_type の種類

| change_type | 説明 |
|-------------|------|
| `create` | 新規作成 |
| `update` | 更新 |
| `delete` | 論理削除 |
| `undelete` | 論理削除からの復活 |
| `restore` | 履歴からの復元 |

---

### GET /studio_settings/:id/histories

設定の履歴一覧を取得。新しい順（version DESC）でソートされる。

クエリパラメータ:

| パラメータ | 説明 |
|-----------|------|
| `include` | `payload` で payload フィールドを含める、`readable_projects` で読める範囲のプロジェクトを含める（カンマ区切りで複数指定可） |
| `offset` | 取得開始位置 |
| `limit` | 取得件数（デフォルト: 25、最大: 100） |

レスポンス:

```json
{
  "studio_setting_histories": [
    {
      "id": 3,
      "studio_setting_id": 1,
      "version": 3,
      "name": "設定名",
      "schema_type": "review",
      "scope_type": "global",
      "scope_id": null,
      "readable_scope": "members",
      "schema_version": 1,
      "change_type": "update",
      "restored_from_version": null,
      "comment": "項目を追加",
      "is_current": true,
      "changed_on": "2026-03-04T10:00:00Z",
      "changed_by": { "id": 1, "name": "Admin" }
    },
    {
      "id": 2,
      "studio_setting_id": 1,
      "version": 2,
      "name": "設定名",
      "schema_type": "review",
      "scope_type": "global",
      "scope_id": null,
      "readable_scope": "members",
      "schema_version": 0,
      "change_type": "update",
      "restored_from_version": null,
      "comment": null,
      "is_current": false,
      "changed_on": "2026-03-03T15:00:00Z",
      "changed_by": { "id": 1, "name": "Admin" }
    }
  ],
  "total_count": 3,
  "offset": 0,
  "limit": 25
}
```

`include=payload` を指定した場合、各履歴に `payload` フィールドが追加される。

- `readable_scope`・`readable_projects` は、その版を書いた時点の読める範囲の写し（設定の今の値ではない）。読める範囲を持つ前の版は `members`
- `readable_projects` は `include=readable_projects` のときだけ返す。読む人から今見えるプロジェクトだけで、削除されたプロジェクトは出ない
- 履歴には `editable` は入らない

---

### GET /studio_settings/:id/histories/:version

指定したバージョンの履歴詳細を取得。payload を常に含む。`include=readable_projects` で読める範囲のプロジェクトを含める（一覧と同じ）。

レスポンス:

```json
{
  "studio_setting_history": {
    "id": 1,
    "studio_setting_id": 1,
    "version": 1,
    "name": "設定名",
    "schema_type": "review",
    "scope_type": "global",
    "scope_id": null,
    "readable_scope": "members",
    "schema_version": 0,
    "payload": "{\"key\":\"value\"}",
    "change_type": "create",
    "restored_from_version": null,
    "comment": "初期作成",
    "is_current": false,
    "changed_on": "2026-03-01T10:00:00Z",
    "changed_by": { "id": 1, "name": "Admin" }
  }
}
```

---

### DELETE /studio_settings/:id/histories/:version

指定したバージョンの履歴を削除（物理削除）。

**制限:**
- `is_current = true` の履歴（最新履歴）は削除できない
- 論理削除した設定の履歴は削除できない（復元で戻せる版を残すため。422）

レスポンス: 204 No Content

エラーレスポンス（最新履歴を削除しようとした場合）:

```json
{ "errors": ["Cannot delete the current version"] }
```

エラーレスポンス（論理削除した設定の履歴を削除しようとした場合）:

```json
{ "errors": ["Cannot delete a version of a deleted setting"] }
```

---

### POST /studio_settings/:id/restore

指定したバージョンの履歴から設定を復元。

**復元対象:**
- `payload` と `schema_version` が復元される
- `name` は現在の値を維持（復元されない）
- 読める範囲（`readable_scope`・`readable_project_ids`）は現在の値を維持（復元されない）。復元でできる履歴にも、今の読める範囲が写る

**change_type の判定:**
- 設定が論理削除状態の場合: `undelete`
- それ以外の場合: `restore`

リクエスト:

```json
{
  "version": 1,
  "comment": "v1 に復元"
}
```

| パラメータ | 必須 | 説明 |
|-----------|------|------|
| `version` | ○ | 復元元のバージョン番号 |
| `comment` | - | 変更コメント |

レスポンス:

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
    "version": 5,
    "payload": "{\"key\":\"value\"}",
    "created_on": "2026-03-01T10:00:00Z",
    "created_by": { "id": 1, "name": "Admin" },
    "updated_on": "2026-03-04T12:00:00Z",
    "updated_by": { "id": 1, "name": "Admin" },
    "deleted_on": null,
    "editable": true
  }
}
```

`?include=readable_projects` を付ければ、返事に `readable_projects` が入る。

エラーレスポンス（最新バージョンに復元しようとした場合）:

```json
{ "errors": ["Cannot restore to the current version"] }
```

---

## エラーレスポンス

### 403 Forbidden

権限のないスコープの設定にアクセスした場合に返す。以下の場合に 403 が返される:

- `project` スコープの設定を、そのプロジェクトの非メンバーで読める範囲にも入らない人が取得・作成・更新・削除・復元・ユーザー割り当て操作した
- `project` スコープの設定を、読める範囲に入るだけの人（そのプロジェクトのメンバーでない人）が作成・更新・削除・復元・履歴の削除・ユーザー割り当ての追加・置換・削除しようとした（読むことはできる）
- 管理者でない人が、`project` スコープの設定を `force=1` で物理削除しようとした
- 管理者でない人が、更新で設定の範囲を変えようとした（`scope_type` を変える、`project` の設定をほかのプロジェクトへ付け替える）
- `user` スコープの設定を、持ち主以外かつ非管理者が更新・削除・復元・ユーザー割り当て操作した、または他のユーザーの分を作成しようとした
- `GET /users/:id/studio_settings` を、自分以外かつ非管理者が要求した

### 404 Not Found

標準的な HTTP 404 ステータスを返す（レスポンスボディなし）。

以下の場合に 404 が返される:
- 指定された設定が存在しない
- 指定されたユーザーが存在しない
- 指定された割り当てが存在しない
- 指定されたバージョンの履歴が存在しない

### 409 Conflict

本文は `{ "errors": [...] }` ではなく、今の設定（`GET /studio_settings/:id` と同じ形・payload・`readable_scope`・`editable` 込み。`?include=readable_projects` を付けていれば `readable_projects` も）。以下の場合に返される:

- `POST /studio_settings` で、同じ持ち主・同じ `schema_type` の `user` スコープの設定が既にある
- `PUT /studio_settings/:id` で、`expected_version` が今の `version` と違う

ただし `PUT /studio_settings/:id/users` の 409（ほかの依頼と書き込みがぶつかった。何も変えていないので送り直す）は、ほかのエラーと同じ `{ "errors": [...] }` の形。

### 422 Unprocessable Entity

```json
{ "errors": ["Name cannot be blank", "Schema type cannot be blank", "Scope type cannot be blank"] }
```

```json
{ "errors": ["User does not exist: 99999"] }
```

```json
{ "errors": ["user_ids must be an array"] }
```

送った値の形と長さに関するもの（作成・更新・削除・復元）。形の誤りは、あればすべて並べて返す。長さと、プロジェクト・ユーザーの実在は、形が正しいときに確かめて返す:

| メッセージ | 発生する場合 |
|-----------|-------------|
| `studio_setting is required` | 作成・更新で `studio_setting` が無い・空 |
| `studio_setting must be an object` | `studio_setting` が項目をまとめたもの（JSON のオブジェクト、子要素を持つ XML の要素）でない（文字列・配列など） |
| `name must be a string`（`schema_type`・`scope_type`・`payload`・`readable_scope` も同じ） | その項目が文字列でない。`payload` は JSON を文字列にして送る（オブジェクトのままは不可） |
| `readable_project_ids must be an array of integers` | `readable_project_ids` が配列でもカンマ区切りの文字列でもない（数・オブジェクトなど。XML で `type="array"` が無い場合も） |
| `scope_id must be an integer`（`schema_version` も同じ） | その項目が整数として読めない、または -2147483648〜2147483647 の外 |
| `version must be an integer` | 復元で `version` が無い・整数として読めない |
| `comment must be a string` | `comment` が文字列でない（`comment` を使わない削除〔`force=1`・`user` スコープ〕でも確かめる） |
| `comment is too long (maximum is 255 characters)` | `comment` が 255 文字を超える |
| `Name is too long (maximum is 255 characters)`（`Schema type` も同じ） | `name`・`schema_type` が 255 文字を超える |
| `Scope cannot be blank` | `project` スコープの作成・管理者の付け替えで `scope_id` が無い（作成で管理者でなければ 403） |
| `Scope must be an existing project` | `project` スコープの作成・管理者の付け替えで、`scope_id` のプロジェクトが無い（作成で管理者でなければ 403） |
| `Scope must be an existing user` | `user` スコープで、`scope_id` のユーザーが無い（グループ・匿名も不可） |

`Name is too long …` など、モデルの検証で出るメッセージ（項目名で始まるもの）は、利用者の言語で返る（例: 日本語なら「名称 は255文字以内で入力してください」）。ほかのメッセージは英語のまま。

読める範囲に関するもの（`Readable …` はモデルの検証のメッセージなので、利用者の言語で返る。例: 日本語なら「読める範囲のプロジェクト に存在しないプロジェクトがあります: 5」）:

| メッセージ | 発生する場合 |
|-----------|-------------|
| `Readable scope is not included in the list` | `readable_scope` が `members`・`projects`・`all` のどれでもない（空・`null` も） |
| `Readable scope must be members unless the setting is a project setting` | `global`・`user` スコープで `readable_scope` を `members` 以外にした |
| `Readable projects can be given only when the readable scope is projects` | `readable_scope` が `projects` でないのに `readable_project_ids` を送った（空の配列も） |
| `Readable projects can have at most 100 projects` | `readable_project_ids` が 101 個以上（重複をまとめた後で、範囲のプロジェクト自身も含めて数える） |
| `Readable projects contains projects that do not exist: <ID, ...>` | 送ったプロジェクトに、無い・書く人から見えないものがある（今の一覧にあるものも） |
| `Cannot delete a version of a deleted setting` | 論理削除した設定の履歴を削除しようとした |
| `usable_in_project_id must be an integer` | 一覧の `usable_in_project_id` が整数でない |

`Cannot delete a version of a deleted setting`・`usable_in_project_id must be an integer` は英語のまま返る。

ユーザー割り当てに関するもの（`User …` はモデルの検証のメッセージなので、利用者の言語で返る。例: 日本語なら「ユーザー には実在するユーザーを指定してください: 5」）:

| メッセージ | 発生する場合 |
|-----------|-------------|
| `user_ids must be an array` | 置換で `user_ids` が配列でない |
| `User does not exist: <ID>` | 割り当てる相手が、いない・割り当てる人から見えない・有効でない（グループ・匿名・ロック中・未承認） |
| `User cannot read this setting: <ID>` | `project` スコープの設定に、その設定を読めない人（そのプロジェクトのメンバーでなく、読める範囲にも入らない人）を割り当てようとした |
| `User has already been taken` | 置換で、同じユーザーを 2 回送った |

本人の設定と版に関するもの:

| メッセージ | 発生する場合 |
|-----------|-------------|
| `expected_version is required` | `user` スコープの更新で `expected_version` が無い |
| `expected_version must be an integer` | `expected_version` が整数として読めない |
| `scope_type cannot be changed to or from user` | `scope_type` を `user` から／へ変えようとした |
| `A user setting cannot be assigned to users` | `user` スコープの設定にユーザーを割り当てようとした |
| `own or ids is required` | `POST /studio_settings/versions` に `own` も `ids` も無い |
| `own must be an array of schema_type` | `own` が文字列の配列でない |
| `ids must be an array of integers` | `ids` が整数の配列でない |
