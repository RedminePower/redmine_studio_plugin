# Issues Bulk Write API

複数の Issue の作成/更新を 1 リクエストで完結させるための API。

Redmine 標準の `POST /issues.json` は以下 2 つの制約があり、大量の Issue を扱うクライアント（例: Redmine Studio のチケット表編集「一括追加」）で認証・セッション・DB 接続のオーバヘッドが N 倍になる問題があった。本 API はこれを解消する。

**制約 1**: 1 リクエストあたり 1 Issue のみ  
**制約 2**: `notes`（コメント）を送っても silent no-op で無視される（`init_journal` が呼ばれないため）

## エンドポイント

| エンドポイント | 説明 |
|---------------|------|
| `POST /issues/bulk_write.json` | 複数 Issue の作成/更新（JSON レスポンス） |
| `POST /issues/bulk_write.xml` | 同上（XML レスポンス） |
| `GET /bulk_write_requests/:request_id.json` | 全部取り消し（`"atomic": true`）で確定した結果の問い合わせ（下の「全部取り消し（atomic）」） |
| `GET /bulk_write_requests/:request_id.xml` | 同上（XML レスポンス） |

## 権限

各 operation の権限は Redmine 標準に従う:
- **create**: `User.current.allowed_to?(:add_issues, project, global: true)`
- **update**: 対象 Issue の Project に対して `edit_issues` 相当（`{controller: 'issues', action: 'update'}` の allowed_to?）

権限が無い operation は個別に失敗するが、他の operation は影響を受けない（Partial success）。

## リクエスト形式

### JSON

```json
{
  "operations": [
    {
      "op": "create",
      "issue": {
        "project_id": 1,
        "tracker_id": 2,
        "subject": "新規チケット",
        "description": "説明",
        "assigned_to_id": 5,
        "custom_field_values": { "3": "value1" },
        "notes": "初期コメント（任意）"
      }
    },
    {
      "op": "update",
      "id": 123,
      "issue": {
        "subject": "更新後の題名",
        "notes": "更新コメント"
      }
    }
  ]
}
```

### XML

```xml
<?xml version="1.0" encoding="UTF-8"?>
<operations type="array">
  <operation>
    <op>create</op>
    <issue>
      <project_id>1</project_id>
      <subject>新規チケット</subject>
    </issue>
  </operation>
  <operation>
    <op>update</op>
    <id>123</id>
    <issue>
      <subject>更新後の題名</subject>
      <notes>更新コメント</notes>
    </issue>
  </operation>
</operations>
```

**注意**: Rails の XML パーサーは root 要素名を top-level params キーとして使用するため、`<operations>` を root にする（`<params>` の外側ラッパーは不要）。

## リクエストパラメータ

### 共通: `operations` 配列

各要素は以下のプロパティを持つ。

| プロパティ | 型 | 必須 | 説明 |
|-----------|-----|------|------|
| `op` | string | ○ | `"create"` または `"update"` |
| `id` | int | update のみ ○ | update 対象の Issue id |
| `issue` | object | ○ | Issue の属性ハッシュ |

### `issue` オブジェクト

Redmine 標準の `POST /issues.json` / `PUT /issues/:id.json` と同じ属性を受け付ける。加えて `notes` を **create でも update でも** サポートする（Redmine 標準では notes は update でのみ動作）。

| 属性 | 説明 |
|------|------|
| `project_id` | int または identifier 文字列。create の場合は必須 |
| `tracker_id` | int。省略時は allowed_target_trackers の先頭 |
| `status_id` | int。省略時は default status |
| `subject`, `description`, `priority_id`, `assigned_to_id`, `category_id`, `fixed_version_id`, `parent_issue_id`, `start_date`, `due_date`, `done_ratio`, `estimated_hours`, `is_private` | 標準 Issue 属性 |
| `custom_field_values` | ハッシュ `{ "<cf_id>": "value" }` |
| `notes` | string。create/update 共に journal（コメント履歴）として記録 |
| `assigned_to_id: "me"` | 特別扱い: 認証ユーザーの id に自動置換 |
| `<attr>: "none"` (update のみ) | Redmine 標準の `replace_none_values_with_blank` により空値にリセット |

## レスポンス形式

### JSON

