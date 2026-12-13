# New Issue Fields API

新しいチケットを作る前に、プロジェクトごとに「どのトラッカーで作れるか」「初めにどのステータスを選べるか」「そのステータスで、どの項目が必須・読み取り専用か」「どの項目・カスタムフィールドを出すか」をまとめて返す API。

標準の REST API には、新しいチケットの画面が使っている「トラッカー・ステータスで変わる必須・読み取り専用」（ワークフローの項目の権限）を取る口が無い。クライアントがチケットを作る前に、入力の足りない項目を知らせられるようにするために使う。判定は Redmine 本体の部品（新しいチケットの組み立て・ワークフロー・カスタムフィールドの見える範囲）で行い、新しいチケットの画面と同じ答えにする。何も保存しない。

## エンドポイント

| エンドポイント | 説明 |
|---------------|------|
| `GET /new_issue_fields.json?project_ids=1,2` | 項目の決まりを取得（JSON） |
| `GET /new_issue_fields.xml?project_ids=1,2` | 同上（XML） |

この API が無い版のプラグインでは 404 になる。クライアントは Plugin API でプラグインの版を見てから呼ぶ。

## 権限

認証は必須で、匿名アクセスは 401 で拒否する（本体の「認証が必要」の設定に関わらない）。

返す中身は、呼んだ人の権限と見える範囲に従う。

- 呼んだ人から見えない・存在しないプロジェクトは、そのプロジェクトの答えだけを `reason: "not_found"` にする。ほかのプロジェクトの答えは返す
- チケットを作る権限が無いプロジェクト・トラッカーも断らずに返し、`creatable: false` を付ける
- ブラウザでのサインイン（OAuth）で得たトークンでも呼べる。新しいスコープは要らない（チケットを作る権限 `add_issues` で判定する）

## パラメータ

| パラメータ | 必須 | 説明 |
|-----------|------|------|
| `project_ids` | ○ | プロジェクトの ID。カンマ区切り（`project_ids=1,2`）か配列（`project_ids[]=1&project_ids[]=2`）。1〜100 個 |

- 数字の ID だけを受ける。識別子（`my-project` など）は受けない
- 同じ ID が重なっていたら 1 つにまとめる。返事の並びは、まとめた後の指定の順
- 100 個の上限は、重なりをまとめた後の数で見る

### エラー（422）

次のときは 422 で `errors` を返す（返事全体を断る）。

| 条件 | メッセージ |
|------|-----------|
| `project_ids` が無い・空 | `project_ids is required` |
| 数字でない値・空の要素がある（`a`・`1,,2`・末尾の `1,2,` など） | `project_ids must be a list of integers` |
| 重なりをまとめた後で 101 個以上 | `project_ids can have at most 100 items` |

```json
{ "errors": ["project_ids must be a list of integers"] }
```

## レスポンス

### JSON

```json
{
  "new_issue_fields": [
    {
      "project": { "id": 1, "name": "開発" },
      "custom_fields": [
        {
          "id": 5, "name": "作業区分", "field_format": "list", "multiple": false, "default_value": "",
          "possible_values": [ { "value": "設計", "label": "設計" }, { "value": "実装", "label": "実装" } ]
        },
        {
          "id": 6, "name": "確認者", "field_format": "user", "multiple": false, "default_value": null,
          "possible_values": [ { "value": "3", "label": "Test User" } ]
        }
      ],
      "trackers": [
        {
          "id": 2, "name": "機能", "creatable": true,
          "default_status": { "id": 1, "name": "新規" },
          "enabled_standard_fields": ["subject", "assigned_to_id", "start_date", "due_date", "estimated_hours", "description", "priority_id"],
          "custom_field_ids": [5, 6],
          "statuses": [
            {
              "id": 1, "name": "新規", "is_closed": false,
              "required_fields": ["due_date"],
              "required_custom_field_ids": [5],
              "read_only_fields": ["start_date"],
              "read_only_custom_field_ids": []
            },
            {
              "id": 2, "name": "進行中", "is_closed": false,
              "required_fields": [],
              "required_custom_field_ids": [],
              "read_only_fields": [],
              "read_only_custom_field_ids": []
            }
          ]
        },
        {
          "id": 1, "name": "バグ", "creatable": false,
          "default_status": { "id": 1, "name": "新規" },
          "enabled_standard_fields": ["subject", "assigned_to_id", "description", "priority_id"],
          "custom_field_ids": [],
          "statuses": [ { "id": 1, "name": "新規", "is_closed": false, "required_fields": [], "required_custom_field_ids": [], "read_only_fields": [], "read_only_custom_field_ids": [] } ]
        }
      ]
    },
    { "project": { "id": 9 }, "reason": "not_found" }
  ]
}
```

