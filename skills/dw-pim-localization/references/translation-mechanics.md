# Product translation mechanics — tables, verbs, flags, traps

PIM-side localization in Dynamicweb 10 — translating products, product groups, and the eight other
ecommerce objects that can carry translations. Field-validated internals: the two-table mental model,
the `EcomProductField` flag gates, the facet-label wipe hazard, and the new-language platform steps.

## Contents

- [The two-table mental model](#the-two-table-mental-model)
- [What can be translated (and what falls back)](#what-can-be-translated-and-what-falls-back)
- [The admin-UI flow (what a human does)](#the-admin-ui-flow-what-a-human-does)
- [Backstage data model](#backstage-data-model)
- [Surfaces — which MCP tools do what](#surfaces--which-mcp-tools-do-what)
- [Enable per-language editing on standard fields (one-time seed)](#enable-per-language-editing-on-standard-fields-one-time-seed)
- [Read `EcomProductField` BEFORE planning any per-language or per-variant product write](#read-ecomproductfield-before-planning-any-per-language-or-per-variant-product-write)
- [Per-product category field VALUES are language-invariant by configuration](#per-product-category-field-values-are-language-invariant-by-configuration--the-language-column-is-a-decoy)
- [Facet option labels: the MCP route writes them, and an admin edit destroys them](#facet-option-labels-the-mcp-route-writes-them-and-an-admin-edit-destroys-them)
- [Minting the language ROW comes first](#minting-the-language-row-comes-first-and-a-400-unable-to-load-query-parameters-means-the-row-is-missing)
- [Per-language PIM chrome IS writable: four verbs, three payload shapes](#per-language-pim-chrome-is-writable-four-verbs-three-payload-shapes)
- [Order / quote / cart state badges — `OrderStateTranslationSave`](#order--quote--cart-state-badges--orderstatetranslationsave-no-sql-needed)
- [Adding a new language — the platform steps](#adding-a-new-language--the-platform-steps)
- [Cross-references](#cross-references)

**TL;DR:** PIM languages live in `EcomLanguages` (the PRODUCT-side language table) and are completely
separate from CONTENT-side area language layers (`Area.AreaMasterAreaId`). Translating a product is a
write-per-language to `EcomProductTranslation` (and friends) keyed by (ProductId, LanguageId,
VariantId). Everything else (variant options, attribute fields, RMA states, countries, currencies,
VAT, units, asset categories, custom-field labels) **falls back to the default language** if no row
exists — translations are additive. Products + product groups are the only objects that **must** be
translated to appear in non-default-language frontends.

## The two-table mental model

| Surface | Table | Default seeded | Driver of |
|---------|-------|----------------|-----------|
| **PIM / product** | `EcomLanguages` (`LanguageId` string keys like `LANG1`, `LANG2`) | Yes — `LANG1`/en-US/IsDefault=1 | Per-language product names, descriptions, custom-field values, group names, etc. |
| **Content / area** | `Area` (with `AreaMasterAreaId` pointing back) + (legacy) `Languages` table | No — `Languages` is empty in a fresh suite scaffold | Page tree, paragraphs, header/footer item references, URL slugs, culture (date/number formatting) |

Both surfaces have a `LanguageId` concept but they are **different ID spaces**. `Area.AreaEcomLanguageId`
is the FK that bridges content → PIM (tells the frontend "when rendering this area, fetch product
values in language X").

The `Languages` (content) table is empty in a fresh dw10-suite scaffold because language layers are now
created via the website-language flow (Settings → Websites → "+ New website Language"), which creates a
sibling **Area** row directly — the legacy `Languages` table is not populated.

## What can be translated (and what falls back)

Per the official doc page `dynamicweb10/products/concepts/localization.html`:

**Must be translated** (won't appear in non-default-language storefront otherwise):
- Products (`EcomProductTranslation` row per LanguageId)
- Product groups (`EcomGroupTranslation` row per LanguageId)

**Fall back to default language** (translations are nice-to-have, not required):
- Countries
- Currencies
- VAT Groups
- Standard fields
- Global custom fields (the per-product fields you defined)
- Attribute group fields
- Variant Group options
- Relation groups
- Product units
- Asset categories
- Order/Cart/Quote/RMA flow states + RMA events

**Variant rule:** Each language version of a product can have its own variant text per
`EcomVariantOptionsTranslation`. But variant **groups** themselves fall back.

### "Falls back" means to the DEFAULT language row, and only to that one

The fallback reads one layer: the language marked `LanguageIsDefault=1`. It is not a search across
the other layers, so **rows authored under a non-default layer are invisible, not "fallen back"** —
`StockLocation.GetName(languageId)` and its siblings look for the requested language, then the
default, and stop. A restored or cloned database is where this bites: a translation set can exist
only under a dead layer (`EcomUnitTranslations`, `EcomStockLocationTranslations` and
`EcomDetailsGroupTranslation` all under one legacy `LanguageId`) while the live site's default is a
different one, and the result is empty unit names on the PDP and MCP `get_stock_locations` returning
`name: ""` for every location. Marking a different language default does not rescue them either —
measured before and after exactly that fix, with the same empty result both times.

**So author or migrate those rows under the site's live default language rather than relying on
cross-language fallback.** Establish which layer that is with MCP `get_languages` — the row flagged
default is the only one the fallback reads — before writing anything, then write through the tool
that owns the object: `save_unit_translation`, `save_group_translations`,
`set_option_translations`, `save_country_translation` and the rest of the chrome table below. Re-run
the empty-string probe on the rendered surface to confirm; the row is not proof, the render is.

`EcomDetailsGroupTranslation` is the one exception — asset-category names have no tool and no verb on
10.28.x, so in product they are an admin-screen edit under the product's asset categories. Outside
the product: see dw-data-access `recipes-pim.md` §Asset-category names.

### A missing translation is never an error — and each view model hides it differently

Nothing reports a missing translation row, and a view model's fallback can hand back a plausible
name for a row that does not exist. Two fallbacks worth knowing by heart:

- **An asset-category name falls back to its SystemName.** The view model is SystemName-derived on
  this build and never consults `EcomDetailsGroupTranslation`, so asking for a language with zero
  translation rows in any layer still returns a plausible English name. **No read that goes through
  that view model can verify an asset-category translation.**
- **A related-group name falls back to the raw id** (`{"id":"<RELGROUPID>","name":"<RELGROUPID>"}`).
  A name equal to the id is a missing-row signal, not a label.

So verify an asset-category translation by rendering one of the templates that actually call
`DetailsGroup.GetName()`, never by reading a name back off a product model. Make the two checks
standing assertions: every group referenced by a live product has `name != id`, and every asset
category has a translation row in the default language before any surface's name is trusted. The
full per-field fallback table for the delivery API is in dw-data-access `recipes-pim.md`
§Reading translations back off the delivery API.

### What the storefront shows when a product's translation is missing

The fallback list above covers objects such as units and variant options. A **product's own text**
has no default-language fallback: no shop, website or global setting shows a product or its text from
the default language when the visitor's language lacks it. Three states, each measured on a
second-language website after a product index rebuild and a product cache flush
[dw 10.30.8 · swift 2.5.0]:

| Product state in the visitor's language | Product list and search | Product page |
|---|---|---|
| No language version | absent; the index for that language loses the document | 404, by friendly URL and by `?ProductID=` |
| Language version with empty per-language fields (what Add languages and `add_products_to_language` create) | listed, and found by name and number | 200, page chrome in the visitor's language, description area empty |
| Field whose language editing is off (`AllowChangesAcrossLanguages = 0`) | shows the default-language value | shows the default-language value |

The third row is the only built-in fallback, and it is field-wide: it applies to every product and
the field cannot then hold a translation. Default-language text in a language version is written there
by something (an import mapping, an editor, a translation run), or rendered by a custom template.

## The admin-UI flow (what a human does)

1. Settings → Ecommerce → Languages → add a new language row (give it `LanguageId` like `LANG2`, ISO `Culture` like `nl-NL`, native name "Nederlands").
2. PIM → product list → select one or more products → action menu **"Add languages"** → pick languages + state (Draft/Active) → Save.
3. Open a product → **"Translations"** button → side-by-side editor → fill in fields. Field-locking is controlled by per-field "Editable on language version" config (column `EcomProductField.ProductFieldAllowChangesAcrossLanguages`). **On a fresh dw10-suite scaffold none of the standard text fields have this set — every field appears disabled in the side-by-side editor.** See "Enable per-language editing on standard fields" below for the one-time seed.
4. Product groups: open group edit view → action menu **"Manage languages"** → select languages → Create. Then "Translations" same as products.
5. For the eight fallback objects (countries, currencies, etc.): open the object's edit view → **"Translations"** button → side-by-side. Skip unless these objects need translating.

## Backstage data model

`EcomLanguages` (product-side language registry):

| Column | Type | Notes |
|--------|------|-------|
| `LanguageId` | nvarchar | String key, e.g. `LANG1`. Stable across deserializes. |
| `LanguageCulture` | nvarchar | e.g. `en-US`, `nl-NL`, `da-DK`. Drives number/date formatting. |
| `LanguageCode2` | nvarchar | ISO 2-letter code, e.g. `US`, `NL`, `DK`. |
| `LanguageName` | nvarchar | English-language name shown in admin. |
| `LanguageNativeName` | nvarchar | Native-language name, e.g. "Nederlands". Shown in the LanguageSelector dropdown. |
| `LanguageIsDefault` | bit | Exactly one row should be 1; others 0. |

Product translation row (one per product per language):

- `EcomProductTranslation` (verify exact name via `sys.tables LIKE 'EcomProduct%Translation%'` — the table also stores a copy of every per-product field with localizable values, including custom fields)

Group translation row:

- `EcomGroupTranslation` (similarly stores per-language name, navigation name, description for each `EcomGroup.GroupId`)

**Schema discovery rule:** When in doubt, `SELECT name FROM sys.tables WHERE name LIKE 'Ecom%Translation%' OR name LIKE 'Ecom%Language%'` first, then `SELECT name FROM sys.columns WHERE object_id = OBJECT_ID('<table>')` to confirm column shape on the specific DW version. Schemas drift between minor DW versions. **Local installs only**: on a hosted install the MCP column below is the reachable surface.

## Surfaces — which MCP tools do what

| Want to... | MCP tool (preferred) | SQL fallback |
|---|---|---|
| List existing languages | `get_languages` | `SELECT * FROM EcomLanguages` |
| Create a new EcomLanguage | `save_languages` | `INSERT INTO EcomLanguages (...)` |
| List which language each product is translated to | (none — admin-only "Languages overview" page) | `SELECT ProductId, LanguageId FROM EcomProductTranslation` |
| Create a language version of a product | (none — admin-only "Add languages" action) | Cloning rows in `EcomProductTranslation` (and any per-field tables) |
| Set/update translated field values | `update_products` with `languageId` param OR `patch_products_safe` | Update column on `EcomProductTranslation` (and per-field translation tables) |
| Translate a group | (none) | Insert + update `EcomGroupTranslation` |

**Local installs only**: the SQL fallback column. On a hosted install, a product language version is `add_products_to_language`, a group name is `save_group_translations`, and the per-product language list has no MCP read.

**Important MCP gotcha:** `update_products` accepts a `languageId` parameter. Pass the language string
ID (e.g. `LANG2`) to write to that language version. Omitting it writes to the default (master)
language. **First call must be against `LANG1` (master)** before `LANG2` can exist — DW10 forbids
creating language versions of a product whose master row is missing.

**`create_products` ignores `languageId` — every new product lands on the master (default) language.**
Unlike `update_products`, the `create_products` tool honors no language parameter: it writes each
product to the default `EcomLanguages` row (`LanguageIsDefault=1` — typically `LANG1`/en-US, i.e. ENU).
If the storefront's area serves a **different** language layer, those products are **invisible on that
PLP** — products are on the must-translate list (above), so a product with no translation row for the
served language does not render (the PLP comes up empty even though the products exist in admin). Two
recoveries, depending on intent:

- The product should exist in the served language *in addition* to the default → after `create_products`,
  add the language version and write name/description via `update_products` with `languageId=<served>`
  (or, on local installs only, SQL on `EcomProductTranslation`), then rebuild the Products index.
- The served language should itself be the default the products land on → set that `EcomLanguages` row
  `LanguageIsDefault=1` **before** `create_products`, or (local installs only) SQL-repoint the created rows' language column,
  then rebuild the index.

**Validate:** after the index rebuild, the product is visible on the served-language PLP (not just in
the admin product list).

**The group-translation null gotcha (validated DW 10.25.x):** translating group names is **load-bearing,
not cosmetic.** `Services.ProductGroups.GetGroup(id)` resolves against the CURRENT language context, and
with no group rows for the new language it returns **null** — group-driven frontend components
(`Swift-v2_ProductGroupGrid`, group-name surfaces) render **empty**, not English-fallback. The proven
shape on 10.25 is a per-language `EcomGroups` row per group (clone the default-language rows overriding
`GroupLanguageId` + `GroupName` via a dynamic column-list INSERT that excludes identity columns). A
blank category grid on a language layer is this gap, every time. In product: `save_groups` writes the
group row and `save_group_translations` writes the per-language name; no update_groups tool is registered.
Outside the product the bulk path is the per-language `EcomGroups` clone: see
[dw-data-access](../../dw-data-access/SKILL.md) `references/recipes-pim.md`.

**Cache invalidation:** After bulk-translating products, run the `build_assortments` MCP tool
plus a full Products index build with `wait_for_product_index` with `repositoryName: "Products"` and `indexName: "Products.index"`.
The catalog frontend pulls names + facets from the index; without a rebuild, the storefront still renders
the master language strings even when the storefront context switches.

## Enable per-language editing on standard fields (one-time seed)

**Symptom:** "I opened a product, clicked Translations, selected a second language side-by-side with
English, and every field is disabled — I can't type anything in the second column."

**Root cause:** DW10 has ~40 standard product fields hardcoded in
`Dynamicweb.Ecommerce.Products.ProductField.GetStandardProductFieldFallbackInstance` — they're presented
in the admin product editor whether or not a corresponding `EcomProductField` row exists. **But
`AllowChangesAcrossLanguages` defaults to `False`** when there's no DB row, which is what gates the
side-by-side editor. A fresh scaffold ships zero standard-field rows in `EcomProductField` (only the 5
custom dimension fields Weight/Height/Width/Depth/Volume are persisted by default), so the side-by-side
editor renders every field as read-only.

The fix is to INSERT one `EcomProductField` row per standard field that **needs translation** — name,
descriptions, meta. Leave physical dimensions, prices, stock, dates, manufacturer FK, etc. alone (they
should NOT be per-language).

The seed is one row per translatable standard field, carrying the flags in the table below.
`ProductFieldAutoId` is an identity column and `ProductFieldId` continues the existing `FIELD<n>`
sequence (`FIELD1`-`FIELD7` hold the scaffold's dimensions). `update_product_fields` sets
`allowChangesAcrossLanguages` on a field it resolves by id or system name:
`{fieldId: "ProductWorkflowStateId", allowChangesAcrossLanguages: true}` answered succeeded with a
`FIELD<n>` id, and a per-language write of that field landed afterwards [dw 10.30.8 · mcp 0.6.3-BETA].
Whether the row existed before the call was not recorded, so read the field back after it. A seed that
covers only some of the fields leaves the rest locked: a site seeded with six standard-field rows had
none for the name and the long description.

Out of product: [`recipes-pim.md`](../../dw-data-access/references/recipes-pim.md) "Seeding standard-field `EcomProductField` rows for per-language editing".

| SystemName | TypeId/Name | LangEdit | VarEdit | Notes |
|---|---|---|---|---|
| `ProductName` | 1 / Text | ✓ | ✓ | Variants often differ ("Red Headset" / "Blue Headset") |
| `ProductShortDescription` | 14 / EditorText | ✓ | – | RTE field |
| `ProductLongDescription` | 14 / EditorText | ✓ | – | RTE field |
| `ProductMetaTitle` | 1 / Text | ✓ | – | SEO |
| `ProductMetaDescription` | 2 / LargeText | ✓ | – | SEO |
| `ProductMetaKeywords` | 2 / LargeText | ✓ | – | SEO |
| `ProductMetaCanonical` | 1 / Text | ✓ | – | SEO |
| `ProductMetaUrl` | 1 / Text | ✓ | – | Friendly URL slug per language |

**What NOT to seed:** `ProductPrice` (currency-localized via area, not per-language), `ProductStock` /
`ProductStockGroupId` (per-warehouse), `ProductNumber` / `ProductEAN` (identifiers), `ProductWeight` /
`ProductHeight` / `ProductWidth` / `ProductDepth` / `ProductVolume` (physical attributes — already
seeded as Lang=0/Var=0 in a fresh scaffold; leave them), `ProductCreated` / `ProductUpdated`
(timestamps), `ProductManufacturerId` (FK — manufacturer names translate via their own table). Surfacing
those as editable per-language confuses translators and lets them desync data they shouldn't touch.

**Legacy XML config** (`Files/GlobalSettings.config` → `/Globalsettings/Ecom/ProductLanguageControl/Variant`
and `/Language`): older DW10 versions read this XML to populate `EcomProductField` rows at first run.
Modern DW10 (≥10.25) marks the migration as complete via
`/Globalsettings/Ecom/ProductLanguageControl/MigrationToDatabaseDone = true` after the first walk, after
which the XML is ignored and the DB rows are authoritative. **Don't edit the XML — it's vestigial.**
The DB rows are the authority.

**Cache:** the EcomProductField list is loaded at startup. Restart the host after seeding before
reopening a product translation page.

**Local installs only**: on a hosted install no MCP tool is known to write a standard-field `EcomProductField` row, so ask the user.

## Read `EcomProductField` BEFORE planning any per-language or per-variant product write

`ProductSave` returns `status: ok` for fields it never writes. Three separate registration/flag facts decide
whether a field can take the value, and none of them produce an error — the save echoes the posted model and
`ProductById` reads it back, which makes the round trip look convincing.

- **An unregistered field is DISCARDED.** `EcomProductField` ships rows for `ProductMetaTitle` and
  `ProductMetaUrl` but, on a fresh install, **no row at all for `ProductMetaDescription` or
  `ProductMetaKeywords`** — and the save pipeline drops fields it has no row for. Measured on one translation
  run: 148 saves carried translated `metaTitle`, `metaDescription` and `metaKeywords` in the same model;
  `metaTitle` landed for every language, and **0 of 194 localized rows differed from the master** on either of
  the other two, anywhere in the table. Net effect on the storefront: localized PDPs serve a translated
  `<title>` with an untranslated `<meta name="description">` and `og:description`. The fix is **registration**
  — the seed above already includes `ProductMetaDescription` / `ProductMetaKeywords`, after which the same
  `ProductSave` path works unchanged.
- **`AllowChangesAcrossVariants=False` silently ignores a per-variant write of that field.**
  `ProductShortDescription` ships `False` (while `ProductName` and `ProductLongDescription` ship `True`), so
  the master value is pushed to every variant row and a per-variant write of that one field is discarded —
  `ProductSave` returns `ok` and the row keeps the master text. What makes it look arbitrary is that names and
  long descriptions on the **same rows in the same call** save correctly and stay variant-specific.
- **`AllowChangesAcrossLanguages=False` does the same for a per-language write** (§"Enable per-language
  editing on standard fields" above is the seed that flips it).
- **The MCP product writes refuse that write instead of discarding it** [dw 10.30.8 · mcp 0.6.3-BETA]:
  `patch_products_safe` answers that language editing is disabled for the fields in the product field
  settings, and `update_products` names the field as `(not editable per language; the value is inherited
  from the default language)`. Either answer means the flag, not the payload: flip it, then send the
  same write again.

**Rule: for each field you intend to write, read its `EcomProductField` flags first and verify the result
against `EcomProducts`, never against the `ok` response.** A harness leg that asserts the flag permits the
write before attempting it turns a silent no-op into a red step.

## Per-product category field VALUES are language-invariant by configuration — the language column is a decoy

`EcomProductCategoryFieldValue` carries a `FieldValueProductLanguageId` column, which reads as "spec values are
translatable". They are not, unless the field says so: with `FieldAllowChangesAcrossLanguages=False` on the
category field, the VALUE is language-invariant by configuration and `ProductById` reports every one of those
fields `readonly: true`. Measured on one catalogue: 56 attribute fields all carrying the flag `False`, and
**zero** localized values differing from their master twin anywhere in the table — PDP specification values
stay in the master language no matter how they are written.

**A language column on a table does not imply a translatable value.** Localizing spec values is a **PIM
data-model change first** (flip `FieldAllowChangesAcrossLanguages` via `ProductFieldSave`), not a translation
task — so scope it as a modelling decision, or exclude it explicitly from the language pass rather than
attempting it and reporting a failure.

## Facet option labels: the MCP route writes them, and an admin edit destroys them

Two facts that turn "translate the PLP filters" from a write into a project:

- **The index value is the option KEY and must never be translated** (`StainlessSteel`, `Zinc`) — translating
  it breaks the filter. The PLP sidebar renders `facetOption.Label`, and the per-language display name lives in
  **`EcomFieldOptionTranslation`**.
- **The Management API `ProductFieldOptionSave` has no language dimension, but MCP
  `set_option_translations` does.** `ProductFieldOptionSave`'s model is
  `{OptionId, FieldId, Name, Value, IsDefault, Sort, Image}`, one `Name` only, so that verb cannot express a
  per-language option label. The MCP route writes them directly:
  `set_option_translations {requests:[{fieldId:"ProductCategory|<cat>|<field>", optionValue:"corrosive",
  languageId:"FRC", name:"Corrosif"}]}` landed 88/88 rows, `EcomFieldOptionTranslation` FRC rows 0 → 88,
  SQL-verified. Reach for that before SQL. Option ids live in the
  `ProductCategory|reference_category|<field>` bucket, not the per-type qualified twins
  ([dw-pim-modelling structural-model.md](../../dw-pim-modelling/references/structural-model.md) §2.8).
- **The option collection is cached in-process and does not pick the rows up.** Neither a cache-busted request
  (`?cb=<guid>`) nor a `ProductFieldOptionSave` round-trip on the same option surfaced the inserted labels —
  the localized PLP kept rendering master-language options. **Facet option labels require an app-pool recycle
  to go live**, so sequence any language work that includes them against a recycle window.
- **STANDING HAZARD: `ProductFieldOptionSave` WIPES that option's other-language rows.** The save replaces the
  option's translation set from a model carrying a single `Name`, so every other-language row is dropped —
  measured directly, and it fires on **normal admin use**: an editor tweaking one facet option in the UI
  silently destroys its localizations. **Re-apply the per-language names after any facet option edit**, and
  assert the `EcomFieldOptionTranslation` row count per option is unchanged across one.

## Minting the language ROW comes first, and a `400 "Unable to load query parameters"` means the row is missing

A translation write needs a row to write into, and the two creates work differently.

- **`ProductSave` writes exactly ONE `EcomProducts` row, the language it was called with.** It does not
  fan out to the other site languages, so a freshly created product is single-language. Measured on one
  host: 11 969 of 12 059 products had exactly 1 language row; the 90 with 3 were the ones a translation
  pass had explicitly minted. `ProductCreated` on a minted row is COPIED from the master, so it falsely
  suggests the rows were created together. **`ProductUpdated` is the field that tells the truth.**
- **Creating a multi-language product is a two-verb sequence.** `ProductNew`/`ProductSave`, then
  `ProductSetLanguages {Model:{ProductKeys:["<PROD>|ENU|"], LanguageIds:["ENU","ESU","FRC"],
  ActivateNewLanguages:true, CopyMainProduct:true, RemoveExistingLanguages:false, VariantId:""}}`. Assert
  the expected language-row count after any create that is meant to be multilingual, before attempting
  translation. (MCP `add_products_to_language` is the tool-side equivalent: it CREATES the layers and
  does not populate them.) **The rows it creates are empty in the language-independent columns too**
  [dw 10.30.8]: price 0, no number, no stock and no pictures, with no detail rows and no category field
  values in the new language, and a storefront in that language listed none of the products until those
  columns and rows were filled from the default-language rows and the index was rebuilt. Read the new
  language's rows back and assert a non-empty number and a price before any storefront check. **A patch
  sent straight after the add can answer succeeded and not land** [dw 10.30.8 · mcp 0.6.3-BETA]:
  `patch_products_safe {id, languageId, number}` answered `succeeded: 1` and the row stayed empty, and
  the same patch a few seconds later stuck. Read back after each patch and send it again until the
  value is there; why the first one is lost was not established.
- **`ProductCatalogGroupSave` cannot CREATE a catalogue-group language row.** It is an UPDATE path only:
  it resolves the target through `Dynamicweb.Ecommerce.Products.GroupService` keyed on
  (GroupId, LanguageId), and when no row exists for that language the resolve misses, the handler falls
  through without inserting, and it **still answers `{"status":"ok"}`**. Four shapes were measured, all
  `ok`, all zero rows inserted: `Model.LanguageId` set with the default `modelIdentifier`;
  `modelIdentifier` rewritten to `GROUP513|ESU`; `LanguageId` passed as a sibling command parameter; and
  `modelIdentifier` removed entirely. The recipes that appear to work with this verb only work because
  those groups already HAD the target language row. In product `save_group_translations` writes the
  language row (see the table below). A row created outside the tools sits behind the
  `Dynamicweb.Ecommerce.Products.GroupService` cache, so every read stays stale until that cache is
  flushed; after the flush `ProductCatalogGroupSave` works normally on the new row.
  `ProductCatalogGroupTranslationsSave` is the auto-translate action and needs a configured translation
  provider; `ProductCatalogGroupNew` requires a `ParentId` and mints a new group, not a language row.
  Out of product: [`recipes-pim.md`](../../dw-data-access/references/recipes-pim.md) "Minting a catalogue-group language row: the `EcomGroups` clone".
- **A `400 {"successful":false,"message":"Unable to load query parameters for query type: '<Verb>ById'"}`
  from any `*ById` query means the requested ROW does not exist, not that the parameters are wrong.**
  Measured on both `ProductById?Id=<new product>&LanguageId=ESU` and
  `ProductCatalogGroupById?Id=GROUP513&LanguageId=ESU`, while the identical shape returns 200 for an
  entity that has the language row. The message names the QUERY PARAMETERS, so it sends you probing
  `VariantId` / `ModelIdentifier` variants that cannot help. **Check for the row first.**

## Per-language PIM chrome IS writable: four verbs, three payload shapes

Field labels, group names, option labels and variant names all take a per-language write. Each surface
takes a DIFFERENT payload shape, and the wrong shape answers either a bare
"An error occurred invoking `<tool>`" with no field detail (MCP) or a 400 naming a property that is in
no read model (Management API), which is what makes this read as "there is no write path". All four
verified by SQL row counts on one 10.28.4 host:

| Surface | Verb | Payload | Verified |
|---|---|---|---|
| Category-field LABEL | no MCP tool; the Management API `ProductCategoryFieldTranslationSave` | a flat model of category, field, language and `Name`, where `Name` carries the LABEL | 160/160 rows, 0 failures, `EcomProductCategoryFieldTranslation` FRC rows appear |
| Catalogue-group NAME | MCP `save_group_translations` | `{translations:[{groupId, languageId, name}]}` | 56 succeeded, `EcomGroups` FRC rows 0 → 56 |
| Field-option LABEL | MCP `set_option_translations` | `{requests:[{fieldId:"ProductCategory\|<cat>\|<field>", optionValue, languageId, name}]}` | 88/88, `EcomFieldOptionTranslation` FRC rows 0 → 88 |
| Variant group / option NAME | MCP `save_variant_groups` / `save_variant_options` | a per-language `names` array of `{id, value}` where **`id` is the LANGUAGE id** | 5 groups + 40 options, `EcomVariantsOptions` FRC rows 0 → 40 |

- **The variant verbs take `{id: <languageId>, value: <name>}`, not the natural `{languageId, name}`**,
  and the natural shape fails with no diagnostic.
- **Both variant verbs are whole-entity replaces: read the current model first and APPEND the new
  language to `names`,** or the existing name is dropped. Assert the prior-language rows still exist
  afterwards.
- The category-field label has no MCP tool. Out of product: [`recipes-pim.md`](../../dw-data-access/references/recipes-pim.md) "Category-field label translations: `ProductCategoryFieldTranslationSave`".
- A **global** product field's label per language has no MCP tool either: `set_option_translations`
  covers list options only. A written label shows on the storefront only after an app-pool recycle
  [dw 10.30.8]. Out of product:
  [`recipes-pim.md`](../../dw-data-access/references/recipes-pim.md) "Global product-field label
  translations: `EcomProductFieldTranslation`".
- This covers the CHROME. Per-product field VALUES on a non-master language layer are a separate
  question, governed by `EcomProductField` flags (see the section above).

## Order / quote / cart state badges — `OrderStateTranslationSave` (no SQL needed)

State labels live in `EcomOrderStateTranslations`, which typically ships master-language rows only — so
localized customer-centre order lists render master-language badges and the fix *looks* SQL-only. It is not:
there is a first-class verb.

```
POST OrderStateTranslationSave { Model: { OrderStateId, LanguageId, Name, Description } }
```

One row per (state × language); on one pass 27 states × 2 languages = 54 rows, all read back from
`EcomOrderStateTranslations`. It covers order, quote and cart states alike (including the workflow-specific
and `cart_*` states). **Use the verb — do not reach for SQL on this table.** (`EcomOrderStates` *column*
changes such as `OrderStateColor` are a different surface — those are cached and owe a host restart.)

## Adding a new language — the platform steps

1. **Verify framework readiness** — does the host have countries/currencies/area set up? Check `EcomLanguages` for the default row first.
2. **Create the new EcomLanguage row** with `save_languages` (or in the admin UI: Settings → Ecommerce → Languages → "+ New").
3. **Translate group names** first (groups must be translated so the navigation tree localizes) — see the group-translation null gotcha above. Use `save_groups` plus `save_group_translations` with the target `languageId`.
4. **Create the language versions** with `add_products_to_language`, then fill the number, price and the other language-independent values the new rows lack ([Minting the language ROW](#minting-the-language-row-comes-first-and-a-400-unable-to-load-query-parameters-means-the-row-is-missing)). Assert: reading the products back with `languageId=<new>` gives a non-empty number on every row, retried as that section says.
5. **Unlock per-language editing on every field the translation writes**, before the first translated value: `update_product_fields` with `allowChangesAcrossLanguages: true` per field, or the seed in [Enable per-language editing](#enable-per-language-editing-on-standard-fields-one-time-seed), then restart the host. Assert: a `patch_products_safe` of one field on one product with `languageId=<new>` succeeds and reads back; the refusal text means the field is still locked.
6. **Translate product name + short description** via `update_products`/`patch_products_safe` with `languageId=<new>`. A field left locked shows the default-language value in every language ([What the storefront shows](#what-the-storefront-shows-when-a-products-translation-is-missing)); a field unlocked and left empty shows nothing.
7. **Rebuild the index** + run `build_assortments` if assortments are in play.
8. **Do NOT sweep the unused `EcomLanguages` rows.** Currency records are per language: every unused
   locale still owns **11 `EcomCurrencies` rows**, and individual locales carry more (one host: `DAN`
   also owned 7 shippings and 2 payments, `ESM` owned an `EcomShopLanguageRelation`). Deleting a locale
   cascades into the currency table. On the measured host 16 of 20 locales were unused by products,
   groups and areas and **none was cleanly removable**. Broken cultures (a locale row pointing at an
   unrelated culture) are cosmetic in the picker and not worth the cascade. Count
   `EcomCurrencies` / `EcomShippings` / `EcomPayments` per `LanguageId` before proposing any deletion,
   and expect the answer to be "leave them".
9. **Wire the area** to the new language as a SECOND language layer — on the area side you need a sibling `Area` row with `AreaEcomLanguageId=<langId>` so the storefront actually serves the translated values. The content-side language-layer flow (website language + `LanguageSelector`) is covered by [dw-content-modelling](../../dw-content-modelling/SKILL.md).

## Cross-references

- [dw-content-modelling](../../dw-content-modelling/SKILL.md) — the area / content side of the same picture; how to add a website language layer + wire the `LanguageSelector` paragraph type so the frontend can actually switch.
- Official Dynamicweb doc: `https://doc.dynamicweb.dev/manual/dynamicweb10/products/concepts/localization.html`
