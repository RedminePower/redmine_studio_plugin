# Issues Bulk Write API

An API for creating/updating multiple issues in a single request.

Redmine's standard `POST /issues.json` has two limitations that cause N× overhead for clients handling many issues (e.g., Redmine Studio's "Bulk Add" in the Ticket Editor). This API solves both.

**Limitation 1**: One issue per request  
**Limitation 2**: `notes` in the create request are silently ignored (init_journal is not called)

## Endpoints

| Endpoint | Description |
|----------|-------------|
| `POST /issues/bulk_write.json` | Create/update multiple issues (JSON response) |
| `POST /issues/bulk_write.xml` | Same (XML response) |
| `GET /bulk_write_requests/:request_id.json` | Look up the committed result of an all-or-nothing (`"atomic": true`) request (see "All-or-nothing (atomic)" below) |
| `GET /bulk_write_requests/:request_id.xml` | Same (XML response) |

## Permissions

Per-operation permissions follow Redmine standards:
- **create**: `User.current.allowed_to?(:add_issues, project, global: true)`
- **update**: `edit_issues`-equivalent on the target issue's project

Operations that lack permission fail individually without affecting others (Partial success).

## Request Format

### JSON

```json
{
  "operations": [
    {
      "op": "create",
      "issue": {
        "project_id": 1,
        "tracker_id": 2,
        "subject": "New ticket",
        "description": "Details",
        "assigned_to_id": 5,
        "custom_field_values": { "3": "value1" },
        "notes": "Initial comment (optional)"
      }
    },
    {
      "op": "update",
      "id": 123,
      "issue": {
        "subject": "Updated title",
        "notes": "Update comment"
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
      <subject>New ticket</subject>
    </issue>
  </operation>
</operations>
```

**Note**: Rails' XML parser uses the root element name as the top-level params key. Use `<operations>` as the root directly (no `<params>` wrapper needed).

## Request Parameters

### Common: `operations` array

Each element has:

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `op` | string | Yes | `"create"` or `"update"` |
| `id` | int | Yes for update | Target Issue id |
| `issue` | object | Yes | Issue attributes hash |

### `issue` object

Accepts the same attributes as standard `POST /issues.json` / `PUT /issues/:id.json`. Additionally, `notes` is supported **on both create and update** (Redmine standard only supports notes on update).

| Attribute | Description |
|-----------|-------------|
| `project_id` | int or identifier string. Required for create |
| `tracker_id` | int. Defaults to the first of allowed_target_trackers |
| `status_id` | int. Defaults to the default status |
| `subject`, `description`, `priority_id`, `assigned_to_id`, `category_id`, `fixed_version_id`, `parent_issue_id`, `start_date`, `due_date`, `done_ratio`, `estimated_hours`, `is_private` | Standard Issue attributes |
| `custom_field_values` | Hash `{ "<cf_id>": "value" }` |
| `notes` | string. Recorded as a journal entry (comment) for both create and update |
| `assigned_to_id: "me"` | Special: automatically replaced with the authenticated user's id |
| `<attr>: "none"` (update only) | Reset to blank via Redmine's standard `replace_none_values_with_blank` |

## Response Format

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
        "subject": "Updated title",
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

**Note**: On update success, the full updated Issue is returned in the same structure as create success. Standard Redmine's `PUT /issues/:id.json` returns 204 No Content, so this is an intentional divergence to save the client from re-fetching the updated state.

### Response Properties

| Property | Type | Description |
|----------|------|-------------|
| `index` | int | Position in the request's operations array |
| `op` | string | `"create"` or `"update"` |
| `success` | bool | True on success, false on failure |
| `issue` | object | Present on success only. The created/updated issue (same fields as `GET /issues/:id.json`). Also returned on update success in the same structure |
| `errors` | string[] | Present on failure only. Array of error messages |

## Transaction Boundary