### XML

JSON と同じ並びで、配列は `type="array"` の要素になる。配列の中の要素名は次のとおり。`project` と `default_status` は、`id`・`name` を属性で持つ。

| 配列 | 中の要素 |
|------|---------|
| `new_issue_fields` | `new_issue_field` |
| `custom_fields` | `custom_field` |
| `possible_values` | `possible_value`（`value`・`label` を子に持つ） |
| `trackers` | `tracker` |
| `statuses` | `status` |
| `enabled_standard_fields`・`required_fields`・`read_only_fields` | `field` |
| `custom_field_ids`・`required_custom_field_ids`・`read_only_custom_field_ids` | `id` |

```xml
<new_issue_fields type="array">
  <new_issue_field>
    <project id="1" name="開発"/>
    <custom_fields type="array">...</custom_fields>
    <trackers type="array">
      <tracker>
        <id>2</id>
        <name>機能</name>
        <creatable>true</creatable>
        <default_status id="1" name="新規"/>
        <enabled_standard_fields type="array"><field>subject</field><field>assigned_to_id</field>...</enabled_standard_fields>
        <custom_field_ids type="array"><id>5</id></custom_field_ids>
        <statuses type="array">
          <status>
            <id>1</id>
            <name>新規</name>
            <is_closed>false</is_closed>
            <required_fields type="array"><field>due_date</field></required_fields>
            <required_custom_field_ids type="array"><id>5</id></required_custom_field_ids>
            <read_only_fields type="array"><field>start_date</field></read_only_fields>
            <read_only_custom_field_ids type="array"></read_only_custom_field_ids>
          </status>
        </statuses>
      </tracker>
    </trackers>
  </new_issue_field>
  <new_issue_field>
    <project id="9"/>
    <reason>not_found</reason>
  </new_issue_field>
</new_issue_fields>
```

## 各項目の意味

### プロジェクト（`new_issue_fields` の 1 要素）

| 項目 | 説明 |
|------|------|
| `project` | `id`・`name`。見えない・無いときは `id` だけ |
| `reason` | 見えない・無いときだけ `not_found`。このときほかの項目は返さない |
| `custom_fields` | このプロジェクトのどれかのトラッカーで出すカスタムフィールドの定義（下の表）。カスタムフィールドの表示順 |
| `trackers` | プロジェクトで使うトラッカーをすべて（作れないものも含む）。トラッカーの表示順。トラッカーが無いプロジェクトは空 |

### カスタムフィールドの定義（`custom_fields`）

| 項目 | 説明 |
|------|------|
| `id`・`name` | カスタムフィールドの ID と名前 |
| `field_format` | 形式（`string`・`list`・`user`・`version`・`bool` など。本体の形式の名前） |
| `multiple` | 複数の値を持てるか |
| `default_value` | 既定値（無ければ `null` か空の文字） |
| `possible_values` | 選択肢。`value` は Redmine に送る値、`label` は表示の文字。ユーザー・バージョンの形式は、そのプロジェクトで選べるもの（`value` は ID の文字）。ユーザーの形式に、本体の画面が先頭に足す「<< 自分 >>」は入れない（呼んだ人は名前で入る）。自由入力の形式は空 |

呼んだ人に見えないカスタムフィールドは、定義にも `custom_field_ids` にも出さない。

### トラッカー（`trackers`）

