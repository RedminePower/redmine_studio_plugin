# New Issue Fields API

Before creating new issues, returns per project: which trackers the user can create issues with, which initial statuses can be selected, which fields are required / read-only for each status, and which fields and custom fields are shown.

The standard REST API has no way to get the "required / read-only depending on tracker and status" rules (workflow field permissions) that the new issue form uses. This API lets a client tell the user about missing fields before creating issues. The decision is made with Redmine's own building blocks (building a new issue, workflows, custom field visibility), so the answer matches the new issue form. Nothing is saved.

## Endpoints

| Endpoint | Description |
|----------|-------------|
| `GET /new_issue_fields.json?project_ids=1,2` | Retrieve the field rules (JSON) |
| `GET /new_issue_fields.xml?project_ids=1,2` | Same as above (XML) |

Plugin versions without this API return 404. Clients should check the plugin version with the Plugin API before calling it.

## Permissions

Authentication is required; anonymous access is rejected with 401 (regardless of Redmine's "Authentication required" setting).

The content follows the caller's permissions and visibility.

- For a project that the caller cannot see or that does not exist, only that project's entry becomes `reason: "not_found"`. Entries for the other projects are still returned
- Projects and trackers where the caller cannot create issues are not rejected; they are returned with `creatable: false`
- Tokens obtained through browser sign-in (OAuth) can be used. No new scope is needed (the decision uses the issue creation permission `add_issues`)

## Parameters

| Parameter | Required | Description |
|-----------|----------|-------------|
| `project_ids` | Yes | Project IDs, comma separated (`project_ids=1,2`) or as an array (`project_ids[]=1&project_ids[]=2`). 1 to 100 IDs |

- Only numeric IDs are accepted. Identifiers (such as `my-project`) are not
- Duplicate IDs are merged. The response follows the order of the IDs after merging
- The limit of 100 is checked after duplicates are merged

### Errors (422)

In the following cases the whole request is rejected with 422 and `errors`.

| Condition | Message |
|-----------|---------|
| `project_ids` is missing or empty | `project_ids is required` |
| A value is not a number, or an element is empty (`a`, `1,,2`, a trailing `1,2,`, ...) | `project_ids must be a list of integers` |
| 101 or more IDs after merging duplicates | `project_ids can have at most 100 items` |

```json
{ "errors": ["project_ids must be a list of integers"] }
```

## Response

### JSON

```json
{
  "new_issue_fields": [
    {
      "project": { "id": 1, "name": "Development" },
      "custom_fields": [
        {
          "id": 5, "name": "Work type", "field_format": "list", "multiple": false, "default_value": "",
          "possible_values": [ { "value": "Design", "label": "Design" }, { "value": "Coding", "label": "Coding" } ]
        },
        {
          "id": 6, "name": "Reviewer", "field_format": "user", "multiple": false, "default_value": null,
          "possible_values": [ { "value": "3", "label": "Test User" } ]
        }
      ],
      "trackers": [
        {
          "id": 2, "name": "Feature", "creatable": true,
          "default_status": { "id": 1, "name": "New" },
          "enabled_standard_fields": ["subject", "assigned_to_id", "start_date", "due_date", "estimated_hours", "description", "priority_id"],
          "custom_field_ids": [5, 6],
          "statuses": [
            {
              "id": 1, "name": "New", "is_closed": false,
              "required_fields": ["due_date"],
              "required_custom_field_ids": [5],
              "read_only_fields": ["start_date"],
              "read_only_custom_field_ids": []
            },
            {
              "id": 2, "name": "In Progress", "is_closed": false,
              "required_fields": [],
              "required_custom_field_ids": [],
              "read_only_fields": [],
              "read_only_custom_field_ids": []
            }
          ]
        },
        {
          "id": 1, "name": "Bug", "creatable": false,
          "default_status": { "id": 1, "name": "New" },
          "enabled_standard_fields": ["subject", "assigned_to_id", "description", "priority_id"],
          "custom_field_ids": [],
          "statuses": [ { "id": 1, "name": "New", "is_closed": false, "required_fields": [], "required_custom_field_ids": [], "read_only_fields": [], "read_only_custom_field_ids": [] } ]
        }
      ]
    },
    { "project": { "id": 9 }, "reason": "not_found" }
  ]
}
```

### XML

Same structure as JSON; arrays are elements with `type="array"`. The element names inside the arrays are as follows. `project` and `default_status` carry `id` and `name` as attributes.

| Array | Elements |
|-------|----------|
| `new_issue_fields` | `new_issue_field` |
| `custom_fields` | `custom_field` |
| `possible_values` | `possible_value` (with `value` and `label` children) |
| `trackers` | `tracker` |
| `statuses` | `status` |
| `enabled_standard_fields`, `required_fields`, `read_only_fields` | `field` |
| `custom_field_ids`, `required_custom_field_ids`, `read_only_custom_field_ids` | `id` |

```xml
<new_issue_fields type="array">
  <new_issue_field>
    <project id="1" name="Development"/>
    <custom_fields type="array">...</custom_fields>
    <trackers type="array">
      <tracker>
        <id>2</id>
        <name>Feature</name>
        <creatable>true</creatable>
        <default_status id="1" name="New"/>
        <enabled_standard_fields type="array"><field>subject</field><field>assigned_to_id</field>...</enabled_standard_fields>
        <custom_field_ids type="array"><id>5</id></custom_field_ids>
        <statuses type="array">
          <status>
            <id>1</id>
            <name>New</name>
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

## Field reference

### Project (one element of `new_issue_fields`)

| Field | Description |
|-------|-------------|
| `project` | `id` and `name`. Only `id` when the project is not visible or does not exist |
| `reason` | `not_found` only when the project is not visible or does not exist. No other fields are returned in that case |
| `custom_fields` | Definitions of the custom fields shown for any tracker of this project (table below), in custom field order |
| `trackers` | All trackers used by the project (including ones the caller cannot create with), in tracker order. Empty for a project with no trackers |

### Custom field definitions (`custom_fields`)

| Field | Description |
|-------|-------------|
| `id`, `name` | Custom field ID and name |
| `field_format` | Format (`string`, `list`, `user`, `version`, `bool`, ...; Redmine's format names) |
| `multiple` | Whether multiple values are allowed |
| `default_value` | Default value (`null` or an empty string if none) |
| `possible_values` | Choices. `value` is the value to send to Redmine, `label` is the text to display. For the user and version formats, the choices available in that project (`value` is the ID as a string). For the user format, the "<< me >>" entry that Redmine's form adds at the top is not included (the caller appears under their name). Empty for free-input formats |

Custom fields the caller cannot see appear neither in the definitions nor in `custom_field_ids`.

### Trackers (`trackers`)

| Field | Description |
|-------|-------------|
| `id`, `name` | Tracker ID and name |
| `creatable` | Whether the caller can create issues with this tracker in this project. `true` when the caller has the issue creation permission (`add_issues`) and the role's per-tracker permissions allow this tracker. In a closed project Redmine does not allow writes, so every tracker is `false` |
| `default_status` | The status a new issue starts with. The tracker's default status if it can be selected, otherwise the first selectable status (same as the new issue form) |
| `enabled_standard_fields` | Standard fields shown for this tracker (Redmine attribute names): those used by the tracker and settable by the caller. Fields made read-only by the workflow are included (that depends on the status). Subject (`subject`) is included (the workflow can make it read-only). Priority (`priority_id`) is included when the tracker uses it (on 5.0 it cannot be turned off, so it is always included). Project, tracker and the private flag are not included |
| `custom_field_ids` | IDs of the custom fields shown for this tracker (visible to the caller and used by the tracker). Definitions are in the project's `custom_fields` |
| `statuses` | Initial statuses selectable for a new issue, with the rules for each status (table below), in status order |

Trackers with `creatable: false` still carry the other fields (reference values based on the caller's roles).

### Rules per status (`statuses`)

| Field | Description |
|-------|-------------|
| `id`, `name`, `is_closed` | Status ID, name, and whether it is a closed status |
| `required_fields` | Standard fields (Redmine attribute names) required when creating with this status. May include fields that are not in `enabled_standard_fields` (for example, a parent issue that the workflow requires but the caller cannot set; the caller then cannot create issues with this status) |
| `required_custom_field_ids` | IDs of custom fields required when creating with this status |
| `read_only_fields` | Standard fields read-only when creating with this status; a subset of `enabled_standard_fields` |
| `read_only_custom_field_ids` | IDs of custom fields read-only when creating with this status; a subset of `custom_field_ids` |

Required and read-only fields depend on the status the issue is created with. If you create without sending a status, use the rules of `default_status`.

#### What "required" means

"Required" means "fields that Redmine rejects when left empty, and that depend on the tracker and status".

- Always-required fields such as subject, priority and status are not included
- In addition to the workflow's "required", custom fields whose own "Required" setting is on are included in `required_custom_field_ids`
- Read-only fields are never required (a field is never in both lists)
- Fields not used by the tracker are not included even if the workflow marks them required
- The following fields are not included even if the workflow marks them required, because Redmine does not reject them
  - Category (`category_id`) in a project with no issue categories
  - Target version (`fixed_version_id`) when there is no assignable version
- For a user with several roles, as in Redmine, only the rules common to all the roles apply. When the API key belongs to a system administrator, the decision uses all roles, as in Redmine

#### Fields not returned

The private flag (`is_private`) appears in none of the required, read-only or `enabled_standard_fields` lists. It is decided by the tracker default and permissions and is out of scope of this API. Watchers are not returned either.

## Limitations

- Assignee candidates can vary by tracker, but this API does not return them
- Choices for standard fields (assignee, category, target version, priority, ...) are not returned. Get them from the standard APIs (memberships, issue categories, versions, enumerations)
- `enabled_standard_fields` does not check whether choices exist. For example, `category_id` may be included in a project with no categories
- Workflows are looked up per project x tracker x status, so many projects or trackers make the request slower. Pass only the projects you need