**Partial success** (default): Each operation runs in its own transaction. When one fails, the others are still committed.

Same behavior as Redmine's standard `bulk_update`.

**All-or-nothing**: When the request has `"atomic": true`, all rows are created in a single transaction, and if any row cannot be created, none are created (create only). See "All-or-nothing (atomic)" below.

## All-or-nothing (atomic)

A request with `"atomic": true` works as follows:

- All rows are created in order inside one transaction (with a savepoint per row)
- It does not stop at the first failure: every row is checked, and if any row cannot be created, everything is rolled back. A rolled-back request still returns 200, with a `reason` for each row
- Only `op: "create"` is accepted (update returns 422). Up to 100 rows per request
- A row can use another row of the same request as its parent (`parent_key`)
- Resending with the same `request_id` never creates the issues twice (the committed result is returned)

As in the normal path, attachments and time entries are not accepted. Rows may target different projects.

### Request

```json
{
  "atomic": true,
  "request_id": "6f1c2a0e9b7d4c58a3e2f1d0c9b8a7e6",
  "operations": [
    { "op": "create", "key": "r1", "issue": { "project_id": 1, "tracker_id": 2, "subject": "Parent", "parent_issue_id": 123 } },
    { "op": "create", "key": "r2", "parent_key": "r1", "issue": { "project_id": 1, "tracker_id": 2, "subject": "Child" } }
  ]
}
```