| 項目 | 説明 |
|------|------|
| `id`・`name` | トラッカーの ID と名前 |
| `creatable` | 呼んだ人がこのプロジェクトで、このトラッカーのチケットを作れるか。チケットを作る権限（`add_issues`）があり、かつロールの「トラッカーごとの権限」でこのトラッカーが許されているとき `true`。終了したプロジェクトは、本体が書き込みを許さないので、どのトラッカーも `false` |
| `default_status` | 新しいチケットを作るときに初めに付くステータス。トラッカーの既定のステータスが選べるならそれ、選べなければ選べる最初のもの（新しいチケットの画面と同じ） |
| `enabled_standard_fields` | このトラッカーで出す標準の項目（本体の属性の名前）。トラッカーで使い、呼んだ人が値を当てられるもの。ワークフローで読み取り専用になる項目も含む（ステータスで変わるため）。題名（`subject`）も入る（ワークフローで読み取り専用にできるため）。優先度（`priority_id`）は、トラッカーで使えば入る（5.0 は外せないので、いつも入る）。プロジェクト・トラッカー・プライベートの印は入れない |
| `custom_field_ids` | このトラッカーで出すカスタムフィールドの ID（呼んだ人に見えて、このトラッカーで使うもの）。定義はプロジェクトの `custom_fields` にある |
| `statuses` | 新しいチケットで選べる初めのステータスと、ステータスごとの決まり（下の表）。ステータスの表示順 |

`creatable: false` のトラッカーにも、ほかの項目は入る（呼んだ人のロールで判定した参考の値）。

### ステータスごとの決まり（`statuses`）

| 項目 | 説明 |
|------|------|
| `id`・`name`・`is_closed` | ステータスの ID・名前・終了のステータスか |
| `required_fields` | このステータスで作るときに必須の標準の項目（本体の属性の名前）。`enabled_standard_fields` に無い項目も入りうる（たとえば値を当てる権限が無いが、ワークフローで必須の親チケット。このとき、その人はこのステータスでは作れない） |
| `required_custom_field_ids` | このステータスで作るときに必須のカスタムフィールドの ID |
| `read_only_fields` | このステータスで作るときに読み取り専用の標準の項目。`enabled_standard_fields` の中から |
| `read_only_custom_field_ids` | このステータスで作るときに読み取り専用のカスタムフィールドの ID。`custom_field_ids` の中から |

必須・読み取り専用は、作るときのステータスで決まる。ステータスを送らずに作るなら `default_status` の決まりを見る。

#### 必須の意味

必須は「空のまま作ると Redmine が断る項目のうち、トラッカー・ステータスで変わるもの」。

- 題名・優先度・ステータスなど、いつも必須の項目は含まない
- ワークフローの「必須」に加えて、カスタムフィールド自体の「必須」の設定も `required_custom_field_ids` に含む
- 読み取り専用の項目は、必須にしない（必須・読み取り専用の両方には入らない）
- トラッカーで使わない項目は、ワークフローで必須でも含まない
- ワークフローで必須でも、本体が断らない次の項目は含まない
  - カテゴリーが 1 つも無いプロジェクトのカテゴリー（`category_id`）
  - 割り当てられるバージョンが無いときの対象バージョン（`fixed_version_id`）
- ロールが複数ある人は、本体と同じく、全部のロールで共通の決まりだけが効く。API キーがシステム管理者のときは、本体と同じく全部のロールで判定する

#### 返さない項目

プライベートの印（`is_private`）は、必須・読み取り専用・`enabled_standard_fields` のどれにも入れない。トラッカーの既定や権限で決まり、この API では扱わない。ウォッチャーも返さない。

## 限界

- 担当者の候補は、トラッカーで変わることがあるが、この API は返さない
- 標準の項目の選択肢（担当者・カテゴリー・対象バージョン・優先度など）は返さない。本体の API（メンバーシップ・チケットのカテゴリー・バージョン・列挙項目）から取る
- `enabled_standard_fields` は、選択肢があるかを見ない。たとえばカテゴリーが無いプロジェクトでも `category_id` が入ることがある
- プロジェクト×トラッカー×ステータスごとにワークフローを引くので、プロジェクトやトラッカーが多いと遅くなる。要るプロジェクトだけを渡す
