# Canonical render surfaces and Razor/CSS pitfalls

Vendor-generic DW10 Razor-rendering knowledge: canonical `Services.*` surfaces to call from
templates, `ViewModelTemplate<>` execution pitfalls, project-scoped head-include / stylesheet
wiring, color-scheme architecture, and the CSS pitfalls that bite re-skins.

## Contents

- [1. Canonical surfaces — use these, don't re-implement](#1-canonical-surfaces--use-these-dont-re-implement)
- [2. `ViewModelTemplate<>` Razor pitfalls](#2-viewmodeltemplate-razor-pitfalls) (moved)
- [3. Project-scoped stylesheet wiring (`CustomHeadInclude`)](#3-project-scoped-stylesheet-wiring-customheadinclude)
- [4. Color schemes architecture + cascade](#4-color-schemes-architecture--cascade)
- [5. CSS pitfalls that bite re-skins](#5-css-pitfalls-that-bite-re-skins)

## 1. Canonical surfaces — use these, don't re-implement

Every "fake pattern" in a Swift template (raw SQL probes, hard-coded area prefixes, master-template
`WriteLiteral` redirects, `EcomOrders` SQL chains in Razor) is a workaround for a surface the author
didn't know was there. When in doubt, search the DW10 source for the canonical surface before writing
SQL or parsing URLs.

**SQL in Razor is never warranted**: no `Database.*`, no `SqlConnection`, no `CommandBuilder` in a
template, for any table, read or write. A requirement of no compile, no deploy or no restart does not
justify it, because `Services.*` and `Pageview.*` are callable from Razor with none of those. Data no
service reaches belongs behind a compiled service in an add-in, or in item types or custom fields a
service does reach. An existing template that contains SQL is a defect to fix, never a pattern to copy.

### Products

- **Get product**: `Services.Products.GetProductById(productId, variantId, true)` (the `true` =
  include all fields, materialise `ProductFieldValues`).
- **Get product URL**: `Services.Products.GetProductUrl(...)` or
  `SearchEngineFriendlyURLs.GetFriendlyUrl(...)`.
- **Get product groups**: `Services.ProductGroups.GetGroup(id).Subgroups`.
- **Identify a product via `Services.Products.GetProductById(...)`, never by parsing a URL or
  `Request.RawUrl`.**

(Pricing read surfaces live in [dw-commerce-catalog](../../dw-commerce-catalog/SKILL.md) (`catalog-publishing.md`); customer-order read
surfaces in [dw-commerce-orders](../../dw-commerce-orders/SKILL.md) (`order-lifecycle.md`).)

### URLs

- **Friendly URL for a page**: `SearchEngineFriendlyURLs.GetFriendlyUrl(pageId)`.
- **Page ID by tag**: `GetPageIdByNavigationTag("tag")` (helper available in Swift templates).
- **Canonical share URL**: `Pageview.Meta.Canonical?.ToString()` (NOT `Request.Url.AbsoluteUri` —
  that captures tracking params + proxy hostnames).
- **Build links via `SearchEngineFriendlyURLs.GetFriendlyUrl(...)` / `GetPageIdByNavigationTag(...)`,
  never hard-coded area prefixes (`/<slug>/...`) or synthesized `/Default.aspx?ID=...` strings.**

### Stylesheets / scripts

- **Page-scoped css/js**: `AddStylesheet(...)` / `AddScript(...)` in the same `@{}` block as the
  paragraph setup code. The Swift master hoists, dedups, and orders them into `<head>`.
- **Project-scoped includes**: `Area.Item.CustomHeadInclude` field pointing at a
  `Custom\<Name>HeadInclude.cshtml` partial. The stock master already renders this partial if set
  (stock example: `Custom\CustomHeadIncludeExample.cshtml`). See §3 below.
- **Add scripts via `AddScript(...)` in the paragraph's `@{}` block, never an inline
  `<script src="...">` in a paragraph template** (it re-emits per paragraph appearance and breaks
  cache-busting). **Add project-scoped includes via `Area.Item.CustomHeadInclude`, never an inline
  `AddStylesheet(...)` in the master template.**

### Cross-cutting redirects (anon gate, role gate, etc.)

- **Canonical hook**: a `NotificationSubscriber` on `Notifications.Standard.Page.Loaded` that sets
  `loadedArgs.OutputResult = new RedirectOutputResult { RedirectUrl = ... }`. Fires before any Razor
  streams (`PageView.cs:388-392`). For the subscriber lifecycle, see
  [dw-extend-providers](../../dw-extend-providers/SKILL.md).
- **For "anon hits a permission-required page"**: don't write anything. Configure
  `Page.PermissionType = 0` + a `Permission` row, and `CheckPermissionsAndRedirect()` handles it —
  see [dw-users-permissions](../../dw-users-permissions/SKILL.md) (`permission-layers.md`).
- **Use a `NotificationSubscriber` on `Notifications.Standard.Page.Loaded` for cross-cutting
  redirects, never `WriteLiteral` + `return;` from inside the master template.**

### Per-category behavior

- **Storage**: `ProductGroup.ProductGroupFieldValues` (group-level custom fields).
- **Read**: `product.PrimaryOrDefaultGroup.ProductGroupFieldValues["FieldName"]`.
- **Read per-category behavior from `product.PrimaryOrDefaultGroup.ProductGroupFieldValues["..."]`,
  never `product.PrimaryOrDefaultGroup.Name.Contains("...")` in Razor.** Marketing renames the group
  → silent breakage.

### Product field arrays / lists

- **Define** a `ProductField` of type `ListBox` / `EditableList` / repeater.
- **Read list data from the `ProductField`, never regex on `LongDescription` to lift `<li>` items.**

## 2. `ViewModelTemplate<>` Razor pitfalls

Moved. Compile-time behaviour, which helpers exist on `ViewModelTemplate<T>` versus the classic tag
base, `@Include` scope sharing, `ParagraphTemplate` path resolution and render order now live in
[`template-compilation.md`](template-compilation.md) — one home for everything that decides whether
a template compiles and which template a request reaches.

Serving a non-page payload from a paragraph (JSON, CSV, an upload parse, a file) lives in
[`paragraph-endpoints.md`](paragraph-endpoints.md).

An item field that a template reads and the item type does not declare returns the getter's default
with no error; the audit by call site, shared partials included, is in
[`component-system-and-reskin.md`](../../dw-swift-building/references/component-system-and-reskin.md) §3.

The remaining pitfall of this kind is Swift-specific rather than Razor-level:

### `ToggleFavorite.cshtml` silently no-ops when `FavoriteListId=0`

The Swift "Add to favorites" icon inside `Swift-v2_ProductAddToCart` calls
`RenderPartial("Components/ToggleFavorite.cshtml", product)` **without** the `ListId` view parameter,
so its resolver computes `favoriteListId = 0` regardless of how many lists the user has. The button
ships `FavoriteListId=0` and the AJAX call either silently fails, adds to "list 0" (no-op), or opens
an empty offcanvas — depending on single-list vs multi-list mode. Fix in a project override of
`Components/ToggleFavorite.cshtml` (a content-layout override of an existing item type — no `.cs`):
auto-resolve `favoriteListId` to the user's first list when exactly one exists, and route zero-list
users to the favorites overview page.

## 3. Project-scoped stylesheet wiring (`CustomHeadInclude`)

Swift v2 doesn't auto-load arbitrary CSS from `Custom/`. To get a project-scoped override file served
on every page, register it via the Master area's `CustomHeadInclude` field, which points at a Razor
partial that calls `AddStylesheet`. Convention: `Custom/<name>HeadInclude.cshtml`:

```cshtml
@inherits Dynamicweb.Rendering.ViewModelTemplate<Dynamicweb.Frontend.PageViewModel>
@using Dynamicweb.Frontend
@{
    AddStylesheet("/Files/Templates/Designs/Swift-v2/Custom/<name>_custom.css", "all");
}
```

Wire it once in admin (Settings → Areas → SHOP1 → Site Settings → Master → "Custom <head> include
file"). After that every page's `<head>` carries
`<link rel="stylesheet" href="/.../Custom/<name>_custom.css?<token>" media="all">`.

### The `AddStylesheet` cache-buster token — what it is and how to force a refetch

`AddStylesheet` appends **the site's own token** to the URL it emits, and that token can be static:
on builds from DW 10.25.x through 10.28.x it has been observed never to change across CSS edits,
deploys, or host restarts. The server serves the new file content; a browser holding the URL keeps
the stale copy. That is the reason a stylesheet whose content changed needs an **explicit**
cache-buster at all.

**Add your own version token to the path you pass to `AddStylesheet`** whenever the CSS content
changes:

```cshtml
AddStylesheet("/Files/Templates/Designs/<design>/Custom/<name>_custom.css?v=<token>", "all");
```

Expect the emitted URL to carry **two** `?` characters — `…_custom.css?v=<token>?0` — because the
helper appends its own token after whatever query string the caller supplied rather than merging
into one query string. The malformed-looking URL serves `200` and does bust the browser cache; it
is cosmetic, and the explicit token is the half that does the work.

Three follow-on rules:

1. **Verify the token moved, not just that the server has the new file.** After the first CSS edit
   on a new host, save, reload the page source, and read the emitted `href`. Your own `v=` value
   should be the part that changed.
2. **Put render-critical CSS in an inline `<style>` block inside the head-include partial** —
   visibility hides, brand chrome, layout fixes. Razor recompiles live and an inline block has no
   cache key to go stale. Keep the CSS file for polish. (This also matters for the
   `ProductListComponentSelector` CSS-hide lever in
   [`component-system-and-reskin.md`](../../dw-swift-building/references/component-system-and-reskin.md) — a hide that lives only in a stale-cached CSS file is no
   hide at all.)
3. **Version every `/Files` link that does not go through `AddStylesheet` / `AddScript`.** Static
   files under `/Files` are served with `Cache-Control: public, max-age=604800` (a week, under IIS
   [dw 10.30.8]), and a link written with `Pageview.Meta.AddCustomTag` or as literal markup
   gets no token at all. A web app manifest, icon, `apple-touch-icon` or preload link without one
   stays stale on a phone for that week: an installed home-screen icon keeps the old short name.
   Append `?v=<System.IO.File.GetLastWriteTimeUtc(path).Ticks>` in the head include, put `?v=` on the
   icon URLs inside the manifest too, and keep the manifest's `id` fixed so an installed app keeps
   its identity. Test: every `<link rel="manifest|icon|apple-touch-icon">` under `/Files` carries
   `?v=`, and touching the file changes it in the next page response.

**Why `Custom/` not `Assets/css/`?** `Assets/css/` is Swift-shipped output; a file there is
indistinguishable from Swift's own. Keeping the project file in `Custom/` (the tenant-extension
folder) makes upgrade-time diffing and cleanup trivial. (The "never write a file named exactly
`custom.css`" hard rule lives in [`component-system-and-reskin.md`](../../dw-swift-building/references/component-system-and-reskin.md).)

## 4. Color schemes architecture + cascade

Swift v2 color schemes live in `/Files/System/Styles/ColorSchemes/`. Three pieces:

| File | Role | Edited by |
| --- | --- | --- |
| `ColorScheme.config` | JSON list of scheme NAMES available for selection (`"Light"`, `"Dark 1"`, `"Primary"`, …) | Hand-edit / ships with Swift |
| `colorscheme.json` | Per-scheme color values (background, foreground, button) — source of truth | Admin Style Tools (Settings → Content → Styles → Color Schemes) writes this on save |
| `colorscheme.css` | Generated from the JSON — `[data-dw-colorscheme="<name>"] { ... }` CSS-variable rules | Auto-generated; do not edit directly |

A scheme attaches at any level of the content hierarchy: **area** (master) → **page** → **row** →
**paragraph**, where **lower scope overrides higher**. The rendered HTML carries the resolved scheme
as `data-dw-colorscheme="<name>"` on the wrapper element. Swift emits a non-empty value only if the
scheme is registered AND has a value-config (the JSON entry). Without admin-UI configuration — common
on a fresh deserialize — `ColorScheme.config` still lists the names but `colorscheme.json` is missing,
so every level renders `data-dw-colorscheme=""` regardless of what's stored, and the project CSS rule
for the empty scheme decides the look.

**Pitfall: scheme name typos / casing mismatches.** The `colorSchemeId` stored on a row must EXACTLY
match a name in `ColorScheme.config` (case-sensitive, including spaces). `"dark"` / `"lightgrey1"`
won't resolve against `"Dark 1"` / `"Light gray 1"` — Swift falls back to empty.

**Diagnostic playbook when a scheme isn't applying:**

1. Check the row's stored `colorSchemeId` (`GridRow.GridRowColorSchemeId`); confirm it matches a name
   in `ColorScheme.config` exactly.
2. Inspect the rendered wrapper in DevTools — `data-dw-colorscheme=""` with a value set means the JSON
   config is missing or the name mismatched. Open Settings → Content → Styles → Color Schemes and
   Save the scheme to materialise `colorscheme.json`.
3. If `data-dw-colorscheme="<name>"` is correct but the visual is off, it's a project-CSS cascade /
   specificity issue.

**CSS bridge when admin-UI scheme config isn't an option (headless seed flows):** add a
higher-specificity rule keyed off `data-dw-colorscheme=""` for the specific surface that needs to look
branded, and document the workaround inline so the next reader removes it once schemes are
admin-configured.

## 5. CSS pitfalls that bite re-skins

### Over-broad `[data-dw-button]` selectors

Swift tags every button-flavoured anchor and `<button>` with `data-dw-button` — not just the primary
CTAs. A naked `[data-dw-button] { background-color: var(--brand) !important; color: #fff; }` paints
**outline buttons, ghost buttons, table-action ellipsis menus, dropdown chevrons, and pagination
chevrons** the same solid brand colour. Symptom: customer-center grids show ACTIONS columns where
every icon button is a solid tile with no icon contrast, and `…` / `<` / `>` controls vanish into a
blob. Easy to miss because the home page and PDP look right (they only use primary CTAs); the breakage
is one click deeper. Fix — narrow the selector and add an explicit outline reset:

```css
[data-dw-button]:not(.btn-link):not(.btn-outline-primary):not(.btn-outline-secondary):not(.btn-outline-success):not(.btn-outline-info):not(.btn-outline-warning):not(.btn-outline-danger):not(.btn-outline-light):not(.btn-outline-dark):not(.btn-ghost) {
    background-color: var(--brand);
    color: #fff;
}
.btn-outline-secondary[data-dw-button] { background-color: transparent; color: inherit; border-color: transparent; }
.btn-outline-secondary[data-dw-button]:hover { background-color: rgba(var(--bs-body-color-rgb), .0675); }
```

**Rule of thumb:** any `[data-dw-button]` rule that sets `background-color` without a `:not()` chain
is a bug-in-waiting.

### Bare `footer { ... }` selectors clobber card action-bars

Swift uses `<footer>` as a semantic landmark **inside card components** (notably
`Components/Lists/FavoriteLists.cshtml`, which renders each card's Rename/Delete action-bar as
`<footer class="d-flex …">`). A generic `footer { background: var(--brand); … }` repaints every
`<footer>` on the page, not just the page footer. Fix — scope the page-footer paint to the landmark:

```css
body > footer,
[data-swift-page-footer] {
    background: var(--brand);
    border-top: 4px solid var(--accent);
}
```

**Rule of thumb:** any rule using a bare element selector (`footer`, `header`, `nav`, `aside`,
`main`, `section`) for paint is a bug-in-waiting — Swift uses HTML5 landmarks semantically throughout.
Scope by class, ID, parent selector, or data-attribute instead.

### A `<style>` element in a product list card renders as text

A custom template that renders inside the product list card (a short-description layout, say) must not
emit a `<style>` element: the card lays that area out so its children render inline, and the CSS rules
show up as visible text in the card on category lists and search results, cutting off the text after
them on desktop [swift 2.5.0]. The same block on the product page is harmless, which is why it passes a
PDP check. Put card styling in the site's custom sheet, or in `style` attributes on the elements.
Assert on a list page: no card's `innerText` contains `{`.

### Colorscheme rules out-specify simple header/footer brand rules

Painting the page header via the landmark attribute is necessary but not sufficient — three
swift.css cascade layers bite in order:

1. **Target `header[data-swift-page-header]`, never `.navbar`.** Swift also renders the desktop
   category sidebar as `nav.navbar.d-none.d-lg-block` on product-list pages. A `.navbar` brand-bar
   rule paints that sidebar solid brand colour while its text keeps the default dark foreground
   (unreadable) — and the real page header stays unpainted, so a white-on-transparent logo SVG
   simply disappears into the white header. The breakage is invisible at mobile widths where the
   sidebar is `d-none` — check desktop.
2. **Child grid-row sections repaint over the header.** Header rows carrying a colorscheme match
   swift.css's `[data-dw-colorscheme]:not([data-dw-colorscheme=""]):not([data-swift-gridcolumn])`
   — specificity (0,3,0) — which sets its own `background-color` on top of the header paint. A
   plain `header[…] section[…]` override at (0,2,2) loses silently. Clear them with a selector at
   or above (0,3,0), scoped to the header:

   ```css
   header[data-swift-page-header] section[data-swift-gridrow][data-dw-colorscheme] {
       background-color: transparent;
   }
   ```

3. **Link colours inside colorscheme scopes come from a ~(0,5,1) swift.css rule**
   (`[data-dw-colorscheme]:not(…) a:not(.btn):not(.page-link):not(.dropdown-item)…`). Out-specify
   it with a stacked `:is()/:not()` selector, and exclude menu content *structurally* so offcanvas
   and dropdown panels rendered inside the header keep their own dark-on-light text:

   ```css
   header[data-swift-page-header] :is(a, .nav-link, button.nav-link):not(.btn):not(.page-link):not(.dropdown-item):not(.offcanvas *):not(.dropdown-menu *) {
       color: #fff;
   }
   ```

Diagnostic: DevTools computed-style on the losing element names the winning swift.css selector;
match or exceed its attribute+`:not()` count (each counts at class level). Reach for `!important`
only when a later guard rule in the same sheet must still be able to override.

### Declared typography fonts must be vendored — Swift ships no webfont files

`--dw-font-family: <Font>` in a Typography style is a *request*, not a font. Swift's asset
pipeline bundles no webfont files, so unless the font is installed on the serving machine or the
project vendors it, the browser falls back to its default — Times New Roman on Windows — and the
whole storefront quietly renders serif. A CDN `@import` (Google Fonts) masks the gap until the
site must run without internet access; removing that import for offline-safety *without vendoring the files* is the
same serif fallback with extra steps. Recipe:

1. Vendor the woff2 files (from the font's official distribution) under the design's
   `Custom/fonts/` and declare `@font-face` blocks (`font-display: swap`) with site-absolute
   `/Files/…` src paths in the Typography CSS — zero runtime CDN references.
2. End every `--dw-font-family` stack with a generic family —
   `--dw-font-family: <Font>, 'Segoe UI', system-ui, sans-serif;` — so a font-file failure
   degrades to a sans-serif, never a serif.
3. Verify empirically, not via `document.fonts.check()` alone (it also returns true for
   system-installed fonts): compare canvas text widths — `ctx.font = '32px <Font>'` vs
   `'32px "Times New Roman"'` on the same string; equal widths mean the font never loaded.

### Emoji codepoints render in color regardless of CSS `color:`

Unicode emoji codepoints (`📞`, `✉`, `🚛`, `▲`) drop into Razor and inline-HTML fields freely as
"icon-ish" affordances. **On Windows the system falls back to the Segoe UI Emoji color-font, which
renders glyphs in their fixed multi-color palette regardless of any CSS `color:`** — so a navy/cream
brand reads as pink/yellow/green in a contact strip or value-props band. This is OS-level font
fallback, not CSS specificity. Workarounds:

1. **Drop the emoji and use a text label** — usually preferable for B2B chrome anyway.
2. **Inline SVG** (Unicons / Lucide / Heroicons path data) filled via `currentColor` / `fill:
   var(--brand)` — survives the color-font fallback.
3. **`<i class="bi bi-...">` Bootstrap Icons** — already loaded by Swift's vendor pipeline, monochrome,
   honors `color:`.

Verification: fetch the rendered page with `fetch_frontend_page_html` and search the HTML for
codepoints in the ranges U+1F300 to U+1F9FF and U+2600 to U+27BF inside branded chrome.
Out of product: [`recipes-content.md`](../../dw-data-access/references/recipes-content.md) "Find emoji codepoints in rendered chrome".

Any hits in `<header>`/`<footer>`/`<nav>`/value-props bands render in color (e.g. on a developer machine) even
if they look fine on a Mac (which renders some codepoints monochrome by default).

## Cross-references

- [dw-render-viewmodels](../../dw-render-viewmodels/SKILL.md) — the data side: which fields surface on
  `ProductViewModel` vs the underlying entity, and the user/group accessors.
- [`component-system-and-reskin.md`](../../dw-swift-building/references/component-system-and-reskin.md) — the Swift component system, the re-skin escalation ladder,
  Style assets, the `custom.css` naming hard rule, and the discipline grep-pack.
- [dw-users-permissions](../../dw-users-permissions/SKILL.md) (`permission-layers.md`) — the Permission entity store for gating
  page/paragraph visibility (the canonical alternative to template-side SQL gates).
- [dw-commerce-catalog](../../dw-commerce-catalog/SKILL.md) (`catalog-publishing.md`) / [dw-commerce-orders](../../dw-commerce-orders/SKILL.md) (`order-lifecycle.md`) — pricing
  and customer-order read surfaces.
- [dw-extend-providers](../../dw-extend-providers/SKILL.md) — `NotificationSubscriber` lifecycle.
