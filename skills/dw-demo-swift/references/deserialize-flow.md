# deserialize-flow.md

## Contents

- [1. Prerequisites](#1-prerequisites)
- [Design-package deploy (before any deserialize)](#design-package-deploy-before-any-deserialize)
- [2. Step 0 — Discover project context](#2-step-0--discover-project-context)
- [3. Step 1 — Stage baseline YAML from the demo's baselines folder](#3-step-1--stage-baseline-yaml-from-the-demos-baselines-folder)
- [4. Step 2 — POST against running host](#4-step-2--post-against-running-host)
- [5. Strict-mode contract](#5-strict-mode-contract)
- [6. Identity model](#6-identity-model)
- [7. Post-deserialize host restart guidance](#7-post-deserialize-host-restart-guidance)
- [8. Mandatory next step](#8-mandatory-next-step)
- [9. Known schema-drift workaround (Swift 2.4 layers ↔ DW10)](#9-known-schema-drift-workaround-swift-24-layers--dw10)

> Deserialize the Swift layers (framework-only `base` + the `surface-swift` content surface) from the demo's own `<demo-root>\distribution\layers\` checkout into the per-demo project DB. Uses the DW Serializer + Management API. Strict mode is on by default — failures surface as `CumulativeStrictModeException`. Always followed by [`integrity-sweep.md`](integrity-sweep.md).
>
> **Scope: Swift demos only.** PIM demos start from a blank/fresh DB and skip this flow entirely. This file is owned by `dw-demo-swift`; the underlying Serializer install + background reference live in `dw-demo-base/references/serializer-reference.md`.

## 1. Prerequisites

`dw-demo-base` setup is complete:

- [`../../dw-demo-base/references/setup-checks.md`](../../dw-demo-base/references/setup-checks.md) is green (NODE_TLS_REJECT_UNAUTHORIZED, .NET SDK, ProjectTemplates, SQL Express all probed and resolved).
- The Distribution has been **cloned** (`justdynamics/Truvio.Commerce.Distribution`, or the `$env:DW_DISTRIBUTION_REPO` mirror override when set) and pulled `--ff-only` up to `origin/main` into the demo's own `distribution\` folder (see §3 — the staging snippet clones + fast-forwards on first run). **Main IS the version**: consume the latest gate-proven `main` (assert `layers/INDEX.json` `gateProven` is present) and compose the edition's layers from the live `INDEX.json` `layers` entries. The reproducibility pin is the resolved commit SHA, recorded in `CUSTOMISATIONS.md`.
- [`../../dw-demo-base/references/scaffold.md`](../../dw-demo-base/references/scaffold.md) produced a running `Dynamicweb.Host.Suite` (port reachable, host responds at `/admin`).
- [`../../dw-demo-base/references/mcp-setup.md`](../../dw-demo-base/references/mcp-setup.md) verification gate passed (`claude mcp list` shows `dynamicweb-commerce-mcp ✓ Connected` AND in-conversation `ToolSearch +dynamicweb` returns >200 tools).
- **The DW Serializer is installed in the host** per [`../../dw-demo-base/references/serializer-reference.md`](../../dw-demo-base/references/serializer-reference.md) "Installation" section (the `Truvio.Commerce.Serializer` NuGet package added as a `PackageReference` + restored, `Files/System/Serializer/Serializer.config.json` staged, host restarted). This is a one-time-per-host step.
- A Management API bearer token has been captured via `AskUserQuestion` in the current conversation. Format: `CLAUDE.<hex>`. Token lives in conversation state, never persisted to disk. Do not write the token to any file.

If any of those are unmet, return to the relevant reference before attempting a deserialize. A deserialize against a half-wired host is the fastest way to corrupt a demo's state silently.

## Design-package deploy (before any deserialize)

The surface's content predicates reference `Swift-v2_*` item types. Their XML definitions ship **with the `surface-swift` layer itself** (`layers/surface-swift/itemtypes/` — 128 `ItemType_Swift-v2_*.xml` files); copy those into the host's `wwwroot/Files/System/Items/` as part of staging (§3). The **Swift design package clone** still supplies everything else on disk — Designs, Styles, icons. Deploy both BEFORE running the deserialize — without the item-type XMLs on disk every page row fails with `Unable to resolve the item type. The item cannot be saved.` (see §9.1).

**Source.** A local clone of `https://github.com/dynamicweb/Swift` (the demo's Swift release tag, e.g. `v2.4.0`). Clone it into `<demo-root>\dw-swift\`, or reuse an existing local clone if one is already on the machine.

**Build first.** The repo ships only source SCSS/JS — `Assets/css/` and `Assets/js/` are gitignored. Run `npm install` then `npm run build` in the Swift clone BEFORE copying assets (`node_modules/` is per-machine — rebuild on each machine). Verify post-build: `Files/Templates/Designs/Swift-v2/Assets/css/swift.css` (~340KB) and `Assets/js/swift.js` (~45KB) plus `Assets/lib/` (Bootstrap/htmx/Alpine vendored deps, 200+ JS files) all exist on disk. Skipping the build leaves the storefront unstyled — pages render text-only with broken layout because every Swift template references `/Files/Templates/Designs/Swift-v2/Assets/css/swift.css` which 404s.

**Copy list.**

From the **`surface-swift` layer** (`<demo-root>\distribution\layers\surface-swift\`) to the host's `wwwroot/`:

- `itemtypes/*.xml` → `Files/System/Items/` (the 128 item-type definitions the content predicates need — the surface owns them; they are no longer sourced from the design-package clone)

From the **Swift clone** (`<demo-root>\dw-swift\`) to the host's `wwwroot/`:

- `Files/Templates/Designs/Swift-v2/`
- `Files/System/Styles/` (this lands `ColorScheme.config` ONLY — see the theme-staging step below)
- `Files/Images/Icons/` (~80 SVGs incl. `Flags/` and `LoginProviders/` — the set integrity-sweep Check 6 verifies; verified present in the Swift clone. These stock icons are also what `theme-default`'s opt-in nav icons bind to — see [`header-menu.md`](header-menu.md))

**Stage the theme's Style assets (mandatory — the Swift clone ships none).** The Swift repo's
`Files/System/Styles/` contains only `ColorSchemes/ColorScheme.config` — NO `<id>.{json,css}`
pairs — while the surface's serialized `Area` rows arrive wired to
`AreaColorSchemeGroupId='swift'` / `AreaButtonStyleId='buttons'` / `AreaTypographyId='fonts'`.
`TryGet*Style` fails silently when the file behind an id is absent (the empty-state pitfall,
[`component-system-and-reskin.md`](../../dw-swift-building/references/component-system-and-reskin.md) §7), so a
host built without this step renders every page in the browser's serif fallback with unstyled
buttons and a `Styles/Buttons/buttons.css` 404 — and it looks "almost right", which is exactly
why it ships unnoticed. Stage `theme-default`'s three pairs
(`ColorSchemes/Buttons/Typography` `default.{json,css}`) per
[`styles-assets.md`](styles-assets.md) and rewire the Areas to `default` (keep
`AreaColorSchemeId='light'`). Verify: the home page `<head>` emits all three
`/Files/System/Styles/{ColorSchemes,Buttons,Typography}/…css` links and each returns 200 —
integrity-sweep Check 8 owns the gate.

**Repositories skip rule.** For `Files/System/Repositories/`, copy **everything EXCEPT `ProductsBackend/` and `ProductsFrontend/`** — those two index Swift's bike-demo custom fields (`PlantHardiness`, `BikeFrameSize`, plant/bike-specific facets, etc.). Copying them into a host whose products use a different data-model causes `BuildIndex` Full to fail with "field not found in products" — the index builder validates every field reference against the live `EcomProductCategoryField` table. The other Swift-shipped indexes (`Content/`, `Files/`, `Post/`, `Secondary users/`) are demo-data-agnostic — they index Pages/Files/blog Posts/Users via standard fields plus item-type fields that DO resolve cleanly; copy those alongside. Hand-write a per-demo Products index targeting the demo's actual data-model fields instead — see [`../../dw-demo-pim/references/canonical-setup-order.md`](../../dw-demo-pim/references/canonical-setup-order.md) Step 16. (For PIM-data + Swift-frontend hybrid demos with N categories × M custom fields each, pick 5-10 demo-relevant fields per category for the index — not the full set; index size is rarely the constraint, but maintenance and admin-UI clarity are.)

**Catalog-paragraph path rewrite — the fallback, not the default.** `ProductsFrontend` is the storefront repository name, and the repository question has one home: [`../../dw-demo-pim/references/canonical-setup-order.md`](../../dw-demo-pim/references/canonical-setup-order.md) Step 17 "Storefront catalog query". Check whether the host's Swift design package already shipped `Files/System/Repositories/ProductsFrontend/`, and author it there if it did not. The `eCom_ProductCatalog` paragraphs from the Swift baseline reference `/Files/System/Repositories/ProductsFrontend/Products.query` and `Products.facets` in their `ParagraphModuleSettings` XML, so keeping the name is the cheap path.

Only when a host genuinely cannot carry a `ProductsFrontend/` repository, repoint the paragraphs at the repository it does carry. This rewrites shipped content across every catalog paragraph on the host, so treat it as a last resort:

```sql
UPDATE Paragraph SET ParagraphModuleSettings =
  REPLACE(REPLACE(ParagraphModuleSettings,
    '/Files/System/Repositories/ProductsFrontend/', '/Files/System/Repositories/Products/'),
    '/Files/System/Repositories/ProductsBackend/',  '/Files/System/Repositories/Products/')
WHERE ParagraphModuleSettings LIKE '%ProductsFrontend%' OR ParagraphModuleSettings LIKE '%ProductsBackend%';
```

Restart the host so the paragraph-settings cache reloads. Touched paragraphs are typically the Shop module on Page "Shop", an Express-Buy module, and the Search field's QueryPublisher.

**Local installs only**: on a hosted install, repoint each paragraph with MCP `set_module_settings` (read back with `get_module_settings`), then restart through the CloudHosting `recycle.txt` control file.

**Card-template path mismatch in `Swift-v2_ProductComponentSlider`.** Swift v2.3.0 ships card templates (`Card.cshtml`, `CardCover.cshtml`, `CardCoverFull.cshtml`, `CardCoverNavInline.cshtml`) at `Files/Templates/Designs/Swift-v2/Paragraph/Swift-v2_Slider/`, but the slider's `RenderRazorTemplate` resolver looks for them at the legacy path `Files/Templates/Paragraph/<filename>`. Symptom: slider div renders the inline error `Template file not found (in RenderRazorTemplate()): ...\Files\Templates\\Paragraph\CardCoverNavInline.cshtml` (note the literal `\\`). Fix: copy the four card files to `Files/Templates/Paragraph/` so the legacy resolver path resolves: `Copy-Item "<host>/wwwroot/Files/Templates/Designs/Swift-v2/Paragraph/Swift-v2_Slider/*.cshtml" "<host>/wwwroot/Files/Templates/Paragraph/" -Force`. No host restart needed — Razor template resolution is per-request.

## 2. Step 0 — Discover project context

The flow needs three values per project. Read them, never hardcode (the discover-from-project-files rule).

### 2.1 `$port` — HTTPS port from `launchSettings.json`

Use the same snippet documented in [`../../dw-demo-base/references/mcp-setup.md`](../../dw-demo-base/references/mcp-setup.md) Section 1 (port-discovery from `Dynamicweb.Host.Suite/Properties/launchSettings.json`). That reference is the single source of truth for port discovery; do not duplicate it here.

After running that snippet, `$port` is populated for use in Section 4 and downstream.

### 2.2 `$db` — Database name from `GlobalSettings.Database.config`

```powershell
$cfg = Get-Content "Dynamicweb.Host.Suite/GlobalSettings.Database.config" -Raw
if ($cfg -match '(?:Database|Initial Catalog)\s*=\s*([^;"<]+)') {
  $db = $Matches[1].Trim()
} else {
  $db = Split-Path -Leaf (Get-Location)  # fallback per PIM-skill discovery rule
}
Write-Host "Discovered DB: $db"
```

### 2.3 `$token` — Management API bearer token (via `AskUserQuestion`)

Captured via `AskUserQuestion` in the current conversation. Format: `CLAUDE.<hex>`. Keep in conversation state only; never persist. The token is a credential and must not be committed, logged to a file, or echoed into a transcript that survives the session.

## 3. Step 1 — Stage baseline YAML from the demo's baselines folder

Layer path resolution: every layer path resolves under the demo's own `<demo-root>\distribution\layers\<name>\` folder — the per-demo clone of the Distribution repo (URL from `$env:DW_DISTRIBUTION_REPO`, default below), pulled `--ff-only` up to `origin/main`. No hardcoded machine-wide literals.

**The Serializer reads from `Dynamicweb.Host.Suite/wwwroot/Files/System/Serializer/SerializeRoot/<replace|merge>/`** (joined from `outputDirectory: "Serializer"` in `Files/System/Serializer/Serializer.config.json` + `outputSubfolder` per mode). The demo's `distribution\layers\base\` folder is the **checked-out/staging copy only** — the deserialize endpoint never reads it. The snippet below copies `layers\base\` INTO `SerializeRoot/`; that copy step is what makes the content visible. Skipping the copy (or pointing the flow at `layers\base\` directly) silently no-ops — any "121 updated" you then see comes from whatever else is already in `SerializeRoot/replace/` (typically a previous serialize roundtripping itself). Verified during a Swift2 baseline import — the original recipe pointed at the source tree and silently no-op'd.

**Layer shape — the base split (Swift 2.4).** The staging story is a **two-layer composition**, not a single base tree:

- **`base` (kind base) is FRAMEWORK-ONLY.** A replace-only tree (`fragmentModes: ["replace"]`): `replace/_sql/` ships 16 framework SQL sets (EcomCountries, EcomCountryText, EcomCurrencies, EcomLanguages, EcomShops, EcomShopGroupRelation, EcomShopLanguageRelation, EcomPayments, EcomShippings, EcomMethodCountryRelation, EcomVatGroups, EcomVatCountryRelations, EcomOrderFlow, EcomOrderStates, EcomOrderStateRules, AccessUser) plus the machine-readable `base.contract.json` and SQL-predicate config. It ships **zero content, zero pages, zero item types, zero catalog** — a `base`-only deserialize lands an empty storefront skeleton by design.
- **`surface-swift` (kind surface) carries ALL Swift content.** The one `Swift 2` area in `replace/_content/` and `merge/_content/` (the second Swift area and its language were dropped from the Distribution in surface-swift 1.2.0 — assert an area count of 1 after deserialize, not 2), `UrlPath` in `replace/_sql/`, and its **own item-type XMLs** (`itemtypes/` — 128 `ItemType_Swift-v2_*.xml`). Content-scoped contract bits (content areas, langPrefix, navDepth obligation, page anchors, protected item types) live in its `surface.contract-notes.json`.
- **`sample-data` (kind sample-data) ships ALL demo content as SQL:** `merge/_sql/catalog.sql` (products / groups / prices) + `merge/_sql/identities.sql` (buyer + CSR). Editions activate it via `sampleData: true` (e.g. `swift-demo`); otherwise author the catalog **per-demo** via the PIM modelling recipes ([`../../dw-demo-pim/SKILL.md`](../../dw-demo-pim/SKILL.md)) — do not expect base or surface to supply products (each demo tailors its own catalog rather than inheriting a pre-baked store).

**Composition order: base → sample-data catalog → content surface(s) → feature fragments.** Features FK into surface-carried areas, so the surface must land before any feature fragment. The surface's area YAML hardcodes `"AreaEcomShopId": "SHOP1"` and `"AreaEcomCountryCode": "DE"` as **string FKs** that resolve against the framework rows the base pass lands. **Mode-semantics warning for PIM-curated hosts:** framework rows travel in `replace`, and `replace` is **source-wins** — the base layer's SHOP1/DE/EUR/LANG1 rows UPDATE matching rows already in the target. A host with hand-curated framework rows is therefore NOT automatically preserved: review (and if needed trim) `replace/_sql/` against the target's curated framework data before deserializing.

**Version facts (current cycle):** Swift **2.4** on DW **10.28.1-PreRelease** — the editions (`swift-demo`, `base-only`, `headless-demo`, `dap-portal`) are attested proven on that pair; a stable-release re-prove is pending. The Distribution supports the latest Swift release only and rolls forward with it.

**Do not pull here — assert the scaffold SHA.** The scaffold pass owns the Distribution checkout and
recorded its SHA in `CUSTOMISATIONS.md` as the build's reproducibility stamp
([`dw-demo-base/references/scaffold.md`](../../dw-demo-base/references/scaffold.md) "This pass owns
the checkout"). Read `git -C $dist rev-parse HEAD`, compare it with the recorded stamp, and **stop**
on a mismatch with "distribution checkout moved since scaffold, <recorded> -> <current>" rather than
continuing on layer content the earlier passes never saw. The clone branch below stays only for a
checkout that does not exist yet; record its SHA as the stamp if this is the first pass to run.

```powershell
$demoRoot = (Get-Location).Path                    # the demo project root
$dist     = "$demoRoot\distribution"               # the demo's own Distribution checkout
if (Test-Path "$dist\.git") {
  git -C $dist pull --ff-only origin main             # main IS the version — fast-forward to the gate-proven tip
} else {
  # Clone the single Distribution repo ($env:DW_DISTRIBUTION_REPO, owner/name form, only overrides the public default).
  # See base SKILL "Layer resolution" — pin origin/main + read layers/INDEX.json, never a tag.
  $repo = if ($env:DW_DISTRIBUTION_REPO) { $env:DW_DISTRIBUTION_REPO } else { "justdynamics/Truvio.Commerce.Distribution" }
  git clone "https://github.com/$repo" $dist          # base + surface-swift + sample-data + ... + INDEX.json all present
}
$index = Get-Content "$dist\layers\INDEX.json" -Raw | ConvertFrom-Json
if (-not $index.gateProven) { throw "INDEX.json has no gateProven marker — main is not gate-proven; do not deserialize." }
Write-Host "On main $(git -C $dist rev-parse --short HEAD) — record the commit SHA in CUSTOMISATIONS.md (reproducibility stamp)"
$serializeRoot = "Dynamicweb.Host.Suite/wwwroot/Files/System/Serializer/SerializeRoot"
$layers = @('base','surface-swift')               # every layer the edition composes, in composition order
# Trees 1 + 2: the mode YAML with ONE merged <mode>-manifest.json per mode, plus the union
# predicate config. Never Copy-Item the mode trees layer by layer: every layer ships its own
# replace-manifest.json / merge-manifest.json at the same path, so the last layer's manifest
# wins and the run silently covers that layer only. Dry run first (no -Apply), read the
# per-layer entry counts, then re-run with -Apply. Add -AreaId <local area id> when the content
# lands in an area whose id differs from the shipped areaId.
$skill = '<path to the installed dw-demo-swift skill>'
pwsh -NoProfile -File "$skill/scripts/Merge-DwLayerManifests.ps1" -DistributionRoot $dist `
  -Layer ($layers -join ',') -SerializeRoot $serializeRoot `
  -SerializerConfigPath "Dynamicweb.Host.Suite/wwwroot/Files/System/Serializer/Serializer.config.json" -Apply
if ($LASTEXITCODE -ne 0) { throw 'Layer staging failed its asserts; do not deserialize.' }
foreach ($layer in $layers) {
  # Tree 3 — item-type XMLs of EVERY composed layer, BEFORE deserializing. A running host
  # does not pick them up: restart it before the first dry run (step 3 below).
  if (Test-Path "$dist\layers\$layer\itemtypes") {
    Copy-Item "$dist\layers\$layer\itemtypes\*.xml" `
      "Dynamicweb.Host.Suite/wwwroot/Files/System/Items/" -Force
  }
  # Tree 4 — templates of EVERY composed layer, preserving their sub-paths.
  if (Test-Path "$dist\layers\$layer\templates") {
    Copy-Item -Recurse "$dist\layers\$layer\templates\*" `
      "Dynamicweb.Host.Suite/wwwroot/Files/Templates/" -Force
  }
}
# The base+surface deserialize lands framework + all Swift content and an EMPTY catalog — run the
# sample-data layer's merge/_sql (activated via an edition's sampleData: true), or author
# the catalog per-demo via dw-demo-pim.
```

**Stage FOUR trees per composed layer, not one.** A layer is `<mode>/` YAML *plus three sibling
directories*, and a composer that copies only the mode trees leaves the other three unstaged with no
error anywhere: the compose step reports `conflicts: []` and `silentNoOpLayers: []`, and the gap
surfaces later as a deserialize failure or a blank storefront region. Run these four steps in order,
for **every** layer the edition composes (feature layers included), before the first POST:

1. **Mode YAML** — stage `<layer>/replace/` and `<layer>/merge/` into `SerializeRoot/<mode>/` with
   the manifests **merged, never copied** ([`Merge-DwLayerManifests.ps1`](../scripts/Merge-DwLayerManifests.ps1),
   a port of the Foundry edition composer's manifest merge). *Assert:* the staged manifest's entry
   count per mode equals the sum of the composed layers' own manifest entries (minus replace
   overrides the script names), each staged manifest names only files the composed tree stages (checked on the union of the layers, never per layer: a feature layer's manifest may name the area and ancestor page documents another composed layer ships), and the first
   Replace dry run reports that same count. The failure this catches is silent: with a per-layer
   copy loop, base + `surface-swift` staged one manifest of 2 entries against a config of 18
   predicates, and the dry run answered 0 failed for the 2 it ran
   [dw 10.28.11 · mcp 0.6.0].
2. **`config/`** — stage the layer's predicate config to
   `Files/System/Serializer/Serializer.config.json`. When more than one composed layer ships a
   config, the staged file is the **union** of their `predicates` lists in composition order (a name
   collision across layers is an authoring bug, not something to resolve here), with both exclude
   maps deep-unioned (the staging script's `-SerializerConfigPath` writes exactly this union). *Assert:* `GET /Admin/Api/SerializerSettings` returns `needsSetup: false` and a
   `predicatesSummary` whose replace + merge counts equal the union count — a composed edition that
   still reports `{"needsSetup":true,"configFilePath":""}` has staged no config at all.
3. **`itemtypes/`** — copy every composed layer's `itemtypes/*.xml` into `Files/System/Items/`.
   *Assert:* for every `itemType` named in the staged YAML there is a matching
   `Files/System/Items/ItemType_<name>.xml`. A missing one fails exactly one entry at merge time with
   `ERROR deserializing paragraph <guid> on page <n>: Unable to resolve the item type. The item cannot
   be saved.` — a feature layer's own item type is the usual culprit, because the paragraph that uses
   it travels in the *content* surface while the XML ships with the *feature* layer.
   **Then restart the host before the first dry run.** DW creates the item-type backed columns and
   `ItemType_*` tables at host startup from `Files/System/Items/*.xml`, so XMLs copied onto a
   running host are not there yet. The failure shape is a strict-mode schema-drift list:
   `Invalid column name '<field>'` for fields a staged XML added to an existing type, and
   `Invalid object name 'ItemType_<name>'` for a type that is new to the host; one measured run
   failed 7 entries this way and passed with 0 failed after a restart
   [dw 10.28.11 · mcp 0.6.0]. Restart with the host-lifecycle script
   ([`host-lifecycle.md`](../../dw-demo-base/references/host-lifecycle.md)), then *assert* the
   `ItemType_*` table of every staged type exists before the first POST.
4. **`templates/`** — copy every composed layer's `templates/**` into `Files/Templates/**`, preserving
   sub-paths. *Assert:* every path under each layer's `templates/` exists under `Files/Templates/`.
   Missing templates do **not** fail the deserialize; they surface afterwards as a blank or erroring
   storefront region, so this assert is the only thing that catches them.

**Pre-import: re-serialize before merging baseline YAML.** If the target host has any pre-existing predicates (e.g. `"Content - <ExistingArea>"`), POST `/Admin/Api/Serialize` FIRST so the replace folder reflects current DB state. Otherwise the deserialize will revert any in-DB changes you made since the last serialize (we hit this in practice: a recent area-rename via API was reverted by re-applying stale YAML for the old area name). After serializing, also delete any folders in `_content/` whose name matches a stale area name — `Serialize` writes the current name's folder but does NOT clean the old one (e.g. `_content/<old-area-name>/` survives a rename to `_content/<new-area-name>/`).

**Renaming an Area re-slugs its frontend URLs.** The area name drives the URL segment, so renaming an Area changes the public URL of every page under it — any bookmark / link / cheat-sheet URL built against the old slug then 404s. Settle the area name **before** publishing links or building the demo's URL list, not after; if a rename is unavoidable late, re-capture the affected URLs.

**Predicate config: each `_content/<AreaName>/` folder needs a matching predicate.** Add a content predicate to `Files/System/Serializer/Serializer.config.json` per area you want imported:
```json
{
  "name": "Content - <Area Name>",
  "providerType": "Content",
  "areaId": <numeric area id in target DB>,
  "path": "/", "pageId": 0,
  "excludes": [], "serviceCaches": [], "xmlColumns": [],
  "excludeFields": [], "excludeXmlElements": [], "excludeAreaColumns": [],
  "includeFields": [], "resolveLinksInColumns": [], "acknowledgedOrphanPageIds": []
}
```
**`areaId` must be > 0** — the validator rejects `0` with `"deploy.predicates[N] is missing required field 'areaId' (must be > 0)"`. For NEW areas not yet in target (e.g. importing Swift2.2's "Swift 2" area onto a host that doesn't have it), pre-create a stub area first via `POST /admin/api/AreaSave` with `Id: 0, Name: "<area name>", ItemType: "Swift-v2_Master", LayoutTemplate: "Designs/Swift-v2/Swift-v2_Page.cshtml"` (and other Swift defaults), capture the assigned numeric id from the response, set the predicate's `areaId` to it, then deserialize. The deserialize will populate the area's pages + paragraphs from the YAML; GUID identity ensures the YAML's `areaId: <GUID>` survives the local numeric-id assignment.

**`excludeAreaColumns` governs serialize-OUT, not deserialize-IN.** The `excludeAreaColumns` field in the predicate above controls which `Area` columns get *written to* `area.yml` when you serialize; it does NOT suppress `source column [Area].[<col>] not present on target schema` drift when *applying* an `area.yml` captured on an older platform to a newer host. Setting it has no effect on an inbound deserialize. Working recovery when an older baseline's `area.yml` carries a column the newer host's schema no longer has: strip the offending column lines from the **staged** copy (`Files/System/Serializer/SerializeRoot/replace/_content/<Area>/area.yml`), never from the checked-out original under `distribution\layers\base\`, then re-POST. Baselines captured on older DW versions can legitimately carry a few such Area columns on a newer host — see the failure-pattern entry in [`../../dw-demo-base/references/serializer-reference.md`](../../dw-demo-base/references/serializer-reference.md) ("source column ... not present on target schema").

**No recycle after editing `Serializer.config.json`** — on serializer 0.9.0-beta the config loader runs on the request path, not at host start-up. Confirm an edit with `GET /Admin/Api/SerializerSettings` on the same worker process: a host that answered `{"needsSetup":true,"configFilePath":""}` before the write answers `needsSetup: false` with the resolved `configFilePath` and a `predicatesSummary` immediately after it. A recycle buys nothing here and costs the whole ready-again wait on every config edit.

**Strategy note (verified during a Swift2 baseline import):** Two strategies were considered —

- **(a)** Copy YAML directly into `Dynamicweb.Host.Suite/wwwroot/Files/System/Serializer/SerializeRoot/replace/` (this snippet — verified working).
- **(b)** ~~Configure `Serializer.config.json` `outputDirectory` to point at the checked-out layer copy.~~ **This does not work: `outputDirectory` is not consulted on the deserialize path at all** — the engine resolves what to run from `SerializeRoot/<mode>/<mode>-manifest.json` under the default root, whatever the config says, so a run pointed elsewhere quietly deserializes whatever the default root still holds. Copy the tree in (a), and to scope a run to one entry swap the **manifest**, per [`../../dw-demo-base/references/serializer-reference.md`](../../dw-demo-base/references/serializer-reference.md) "Deserialize is driven by the MANIFEST".

**Single canonical layer paths:** `layers/base` (framework-only) and `layers/surface-swift` (all Swift content) resolve under `<demo-root>\distribution\layers\`. Per-demo customer-flavoured catalogs are authored on top (via the `sample-data` layer, the `swift-demo` edition, or dw-demo-pim), never by forking the base or surface layers. Legacy content-only `Swift2.2` baselines and the pre-split "scaffolding-only base" (content inside `layers/base`) predate this model and are no longer the default.

## 4. Step 2 — POST against running host

> **The call shape lives in one place.** `Deserialize` is invoked with `Mode` in a flat JSON body, and the canonical snippet, the dry-run gate, the response shape and the engine/platform floors are owned by [`../../dw-demo-base/references/serializer-reference.md`](../../dw-demo-base/references/serializer-reference.md) "Invocation — one shape". Read it before the first POST and call it from there; this section owns only the *sequence* and what each pass lands in a Swift build.

**Two passes, replace first then merge**, each a separate `Deserialize` call carrying `Mode` in its body (`Replace`, then `Merge`) — run each as a dry run first and gate on the entry count, per the reference. A run reads only its own mode subfolder, so a `Mode` that names a subfolder §3 did not stage returns `Mode subfolder not found` or `<path> contains no YAML files`: a staging fault, fixed in §3, never worked around by changing the call.

With base + surface-swift staged (§3), the **replace** pass lands the base's framework `_sql/` plus the surface's areas/pages/UrlPath (source-wins); the **merge** pass applies the surface's `merge/_content/` rows. Neither layer carries a catalog — the storefront comes up with an **empty catalog by design**; that is expected, not a missing-products failure. Run the `sample-data` layer's `merge/_sql` (activated via the `swift-demo` edition's `sampleData: true`) or author the catalog per-demo via [`../../dw-demo-pim/SKILL.md`](../../dw-demo-pim/SKILL.md). (The two-pass mechanic matters beyond the base build: feature-pack fragments deserialize in `merge` mode — see [`pack-activation.md`](pack-activation.md).)

**On a host whose `Area` table is still empty, the dry run of the replace pass answers 400 and that 400 is expected.** The escalated warnings read `Warning: Area with ID <n> not found. Skipping entry 'content/area-<n>...'`, and the content entries report `C0 U0 S0 F0`, because a dry run never writes and the content provider resolves the area by id before applying `area.yml`. Read the escalated list: when it contains only that warning, proceed to the live run with the same body and `IsDryRun: false` — it creates the area and returns 200. The pattern and its assert are in [`../../dw-demo-base/references/serializer-reference.md`](../../dw-demo-base/references/serializer-reference.md) "Strict-mode false positives".

Each pass returns HTTP 200 with `0 failed` on success; on failure it returns 4xx whose body carries the `CumulativeStrictModeException` detail. (A content-only legacy `Swift2.2` baseline ships no `merge/` tree, so the merge pass is a no-op there. Neither `base` nor `surface-swift` ships a sample catalog, so the merge pass lands no products — the catalog comes from `sample-data` or is authored per-demo, never deserialized from base/surface.)

**Keep strict mode on; never disable it** by passing a `strictMode` query parameter or body field set to a falsy value. Strict mode is the first line of defence (FK orphans, missing templates, cache failures, schema drift). Disabling it produces a deserialized DB that *looks* succeeded but is silently inconsistent — the deserialize-blind failure mode in its purest form.

If the POST returns 4xx with a `CumulativeStrictModeException` body, the body itself is the diagnostic. Read the listed FK orphans / missing templates / schema drift entries; the fix is almost always upstream (the baseline YAML), not on the host. Cross-check the checked-out `base` layer's tag against the host's DW10 version (the baseline-drift self-diagnosis rule).

## 5. Strict-mode contract

For internals (where each category is detected in source), see [`../../dw-demo-base/references/serializer-reference.md`](../../dw-demo-base/references/serializer-reference.md).

Strict mode raises four categories of failure as `CumulativeStrictModeException`:

1. **FK orphans** — references to GUIDs that don't exist in the deserialized graph.
2. **Missing templates** — `EcomFeed` / `EcomShop` rows referencing template paths that don't exist on disk.
3. **Cache failures** — DW caches that fail to invalidate or rebuild during the deserialize.
4. **Schema drift** — YAML schemas that don't match the current DW10 EF model.

The integrity sweep ([`integrity-sweep.md`](integrity-sweep.md)) — specifically Check 1 (delegated to strict mode) and Check 4 (template-reference walk) — adds defense-in-depth. Strict mode covers most cases; the sweep covers DW10-specific completeness rules and GUID dedup that strict mode does not detect.

## 6. Identity model

GUID-based identity. Cross-environment `Default.aspx?ID=N` rewriting is handled by Serializer automatically — `ID=` query parameters in YAML are resolved against the destination DB's GUID-to-numeric-id mapping at deserialize time, so the same baseline can be deployed to a fresh DB or to one with existing rows without manual ID surgery.

Use **`replace`** mode for the base deserialize (base overwrites target). **`merge`** mode is for additive cases — out of scope here; the merge-mode contract is documented in the Serializer README + [`../../dw-demo-base/references/serializer-reference.md`](../../dw-demo-base/references/serializer-reference.md), and a follow-up reference can be authored if a per-demo additive seeding step is needed.

## 7. Post-deserialize host restart guidance

Serializer invalidates caches as part of the strict-mode contract — host restart is **not** mandatory. **BUT** a `BuildIndex` afterwards **IS** mandatory (post-deserialize index staleness) — run it by the `.index` Build Name, twice for a 2-instance index, per [`integrity-sweep.md`](integrity-sweep.md) Check 5.

If a host restart turns out to be necessary in practice (for a category not covered by strict mode's cache-invalidation contract), document it in the per-demo `CUSTOMISATIONS.md` so the deviation is visible to the next deserialize on this machine.

### Mandatory consumer obligation — bind the area's commerce columns (DW 10.28+)

After the deserialize (and before declaring the storefront correct), **bind `AreaEcomCurrencyId` and `AreaEcomLanguageId` explicitly on every content area, then restart the host**. This was always documented as a consumer obligation; on **DW 10.28+ it is mandatory in practice**: the platform resolves an **unbound** area's currency from the area **CULTURE**, not from `CurrencyIsDefault` — an `en-US`-culture area silently prices in **USD** (currency-conversion surprises in cart/checkout on a EUR demo), even though EUR is the default currency. Bind the area currency explicitly; never rely on the fallback:

```sql
UPDATE Area SET AreaEcomCurrencyId = 'EUR', AreaEcomLanguageId = 'LANG1'
WHERE AreaId = <area>;  -- then restart the host (Area rows materialise at startup)
```

**`AreaEcomShopId` is the third column, and it has a precondition the other two do not: bind it only after every browsable group carries a shop relation.** A bound shop makes the platform enforce group-in-shop on every product page, and a subgroup with no `EcomShopGroupRelation` row of its own answers HTTP 200 with a `dw-error` block where the catalogue app should be (`NullReferenceException` in `IsGroupInCorrectShop`, from `RenderProduct`); the PDP addressed through a top group renders, the same product through its subgroup does not, and every PDP probe on that path goes red at once. An unbound area skips the check entirely, which is why the shape ships unnoticed, and price resolution does not need the shop binding (a price row with an empty `PriceShopId` matches any shop). So: relate every browsable group, subgroups included, to the shop first (MCP `save_groups` with `shopId` on the subgroups too, per [`canonical-setup-order.md`](../../dw-demo-pim/references/canonical-setup-order.md) step 8; count the shop relation rows against the browsable group count before binding), then bind the shop; or leave the shop unbound and say so in the ledger. Verify by fetching one PDP through a subgroup and asserting zero `dw-error` blocks.

**Local installs only**: on a hosted install, bind them with MCP `save_areas` and confirm each value echoes in `get_area_by_id`, or round-trip the full `GetAreaById` model through `AreaSave`, then restart through the CloudHosting `recycle.txt` control file.

### The currency is not the only value the replace pass resets: rebind the locale too

On a host whose framework rows were curated before the deserialize (another culture, another
currency, a renamed shop), base + `surface-swift` Replace resets four more values, all silently,
because `replace` is source-wins (§3) and the surface ships `AreaCulture: en-US` without listing it
in its `excludeAreaColumns` [dw 10.28.11 · mcp 0.6.0]:

| Value | What the replace pass leaves | Rebind with |
|---|---|---|
| `Area.AreaCulture` | the shipped `en-US` | MCP `save_areas` (culture), then read it back; never a partial `AreaSave` |
| `EcomShops.ShopName` for the area's shop | the baseline's shop name | MCP `save_shops` (a true partial update: id + name) |
| The default `EcomLanguages` row | the baseline's language set; the curated language id survives as a row but carries the baseline's culture and name, and another language is the default | MCP `save_languages` on the curated language id: culture, name, default flag |
| `Area.AreaEcomCurrencyId` | the baseline's currency | the SQL above |

Record the curated values **before** the deserialize, rebind all four in the same pass as the
currency, restart once, and read them back in one query:

```sql
SELECT AreaID, AreaCulture, AreaEcomCurrencyId, AreaEcomLanguageId, AreaActive, AreaDomain FROM Area;
SELECT ShopId, ShopName FROM EcomShops;
SELECT LanguageId, LanguageCulture, LanguageName, LanguageIsDefault FROM EcomLanguages
WHERE LanguageIsDefault = 1 OR LanguageId = '<curated language id>';
```

**Local installs only** for the query: on a hosted install read the same values with MCP
`get_area_by_id`, `get_shops` and `get_languages`. Every value must equal its pre-deserialize value. The alternative, trimming the rows from the staged
`replace/_sql/` before the run, is the §3 "Composition order" warning; either way decide before the POST.

### A superseded area still wins: deactivate it before trusting `/` or any page id

When the deserialize lands in a NEW area on a host that still carries an earlier storefront area,
clearing the old area's domain is not enough. With both areas `AreaActive = 1`, the active area with
no domain outranked the domain-bound new one: `/` **and** an explicit `Default.aspx?ID=<page of the
new area>` both rendered the old area's header and content [dw 10.28.11 · mcp 0.6.0]. Set
`AreaActive = 0` on every superseded area (MCP `save_areas`, or SQL on a local install), restart,
then verify that `/` and one `Default.aspx?ID=<page of the new area>` render the new area: read the
`data-swift-page-header` id and compare it with the new area's header page. Delete the old area only
after the new one is complete; deactivation is the reversible step.

**Bind these columns by SQL, not by `AreaSave`.** `AreaSave` treats the posted `Model` as authoritative
and full-replace, so a **partial** model wipes what it omits. A save that omitted `websiteItem`
returned HTTP 200 / `ok` and blanked
`Swift-v2_Master.{HeaderDesktop, HeaderMobile, FooterDesktop, FooterMobile, AnonymousUsers}` that the
deserializer had just installed: the storefront then rendered with **no `<header>` and no `<footer>`
while still returning 200**, and nothing in the response signalled the loss. If a partial save has
already happened, the repair is a re-run of `Deserialize` Replace, which is idempotent
(0 created / 281 updated / 746 skipped / 0 failed on the measured host). Two rules follow:

- Either bind the area's ecommerce columns with SQL, or round-trip the **FULL** `GetAreaById` model
  including `websiteItem`. Never post a hand-built partial `Model` to `AreaSave` on an area that
  carries `Swift-v2_Master` values. (`AreaSave`'s one mandatory field is `layoutTemplate`, validation
  label "Default page template". There is no `layout` / `areaLayout` / `template` alias.)
- **Gate after ANY `AreaSave`:** fetch `/` and require both `<header data-swift-page-header=...>` and
  `<footer data-swift-page-footer=...>` to be present. HTTP 200 alone does not prove the area survived;
  the symptom to watch for is a 200 with `grep -c '<header'` equal to 0.

**`EcomCurrencies.CurrencyRate` is a PERCENTAGE against the default currency: `100.0` is par, `1.0`
means one hundredth.** The Swift baseline ships `USD$$<lang>` rows at `CurrencyRate = 1.0` with
`CurrencyIsDefault = 0`, which is harmless only while nothing resolves against them and instantly wrong
the moment USD becomes the default: every price renders at 1 % of value, a 2599.99 product showing
$26.00. The symbol, culture and formatting are all correct, so the page looks entirely plausible and no
error, `dw-error` or log entry marks it. `EcomCurrencies` is keyed `CurrencyCode` + `CurrencyLanguageId`,
so back-fill a row for **every** `EcomLanguages` row (three had none on the measured host) and leave
exactly one `CurrencyIsDefault` per language context:

```sql
UPDATE EcomCurrencies SET CurrencyRate      = 100.0 WHERE CurrencyCode = 'USD';   -- 100.0 = 1:1
UPDATE EcomCurrencies SET CurrencyIsDefault = 0     WHERE CurrencyIsDefault = 1;
UPDATE EcomCurrencies SET CurrencyIsDefault = 1     WHERE CurrencyCode = 'USD';
UPDATE Area SET AreaEcomCurrencyId = 'USD' WHERE AreaId = <area>;
```

**Local installs only**: on a hosted install, set the rate and the default with MCP `save_currencies` (Management API `CurrencySave`) and the area currency with `save_areas`.

Assert the rendered price **equals** `ProductPrice`, not merely that a currency symbol is present: a
1:100 scale error still renders a well-formatted, plausible number. Use a known-value control row (a
100.00 product must render as 100.00) plus `itemprop="price" content="..."` on a hero PDP, and assert
exactly one `CurrencyIsDefault` per language context with zero non-target defaults.

### Site root `/` 404s after deserialize — bind `AreaDomain` + `AreaFrontpage` (DW 10.27.x)

A clean deserialize can still leave the **site root (`/`) returning 404** even though every page exists and resolves under its own path — the area just has no root binding. On **DW 10.27.x the root binding is two `Area` columns**, set on the area the root should serve:

- **`Area.AreaDomain`** — the host the area answers on (e.g. `localhost`, or `localhost:<port>`).
- **`Area.AreaFrontpage`** — the numeric page id that `/` renders.

**There is no `AreaDns` table on 10.27.x** — do not look for one; the older DNS-binding table is gone and the binding lives on the `Area` row itself. **`AreaSave` cannot set `AreaDomain`.** It accepts both `domain` and `hostNames` and maps neither onto the column, so the write is a silent no-op that answers 200, and a full model carrying `hostNames` additionally returns HTTP **500**. A green `AreaSave` response is not evidence the domain is set: read `SELECT AreaDomain FROM Area WHERE AreaId = <id>` back. Set both columns by SQL (`UPDATE Area SET AreaDomain = N'localhost', AreaFrontpage = <homePageId> WHERE AreaId = <area>`), then **restart the host** — `Area` rows are materialised at startup, so the new root binding is not live until the bounce (see [`cache-invalidation.md`](../../dw-data-access/references/cache-invalidation.md), the `Area`-row row). These binding columns are per-environment and excluded from serialization, so they arrive unset on a fresh host — set them at provisioning, don't expect them from the baseline.

**Local installs only**: a hosted install has no write path for `AreaDomain`, so an online build asks the user and verifies with a GET of `/`. `save_areas` has no frontpage member; the frontpage resolves from page sort order ([`dw-swift-building`](../../dw-swift-building/SKILL.md) "Update the Area").

### `AreaSave` writes `AreaDomainLock` WRONG — repair it in the same step

**`Area.AreaDomainLock` is an `nvarchar` column holding a HOST NAME, and the area save model exposes
`domainLock` as a BOOLEAN.** `AreaSave` stringifies `false` into the four-character string `"False"`,
and the URL builder treats a non-empty `AreaDomainLock` as the authoritative host — so **every
absolute URL the platform generates for that area points at a host of literally `false`**
(`/Default.aspx?ID=<n>` answers 301 to `https://false:443/<path>`), while the area itself and all its
pages are correct. The save answers 200 and its response never mentions the column.

It is easy to hit precisely because of the rule that protects you elsewhere: the working reference
area's own column is empty, but its **model** carries `domainLock: false`, not null — so
"round-trip the FULL model, never a hand-built partial" (the rule that keeps `AreaSave` from wiping
the master item bindings) is exactly what carries the defect onto every copied area.

**State it as one rule: the columns `AreaSave` does not write correctly are set by SQL immediately
after the save, in the same step — and a green `AreaSave` response is not evidence that any of them
landed.** The list so far is `AreaDomain` (silently NOT written) and `AreaDomainLock` (silently
written WRONG):

```sql
UPDATE Area SET AreaDomainLock = N'' WHERE AreaId = <newAreaId>;
```

Local installs only (a hosted install has no write path that sets this column correctly, so an online build asks the user); pair it with the same host restart the other `Area` columns owe. Gate it by
asserting that no served body or `Location` header anywhere in the new area contains `false:443`.
Setting the column to the real host also works and buys nothing — it locks the area to that host for
no benefit, and the working reference area carries an empty one.

## 8. Mandatory next step

After this flow returns 2xx, **immediately run [`integrity-sweep.md`](integrity-sweep.md)**. The skill refuses to declare deserialize complete until the sweep passes.

**Also bind the area's commerce columns** (§7 "Mandatory consumer obligation") — `AreaEcomCurrencyId` / `AreaEcomLanguageId` explicitly per area + host restart; on DW 10.28+ an unbound area derives its currency from the area culture (en-US → USD), not `CurrencyIsDefault`. `AreaEcomShopId` only after every browsable group is related to the shop (§7), or subgroup product pages render a `dw-error`. On a host with curated framework rows, rebind the culture, shop name and default language in the same pass (§7 "rebind the locale too"), and deactivate every superseded area before trusting `/` (§7 "A superseded area still wins").

**Also bind the site root** (§7 "Site root `/` 404s after deserialize") as an explicit post-deserialize step: `AreaDomain` / `AreaFrontpage` are per-environment and excluded from serialization, so `/` 404s until you set them — `UPDATE Area SET AreaDomain = N'localhost', AreaFrontpage = <homePageId> WHERE AreaId = <area>` (SQL is the working path: `AreaSave` accepts `domain` / `hostNames` and no-ops on `AreaDomain`), **then restart the host** (Area rows materialise at startup). The integrity sweep's done-condition includes `/` returning 200.

**Local installs only**: a hosted install has no write path for `AreaDomain`, so an online build asks the user (see section 7).

The sweep is the second line of defence for the failures strict mode does not catch:

- `reference_category` parent row presence (Check 2).
- Query GUID dedup across `Repositories/` vs `SmartSearches/Shared/` (Check 3).
- Defense-in-depth on top of strict mode (Checks 1 and 4).
- `BuildIndex` (by the `.index` Build Name, twice for 2-instance indexes) + wait for a fresh successful build on every instance (Check 5).

## 9. Known schema-drift workaround (Swift 2.4 layers ↔ DW10)

The `base` layer ships framework `_sql/` in its `replace/` tree (unlike the content-only `Swift2.2` baselines), but **no catalog `_sql/`** — it is framework-only, zero sample products (see §3). Re-verify the framework `_sql/`-era drift points against a host when adopting a new Swift cycle.

### 9.1 — Content predicates require Swift v2 item-type XMLs

The surface's `Content - Swift 2 (...)` predicates reference item types like `Swift-v2_Master`, `Swift-v2_PageProperties`, `Swift-v2_HomePage`, etc. — XML files that ship **with the `surface-swift` layer** (`itemtypes/`, copied to `Files/System/Items/` during staging — see §3). If the XMLs are not yet on disk, the Content predicates fail with `Unable to resolve the item type. The item cannot be saved.` for every page. Fix: copy the surface's `itemtypes/*.xml` and run §"Design-package deploy (before any deserialize)" above (including the ProductsBackend/ProductsFrontend skip rule stated there), then re-run the deserialize unmodified.

Deploy-design-first is the only viable path; running with strict mode off is forbidden per §4.

### 9.2 — Verified clean outcome (legacy content-only Swift2.2 baseline)

For a content-only baseline against a PIM-set-up host (SHOP1 + DE + EUR + LANG1 already present), the deserialize POST returns **HTTP 200 with 0 failed predicates**. Counts will be in the shape: ~640 content rows created/updated (one Area row "Swift 2", ~50 Pages, ~150 grid-rows, ~440 paragraphs — exact numbers depend on baseline version), 0 framework rows touched. Verify post-deserialize:
- `SELECT COUNT(*) FROM Areas` → +1 (the new "Swift 2" area)
- `SELECT COUNT(*) FROM Page` → ~+50
- Existing PIM data (products, manufacturers, catalog groups, data models, custom field values, EcomDetails image/asset rows) → **untouched**

**Local installs only**: on a hosted install, count with MCP `get_areas` and `get_pages_by_area_id`.

Note (Swift 2.4 split): unlike the content-only `Swift2.2` baseline described in this §9.2, the framework-only `base` layer legitimately touches framework rows (`EcomShops`, `EcomCurrencies`, `EcomCountries`, …) via its `replace/_sql/` pass — that is expected, not a reversion. Neither base nor surface ships catalog rows (zero EcomProducts/Groups/Prices), so the deserialize leaves the catalog empty by design; the catalog comes from `sample-data` or is authored per-demo via `dw-demo-pim`. Capture the base+surface replace counts from a host run and record them here once verified.