| Property | Type | Required | Description |
|----------|------|----------|-------------|
| `atomic` | bool | Yes | `true` makes the request all-or-nothing. JSON accepts `true`, `1`, `"true"` and `"1"` (`true` or `1` in XML). Any other value (such as `"TRUE"` or `"yes"`), or omitting it, uses the normal path (Partial success) |
| `request_id` | string | Yes | Request id. 1 to 64 characters of letters, digits, `_` and `-` (send it as a string). The client creates one per request (e.g., a UUID). Case-sensitive (`ABC` and `abc` are different requests, on every database). Scoped per user (another user's request with the same id is a separate request) |
| `operations[].op` | string | Yes | `"create"` only |
| `operations[].key` | string | Yes | Row identifier. Up to 64 characters, unique within the request. Echoed in the response row |
| `operations[].parent_key` | string | | `key` of the parent row in the same request. The parent row must come before the child row. The created parent's id is applied as `parent_issue_id` |
| `operations[].issue` | object | Yes | Same Issue attributes as the normal path (`notes` and `assigned_to_id: "me"` work the same) |

- A top-level parent (an existing issue) is still given with `issue.parent_issue_id`. A row cannot have both `parent_key` and `issue.parent_issue_id` (422)
- A request without `atomic` (or with a value other than the ones above) that contains `key`, `parent_key` or `request_id` returns 422 (so the normal path does not silently drop them)
- A JSON request may also be wrapped in `bulk_write` (`{ "bulk_write": { "atomic": true, ... } }`)

XML needs a single root element, so wrap the request in `<bulk_write>`.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<bulk_write>
  <atomic>true</atomic>
  <request_id>6f1c2a0e9b7d4c58a3e2f1d0c9b8a7e6</request_id>
  <operations type="array">
    <operation>
      <op>create</op>
      <key>r1</key>
      <issue><project_id>1</project_id><subject>Parent</subject></issue>
    </operation>
    <operation>
      <op>create</op>
      <key>r2</key>
      <parent_key>r1</parent_key>
      <issue><project_id>1</project_id><subject>Child</subject></issue>
    </operation>
  </operations>
</bulk_write>
```

### Response (200)

200 is returned both when the request is committed and when it is rolled back. Use `committed` to tell them apart.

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

| Property | Type | Description |
|----------|------|-------------|
| `request_id` | string | The request's `request_id` |
| `committed` | bool | True when all rows were created and committed. False when everything was rolled back (no issue was created) |
| `replayed` | bool | True when the previously committed result for the same `request_id` is returned |
| `results[].index` | int | Position in the request's operations array |
| `results[].op` | string | `"create"` |
| `results[].key` | string | The request's `key` |
| `results[].success` | bool | True for created rows |
| `results[].issue` | object | Created rows only. Same content as the normal path (re-read after commit) |
| `results[].reason` | string | Failed rows only. See the table below |
| `results[].errors` | string[] | Failed rows only. Present on every failed row |
| `results[].mismatches` | string[] | Rows with `reason: "invalid"` only. Fields that were saved with a different value than the one sent (request key names: `tracker_id`, `status_id`, `parent_issue_id`) |
| `results[].ignored_fields` | string[] | Rows with `reason: "invalid"` only. Standard fields that were sent but the user cannot set (e.g., `is_private` without the permission, `parent_issue_id` without "Manage subtasks") |
| `results[].ignored_custom_field_ids` | int[] | Rows with `reason: "invalid"` only. Ids of custom fields that were sent but the user cannot set (not available for the project/tracker, read-only by workflow, etc.) |

`mismatches`, `ignored_fields` and `ignored_custom_field_ids` are returned separately from the `errors` messages so the client can build its own messages. On `invalid` rows all three are always returned, even when empty.

**`reason` values**

| `reason` | Meaning | `errors` |
|----------|---------|----------|
| `invalid` | The row could not be created (no project, no permission, Redmine validation error, a field that cannot be set, a value saved differently than sent, an exception from the before-save hook, the before-save hook rolled the row back) | The row's reason (same messages as the normal path, or the messages below) |
| `parent_failed` | Not created because the `parent_key` parent row could not be created | `Not created because the parent row failed: <parent_key>` |
| `rolled_back` | The row could be created but was rolled back because another row failed | `Rolled back because another row failed` |
| `missing` | On a resend with the same `request_id` or a result lookup, the created issue had been deleted or is no longer visible. It can also appear in the first response, when the issue is gone on the re-read right after the commit (for example, deleted by a plugin hook after saving) | `The created issue was deleted or is not visible` |

`invalid` messages specific to all-or-nothing requests:

| Condition | Message |
|-----------|---------|
| A standard field cannot be set | `Cannot set these fields: is_private, parent_issue_id` |
| A custom field cannot be set | `Cannot set these custom fields: 5, 7` |
| A value was saved differently than sent | `tracker_id was saved as 1, not 2` |
| The before-save hook rolled the row back (`ActiveRecord::Rollback`) | `The row was rolled back before it was saved` |
| An exception from the before-save hook (including database errors) | `<exception class>: <exception message>` (e.g., `ActiveRecord::StatementInvalid: ...`) |

- Redmine silently drops fields the user cannot set, and silently replaces an unusable tracker or status with the default. In all-or-nothing requests these are treated as row errors (`invalid`) and everything is rolled back
- **Values not counted**: blank or default values (`null`, `""`, `false`, `"false"`, empty arrays) are not counted as fields that cannot be set (sending `is_private: false` or an empty `start_date` every time is not an error). Keys that are not among the fields a user can send in Redmine (safe attributes; a field no role can set is not one of them), such as `updated_on` and `created_on`, are not counted either (silently dropped)
- The fields compared with the saved value (`mismatches`) are `tracker_id`, `status_id` and `parent_issue_id`. `tracker_id` and `status_id` are not checked for whether they can be set; their values are compared instead. Fields that were not sent are not compared
- `project_id` is not compared. The project is decided when the row is built; a project that does not exist or where the user cannot add issues makes the row `invalid` (`project not found or not visible`, `forbidden: add_issues permission required`)
- When a parent row was saved but became `invalid` only because of `mismatches`, its child rows are still created and checked (they come back as `rolled_back` etc.). Only when the parent row could not be saved does the child become `parent_failed`

The XML response is wrapped in `<bulk_write>`. Arrays are elements with `type="array"`, and their child elements are `results` → `<result>`, `errors` → `<error>`, `mismatches` / `ignored_fields` → `<field>`, `ignored_custom_field_ids` → `<id>`.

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

### Request errors (422)

The following reject the entire request without creating any row. Returns status 422 with `{ "errors": ["<msg>"] }` (the first error found). Rejected requests are not remembered, so you may fix the request and send it with the same `request_id`.

| Condition | Message |
|-----------|---------|
| `operations` is not an array / is empty (same as the normal path) | `operations must be an array` / `operations must not be empty` |
| `request_id` is missing, not a string, malformed, or 65+ characters | `request_id must be 1 to 64 characters of letters, digits, '_' or '-'` |
| 101 or more rows | `operations can have at most 100 items` |
| `op` is not `create` | `operations[<i>]: atomic requests accept only the create op` |
| `key` is missing or empty | `operations[<i>]: key is required` |
| `key` is 65+ characters | `operations[<i>]: key must be at most 64 characters` |
| `key` duplicates an earlier row | `operations[<i>]: key is duplicated: <key>` |
| `issue` is not an object | `operations[<i>]: issue must be an object` |
| Both `parent_key` and `issue.parent_issue_id` | `operations[<i>]: parent_key and issue.parent_issue_id cannot be used together` |
| `parent_key` does not match an earlier row's `key` (including a parent placed later) | `operations[<i>]: parent_key must refer to an earlier row: <parent_key>` |
| `key`, `parent_key` or `request_id` without `atomic` | `key, parent_key and request_id need "atomic": true` |

`<i>` is the position in the operations array (from 0).

### Being processed (409)

When a request with the same `request_id` from the same user is still being processed, the later request waits for the earlier one to finish.

- If the earlier request commits, its result is returned with `replayed: true`. If the earlier request is rolled back, the later request is processed as is
- The wait is limited to 60 seconds (PostgreSQL, MySQL). Beyond that, 409 is returned with `{ "errors": ["request is being processed"] }`. For the SQLite wait, and for SQLite returning 409 even for a different request, see "Database-specific limitations" below

**A 409 means the result is unknown** (the earlier request may still commit or roll back). Do not treat it as a failure; wait a little and **resend with the same `request_id` and the same body**. Resending with a new `request_id` may create the issues twice.

### Temporary database error (503)

When everything was rolled back because of a database failure unrelated to the rows (deadlock, lock wait timeout, a connection error or a dropped connection, failing to take the database-wide lock that MySQL uses on Redmine 5.1 or later when putting an issue into a parent-child tree, etc.), 503 is returned with `{ "errors": ["request was rolled back by a temporary database error; send it again with the same request_id"] }`. No issue was created. **You may resend with the same `request_id`.**

### Resending with the same `request_id`

When no response was received (409, 503, 500, a timeout, a dropped connection, etc.), resend with the same `request_id` and the same body.

- If the earlier request was committed, nothing is created again and its result is returned with `replayed: true` and `committed: true`. Issues are re-read with their current content. Rows whose issue has since been deleted or is no longer visible come back as `success: false`, `reason: "missing"`
- The body of a second request with the same `request_id` is not compared. Even with a different body, the earlier result is returned. Create a new `request_id` for each request
- Rolled-back requests and requests rejected with 422 are not remembered. Sending the same `request_id` again processes it as a new request

### Retention

A committed result (each row's `key` and the created issue id) is kept for **at least 24 hours** from when the request was received. Expired results are deleted when an all-or-nothing request arrives.

Sending the same `request_id` after the retention period processes it as a new request and **creates the issues twice**. Keep the time you sent the request, and for requests older than 24 hours, do not resend; check whether the issues were created by other means (e.g., the issue list).

### Result lookup

`GET /bulk_write_requests/:request_id.json` (`.xml`) returns your own committed result in the same shape as the response above (`replayed: true`). Authentication is required (401 without it).

All of the following return 404 and cannot be told apart:

- No request with that `request_id` has arrived
- The request was rolled back
- The request is still being processed
- The result has expired
- The `request_id` belongs to another user

**To find out whether the issues were created, POST again with the same `request_id` and the same body** (if it is being processed, the POST waits and returns the answer; if it never arrived, it is created then). Use GET only as an aid.

### Hooks and notifications

- `controller_issues_new_before_save` is called for each row right before it is saved (same as the normal path). It cannot be undone even if the row is rolled back
- `controller_issues_new_after_save` is called **after commit**, for all rows in order. It is not called when everything is rolled back. Exceptions from this hook are logged and do not affect the response
- Redmine sends the issue-added notification emails after commit. None are sent when everything is rolled back
- The returned `issue` is re-read after commit and the hooks

### Database-specific limitations

- A single transaction stays open until all rows are created and committed (100 rows can take tens of seconds). During that time the rows of the parent issue's tree are locked, and other users who move issues within the same tree or add children to it have to wait
- **When two users create issues under the same parent at the same time**, the later one waits for the earlier one to commit. If the database lock wait limit is exceeded (MySQL `innodb_lock_wait_timeout`, 50 seconds by default, etc.), the later request is rolled back with 503. Resending creates the issues
- The 409 wait limit (60 seconds) applies only to waiting for a request with the same `request_id`. Lock waits while creating issues use the database defaults
- **MySQL** (Redmine 5.1 and later): every time an issue is placed in the parent/child tree, a database-wide lock is taken, and the tree row locks are held until commit. While an all-or-nothing request runs, creating subtasks may have to wait across the whole site
- **SQLite**: there is a single write lock for the whole database, so all other writes wait while a request runs. The wait for a request with the same `request_id` follows the `timeout` in `database.yml` instead of 60 seconds. If another request or any other write holds the write lock beyond `timeout`, 409 is returned as well (even for a different `request_id`). As with any 409, wait a little and resend with the same `request_id`
- Issue ids of rolled-back issues may be skipped, depending on the database

## Errors

### Request-level errors (422)

The following reject the entire request. Returns status 422 with `{ "errors": ["<msg>"] }`.

| Condition | Message |
|-----------|---------|
| `operations` is not an array | `operations must be an array` |
| `operations` is empty | `operations must not be empty` |
| `key`, `parent_key` or `request_id` without `atomic` | `key, parent_key and request_id need "atomic": true` |

The 422, 409 and 503 responses specific to all-or-nothing (`"atomic": true`) requests are described in the sections of "All-or-nothing (atomic)" above.

### Authentication errors (401)

- Missing / invalid `X-Redmine-API-Key` or Basic auth returns the standard Redmine 401 (via `before_action :require_login`). The same applies to `GET /bulk_write_requests/:request_id`.

### Per-operation errors (in response `errors`)

| Condition | Example message |
|-----------|-----------------|
| Unknown `op` | `unknown op: "delete"` |
| create: missing/invalid `project_id` | `project not found or not visible` |
| create: no `add_issues` permission | `forbidden: add_issues permission required` |
| create: no allowed tracker | `no tracker allowed for new issue in project` |
| create: no default status | `no default issue status` |
| update: missing `id` | `id is required for update` |
| update: Issue not found / not visible | `issue 12345 not found or not visible` |
| update: no `edit_issues` permission | `forbidden: edit_issues permission required for issue 12345` |
| update: stale object (concurrent edit) | `stale object: issue 12345 was modified by another user` |
| Validation error | Issue's `errors.full_messages` (e.g., `Subject cannot be blank`) |

## Performance

Measured: **~0.8 seconds** to create 14 issues via bulk_write (vs ~90 seconds with sequential API calls).

## Client Usage (redmine-net-api)

Redmine Studio calls this via `RedmineManager.BulkWrite(operations)`. See the redmine-net-api documentation for details.