```json
{
  "results": [
    {
      "index": 0,
      "op": "create",
      "success": true,
      "issue": {
        "id": 100,
        "project": { "id": 1, "name": "..." },
        "tracker": { "id": 2, "name": "..." },
        "status": { "id": 1, "name": "...", "is_closed": false },
        "priority": { "id": 4, "name": "..." },
        "author": { "id": 5, "name": "..." },
        "assigned_to": { "id": 5, "name": "..." },
        "subject": "...",
        "description": "...",
        "start_date": "2026-07-23",
        "due_date": null,
        "done_ratio": 0,
        "is_private": false,
        "estimated_hours": null,
        "total_estimated_hours": null,
        "spent_hours": 0.0,
        "total_spent_hours": 0.0,
        "custom_fields": [ { "id": 3, "name": "...", "value": "value1" } ],
        "created_on": "2026-07-23T10:00:00Z",
        "updated_on": "2026-07-23T10:00:00Z",
        "closed_on": null
      }
    },
    {
      "index": 1,
      "op": "update",
      "success": true,
      "issue": {
        "id": 123,
        "subject": "更新後の題名",
        "updated_on": "2026-07-23T10:00:01Z"
      }
    },
    {
      "index": 2,
      "op": "create",
      "success": false,
      "errors": ["Subject cannot be blank"]
    }
  ]
}
```

**注意**: update 成功時も create 成功時と同じ構造で更新後の Issue 全フィールドが返される。標準 Redmine の `PUT /issues/:id.json` は 204 No Content で body を返さないため、この点は本 API 独自の挙動（呼び出し側で更新後の状態を再取得する必要が無くなる利便性を優先）。

### レスポンスプロパティ

| プロパティ | 型 | 説明 |
|-----------|-----|------|
| `index` | int | リクエストの operations 配列内での位置 |
| `op` | string | `"create"` または `"update"` |
| `success` | bool | 成功時 true、失敗時 false |
| `issue` | object | 成功時のみ。作成/更新後の Issue の内容（Redmine 標準 `GET /issues/:id.json` と同じフィールド）。update 成功時も同じ構造で返る |
| `errors` | string[] | 失敗時のみ。エラーメッセージの配列 |

## トランザクション境界

**Partial success**（既定）: 各 operation は独立したトランザクションで実行される。1 件が失敗しても他の operation は commit される。

Redmine 標準の `bulk_update` と同じ挙動。

**全部取り消し**: 要求に `"atomic": true` を付けると、全部の行を 1 つのトランザクションで作り、1 行でも作れなければ 1 件も作らない（create だけ）。詳しくは下の「全部取り消し（atomic）」。

## 全部取り消し（atomic）

`"atomic": true` を付けた要求は、次のように動く。

- 全部の行を、並びの順に 1 つのトランザクションの中で作る（行ごとにセーブポイントを置く）
- 最初の失敗で止めず、全部の行を確かめてから、1 行でも作れなければ全部を巻き戻す。巻き戻したときも 200 で、行ごとに理由（`reason`）を返す
- 受けるのは `op: "create"` だけ（update は 422）。1 回の要求は 100 行まで
- 同じ依頼の中の行を親にできる（`parent_key`）
- 同じ `request_id` で送り直しても二重に作らない（確定した結果を返す）

添付・作業時間は、ふつうの道と同じく受けない。行ごとにプロジェクトが違ってもよい。

### 要求

```json
{
  "atomic": true,
  "request_id": "6f1c2a0e9b7d4c58a3e2f1d0c9b8a7e6",
  "operations": [
    { "op": "create", "key": "r1", "issue": { "project_id": 1, "tracker_id": 2, "subject": "親", "parent_issue_id": 123 } },
    { "op": "create", "key": "r2", "parent_key": "r1", "issue": { "project_id": 1, "tracker_id": 2, "subject": "子" } }
  ]
}
```

