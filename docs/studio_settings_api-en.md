# Studio Settings API

API to manage general settings for Redmine Studio.

## Endpoints

| Endpoint | Description |
|----------|-------------|
| `GET /studio_settings.json` | Get settings list |
| `GET /studio_settings/:id.json` | Get setting details |
| `POST /studio_settings.json` | Create setting |
| `POST /studio_settings/versions.json` | Get versions only, in bulk |
| `PUT /studio_settings/:id.json` | Update setting |
| `DELETE /studio_settings/:id.json` | Delete setting |
| `GET /studio_settings/:id/users.json` | Get user assignments |
| `PUT /studio_settings/:id/users.json` | Replace user assignments |
| `POST /studio_settings/:id/users/:user_id.json` | Add user assignment |
| `DELETE /studio_settings/:id/users/:user_id.json` | Remove user assignment |
| `GET /users/:id/studio_settings.json` | Get user's settings |
| `GET /studio_settings/:id/histories.json` | Get history list |
| `GET /studio_settings/:id/histories/:version.json` | Get history details |
| `DELETE /studio_settings/:id/histories/:version.json` | Delete history |
| `POST /studio_settings/:id/restore.json` | Restore from history |

## Response Format

The API supports both JSON and XML.

| Extension | Content-Type |
|-----------|--------------|
| `.json` | application/json |
| `.xml` | application/xml |

Example:
```
GET /studio_settings.json   → Returns JSON format
GET /studio_settings.xml    → Returns XML format
```

---

## Access Control (Visibility)

Visibility is determined by `scope_type`. Login is required for all endpoints. `scope_type` must be one of `global`, `project`, or `user` (any other value returns 422; the match is case-sensitive).

| scope_type | Users who can read | Users who can write (update/delete/assignments/history operations) |
|-----------|--------------------|--------------------------------------------------------------------|
| `global` | All logged-in users | All logged-in users |
| `project` | Members of that project, and users in the readable scope (see "Readable scope" below) | Members of that project (the readable scope is not considered) |
| `user` | Users who can see the owner (including the owner) | The owner (the user in `scope_id`) |
| (admin) | All settings (any scope) | All settings (any scope) |

- A "member" is a user registered as a member of the project (with any role). A user who can only see a public project through the Non member role is not a member.
- `GET /studio_settings` (list) returns only visible settings (`project`-scoped settings are excluded for users who are neither members nor in the readable scope). `user`-scoped settings are visible only to users who can see the owner (following the "Users visibility" of Redmine roles); settings of owners the requester cannot see are not listed (and showing one returns 403). Users who can see the owner can read them in bulk through the list. Settings of locked or not-yet-activated owners can be read only by admins (Redmine shows only active users). Do not put values in a `user`-scoped payload that others must not see (passwords, tokens, etc.).
- Accessing an individual setting, its history, or its user assignments (show/create/update/delete/restore) that the user cannot read or write returns **403 Forbidden**.
- A `project`-scoped setting can only be created by a member of that project (or an admin); users who are only in the readable scope cannot create one. Only an admin can change the scope of a setting on update (`scope_type`, and `scope_id` for a `project`-scoped setting); others get 403, because the contents of earlier versions would become visible to the new scope. To change the scope, create the setting again in the new scope. `scope_id` must be the ID of an existing project (a missing or unknown ID returns 422 for an admin and 403 for others). `global` settings can be created by any logged-in user. For the `user` scope, see "Personal settings (user scope)" below.
- `GET /users/:id/studio_settings` is allowed only when `:id` is the requester themselves or an admin (otherwise 403).
- Only active users that the assigner can see (following the "Users visibility" of Redmine roles) can be assigned; groups, the anonymous user, locked users and registered (not yet activated) users cannot. An admin can assign any active user. A user the assigner cannot see is refused with the same 422 as a user that does not exist. A `project`-scoped setting can only be assigned to users who can read it (members of that project and users in its readable scope; otherwise 422; admins can open any setting, so they can be assigned even if they are not members).
- `editable` in responses tells whether the requester can write the setting (update, delete, assignments, history operations). It is included in the show, list, create, update and restore responses and in the 409 body (not in histories).
- User fields in responses (`user` and `assigned_by` of assignments, `created_by`, `updated_by` and `deleted_by` of settings, and `changed_by` of histories) contain only `id` when the viewer cannot see that user; `name` is omitted. This applies to all setting, history and assignment responses and lists, `include=assignments`, and `GET /users/:id/studio_settings`. Admins get the names of all users.

