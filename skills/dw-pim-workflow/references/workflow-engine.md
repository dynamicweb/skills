# The workflow engine — schema, subscriber, the role-gating gap, workarounds

Dynamicweb 10 has a real product-workflow engine. Tables, state graph, the email-firing subscriber, the verified gap (no native per-state role gating), and three workaround patterns for role-based transitions. Read this before building any "approve / publish" flow — most of the moving parts are already wired and you only need data, not C#.

## Contents

- [1. Schema — five tables, two foreign-key columns](#1-schema--five-tables-two-foreign-key-columns)
- [2. Two attachment paths — group OR product](#2-two-attachment-paths--group-or-product)
- [3. The state-change subscriber — emails fire from state changes](#3-the-state-change-subscriber--emails-fire-from-state-changes)
- [4. Notification template path](#4-notification-template-path)
- [5. VERIFIED GAP — DW10 workflow has NO per-state role gating](#5-verified-gap--dw10-workflow-has-no-per-state-role-gating)
- [6. Three workaround patterns for per-state role gating](#6-three-workaround-patterns-for-per-state-role-gating)
- [7. Cross-references](#7-cross-references)

## 1. Schema — five tables, two foreign-key columns

Source: `dw10source/src/Core/Dynamicweb.Core/Security/Workflows/`. Class files present: `Workflow.cs`, `WorkflowState.cs`, `WorkflowStateRepository.cs`, `WorkflowNotification.cs`, `WorkflowNotificationRepository.cs`, `WorkflowRepository.cs`, `WorkflowService.cs`, `WorkflowNotificationService.cs`, `WorkflowStateService.cs`, `WorkflowUsage.cs`. No `WorkflowGoToState.cs` file — the table is read/written directly from `WorkflowStateRepository.cs` (lines 41-77 via `GetGoToStates` / `SetGoToStates`) and the schema can only be cited by symbol + the SQL strings in that repository.

| Table | Columns | Purpose |
|---|---|---|
| `Workflow` | `WorkflowId`, `WorkflowName`, `WorkflowCreated` | A named workflow (e.g. "Product Lifecycle"). |
| `WorkflowState` | `WorkflowStateId`, `WorkflowStateWorkflowId`, `WorkflowStateName` | The states (Draft / Pending approval / Approved / Active / Offline / etc.). **Three columns only** — verified by reading `WorkflowState.cs` (3 properties: `Id`, `WorkflowId`, `Name`) and `WorkflowStateRepository.ExtractWorkflowState` extracts only those three. See §5 for why this matters. |
| `WorkflowGoToState` | `WorkflowGoToStateStateId`, `WorkflowGoToStateGoToStateId` | Allowed transitions (directed graph). Each row says "from state A you may move to state B". **Two columns only.** Schema cited by SQL strings in `WorkflowStateRepository.cs:48-50, 65, 71, 97-98` — there is no model class for this table. |
| `WorkflowNotification` | `Id`, `WorkflowId`, `Subject`, `Sender`, `SenderName`, `Template`, `Users` | Email-notification config. `Users` is a comma-separated list of recipient user / user-group ids — **recipients, not transitioners** (§5). Verified in `WorkflowNotification.cs:41`. |
| `WorkflowStateNotificationRelation` | `WorkflowStateNotificationRelationStateId`, `WorkflowStateNotificationRelationNotificationId` | Which notifications fire on entering which state. Schema cited by SQL strings in `WorkflowNotificationRepository.cs:28-29, 43, 53, 82` — no model class. |
| `EcomProducts.ProductWorkflowStateId` | int | **Current state per product** (per language row). Zero = no workflow active. |
| `EcomGroups.GroupWorkflowId` | int | Workflow assigned to a group → products under that group inherit. |

State transitions are **graph-defined, not linear**: `WorkflowGoToState` rows say "from state A you may move to states {B, C, F}". So "Pending Approval → Approved" and "Pending Approval → Returned to Draft" are two separate `WorkflowGoToState` rows.

## 2. Two attachment paths — group OR product

A workflow can be attached two ways:

1. **Via a group** — `EcomGroups.GroupWorkflowId`. The column is on `EcomGroups` and applies **regardless of `GroupType`**. So it works on catalog groups (GroupType=0), DataModelFolder (GroupType=1), AND DataModel (GroupType=2) groups equally. Products inherit via their group relations. The enumerator query is in `WorkflowServiceExtensions.cs` line 24 (in method `GetWorkflowsInUseByGroups`, body lines 15-34):
   It selects `GroupWorkflowId` from `EcomGroups` wherever `GroupWorkflowId > 0`.
   **No GroupType filter in the query** — every group type is eligible. Cite by symbol: `WorkflowServiceExtensions.GetWorkflowsInUseByGroups`.
2. **Direct on a product** — `EcomProducts.ProductWorkflowStateId` set to a `WorkflowStateId` whose parent workflow you want active. Enumerator: `WorkflowServiceExtensions.GetWorkflowsInUseByProducts` (line 40, body 40-59).

A DataModelFolder (GroupType=1) can drive workflow state for every product under any descendant DataModel (GroupType=2): the workflow lives on the *origin* side (data structure), not on the publish side (channels). Channel shops (`ShopType=3`) carry no workflow — they only hold publish-target relations. Per-product override (direct attachment) is the per-record fallback.

## 3. The state-change subscriber — emails fire from state changes

Source: `dw10source/src/Features/Ecommerce/Dynamicweb.Ecommerce/Products/ProductWorkflowStateChangedSubscriber.cs`.

The subscriber wires `Notifications.Ecommerce.Product.ProductWorkflowStateChanged` to email sending:

1. On `OnNotify` (line 40), looks up the new `WorkflowState` (line 47).
2. Looks up all `WorkflowNotification`s related to that state via `WorkflowNotificationService.GetByState(state)` (line 51) — this resolves the `WorkflowStateNotificationRelation` rows.
3. For each notification, calls `SendEmailNotification` (line 58) which:
   - Loads the recipients from `notification.Users` via `notificationService.GetRecipients(notification)` (line 66).
   - Loads the template via `GetTemplate(notification)` (line 88).
   - Sends the mail to each recipient with a valid email address.

**Template path**: `Files/Templates/PIM/Workflow Notifications/<filename>.cshtml` — confirmed at `ProductWorkflowStateChangedSubscriber.cs:92` (`TemplateHelper.GetTemplatePath(notification.Template, "PIM/Workflow Notifications")`).

Default template ships at `DefaultTemplates/WorkflowNotificationTemplate.cshtml` — used when `notification.Template` is blank (line 90-97 fallback to `DefaultTemplate.WorkflowNotification.Value`).

Tags available in the template (per the notification args + standard product rendering):
- `ProductWorkflowStateChanged:Product.Link` — deep-links into the admin product overview
- `ProductWorkflowStateChanged:Workflow.Name`
- `ProductWorkflowStateChanged:PreviousState.Name`, `:CurrentState.Name`
- `ProductWorkflowStateChanged:Date`
- All standard product tags via `RenderProduct`
- User tags: `UserName`, `UserFirstName`, `UserLastName`, `UserFullName`

This **directly delivers "PIM sends notification email on state change"** with no custom C#. You need only data: a workflow row, state rows, a notification row, a relation row. No `NotificationSubscriber.cs` to write.

## 4. Notification template path

Same as §3: `wwwroot/Files/Templates/PIM/Workflow Notifications/<filename>.cshtml`. To customise per state, ship one Razor file per notification entry and set `WorkflowNotification.Template` to its filename (relative to the `PIM/Workflow Notifications/` root). Templates are plain Razor with the `ProductWorkflowStateChanged:*` tag set above.

> If you blank out `WorkflowNotification.Template`, the default ships from `DefaultTemplates/WorkflowNotificationTemplate.cshtml` baked into `Dynamicweb.Ecommerce.dll`. For a "no-custom-files" setup, use the default and seed only the data rows.

## 5. VERIFIED GAP — DW10 workflow has NO per-state role gating

This is the one place DW10's workflow engine falls short of "out of the box for enterprise approval flows", and the gap is the same shape in every release:

**Confirmed in source** (a local clone of the DW10 source — location per machine, ask/discover — under `src/Core/Dynamicweb.Core/Security/Workflows/`):

| Table | Columns | Role-aware? | Verification |
|---|---|---|---|
| `Workflow` | Id, Name, Created | No | `Workflow.cs` — 3 properties. |
| `WorkflowState` | Id, WorkflowId, Name | **No** | `WorkflowState.cs` — exactly three properties (`Id`, `WorkflowId`, `Name`); no Users / Roles / Permission column. `WorkflowStateRepository.ExtractWorkflowState` (lines 183-191) reads only these three columns from `SELECT * FROM WorkflowState`. |
| `WorkflowGoToState` | StateId, GoToStateId | **No** | Schema visible only in SQL strings (`WorkflowStateRepository.cs:71-72`); the INSERT writes exactly two columns. Only defines which transitions are *valid*, not who can fire them. |
| `WorkflowNotification` | Id, WorkflowId, Subject, Sender, SenderName, Template, **Users** | The `Users` field is **recipients of notification emails, not who-can-transition** | `WorkflowNotification.cs:41` declares `public string Users`; `ProductWorkflowStateChangedSubscriber.cs:66` uses it as `GetRecipients(notification)`. The field name is misleading; it does not gate transitions. |
| `WorkflowStateNotificationRelation` | StateId, NotificationId | No | Pairs notifications to states for emailing only. |

**Practical consequence**: in DW10, **any user with `PermissionLevel.Edit` on a product can pick any next state listed in `WorkflowGoToState`**. The valid-transitions graph is structural; *who can fire each arrow* is open. There is no native column, no native API, and no native UI for restricting transitions by role / user group.

If a setup needs "only Reviewers may move Pending Approval → Approved", the gate **must live outside the workflow tables**. See §6 for the three workaround patterns.

### `WorkflowUserSave` silently ignores `UserId` — workflow personas cannot be bound through the API

The one surface that looks like it closes the gap does not. `WorkflowUserSave` accepts a row, returns
success, and **drops `UserId`** — `userId` reads back `0` on create *and* on update, on 10.28.3. The
sibling members on the same call (`role`, `notify`, `required`, `priority`) all persist, so the row exists
and looks configured while being bound to nobody. Two further constraints worth knowing before designing
around it:

- the `role` enum is **`administrator | approver`** only — `"editor"` is rejected;
- a saved-but-unbound row is worse than no row, because it reads as a configured persona in the admin
  grid. **Delete the row rather than leaving a blank slot.**

Binding a workflow persona therefore needs the **admin UI**, or a user-group-shaped workaround (§6). Say so
in the plan rather than scripting it: an API pass over these rows produces a governance model that looks
staged and gates nothing.

### The verb-namespace split: `Dynamicweb.Products.UI` vs `Dynamicweb.Content.UI`

**Two unrelated workflow subsystems share verb prefixes but not data**, and that split is the parent fact
behind every surprise in this family, `WorkflowUserSave` dropping `UserId` included:

| Ships from | Verbs | Subsystem |
|---|---|---|
| `Dynamicweb.Products.UI.dll` | `WorkflowSave`, `WorkflowDelete`, `WorkflowStateSave`, `WorkflowStateDelete`, `WorkflowNotificationSave` | The PIM product workflow (the `Workflow` / `WorkflowState` tables in §1) |
| `Dynamicweb.Content.UI.dll` | `WorkflowById`, `WorkflowsAll`, `WorkflowUserSave`, `WorkflowUserNew`, `WorkflowUsersByWorkflowId` | The legacy `AccessWorkflow` CONTENT workflow |

Reaching for a `Content.UI` verb expecting PIM behaviour is why `WorkflowUserSave` looks like it should
bind a PIM persona. It drives `AccessWorkflow` rows instead.

**The short-named container verbs are write-inert; the workflow FEATURE is not.** The short names
`WorkflowSave` and `WorkflowDelete` resolve to the content workflow's commands, not the PIM ones in the
table above; addressed by its full type name the PIM save command does create the container
[dw 10.30.6], see [dw-data-access](../../dw-data-access/SKILL.md) `recipes-pim.md` "The PIM workflow
container and the data-model group save". No MCP tool creates it [mcp 0.6.3-BETA]. The short names,
measured on two 10.28.4 hosts:

- **`WorkflowSave` creates nothing and renames nothing.** It answers
  `200 {"status":"ok","message":"Saved successfully"}` and returns an **incrementing** id (3, then 4 on
  the next call) while the `Workflow` table never gains a row; posting an existing `Id` with a new `Name`
  answers ok and does not rename. The incrementing id suggests the model is constructed and an identity
  allocated before a save step that is skipped or swallowed.
- **`WorkflowSave` also 404s on a row `WorkflowAll` returns.** Where `WorkflowCreatedDate` is NULL,
  `POST WorkflowSave {Model:{Id:4,…}}` answers
  `404 {"status":"notFound","message":"Workflow is not found by specified Id"}` although
  `GET WorkflowAll` returns that same id 4 (`statesCount 3`, `inUse true`). Adding `ModelIdentifier` does
  not help. A workflow created before or outside the admin UI can therefore carry a NULL created date
  that no shipped verb can repair, and the admin Workflows list shows a BLANK Created column: **do not
  promise that column in a demo.**
- **`WorkflowDelete` is inert too.** `POST WorkflowDelete {Id:1}` answers
  `200 {"status":"ok","message":"Deleted successfully"}` and deletes neither the `Workflow` row nor its
  `WorkflowState` rows. `Ids`, `["1"]` and `ModelIdentifiers` variants all behave the same. Curating an
  unwanted baseline workflow away needs another path.

**The surfaces that DO work**, and which a build should be written against:

- **`WorkflowStateSave`** persists states, and **`WorkflowStateDelete`** removes them. Verified by SQL:
  three states written under one workflow plus all four `WorkflowGoToState` transition rows read back.
- **`GroupWorkflowId` via `DataModelGroupSave`** binds the workflow to a group (§2's attachment path).
- **`WorkflowNotificationSave`** round-trips its recipient user ids into
  `WorkflowNotification.WorkflowNotificationUsers`.

So a workflow can be fully built INSIDE an existing container while the short-named verbs cannot
create, rename or delete the container. Create it in the admin UI or through the full type name above, and
**assert every workflow claim in SQL**: `SELECT COUNT(*) FROM Workflow WHERE …` after any step that
claims to have created one, and `SELECT * FROM WorkflowState` / `WorkflowGoToState` after the state
writes. The 200 is affirmatively misleading here, so it is not evidence.

**Local installs only**: on a hosted install read the states back with `get_workflow_states`, which also returns each workflow container with its states nested [mcp 0.6.3-BETA].

## 6. Three workaround patterns for per-state role gating

In increasing fidelity. Pick one or compose — they layer.

### 6.1 Subscriber-reject (`Notifications.Ecommerce.Product.BeforeSave`)

A custom `NotificationSubscriber` on `Product.BeforeSave` (or on `ProductWorkflowStateChanged` if you want to reject post-decision rather than at-save). The subscriber:

1. Reads the proposed new `ProductWorkflowStateId` from the save args.
2. Looks up which AccessUserGroup is allowed to move INTO that state (config lives in a small custom table OR a JSON config file under `Files/System/` — no schema change needed).
3. If the current user (from `args.User` or `Pageview.User`) is not a member of the allowed group, throws — which cancels the save.

Single `.cs` file. A `NotificationSubscriber` is custom code that ships without a config-surface prompt. Compose with §6.2 / §6.3 for UI gating.

**Strength**: backend-enforced — even MCP / raw API can't bypass.
**Weakness**: error surfacing is generic (admin sees "save failed"); UI still shows the dropdown options. Use with §6.2 if dropdown noise matters.

### 6.2 Custom capability key + permission-gated action

Wire a custom "Approve" / "Publish" button to a dedicated capability key (e.g. `/Products/Workflow/Approve`) with `PermissionLevelRequired = PermissionLevel.Create`. This is the same pattern the native "Publish to channel" action uses (`ProductListScreen.cs:726-743`; there is also a duplicate inline-form "Publish to channel" at line 372, and the bulk-action wiring is at line 420).

Layer B (capability) hides the button entirely from non-approvers (the capability tree lives in [dw-users-permissions](../../dw-users-permissions/SKILL.md)). When the button isn't rendered, the user can't even attempt the transition.

**Strength**: clean UI — non-approvers literally don't see Approve. Aligns with the modern DW10 permission model (CapabilityControlFeature flag ON).
**Weakness**: more code (a custom `ActionNode` and screen wiring); doesn't prevent raw API / MCP transitions on its own — compose with §6.1 for hard enforcement.

### 6.3 Soft gating via permission-aware surfaces

The lowest-fidelity option but cheapest to set up. Lean on Layer C entity permissions ([dw-users-permissions](../../dw-users-permissions/SKILL.md)) on **Dynamic Workspaces** and **dashboards**:

- A "Pending approval" workspace is a `DynamicStructure` entity with `PermissionName="DynamicStructure"`, key = its Guid (`DynamicStructure.cs:43`). Grant Read on it only to the Reviewer/Approver group. Non-approvers don't see the surface at all.
- A Reviewer dashboard (showing the pending-approval queue widget) is its own `Dashboard` row — same Layer C grants gate it.
- The "Approve" button only renders inside those surfaces. A user without dashboard-read can't reach the button.

State-aware action visibility: the custom button checks (a) is the current state Pending approval, AND (b) does the user have permission to see this surface. If either fails, the button doesn't render. So even if an editor navigates to a Draft product through `/Products/AllProducts`, they don't see Approve (no-op transition).

**Strength**: zero custom subscribers; relies entirely on permission-entity grants you'd write anyway.
**Weakness**: pure UI gating — a determined user with raw MCP access could still fire any transition. Acceptable where the audience cares about UI gating, not API-level enforcement; pair with an audit log subscriber to catch out-of-band transitions.

### 6.4 Composition rule

For a production-grade flow: 6.1 (backend enforcement) + 6.2 (clean UI) + 6.3 (permission-scoped surfaces) all stacked. For a lighter setup: 6.3 alone usually carries — augment with 6.1 if "what stops a malicious user from bypassing?" must be answered.

In all three workarounds, **add the audit-log subscriber** anyway: a `NotificationSubscriber` on `ProductWorkflowStateChanged` that writes every transition (user, from-state, to-state, timestamp, optional comment) to a custom `ProductWorkflowAudit` table. Accountability is independent of prevention; one `.cs` file delivers it.

## 7. Cross-references

- **Permissions** — [dw-users-permissions](../../dw-users-permissions/SKILL.md). All three §6 workarounds build on Layer B (capability) and Layer C (entity) grants from that skill. Render-time page/paragraph permissions use the same `UnifiedPermission` table with a different key shape (`PermissionName='Page'` + role strings) and gate STOREFRONT renders; the entity-name-keyed rows this ref uses gate ADMIN actions.
- **Custom code** — `NotificationSubscriber` and scheduled-task surfaces are custom code that ships without a config-surface prompt — §6.1 and the audit-log subscriber ship unprompted.
- **Cache invalidation** — state transitions via `WorkflowStateService.Save` go through the domain service and invalidate caches inline; raw `UPDATE EcomProducts SET ProductWorkflowStateId = …` does NOT fire the `ProductWorkflowStateChanged` notification at all (so emails won't fire either) — use the service, not raw SQL.
- **MCP payload schemas** — [completeness-and-workflows.md](completeness-and-workflows.md) for `create_or_update_workflow_states` / `create_or_update_completeness_rules` payloads.

Source-citation line numbers re-verified against a local clone of the DW10 source.
