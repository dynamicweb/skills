---
name: dw-pim-localization
type: knowledge
group: pim
mcp: optional
dynamo: true
description: 'Manage Dynamicweb 10 product translations across EcomLanguages. Triggers: localize product data, EcomLanguage setup, AreaCopy language layers. Non-triggers: page translation -> dw-content-localization; product structure -> dw-pim-modelling.'
---

# PIM Localization

## Without MCP

The knowledge here stands alone; the Dynamicweb MCP tools it names are the way to apply it, and
in-product they are the only way — the MCP tool set plus read/write under `Files/` is the whole
surface these steps may use. When no tool covers the operation, **stop and tell the user**, naming
the admin screen that performs it, rather than substituting a guessed HTTP call, a file edit
outside `Files/`, or SQL. The Management API, the serializer and direct SQL exist only outside the
product, are never a step in this skill, and are owned by
[`dw-data-access`](../dw-data-access/SKILL.md) "Surfaces into a Dynamicweb instance".

## EcomLanguage Setup

Admin path: **Settings > Areas > Products > Internationalization > Languages**

1. Click **New Language**
2. Set **Name** (e.g., "German"), **Native name** (e.g., "Deutsch"), and **Regional setting** (locale, e.g., `de-DE`)
3. Set **permissions**: Action menu → Set permissions → select which user groups can manage this language
4. **Bind to website**: open the Website settings > Ecommerce tab → select which EcomLanguage is the default for that site

Each Dynamicweb website can be bound to one default EcomLanguage. Multi-language sites typically have one website per language, each binding to its own EcomLanguage.

## Product and Group Translation Rules

**Key rule:** Products and product groups **must** be explicitly translated to appear on non-default languages. Other ecommerce content (variants, asset categories, etc.) falls back to the default language if not translated.

This means a product that only exists in the default language is invisible on language-specific storefronts — it returns no results from queries filtered to a non-default language.

## Creating Language Versions for Products

### Bulk creation

1. In the product list, select one or more products
2. **Action menu → Add languages**
3. Select target languages
4. Select the initial state (if using a PIM workflow)
5. Click **Save**

This creates a language version of each selected product in each selected language.

### Removing language versions

Action menu on a product → **Remove language** → select the language to remove.

- Can only remove one language at a time
- Cannot remove the default language version

## Translating Product Fields

### Side-by-side translation view

1. Open any product
2. Click the **Translations** button
3. A side-by-side view opens: default language on the left, target language on the right
4. Edit translatable fields on the right side
5. Save

### Field-level visibility control

Each field can be set as editable or locked per language. This is configured at:

- **Settings > Products > Standard fields** — control standard product field visibility per language
- **Settings > Products > Global custom fields** — control custom field visibility
- **Settings > Products > Attribute group fields** — control attribute visibility

**Field visibility options:**
- Editable per language — each language can have its own value (`EcomProductField.ProductFieldAllowChangesAcrossLanguages = 1`)
- Locked to master value — field value is shared across all languages; editing on one changes all

**The effective default is locked.** `AllowChangesAcrossLanguages` defaults to `False` for any standard field without an `EcomProductField` row, and a fresh scaffold ships zero standard-field rows — so the side-by-side editor renders every standard text field read-only until the rows are seeded. See the one-time seed SQL in [references/translation-mechanics.md](references/translation-mechanics.md).

Use "Locked to master value" for fields like SKU/Number that must be consistent across languages.

### Grid edit for translations

The Grid Edit view also supports editing language version fields. Open the product list in Grid Edit mode and switch the language context to translate multiple products in bulk.

## Translating Product Groups

1. Open a product group
2. **Action menu → Manage languages → select languages → Create**
3. Click the **Translations** button on the group edit page → side-by-side translation

**Language coverage overview:** From a channel's context menu → **Languages option** — shows which languages have been added per group, useful for auditing translation coverage.

## What Else Can Be Localized

**Products-related:**
- Countries and country display names
- Currencies
- VAT Groups
- Variant Group options (color names, size labels, etc.)
- Relation group names
- Product units (kg, piece, box, etc.)
- Asset categories