### Personal settings (user scope)

A setting each user owns one of per `schema_type`. `scope_id` is the owner's user ID.

| Operation | Behavior |
|-----------|----------|
| Create | If `scope_id` is omitted, the setting belongs to the requester. Only an admin can create one for another user (otherwise 403). The owner must be an existing user (otherwise 422). If a setting with the same owner and `schema_type` already exists, nothing is created and **409 Conflict** returns the existing setting |
| Update | `expected_version` is required (see "Version" below). `scope_type` cannot be changed to or from `user` (422). `scope_id` and `schema_type` are ignored if sent (but a value of the wrong shape returns 422) |
| Delete | Always a hard delete (regardless of `force`). The same `schema_type` can be created again afterwards |
| History | Not recorded (the history list is always empty) |
| User assignments | Not assignable. Replace/add return 422 |
| Owner deletion | When the user is deleted in Redmine, that user's personal settings are hard-deleted too |

### Readable scope (project scope)

For a `project`-scoped setting, `readable_scope` widens who can read it beyond the members of its project (`scope_id`). Only the members of that project (and admins) can write it, as before; users who are only in the readable scope can read it but not write it (403).

| readable_scope | Who can read (in addition to the members of the project and admins) |
|----------------|---------------------------------------------------------------------|
| `members` (default) | Nobody else (same as before) |
| `projects` | Members of any of the projects selected in `readable_project_ids` |
| `all` | All logged-in users |

- Only `project`-scoped settings can have a value other than `members`. `global` and `user` settings stay `members` (any other value returns 422), and who can read or write them does not change from the table above
- `projects` with no selected project is the same as `members` (nobody is added)
- Users in the readable scope can read the setting itself, the list, its histories and its assignment list. Such settings are also returned by `ids` of `POST /studio_settings/versions` and by `GET /users/:id/studio_settings`, and such users can be assigned to the setting
- Changing the readable scope is an update (`version` increases by 1 and one history entry is added). Users who can write the setting (members of its project) can widen it
- When a project is deleted in Redmine, it is also removed from `readable_project_ids` of other settings (`readable_scope` is not rewritten; with no project left, it is the same as `members`)
- `readable_projects` in responses contains only the projects that the reader can see (a project the reader cannot see is not returned, neither its ID nor its name, even if it is selected)
- When the reader cannot see the scope project (for example, a user in the readable scope reads a setting of a private project), `scope_id` in setting and history responses is `null` (`scope_type` stays `project`). This applies to a single setting, the list, the create and update responses, and a single history and the history list. Administrators always get the ID
- When writing, projects that the writer cannot see are kept in the list even if they are not sent (see "Writing the readable scope" below)

**Writing the readable scope** (inside `studio_setting` of `POST` / `PUT /studio_settings`):

| Field | Description |
|-------|-------------|
| `readable_scope` | One of `members`, `projects`, `all` (case-sensitive; a non-string returns 422). Unchanged when omitted (`members` on create) |
| `readable_project_ids` | Array of project IDs (a comma-separated string such as `"3,5"` is also accepted). Can be sent only when `readable_scope` is `projects`. Unchanged when omitted (or `null`) |