| プロパティ | 型 | 必須 | 説明 |
|-----------|-----|------|------|
| `atomic` | bool | ○ | `true` で全部取り消しにする。JSON では `true`・`1`・`"true"`・`"1"` を受ける（XML では `true` か `1`）。それ以外の値（`"TRUE"`・`"yes"` など）・省略は、ふつうの道（Partial success） |
| `request_id` | string | ○ | 依頼番号。英数字・`_`・`-` の 1〜64 文字（文字列で送る）。送る側が依頼ごとに作る（UUID など）。大文字と小文字は区別する（`ABC` と `abc` は別の依頼。DB を問わない）。利用者ごとに別に扱う（ほかの人が同じ番号を使っても別の依頼） |
| `operations[].op` | string | ○ | `"create"` だけ |
| `operations[].key` | string | ○ | 行の目印。64 文字まで。同じ依頼の中で重ならないこと。返事の行にそのまま返る |
| `operations[].parent_key` | string | | 同じ依頼の中の親の行の `key`。親の行は子の行より前に並べる。作った親の番号が `parent_issue_id` として当たる |
| `operations[].issue` | object | ○ | ふつうの道と同じ Issue の属性（`notes`・`assigned_to_id: "me"` も同じに動く） |

- 一番上の段の親（今あるチケット）は、今までどおり `issue.parent_issue_id` で指定する。1 つの行に `parent_key` と `issue.parent_issue_id` の両方は書けない（422）
- `atomic` が無い（または上の値でない）要求に `key`・`parent_key`・`request_id` を書くと 422 になる（ふつうの道で黙って捨てないため）
- JSON の要求は `bulk_write` で包んでもよい（`{ "bulk_write": { "atomic": true, ... } }`）

XML は一番外の要素が 1 つ要るので、`<bulk_write>` で包む。

```xml
<?xml version="1.0" encoding="UTF-8"?>
<bulk_write>
  <atomic>true</atomic>
  <request_id>6f1c2a0e9b7d4c58a3e2f1d0c9b8a7e6</request_id>
  <operations type="array">
    <operation>
      <op>create</op>
      <key>r1</key>
      <issue><project_id>1</project_id><subject>親</subject></issue>
    </operation>
    <operation>
      <op>create</op>
      <key>r2</key>
      <parent_key>r1</parent_key>
      <issue><project_id>1</project_id><subject>子</subject></issue>
    </operation>
  </operations>
</bulk_write>
```

### 返事（200）

確定したときも、全部取り消したときも 200 を返す。どちらかは `committed` で見分ける。

```json
{
  "request_id": "6f1c2a0e9b7d4c58a3e2f1d0c9b8a7e6",
  "committed": false,
  "replayed": false,
  "results": [
    { "index": 0, "op": "create", "key": "r1", "success": false, "reason": "rolled_back",
      "errors": ["Rolled back because another row failed"] },
    { "index": 1, "op": "create", "key": "r2", "success": false, "reason": "invalid",
      "errors": ["tracker_id was saved as 1, not 2"],
      "mismatches": ["tracker_id"], "ignored_fields": [], "ignored_custom_field_ids": [] }
  ]
}
```

| プロパティ | 型 | 説明 |
|-----------|-----|------|
| `request_id` | string | 要求の `request_id` |
| `committed` | bool | 全部の行を作って確定したら true。全部取り消したら false（チケットは 1 件も作られていない） |
| `replayed` | bool | 同じ `request_id` で前に確定した結果を返したとき true |
| `results[].index` | int | 要求の operations 配列内での位置 |
| `results[].op` | string | `"create"` |
| `results[].key` | string | 要求の `key` |
| `results[].success` | bool | 作れた行は true |
| `results[].issue` | object | 作れた行だけ。ふつうの道と同じ中身（確定の後に読み直した値） |
| `results[].reason` | string | 作れなかった行だけ。下の表 |
| `results[].errors` | string[] | 作れなかった行だけ。すべての失敗した行に付く |
| `results[].mismatches` | string[] | `reason` が `invalid` の行だけ。保存はできたが、送った値と違う値になった項目（要求のキー名：`tracker_id`・`status_id`・`parent_issue_id`） |
| `results[].ignored_fields` | string[] | `reason` が `invalid` の行だけ。送ったが、その人が当てられない標準の項目（例：権限が無い `is_private`、「子チケットの管理」が無い人の `parent_issue_id`） |
| `results[].ignored_custom_field_ids` | int[] | `reason` が `invalid` の行だけ。送ったが、その人が当てられないカスタムフィールドの id（プロジェクト・トラッカーで使えない、ワークフローで読み取り専用など） |

`mismatches`・`ignored_fields`・`ignored_custom_field_ids` は、`errors` の文とは別に、送る側が自分で文を組み立てられるように返す。`invalid` の行では、空でも 3 つとも返す。

