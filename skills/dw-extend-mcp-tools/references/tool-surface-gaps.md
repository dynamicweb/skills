# Measured gaps in the MCP tool surface

Where an MCP tool's model is narrower than the domain service behind it, and what the honest
verification channel is in each case. The mechanism — the tool's model is a subset, and nothing says
which columns fall outside it — is stated once in
[`backend-mcp-server.md`](backend-mcp-server.md) §5; this file is the catalogue.

Measured on Swift 2.2 / DW 10.28.x. Each row names the surface that does reach the data, in the order
of the action ladder: an MCP tool, then the Management API verb, then `SQL` — which is
**local-install only** and owes the cache flush or host restart its table carries in the
`dw-data-access` skill's post-mutation cache reference.

## Contents

- [Write-only fields: what a save accepts and no read returns](#write-only-fields-what-a-save-accepts-and-no-read-returns)
- [Read-only fields: what a read returns and no save reaches](#read-only-fields-what-a-read-returns-and-no-save-reaches)
- [Entities with no tool at all](#entities-with-no-tool-at-all)
- [Deletes that are not referentially complete](#deletes-that-are-not-referentially-complete)
- [Write gaps with a documented workaround](#write-gaps-with-a-documented-workaround)
- [Known-broken tools, version-pinned](#known-broken-tools-version-pinned)

## Write-only fields: what a save accepts and no read returns

| Entity | Field the save accepts | Why no read-back | Verification channel |
|---|---|---|---|
| Shop | `relatedLanguages[]`, `defaultLanguageId` (MCP `save_shops`) | Neither `get_shop` nor `get_shops` projects language-relation data into the response at all — a before/after diff of those tools shows only the data-model hierarchy | The `EcomShopLanguageRelation` rows themselves. `SQL` read; the write is also `SQL` where no verb reaches it |

Verifying a shop-language change by re-reading through the same tool family is not a weak test, it is
no test: the field never appears in the response.

## Read-only fields: what a read returns and no save reaches

| Entity | Field | Behaviour | Verification / write channel |
|---|---|---|---|
| Order | **custom order field values** | `get_orders_by_ids` surfaces only the standard order fields (`purchaseOrderNumber`, `requisition`, `reference`). Custom order-field values are absent from the response entirely, so a persisted custom field reads as "not written" | `SQL` against `EcomOrders` — the storage columns are real columns. This is the sanctioned proof channel for custom order-field persistence until the tool's model is extended |

## Entities with no tool at all

| Data | Tools that look like they cover it | What they actually cover | Reachable surface |
|---|---|---|---|
| `EcomShippings.ShippingUserGroups`, `EcomPayments.PaymentUserGroups`, and the method↔country relations in `EcomMethodCountryRelation` | the method-scoped families — `create_shipping_method` / `save_shipping_methods` / `copy_shipping_method`; `save_payment_methods` / `copy_payment_method` (0.4.4 registers no payment-create verb; a method is minted by `save_payment_methods`) | Name, description, active, sorting, code, weights, gateway and terms code — the method entity's own row columns, never the join table and never the group-restriction columns | `SQL`. This matters more than it sounds: a method with **no country relation never renders at checkout**, and the group restriction is the only native lever for group-driven payment visibility, so the load-bearing half of a checkout-visibility setup is entirely outside the tool surface |
| The price a visitor or a signed-in user is charged [mcp 0.6.3-BETA] | `get_prices_by_product_id`, `force_price_recalculation`, `validate_order_prices` | The stored price-matrix rows of a product, and an order's totals recalculated without the frontend user's price context | The delivery API product read, anonymous or with the user's token (`dw-headless-delivery` `endpoint-reference.md` "Single product"); an MCP-only agent can only read the stored rows |
| `EcomNumbers` (the order number series), `EcomCustomerFavoriteLists` and their products, an order's date [mcp 0.6.3-BETA] | `convert_cart_to_order` (takes the next number), `create_orders` / `update_orders` | Nothing reads or writes the series, a favourite list or an order's creation date | Series: Management API `GetNumbers` / `NumberSave` (prefix and postfix; the counter is kept). Favourite lists: the delivery API as the signed-in owner. Order date: local SQL only |
| Quotes in a list read [mcp 0.6.3-BETA] | `search_orders` | Orders and carts; a quote never appears, whatever the filter | `get_orders_by_ids` when the id is known; the Management API `GetOrderList?OrderType=Quote` by reference |
| `EcomStockLocationTranslations`, `EcomDetailsGroupTranslation` | the translation family (`save_unit_translation`, `set_option_translations`, and the group / country / currency / region / payment / shipping / VAT-group verbs) | Everything except these two entities — there is no translation verb for either, in either direction, and `get_stock_locations` is read-only | `SQL`, guarded with `NOT EXISTS` on the target language row. A stock location whose name is stranded under another language reads back as an empty `name` from `get_stock_locations`, which looks like missing data rather than a missing translation |

## Deletes that are not referentially complete

**MCP `delete_products` removes the `EcomProducts` row and leaves its relations dangling.** Measured
on a 284-product delete that returned `succeeded: 284, failed: 0`: 284 `EcomGroupProductRelation` rows
and 14 `EcomProductCategoryFieldValue` rows still pointed at ids that no longer existed, with no error
and no warning.

**Sweep both tables by `SQL` after any bulk `delete_products`, before re-importing** — a re-import
onto dangling relation rows produces products that appear in groups they were never assigned to.
Assert the sweep on counts: products, group relations, category field values and related-product rows
back at their pre-delete baseline.

**MCP `delete_stock_locations` removes the location and its translations and leaves its
`EcomStockUnit` rows** [dw 10.30.8 · swift 2.5.0], which Swift's product page keeps counting in its
stock window. The measured cleanup is `SQL` and a restart, in the `dw-data-access` skill's commerce
recipe reference ("Stock rows of a deleted stock location"). The ask: delete the location's stock rows with it, or say in the description that
they stay.

## Write gaps with a documented workaround

Each row is a tool that answers success, or a missing tool, where the skills carry a workaround until the
MCP project changes. The workaround column names its surface; the recipes are in the `dw-data-access`
skill's commerce, PIM and users recipe references.

| Tool | The gap | Workaround | Surface | MCP project change |
|---|---|---|---|---|
| `create_orders`, `add_products`, `convert_cart_to_order` | An order built this way stores no priced totals (0 on the cart path [mcp 0.4.4]) | Place priced orders through the storefront checkout as the buyer | storefront | Price lines through the price provider and save the totals |
| `force_price_recalculation` | Computes the order's prices and saves nothing | None; read the stored totals | none | Save after recalculating |
| `validate_order_prices` | Compares the stored values with themselves, so a 0 order reads valid | Assert the order total against the sum of its lines | MCP read | Recompute, then compare |
| `update_order_line` | Writes the unit price only; line total and order totals stay stale | Re-place the order, or re-total by SQL and flush the order service | storefront or `SQL` | Re-total the line and the order, or warn that totals are stale |
| `update_orders` | No order date member (`OrderDate`, `OrderCompletedDate`) | SQL on the date columns, written last, then the `OrderService` cache flush | `SQL` | Accept both dates and save through the order service, so the customer center sees them with no flush |
| `generate_voucher_codes`, `get_voucher_codes` | No tool issues a code to a user or sets its status (`VoucherAccessUserId`, `VoucherStatus`) [dw 10.30.8] | SQL on the two columns, local installs only | `SQL` | Issue a code to a user id, setting status `Sent` |
| `save_user_groups` | No user-and-group type member, so an account group never lists on the CSR Accounts page | `GroupSave` full-model round trip, or the group's admin screen | Management API | Expose the type |
| `save_prices` | No master-only scope: a row with an empty variant id applies to every variant and the lowest row wins | Write group and quantity rows per variant id | MCP | An explicit variant scope, and a warning on a variant-less row for a master with variants |
| `delete_variant_combinations` | Deletes the combination and leaves its own price rows behind, priced for a variant that no longer exists [mcp 0.6.4-BETA] | `get_prices_by_product_id` on the master, then `delete_prices` for the rows whose variant id is the deleted combination's | MCP | Delete the combination's price rows with it |
| `remove_permissions_from_assortment` | Reports success and deletes nothing | Delete and rebuild the assortment, or SQL delete plus a recycle | MCP or `SQL` | Repair the delete path |
| `assign_completion_rules_to_shops` | A call with several requests answers `succeeded: N`, writes languages for every shop, and persists only the last request's rule ids in `EcomShops.ShopCompletionRules` [mcp 0.6.0-BETA]; `assign_completion_rules_to_groups` persists every request | One call per shop, then `get_completion_rule_assignments_for_shops` | MCP | Apply every request |
| `get_assortment_ids_by_user` | Takes a user id; a group id answers `[]` | Pass a member's user id | MCP | Accept a group id and expand membership, or say "user id" in the description |
| `delete_payment_methods` | Deletes payment methods; no tool or admin command deletes a saved card, and a card id fails with the bare invocation error | The cardholder deletes the card on the storefront | storefront | A saved-card delete tool, and a method delete whose name says method |
| (none) | No tool creates asset categories; BOM lines have no tool before MCP 0.6.3 (`save_product_bom_items` from 0.6.3) | `AssetCategorySave`; `ProductItemAdd` on an older server | Management API | Save, read and delete tools for asset categories |
| (none) | No tool creates a user (`AccessUser`) custom field, and no Management API create command was found: `CustomFieldSave` only updates and answers `notFound` for a new field [dw 10.28.12] | The user custom fields admin screen, or the native `AccessUser` columns where the data fits ([`dw-users-permissions`](../../dw-users-permissions/SKILL.md), reference `user-group-operations.md` §17b) | admin UI | A user custom field create tool |

## Known-broken tools, version-pinned

| Tool | Behaviour | Status |
|---|---|---|
| `force_price_recalculation` | Returns `An error occurred invoking 'force_price_recalculation'.` with no further detail and with no argument supplied | Not root-caused. **On Swift 2.2 / 10.28.x, do not plan a build sequence around it.** A full index rebuild picks up newly written price rows without it, so a rebuild is the available substitute where price rows have changed |