- Duplicates in `readable_project_ids` are merged. The setting's own project (`scope_id`) is removed from the list, because its members can read the setting anyway. Elements that cannot be read as non-negative integers are ignored
- Up to 100 projects at a time (counted after merging duplicates. The setting's own project counts too, because it is counted before it is removed. 101 or more returns 422)
- The list is replaced by the sent list, but **projects that the writer cannot see are kept even if they are not sent** (so that one user's save does not remove projects that someone else selected and this user cannot see)
- Every sent project is checked against what the writer can see. Sending a project that does not exist or that the writer cannot see returns 422 (with the same message as a missing project). This is the same even if the project is already in the current list (otherwise the answer would tell whether a project the writer cannot see is selected). The list is not changed
- Changing `readable_scope` to something other than `projects` empties the list (including projects the writer cannot see). Changing it back to `projects` later does not bring the old list back
- When an admin moves the setting to another project (`scope_id`), the new project is removed from the list
- Restoring (`POST /studio_settings/:id/restore`) does not restore the readable scope (the current one is kept)

**Limitations:**

- A user who can write the setting cannot see or remove a selected project that they cannot see (admins can see and remove all). Sending such a project returns 422 even if it is selected
- Users in the readable scope can read not only the current version but also earlier versions (histories). Use it only for settings whose earlier contents may also be read by them

**Sending to older plugins:** A plugin version without the readable scope **silently ignores** `readable_scope` and `readable_project_ids` (no error; the setting keeps being read as `members`). A client should check the plugin version (`GET /plugins/:id.json`) and send them only to a version that supports them. A supporting version always includes `readable_scope` in setting responses.

### Version

Every setting has a `version`. It is 1 on creation and increases by 1 on every successful write (update, soft delete, restore), even when the content does not change. It is a different value from a history entry's `version` (the history sequence number).

If `PUT /studio_settings/:id` includes `expected_version` inside `studio_setting`, it is compared with the current `version`; if they differ, nothing is written and **409 Conflict** returns the current setting. `expected_version` is required for the `user` scope and optional for the other scopes (when omitted, the write happens without the check).

---

## Settings

### GET /studio_settings

Get a list of settings.

Query parameters:

| Parameter | Description |
|-----------|-------------|
| `ids` | Filter by IDs (comma-separated, e.g. `ids=1,2,3`) |
| `schema_type` | Filter by schema type |
| `scope_type` | Filter by scope type |
| `scope_id` | Filter by scope ID. For the ID of a project the reader cannot see, no `project`-scoped setting is returned (so that the IDs returned as `null` cannot be found by filtering; admins excepted) |
| `usable_in_project_id` | Project ID. Only settings usable in that project (see below) |
| `include_deleted` | Set to `1` to include soft-deleted settings |
| `include` | Set to `payload` to include payload field, `assignments` to include assignments, `readable_projects` to include the projects of the readable scope (comma-separated for multiple) |
| `offset` | Starting position |
| `limit` | Number of items (default: 25, max: 100) |

Response:

```json
{
  "studio_settings": [
    {
      "id": 1,
      "name": "Setting 1",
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

**Note:** `created_by`, `updated_by`, and `deleted_by` are nullable nested objects. When nil, the property is omitted entirely.

**`usable_in_project_id=N`:** Narrows the readable settings to those usable in project N. Can be combined with the other filters.

- Included: `global` settings, settings whose project is N, settings with `readable_scope` `all`, and settings with `projects` that select N (`user`-scoped settings are not included)
- If N does not exist or the reader cannot see it, the result is empty (not even `global` settings are returned)
- An N that is not a non-negative integer returns 422 (`usable_in_project_id must be an integer`). An empty value is the same as no filter
- `creatable` (whether the reader can create issues in N: `true` when the reader has the permission to add issues (`add_issues`) and at least one tracker allows it. This is the same condition under which some tracker has `creatable: true` in the new issue fields API. `false` when N cannot be seen or the project is closed) is added outside the list. In XML it is an attribute of the array element, such as `<studio_settings type="array" ... creatable="true">`
- With `nometa` (the `nometa=1` query or the `X-Redmine-Nometa` header), `creatable` is not returned, like `total_count` and the others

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

Get setting details. Always includes payload.

Query parameters:

| Parameter | Description |
|-----------|-------------|
| `include` | Set to `assignments` to include assignments, `readable_projects` to include the projects of the readable scope (comma-separated for multiple) |

Response:

```json
{
  "studio_setting": {
    "id": 1,
    "name": "Setting 1",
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

| Field | Description |
|-------|-------------|
| `readable_scope` | The readable scope (`members`, `projects`, `all`). Always returned |
| `editable` | Whether the requester can write this setting. Always returned |
| `readable_projects` | Returned only with `include=readable_projects`. Array of `{id, name}` of the selected projects that the reader can see (in ID order). Empty when `readable_scope` is not `projects` |

With `include=readable_projects` (in XML: `<readable_projects type="array"><project id="3" name="Development"/></readable_projects>`):

```json
{
  "studio_setting": {
    "id": 1,
    "scope_type": "project",
    "scope_id": 2,
    "readable_scope": "projects",
    "readable_projects": [{ "id": 3, "name": "Development" }],
    "editable": true
  }
}
```

With `include=assignments`:

```json
{
  "studio_setting": {
    "id": 1,
    "name": "Setting 1",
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

Create a setting.

Request:

```json
{
  "studio_setting": {
    "name": "New Setting",
    "schema_type": "review",
    "scope_type": "global",
    "schema_version": 0,
    "payload": "{\"key\":\"value\"}"
  }
}
```

Creating with a readable scope (`project` scope only; see "Writing the readable scope" above for the fields):

```json
{
  "studio_setting": {
    "name": "Shared Setting",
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

In XML, add `type="array"`, as in `<readable_project_ids type="array"><id>3</id><id>5</id></readable_project_ids>` (422 without it).

Response (201 Created):

```json
{
  "studio_setting": {
    "id": 1,
    "name": "New Setting",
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

Create and update also return `readable_projects` when `?include=readable_projects` is added.

For the `user` scope, if a setting with the same owner and `schema_type` already exists, 409 Conflict is returned. The body is the existing setting (same shape as `GET /studio_settings/:id`, including payload).

---

### PUT /studio_settings/:id

Update a setting.

Request:

```json
{
  "studio_setting": {
    "name": "Updated Setting Name",
    "payload": "{\"updated\":true}",
    "expected_version": 3
  }
}
```

| Parameter | Required | Description |
|-----------|----------|-------------|
| `expected_version` | Yes for the `user` scope | The `version` last read. Put it inside `studio_setting` (a value outside it is ignored). A non-integer value returns 422 |

- Only an admin can change the scope (`scope_type`, and `scope_id` for a `project`-scoped setting); others get 403. Sending the current values does not count as a change (a client may send back the whole setting it read)
- If `expected_version` differs from the current `version`, 409 Conflict is returned. The body is the current setting (same shape as `GET /studio_settings/:id`, including payload). The client should reapply its change on top of that content and resend with that `version`
- The 409 body has a different shape from other errors (`{ "errors": [...] }`). If an intermediate server (such as a proxy) replaces the body with something unreadable, read the setting again with `GET /studio_settings/:id`
- The 409 body also includes `readable_scope` and `editable` (and `readable_projects` when `?include=readable_projects` is added). When reapplying a change, check the current readable scope too
- The readable scope (`readable_scope`, `readable_project_ids`) does not change when omitted. Only members of the setting's project and admins can write it (users who are only in the readable scope get 403)

Response:

```json
{
  "studio_setting": {
    "id": 1,
    "name": "Updated Setting Name",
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

Delete a setting.

Query parameters:

| Parameter | Description |
|-----------|-------------|
| `force` | Set to `1` for hard delete (default is soft delete) |

`user`-scoped settings are always hard-deleted, regardless of `force`.

Only admins can hard-delete a `project`-scoped setting with `force=1` (members get 403, because a hard delete removes the histories too and cannot be undone). Members can still soft-delete it. `force=1` on a `global` setting works as before for anyone who can write it.

Settings are also hard-deleted (including soft-deleted ones) without calling this API in the following cases:

- When a user is deleted in Redmine: that user's `user`-scoped settings
- When a project is deleted in Redmine: that project's `project`-scoped settings (including those of subprojects deleted along with it). The project is also removed from the readable scope of other settings (those settings are not deleted)

Response: 204 No Content

---

### POST /studio_settings/versions

Returns only the `version` of the requester's own personal settings (`own`) and of the settings specified by ID (`ids`), in one call. No payload is returned. Use it to re-read only the changed settings with `GET /studio_settings/:id`.

Request:

```json
{
  "own": ["work_settings"],
  "ids": [12, 34]
}
```

| Parameter | Description |
|-----------|-------------|
| `own` | Array of `schema_type`. Returns the requester's own `user`-scoped settings that are not deleted |
| `ids` | Array of setting IDs (integers). Returns the settings that the requester can read and that are not deleted (any scope) |

- Send `own` and `ids` as arrays. Either one alone is fine. Empty arrays return 200 (an empty result)
- If neither `own` nor `ids` is present, either one is not an array, or `ids` contains a non-integer value, 422 is returned
- A requested item that is not returned can be read as "does not exist (deleted or not readable)"
- The request may be wrapped in `studio_setting_versions` (`{ "studio_setting_versions": { "own": [...], "ids": [...] } }`). XML needs a single outermost element, so wrap it, and add `type="array"` to the arrays (422 without it)

```xml
<studio_setting_versions>
  <own type="array"><schema_type>work_settings</schema_type></own>
  <ids type="array"><id>12</id><id>34</id></ids>
</studio_setting_versions>
```

Response:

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

## User Assignments

### GET /studio_settings/:id/users

Get a list of users assigned to the setting.

Query parameters:

| Parameter | Description |
|-----------|-------------|
| `offset` | Starting position |
| `limit` | Number of items (default: 25, max: 100) |

Response:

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

Replace user assignments (deletes the assignments of users not in `user_ids` and creates assignments for new users). Users in `user_ids` who are already assigned are kept as they are, without checking again whether they can be assigned, so the current list (including users who have since been locked, for example) can be sent back as is. The `id`, `assigned_on` and `assigned_by` of kept assignments do not change. If any new user cannot be assigned, nothing changes and 422 is returned (only the reason for the first refused user is returned). `user`-scoped settings cannot be assigned (422). If the write collides with another request that arrived at the same time, the assignments are read again and the replacement is retried once. If it still collides, nothing changes and 409 (body `{ "errors": [...] }`) is returned; send the request again.

Request:

```json
{
  "user_ids": [1, 2, 3]
}
```

Response:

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

Add a user to the assignment (201). If the user is already assigned, nothing changes and the existing assignment is returned (200; also when the same request arrives at almost the same time, the assignment written first is returned with 200). A user who cannot be assigned (not visible, not existing, not active, or unable to read a `project`-scoped setting) returns 422. `user`-scoped settings cannot be assigned (422).

Response (201 Created):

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

Remove a user from the assignment.

Response: 204 No Content

---

## User's Settings

### GET /users/:id/studio_settings

Get a list of settings assigned to the specified user. Soft-deleted settings and settings the user cannot read (for example, after leaving the project or after the setting's scope or readable scope changed) are excluded.

Query parameters:

| Parameter | Description |
|-----------|-------------|
| `offset` | Starting position |
| `limit` | Number of items (default: 25, max: 100) |

Response:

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

## History

Manage setting change history. History is automatically created when a setting is created, updated, or deleted (`user`-scoped settings do not record history). A history entry's `version` is the history sequence number, a different value from the setting's `version`.

### change_type Values

| change_type | Description |
|-------------|-------------|
| `create` | New creation |
| `update` | Update |
| `delete` | Soft delete |
| `undelete` | Restore from soft delete |
| `restore` | Restore from history |

---

### GET /studio_settings/:id/histories

Get history list for a setting. Sorted by newest first (version DESC).

Query parameters:

| Parameter | Description |
|-----------|-------------|
| `include` | Set to `payload` to include payload field, `readable_projects` to include the projects of the readable scope (comma-separated for multiple) |
| `offset` | Starting position |
| `limit` | Number of items (default: 25, max: 100) |

Response:

```json
{
  "studio_setting_histories": [
    {
      "id": 3,
      "studio_setting_id": 1,
      "version": 3,
      "name": "Setting Name",
      "schema_type": "review",
      "scope_type": "global",
      "scope_id": null,
      "readable_scope": "members",
      "schema_version": 1,
      "change_type": "update",
      "restored_from_version": null,
      "comment": "Added items",
      "is_current": true,
      "changed_on": "2026-03-04T10:00:00Z",
      "changed_by": { "id": 1, "name": "Admin" }
    },
    {
      "id": 2,
      "studio_setting_id": 1,
      "version": 2,
      "name": "Setting Name",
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

When `include=payload` is specified, a `payload` field is added to each history entry.

- `readable_scope` and `readable_projects` are a copy of the readable scope at the time the version was written (not the current value of the setting). Versions written before the readable scope existed show `members`
- `readable_projects` is returned only with `include=readable_projects`. It contains only the projects the reader can see now; deleted projects are not returned
- Histories do not include `editable`

---

### GET /studio_settings/:id/histories/:version

Get history details for the specified version. Always includes payload. Add `include=readable_projects` to include the projects of the readable scope (same as the list).

Response:

```json
{
  "studio_setting_history": {
    "id": 1,
    "studio_setting_id": 1,
    "version": 1,
    "name": "Setting Name",
    "schema_type": "review",
    "scope_type": "global",
    "scope_id": null,
    "readable_scope": "members",
    "schema_version": 0,
    "payload": "{\"key\":\"value\"}",
    "change_type": "create",
    "restored_from_version": null,
    "comment": "Initial creation",
    "is_current": false,
    "changed_on": "2026-03-01T10:00:00Z",
    "changed_by": { "id": 1, "name": "Admin" }
  }
}
```

---

### DELETE /studio_settings/:id/histories/:version

Delete the specified version of history (hard delete).

**Restrictions:**
- Cannot delete history with `is_current = true` (current history)
- Cannot delete history of a soft-deleted setting (to keep the versions that can be restored; 422)

Response: 204 No Content

Error response (when trying to delete current history):

```json
{ "errors": ["Cannot delete the current version"] }
```

Error response (when trying to delete history of a soft-deleted setting):

```json
{ "errors": ["Cannot delete a version of a deleted setting"] }
```

---

### POST /studio_settings/:id/restore

Restore setting from the specified history version.

**What gets restored:**
- `payload` and `schema_version` are restored
- `name` retains its current value (not restored)
- The readable scope (`readable_scope`, `readable_project_ids`) retains its current value (not restored). The history entry created by the restore records the current readable scope

**change_type determination:**
- If setting is soft-deleted: `undelete`
- Otherwise: `restore`

Request:

```json
{
  "version": 1,
  "comment": "Restore to v1"
}
```

| Parameter | Required | Description |
|-----------|----------|-------------|
| `version` | Yes | Version number to restore from |
| `comment` | No | Change comment |

Response:

```json
{
  "studio_setting": {
    "id": 1,
    "name": "Setting Name",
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

Add `?include=readable_projects` to include `readable_projects` in the response.

Error response (when trying to restore to current version):

```json
{ "errors": ["Cannot restore to the current version"] }
```

---

## Error Responses

### 403 Forbidden

Returned when accessing a setting in a scope the user is not allowed to access. A 403 is returned when:

- A user who is neither a member of the project nor in the readable scope accesses (show/create/update/delete/restore/user-assignment) a `project`-scoped setting
- A user who is only in the readable scope (not a member of the project) tries to create/update/delete/restore, delete a history entry of, or add/replace/remove user assignments of a `project`-scoped setting (reading is allowed)
- A non-admin tries to hard-delete a `project`-scoped setting with `force=1`
- A non-admin tries to change the scope of a setting on update (changing `scope_type`, or moving a `project`-scoped setting to another project)
- Someone other than the owner who is not an admin updates/deletes/restores/assigns users to a `user`-scoped setting, or tries to create one for another user
- `GET /users/:id/studio_settings` is requested by someone other than the user themselves and who is not an admin

### 404 Not Found

Returns standard HTTP 404 status (no response body).

Returns 404 in the following cases:
- Specified setting does not exist
- Specified user does not exist
- Specified assignment does not exist
- Specified history version does not exist

### 409 Conflict

The body is not `{ "errors": [...] }` but the current setting (same shape as `GET /studio_settings/:id`, including payload, `readable_scope` and `editable`, plus `readable_projects` when `?include=readable_projects` is added). Returned when:

- `POST /studio_settings` and a `user`-scoped setting with the same owner and `schema_type` already exists
- `PUT /studio_settings/:id` and `expected_version` differs from the current `version`

However, the 409 of `PUT /studio_settings/:id/users` (the write collided with another request; nothing changed, so send it again) has the same `{ "errors": [...] }` shape as other errors.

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

Related to the shape and length of the sent values (create, update, delete, restore). All shape errors are listed together. Length and the existence of the project or user are checked once the shape is correct:

| Message | When |
|---------|------|
| `studio_setting is required` | `studio_setting` is missing or empty on create or update |
| `studio_setting must be an object` | `studio_setting` is not an object (a JSON object, or an XML element with child elements), e.g. a string or an array |
| `name must be a string` (same for `schema_type`, `scope_type`, `payload`, `readable_scope`) | The field is not a string. Send `payload` as a JSON string (an object is not accepted) |
| `readable_project_ids must be an array of integers` | `readable_project_ids` is neither an array nor a comma-separated string (a number, an object, etc.; also an XML element without `type="array"`) |
| `scope_id must be an integer` (same for `schema_version`) | The field cannot be read as an integer, or is outside -2147483648 to 2147483647 |
| `version must be an integer` | `version` is missing or cannot be read as an integer on restore |
| `comment must be a string` | `comment` is not a string (also checked on deletes that do not use it: `force=1` and the `user` scope) |
| `comment is too long (maximum is 255 characters)` | `comment` is longer than 255 characters |
| `Name is too long (maximum is 255 characters)` (same for `Schema type`) | `name` or `schema_type` is longer than 255 characters |
| `Scope cannot be blank` | `scope_id` is missing when creating a `project`-scoped setting or when an admin moves one (on create, non-admins get 403) |
| `Scope must be an existing project` | The project of `scope_id` does not exist when creating a `project`-scoped setting or when an admin moves one (on create, non-admins get 403) |
| `Scope must be an existing user` | The user of `scope_id` does not exist for a `user`-scoped setting (groups and the anonymous user are not allowed) |

Messages from model validation (those starting with a field name, such as `Name is too long …`) are returned in the user's language (e.g. in Japanese: 「名称 は255文字以内で入力してください」). The other messages are always in English.

Related to the readable scope (`Readable …` messages come from model validation, so they are returned in the user's language; e.g. in Japanese: 「読める範囲のプロジェクト に存在しないプロジェクトがあります: 5」):

| Message | When |
|---------|------|
| `Readable scope is not included in the list` | `readable_scope` is none of `members`, `projects`, `all` (including empty and `null`) |
| `Readable scope must be members unless the setting is a project setting` | `readable_scope` other than `members` for a `global` or `user` setting |
| `Readable projects can be given only when the readable scope is projects` | `readable_project_ids` is sent (even an empty array) while `readable_scope` is not `projects` |
| `Readable projects can have at most 100 projects` | `readable_project_ids` has 101 or more projects (counted after merging duplicates, including the setting's own project) |
| `Readable projects contains projects that do not exist: <ID, ...>` | A sent project does not exist or cannot be seen by the writer (even if it is already in the current list) |
| `Cannot delete a version of a deleted setting` | Deleting a history entry of a soft-deleted setting |
| `usable_in_project_id must be an integer` | `usable_in_project_id` of the list is not an integer |

`Cannot delete a version of a deleted setting` and `usable_in_project_id must be an integer` are always in English.

Related to user assignments (`User …` messages come from model validation, so they are returned in the user's language; e.g. in Japanese: 「ユーザー には実在するユーザーを指定してください: 5」):

| Message | When |
|---------|------|
| `user_ids must be an array` | `user_ids` is not an array when replacing |
| `User does not exist: <ID>` | The user to assign does not exist, cannot be seen by the assigner, or is not active (groups, the anonymous user, locked users, registered users) |
| `User cannot read this setting: <ID>` | Assigning a `project`-scoped setting to someone who cannot read it (neither a member of that project nor in its readable scope) |
| `User has already been taken` | The same user is sent twice when replacing |

Related to personal settings and versions:

| Message | When |
|---------|------|
| `expected_version is required` | Updating a `user`-scoped setting without `expected_version` |
| `expected_version must be an integer` | `expected_version` cannot be read as an integer |
| `scope_type cannot be changed to or from user` | Changing `scope_type` to or from `user` |
| `A user setting cannot be assigned to users` | Assigning users to a `user`-scoped setting |
| `own or ids is required` | `POST /studio_settings/versions` without `own` or `ids` |
| `own must be an array of schema_type` | `own` is not an array of strings |
| `ids must be an array of integers` | `ids` is not an array of integers |