**`reason` の種類**

| `reason` | 意味 | `errors` |
|----------|------|----------|
| `invalid` | その行が作れなかった（プロジェクトが無い・権限が無い・Redmine の検証の誤り・当てられない項目がある・作った後の値が送った値と違う・保存の前のフックの例外・保存の前のフックが行を巻き戻した） | その行の理由（ふつうの道と同じ文、または下の文） |
| `parent_failed` | `parent_key` の親の行が作れなかったので、作らなかった | `Not created because the parent row failed: <parent_key>` |
| `rolled_back` | その行は作れたが、ほかの行が失敗したので巻き戻した | `Rolled back because another row failed` |
| `missing` | 同じ `request_id` の送り直し・結果の問い合わせで、作ったチケットが消された、または見えなくなっていた。確定の直後に読み直したとき（保存の後のプラグインのフックなどが消したとき）は、最初の返事でも出る | `The created issue was deleted or is not visible` |

`invalid` で返る文のうち、全部取り消しだけのもの：

| 条件 | 文 |
|------|----|
| 当てられない標準の項目がある | `Cannot set these fields: is_private, parent_issue_id` |
| 当てられないカスタムフィールドがある | `Cannot set these custom fields: 5, 7` |
| 作った後の値が送った値と違う | `tracker_id was saved as 1, not 2` |
| 保存の前のフックが、その行を巻き戻した（`ActiveRecord::Rollback`） | `The row was rolled back before it was saved` |
| 保存の前のフックの例外（DB の誤りを含む） | `<例外のクラス>: <例外の文>`（例: `ActiveRecord::StatementInvalid: ...`） |

- Redmine は、当てられない項目・使えないトラッカー・ステータスを、誤りにせず黙って捨てたり既定の値に替えたりする。全部取り消しでは、これを行の誤り（`invalid`）にして全部を巻き戻す
- **数えない値**：空・既定の値（`null`・`""`・`false`・`"false"`・空の配列）は、当てられない項目に数えない（`is_private: false` や空の `start_date` を毎回送っても誤りにならない）。本体で利用者が値を送れる項目（safe attributes。どのロールでも当てられない項目は入らない）に無いキー（`updated_on`・`created_on` など）も数えない（黙って捨てる）
- 作った後の値で比べる（`mismatches`）のは、`tracker_id`・`status_id`・`parent_issue_id`。`tracker_id`・`status_id` は、当てられるかでなく値で比べる。値を送らなかった項目は比べない
- `project_id` は比べない。プロジェクトは組み立ての時点で決まり、無いプロジェクト・チケットを追加できないプロジェクトは、その行の `invalid` になる（`project not found or not visible`・`forbidden: add_issues permission required`）
- 親の行が保存はできたが `mismatches` で `invalid` になったときは、子の行も作って確かめ続ける（子は `rolled_back` などで返る）。親の行が保存できなかったときだけ、子は `parent_failed`

XML の返事は `<bulk_write>` で包む。配列は `type="array"` の要素で、子の要素名は `results` → `<result>`、`errors` → `<error>`、`mismatches`・`ignored_fields` → `<field>`、`ignored_custom_field_ids` → `<id>`。

```xml
<bulk_write>
  <request_id>6f1c2a0e9b7d4c58a3e2f1d0c9b8a7e6</request_id>
  <committed>false</committed>
  <replayed>false</replayed>
  <results type="array">
    <result>
      <index>0</index><op>create</op><key>r1</key><success>false</success>
      <reason>rolled_back</reason>
      <errors type="array"><error>Rolled back because another row failed</error></errors>
    </result>
    <result>
      <index>1</index><op>create</op><key>r2</key><success>false</success>
      <reason>invalid</reason>
      <errors type="array"><error>tracker_id was saved as 1, not 2</error></errors>
      <mismatches type="array"><field>tracker_id</field></mismatches>
      <ignored_fields type="array"></ignored_fields>
      <ignored_custom_field_ids type="array"></ignored_custom_field_ids>
    </result>
  </results>
</bulk_write>
```

### 依頼そのものの誤り（422）

次の誤りは、行を 1 つも作らずに要求全体を断る。ステータス 422、`{ "errors": ["<文>"] }` を返す（見つけた最初の 1 つ）。断った要求は覚えないので、直して同じ `request_id` で送ってよい。