**Commerce-related:**
- Order flow state names
- Cart flow state names
- Quote flow state names
- RMA states and events

## Workflow and Translation State

When creating language versions (via "Add languages"), you can assign the new language versions an initial **workflow state**. This integrates localization with the PIM workflow — for example, a German language version can start in a "Needs Translation" state and move to "Approved" when ready.

**The state is stored per language row, and is editable per language only once its field says so.**
`ProductWorkflowStateId` is a standard field with language editing off, so a language version shows the
default language's state, and a per-language state write is refused ("language editing is disabled").
A per-language review status ("machine translated, to review") is built in this order
[dw 10.30.8 · mcp 0.6.3-BETA]:

1. **A workflow container exists.** No MCP tool creates one; `get_workflow_states` lists the containers
   with their states. Without one, create it in the admin UI ([dw-pim-workflow](../dw-pim-workflow)).
2. **States** with `create_or_update_workflow_states`, carrying that container's `workflowId`.
3. **Unlock the field**: `update_product_fields {fieldId: "ProductWorkflowStateId", allowChangesAcrossLanguages: true}`.
4. **Set the state on the language row**: `patch_products_safe` with `id`, `languageId` and `workflowStateId`.
5. **The worklist**: a shared query `WorkflowState` Equal the state id with a `System.Int32` constant
   (a string-typed constant matches nothing, see [dw-search-indexing](../dw-search-indexing/SKILL.md)),
   AND `LanguageID` Equal the language.

Assert: the query returns exactly the language rows in that state, and reading the product with the
default `languageId` shows its state unchanged.

## Per-language completeness

**Per-language completeness is queryable only with the "Completeness feature" flag on.** With the flag
off, a query configured for several languages returns exactly the products any one of them returns, so a
translation worklist has to filter on the translated fields themselves. With the flag on, each index
document carries its own `CompletionRule|<id>` score in its language, and a query on `LanguageID = <lang>`
AND `VariantID` empty AND `CompletionRule|<id> < 100` lists that language's gaps [dw 10.29.6].
Use a rule that lists only the translated copy fields: language-shared fields score from the master and
read the same in every language.

The recipe, the measurement and the four-gate chain live in
[dw-pim-completeness](../dw-pim-completeness/SKILL.md) "Per-language completeness needs the Completeness
feature flag"; this skill keeps no second copy.

## Auto-Translation

Dynamicweb 10 supports auto-translation of product fields. Configuration is at the product or product group level. Useful for creating initial drafts that translators then review and approve.

## Deep reference

[references/translation-mechanics.md](references/translation-mechanics.md) — the field-validated internals: the two-table mental model (`EcomLanguages` vs `Area` language layers), what must be translated vs what falls back (and why a row stranded under a non-default layer is invisible rather than fallen back), what each view model returns when a translation row is missing, the MCP/SQL surface matrix (`update_products` `languageId`, the `create_products` master-language trap, the group-translation null gotcha), the standard-field `AllowChangesAcrossLanguages` seed SQL, the `EcomProductField` flag gates that make `ProductSave` silently discard writes, the category-field language-column decoy, facet-option label translation (and the `ProductFieldOptionSave` wipe hazard), `OrderStateTranslationSave`, and the add-a-new-language step list.

## Pitfalls

**Products not appearing on storefront for a language** — the most common cause is missing language version. A product with only a default language version returns no results from language-filtered queries. Use the "Languages" overview on the channel to check coverage.

**Field values not carrying over** — when creating a language version, fields locked to master value share the same value across all languages. Fields not locked start empty in the new language version (they must be translated, not copied automatically).

**Removing a language version is irreversible** — there is no undo for language version removal. All translated field values for that language are deleted permanently.

**Locale format matters** — use IETF BCP 47 format (e.g., `de-DE`, `fr-FR`) for the Regional setting, not just `de` or `German`. An incorrect locale can cause date, number, and currency formatting issues on the storefront.

## Next Steps

- **Setting up workflow states for translation?** See [dw-pim-workflow](../dw-pim-workflow)
- **Checking translation completeness?** See [dw-pim-completeness](../dw-pim-completeness)
- **Product data modelling?** See [dw-pim-modelling](../dw-pim-modelling)