| 条件 | 文 |
|------|----|
| `operations` が配列でない・空（ふつうの道と同じ） | `operations must be an array` / `operations must not be empty` |
| `request_id` が無い・文字列でない・形が違う・65 文字以上 | `request_id must be 1 to 64 characters of letters, digits, '_' or '-'` |
| 101 行以上 | `operations can have at most 100 items` |
| `op` が `create` でない | `operations[<i>]: atomic requests accept only the create op` |
| `key` が無い・空 | `operations[<i>]: key is required` |
| `key` が 65 文字以上 | `operations[<i>]: key must be at most 64 characters` |
| `key` が前の行と重なる | `operations[<i>]: key is duplicated: <key>` |
| `issue` がオブジェクトでない | `operations[<i>]: issue must be an object` |
| `parent_key` と `issue.parent_issue_id` の両方がある | `operations[<i>]: parent_key and issue.parent_issue_id cannot be used together` |
| `parent_key` が前の行の `key` に無い（親が後ろにある場合も） | `operations[<i>]: parent_key must refer to an earlier row: <parent_key>` |
| `atomic` が無いのに `key`・`parent_key`・`request_id` がある | `key, parent_key and request_id need "atomic": true` |

`<i>` は operations 配列内での位置（0 から）。

### 処理中（409）

同じ利用者の同じ `request_id` の依頼がまだ処理中のとき、後から来た依頼は、前の依頼が終わるのを待つ。

- 前の依頼が確定すれば、その結果を `replayed: true` で返す。前の依頼が全部取り消しになれば、後の依頼をそのまま処理する
- 待つ上限は 60 秒（PostgreSQL・MySQL）。超えたら 409、`{ "errors": ["request is being processed"] }` を返す。SQLite の待ちと、SQLite で別の依頼でも 409 になることは、下の「DB ごとの限界」

**409 は結果が分からない**（前の依頼は確定するかもしれないし、取り消しになるかもしれない）。失敗として扱わず、少し待ってから **同じ `request_id`・同じ中身で送り直す**。新しい `request_id` で送り直すと、二重に作ることがある。

### 一時的な DB の誤り（503）

行と関係ない DB の失敗（デッドロック・鍵の待ちの時間切れ・接続の誤りや切れ・MySQL〔Redmine 5.1 以降〕で親子の木に入れるときの DB 全体の鍵が取れないなど）で巻き戻したとき、503、`{ "errors": ["request was rolled back by a temporary database error; send it again with the same request_id"] }` を返す。チケットは作られていない。**同じ `request_id` で送り直してよい**。

### 送り直しと同じ `request_id`

答えを受け取れなかったとき（409・503・500、時間切れ、接続が切れたなど）は、同じ `request_id`・同じ中身で送り直す。

- 前の依頼が確定していれば、作り直さずに、その結果を `replayed: true`・`committed: true` で返す。チケットは今の中身で読み直して返す。2 回目までの間に消された・見えなくなったチケットの行は `success: false`・`reason: "missing"`
- 同じ `request_id` の 2 回目は、中身を比べない。違う中身を送っても前の結果が返る。依頼ごとに新しい `request_id` を作ること
- 全部取り消しになった依頼・422 で断った依頼は覚えない。同じ `request_id` で送ると、新しい依頼として処理する

### 結果を持つ期間

確定した結果（行の `key` と作ったチケットの番号）は、依頼を受けた時刻から**少なくとも 24 時間**持つ。期間を過ぎた結果は、全部取り消しの依頼が来たときに消す。

期間を過ぎた後に同じ `request_id` で送ると、新しい依頼として処理され、**二重に作る**。送った時刻を覚えておき、24 時間を過ぎた依頼は送り直さずに、作れたかを別の手段（チケットの一覧など）で確かめる。

### 結果の問い合わせ

`GET /bulk_write_requests/:request_id.json`（`.xml`）は、本人の確定した結果を、上の返事と同じ形（`replayed: true`）で返す。認証は必須（無ければ 401）。

次の場合は、どれも 404 で、区別がつかない。

- その `request_id` の依頼が来ていない
- 全部取り消しになった
- まだ処理中
- 期間を過ぎた
- ほかの人の `request_id`

**作れたかを確かめるには、同じ `request_id`・同じ中身で POST し直す**（処理中なら待って答えが返り、来ていなければそのとき作る）。GET は補助として使う。

### フックと通知

- `controller_issues_new_before_save` は、行ごとに保存の直前に呼ぶ（ふつうの道と同じ）。行が巻き戻されても、呼んだことは取り消せない
- `controller_issues_new_after_save` は、**確定の後に**、行の順にまとめて呼ぶ。全部取り消しのときは呼ばない。このフックの例外はログに残し、返事には影響しない
- チケットの追加の通知メールは、Redmine が確定の後に送る。全部取り消しのときは送られない
- 返す `issue` は、確定とフックの後に読み直した値

### DB ごとの限界

- 全部の行を作り終えて確定するまで、1 つのトランザクションが続く（100 行で数十秒かかることがある）。その間、親チケットの木の行に鍵がかかり、同じ木のチケットをほかの人が親子で動かしたり子を作ったりすると待たされる
- **同じ親の下に 2 人が同時に作る**と、後の人は前の人の確定を待つ。DB の鍵の待ちの上限（MySQL の `innodb_lock_wait_timeout`、既定 50 秒など）を超えると、後の人の依頼は 503 で全部取り消しになる。送り直せば作れる
- 409 の待ちの上限（60 秒）は、同じ `request_id` の依頼を待つときだけに使う。チケットを作るときの鍵の待ちは DB の既定のまま
- **MySQL**（Redmine 5.1 以降）: チケットを親子の木に入れるたびに DB 全体の鍵を取り、木の行の鍵は確定まで持つ。全部取り消しの依頼の間、サイト全体で子チケットの作成が待たされることがある
- **SQLite**: 書き込みの鍵が DB 全体で 1 つなので、依頼の間、ほかの書き込みはすべて待つ。同じ `request_id` の依頼を待つ上限は 60 秒でなく、`database.yml` の `timeout` に従う。書き込みの鍵を別の依頼やほかの書き込みが握っていて `timeout` を超えたときも、409 になる（同じ `request_id` でなくても）。409 と同じく、少し待って同じ `request_id` で送り直す
- 巻き戻したチケットの番号（id）は、DB によっては使われずに飛ぶ

## エラー

### リクエスト全体のエラー（422）

以下は request 全体を拒否する。ステータス 422、`{ "errors": ["<msg>"] }` を返す。

| 条件 | メッセージ |
|------|-----------|
| `operations` が配列でない | `operations must be an array` |
| `operations` が空配列 | `operations must not be empty` |
| `atomic` が無いのに `key`・`parent_key`・`request_id` がある | `key, parent_key and request_id need "atomic": true` |

全部取り消し（`"atomic": true`）の要求だけの 422・409・503 は、上の「全部取り消し（atomic）」の各節。

### 認証エラー（401）

- `X-Redmine-API-Key` または Basic 認証が無い / 不正な場合、Redmine 標準の 401 を返す（`before_action :require_login`）。`GET /bulk_write_requests/:request_id` も同じ。

### 各 operation のエラー（レスポンス内 `errors`）

| 条件 | メッセージ例 |
|------|------------|
| 未知の `op` | `unknown op: "delete"` |
| create: `project_id` 無し / 不正 | `project not found or not visible` |
| create: `add_issues` 権限無し | `forbidden: add_issues permission required` |
| create: tracker が無い | `no tracker allowed for new issue in project` |
| create: default status が無い | `no default issue status` |
| update: `id` 無し | `id is required for update` |
| update: Issue が見つからない / 不可視 | `issue 12345 not found or not visible` |
| update: `edit_issues` 権限無し | `forbidden: edit_issues permission required for issue 12345` |
| update: stale object（同時編集） | `stale object: issue 12345 was modified by another user` |
| バリデーションエラー | Issue の `errors.full_messages`（例: `Subject cannot be blank`） |

## パフォーマンス

14 件の create を bulk_write で実行した実測: **約 0.8 秒**（比較: 従来の逐次 API 呼び出しで約 90 秒）

## クライアント側の使い方（redmine-net-api）

Redmine Studio では `RedmineManager.BulkWrite(operations)` メソッドから呼び出す。詳細は redmine-net-api のドキュメント参照。
