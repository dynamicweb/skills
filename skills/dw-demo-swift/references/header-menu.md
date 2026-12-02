# header-menu.md

> Make the Swift 2 header nav **read as a menu**: dropdown carets, hover/active states, and
> reachable dropdowns. Owns the mechanism (why a fresh bar is flat), the `save_groups`
> child-authoring recipe (the data prerequisite), the three interaction platform-truths that each
> cost real debugging time, and the pointer to the shared default that ships the fix.
>
> Swift 2.x guidance — never follow `/swift/swift-1/` URLs.

## Contents

- [The default is flat — why](#the-default-is-flat--why)
- [Data prerequisite: author nav depth (`save_groups`)](#data-prerequisite-author-nav-depth-save_groups)
- [The merged page+group tree — how a content page joins a group-driven menu](#the-merged-pagegroup-tree--how-a-content-page-joins-a-group-driven-menu)
- [Nav visibility is not access control — a hidden group still serves a live PLP](#nav-visibility-is-not-access-control--a-hidden-group-still-serves-a-live-plp)
- [The shared default: `theme-default`'s `default_custom.css`](#the-shared-default-theme-defaults-default_customcss)
- [Platform truth 1 (LRN-nav-03): the Popper-gap bridge](#platform-truth-1-lrn-nav-03-the-popper-gap-bridge)
- [Platform truth 2 (LRN-nav-04): the nav-link `::after` has THREE claimants](#platform-truth-2-lrn-nav-04-the-nav-link-after-has-three-claimants)
- [Platform truth 3 (LRN-nav-05): dropdown `min-width`](#platform-truth-3-lrn-nav-05-dropdown-min-width)
- [Platform truth 4 (LRN-nav-06): the megamenu needs a PANEL-anchored apron](#platform-truth-4-lrn-nav-06-the-megamenu-needs-a-panel-anchored-apron)
- [Header height: count grid rows before hunting padding](#header-height-count-grid-rows-before-hunting-padding)
- [Icons: opt-in, keyed on `data-nav-icon`](#icons-opt-in-keyed-on-data-nav-icon)
- [How to verify (probes)](#how-to-verify-probes)

## The default is flat — why

A fresh Swift storefront's header nav renders as flat text next to text: no carets, no hover
states, no dropdown reach. Every demo re-discovers this. Two stacked stock defaults cause it:

- **Data.** The stock menu template `Swift-v2_MenuRelatedContent/Menu.cshtml` (~line 132,
  `bool nodesExist = rootNode.Nodes.Any() || hasRelatedContent;`) only emits the dropdown
  affordance attributes (`data-bs-toggle="dropdown"`, the megamenu panel) when a top node has
  **children**. Fresh demos start childless → every top item takes the bare `nav-link` branch.
- **Style.** Stock Swift ships **no** affordance styling for the bar — no caret, no hover/active
  treatment. There is nothing to make it look like a menu even once depth exists.

Do **not** fix this by editing `Navigation.cshtml` / `Menu.cshtml` to render an affordance for
childless items: a template fork is an upgrade burden, violates the zero-custom posture, and a
caret on an item with no dropdown is a lie. Fix the data (add depth) + add the style overlay.

## Data prerequisite: author nav depth (`save_groups`)

The dropdown/megamenu only renders when top nav nodes have children. For a group-driven bar,
author child ecom groups under the top groups via the Backend MCP `save_groups` recipe
(`parentGroupId`), then cross-assign products:

```jsonc
// save_groups — create children under a top group (parentGroupId = the top group's id)
{
  "groups": [
    { "name": "Sub A", "parentGroupId": "GROUP1", "showInMenu": true },
    { "name": "Sub B", "parentGroupId": "GROUP1", "showInMenu": true }
  ]
}
// then assign_products_to_group to populate each child so the landing isn't empty
```

Group nodes carry a `GroupId`, not a page `PropertyItem["Icon"]`, so the page-`Icon` mechanism
does **not** apply to a group-driven bar (this is why icons are keyed on a neutral hook, below).
After authoring depth, restart the host (nav is cached at startup). The obligation is recorded
machine-readably in the Distribution `layers/surface-swift/surface.contract-notes.json` →
`navDepth` (content-scoped contract bits moved there in the Swift 2.4 base split): an edition
that promises a menu-bar default must ship or author nav depth; the base stays framework-only.

## The merged page+group tree — how a content page joins a group-driven menu

A group-driven bar is **one paragraph** (`Swift-v2_MenuRelatedContent`) whose `NavigationRoot` points at
a `Swift-v2_Shop` page. `Navigation.GetNavigationViewModel(<navRootPageId>, ExpandMode.All)` **merges**
that page's child PAGES and its ecom GROUPS into a single tree — so the bar is not "groups only", and
there is a supported way to put a content page in it that needs no template fork.

**A content page joins the menu by being an UNTAGGED child of the `NavigationRoot` page.** The
suppression flag is `navigationTag`: a child carrying one (`ProductDetailPage`, `ProductListPage`, …) is
withheld from the rendered nav; a child carrying **none** is published to it. So the recipe for surfacing
an existing top-level page without moving it in the tree is a **shortcut child**:

```
PageSave  parentPageId = <navRootPageId>
          navigationTag = ""                       // empty is what publishes it
          shortCut      = "Default.aspx?ID=<targetPageId>"
```

The anchor then renders with the *target's* friendly URL, resolved through the shortcut. Verify by
fetching `/` and extracting the header anchors in DOM order: the new label must be present with an
`href` resolving to the shortcut target.

**Pages always precede groups — a page sort value can never push a content page past the catalogue.**
Sort orders pages among PAGES; the two node classes are not interleaved by one key, and the page block is
emitted first regardless. A content page given a sort above every group still renders immediately after
the other content pages. Do not promise a brief a specific menu slot for a content page in a group-driven
bar, and do not reach for CSS `order` or a template hack to force one — **if a specific slot is genuinely
required that is a template change, not a sort value.** Assert it the honest way: fetch the rendered
header anchor list and assert the node's index, expecting it ahead of the first group node.

**One `NavigationRoot` feeds every paragraph that names it — an addition is never a single-surface
change.** The same shop page is routinely the root of three different paragraphs: the desktop header
(`Swift-v2_MenuRelatedContent`, `NavigationRoot`), the mobile off-canvas (`Swift-v2_OffCanvasNavigation`,
`MainNavigationRoot` + a separate `SecondaryNavigationRoot`) and a footer column
(`Swift-v2_Navigation`, `NavigationRoot`, `ShowOnlyFirstNavLevel=true`). **Any untagged child of that page
appears in all three.** The usual damage is a footer that now names the same destination twice, one column
away from an existing heading with the same word.

- **Before adding a node, enumerate every paragraph whose `NavigationRoot` / `MainNavigationRoot` points
  at the same page, and state the intended outcome per surface.** There is no per-page exclusion to fall
  back on: `showInLegend` is inert ([admin-ui-authoring.md](admin-ui-authoring.md)) and a `navigationTag`
  suppresses the node from **all** the surfaces, including the one you wanted. De-duplication is therefore
  a CSS or information-architecture decision, not a page-flag one.
- Validation is per surface, not per page: assert the rendered node list of the header anchors, the
  off-canvas anchors and each footer column against the intended outcome for that surface.

**Nav MEMBERSHIP is the startup-cached part.** Adding or removing a node needs a host recycle before the
bar reflects it. Label and URL changes do **not** — see the group-rename rule in
[admin-ui-authoring.md](admin-ui-authoring.md), which is the truth earlier passes mis-attributed to the
recycle they happened to run in the same session.

## Nav visibility is not access control — a hidden group still serves a live PLP

**`navigationShowInMenu=false` (and every other menu flag) hides a group from the rendered nav and does
nothing to its URL.** Reachability and nav membership are independent: the group's URL keeps resolving
**200** for anyone who has it, so a catalogue tidied by hiding nodes still publishes them. One audit found
**14** empty groups hidden from the nav, every one of them serving a live PLP reading "0 products" — the
kind of page that surfaces in a search result or a shared link during a demo.

- **Treat every nav-hidden group as a live surface.** If it must not be reachable, **delete it** (the URL
  then 404s); hiding is presentation, not removal.
- Probe shape: enumerate the shop's groups, request each group URL, and report any that answers 200 with a
  zero-product list — the count is the finding, not the nav flag.
- The same split applies to pages: a `navigationTag` withholds a page from the bar and leaves it served
  (see the shortcut-child recipe above, which relies on exactly that).

## The shared default: `theme-default`'s `default_custom.css`

The affordance CSS is not a per-demo copy step — it is a first-class Distribution default, and it
is **not a separate layer**: the header-nav affordance core (carets, hover states, the reach
fixes below) ships **inside `theme-default`**
at `Templates/Designs/Swift-v2/Custom/default_custom.css`. There is no overlay concept in the
Distribution anymore — `theme-default` is the ONE presentation layer every edition composes
(`themes: ["default"]`), and the customer re-skin ladder starts FROM it ([`re-skin.md`](re-skin.md)).
Every Swift demo inherits carets/hover/reachable-dropdowns with zero per-demo CSS. Point new demos
at `theme-default`; only re-author the three truths below if building a bespoke skin that cannot
use it.

**A header row's colour scheme recolours its text, not its band.** Set to `dark` with MCP
`save_grid_rows` `colorSchemeId`, a header row's links turn white while the section's computed
`backgroundColor` stays `rgba(0, 0, 0, 0)`: white text on a white header. Measured on all three
header rows; a plain `brand.css` rule painting that section loaded and parsed but did not win, and
only `!important` painted it [dw 10.30.8 · swift 2.5.0]. To make a header row a coloured bar, set the scheme for
the text and paint the section in `brand.css` with `!important`. The category menu row needs
neither on `theme-default` 2.11.0 and later: the theme paints that band itself when the row carries
no scheme of its own, so set `--td-menubar-bg` in `brand.css` instead.
*Check:* the computed `backgroundColor` of that header section equals the scheme background, and
the nav links on it reach 4.5:1.

## Platform truth 1 (LRN-nav-03): the Popper-gap bridge

Hover opens the dropdown, but moving the mouse **down** toward it closes the panel mid-travel —
the submenu is unreachable at human mouse speed (Playwright's synthetic jump masks it, which is
why a first "verified" pass is often wrong). The panel is opened by Bootstrap/Popper, which
positions it with an inline `transform: translate3d(0, 56px, 0)` ≈ **16px below** the trigger.
That gap is dead space: the cursor entering it leaves the item's `:hover`, Swift's JS closes the
panel. `margin-top:0` cannot beat an inline transform, and any `:hover`-gated bridge is
self-defeating (`:hover` is already lost inside the gap).

Fix: bridge the gap with the **item's own `::after`, gated on the OPEN state** (`:has(> .show)`),
never on `:hover`. As the item's pseudo it hit-tests as the item, so the JS mouseleave-close never
fires while the cursor crosses:

```css
.megamenu-wrapper > nav > .nav-item.dropdown:has(> .dropdown-menu.show)::after,
.megamenu-wrapper > nav > .nav-item.dropdown:has(> .megamenu.show)::after {
  content: ""; position: absolute; left: 0; right: 0; top: 100%;
  height: 1.25rem;   /* must exceed the ~16px Popper offset */
  z-index: 1001;     /* above the header layout */
}
```

Requires CSS `:has()` (evergreen browsers 2023+). Rejected (both tried, both failed): `margin-top:0`
(inline transform wins) and a `:hover`-gated `::before` bridge. **A panel-anchored `::before` apron is
NOT rejected** — it fails only while the panel clips its own pseudo-elements, and it is the bridge
that works on the megamenu variant, where this item-anchored one cannot anchor at all (truth 4).

## Platform truth 2 (LRN-nav-04): the nav-link `::after` has THREE claimants

**There is no stock caret to restyle.** Swift's mega-menu parents carry
`data-bs-toggle="dropdown"` but **not** the `.dropdown-toggle` class Bootstrap keys its caret on, so
nothing on screen distinguishes a category that opens a panel from a plain link until a re-skin draws
one. A caret is therefore always net-new CSS — and the element has exactly one `::after`, which two
shipped rules already claim:

| Claimant | Selector shape | What it declares on `::after` |
|---|---|---|
| Underline utility | `.text-decoration-underline-hover` / `-accent-hover`, on every `Menu.cshtml` nav-link | an animated underline: absolute at the link's bottom-left, side borders collapsed to `0` |
| `swift.css` hover-bridge | `.dropdown:has(.dropdown-menu:where(.mouseover)) > [data-bs-toggle=dropdown]::after` | an invisible bridge box: `width:100%; height:var(--swift-dynamic-offset); border:none !important` |

Both fire in the **open** state, which is why a caret that looks right closed misbehaves the moment
the panel opens. Two distinct symptoms, one shared cause:

- **The caret disappears.** The underline rule wins on the borders (the pseudo still exists and still
  rotates, it just draws nothing) and re-positions it absolutely at the link's bottom-left, so a
  border-restored caret renders *below* the item.
- **The caret becomes a flipping bar.** A custom rule that wins `display`/`position` but declares no
  `width`/`height` **inherits the hover-bridge's box** — a full-link-width, offset-tall rectangle —
  while its own `!important` borders beat the bridge's `border:none`. Any `transform: rotate` on
  hover then flips that whole bar, and the nav row jumps by the bridge height.

Author the caret to leave nothing implicit:

```css
/* key on the ATTRIBUTE — Swift parents have no .dropdown-toggle class, and the class
   Bootstrap does apply mutates on open */
.megamenu-wrapper > nav > .nav-item.dropdown > .nav-link[data-bs-toggle="dropdown"]::after,
.megamenu-wrapper > nav > .nav-item.dropdown:hover > .nav-link::after,
.megamenu-wrapper > nav > .nav-item.dropdown > .nav-link.show::after,
.megamenu-wrapper > nav > .nav-item.dropdown > .nav-link[aria-expanded="true"]::after {
  position: static !important; inset: auto !important;   /* undo the underline's absolute bottom-left */
  display: inline-block !important;
  width: auto !important; height: auto !important;       /* refuse the hover-bridge's box */
  border: 0 !important;
  border-right: 1.5px solid currentColor !important;     /* PX, never em */
  border-bottom: 1.5px solid currentColor !important;
  transform: translateY(1px) rotate(-135deg);
}
.megamenu-wrapper > nav > .nav-item.dropdown > .nav-link:hover::after { transform: translateY(1px) rotate(-135deg); }
```

- **Border widths in `px`, not `em`.** `em` widths resolve to `0` in the contested state even where
  the rule otherwise matches.
- **Pin `width`/`height` explicitly** (`auto`, or a fixed box) so the bridge's `width:100%` cannot
  leak in, and **suppress hover transforms** so nothing rotates the inherited box.
- **Retire the competing underline** when a `border-bottom` is the brand's own affordance: drop
  `text-decoration-underline-hover` from the nav links rather than fighting it every state.
- A dropdown fade needs `@keyframes` on `.megamenu.show` — `display:none → block` cannot transition —
  with a `prefers-reduced-motion` guard.

Rule of thumb: **on Swift nav links, `::before` belongs to the icon and `::after` is contested** — a
third consumer must out-declare both shipped rules or relocate. Alternative for a bespoke skin: draw
the caret as a `background-image`/mask on the link and side-step the collision entirely. Debug trap:
CSSOM sheet-walking (`document.styleSheets` rule enumeration) returns empty for these colliding rules
— go straight to computed-style state diffs (closed vs real-JS-open) for pseudo-element fights, and
read the `::after` box: a caret measures single-digit pixels on both axes, and anything link-width is
the bridge.

## Platform truth 3 (LRN-nav-05): dropdown `min-width`

With long top-category labels, hover-open works but a straight-down move from the **right half** of
the label loses the panel. The stock `.dropdown-menu` `min-width` (~192px Bootstrap default) is
narrower than a long label (254px measured), and the panel is left-aligned, leaving a right-side
dead strip (31px measured) a downward path lands in.

```css
.megamenu-wrapper > nav > .nav-item.dropdown > .dropdown-menu,
.megamenu-wrapper > nav > .nav-item.dropdown > .megamenu { min-width: 100%; }  /* 100% of the trigger */
```

This is the **horizontal** half of the reach fix; LRN-nav-03 is the **vertical** half. Neither
alone suffices — the pair is the complete reach fix.

## Platform truth 4 (LRN-nav-06): the megamenu needs a PANEL-anchored apron

**On the megamenu variant, bridge the Popper gap with an apron on the PANEL, and give the panel
`overflow: visible` so it cannot clip its own pseudo-element.** The two bridges above are both
unavailable there, and each is unavailable for a reason worth knowing:

- Swift's own stock `::after` bridge on the toggle is dead wherever the caret rules of truth 2 apply,
  because those rules force that pseudo to `position: static !important` in every open state.
- The item-anchored `::after` bridge of truth 1 cannot anchor on a megamenu item at all: megamenu
  items carry Bootstrap's `.position-static` **by design**, so an absolutely-positioned pseudo on the
  item resolves against a distant ancestor. Un-static-ing the item to fix it breaks the panel's
  full-bleed sizing.

With both bridges gone the panel is mouse-unreachable: the pointer crosses the ~16px band the
Popper offset opens, hit-tests as the grid column rather than the item, and Swift's `mouseleave`
handler closes the panel. A real-pointer walk dies a couple of pixels below the trigger; a synthetic
jump never sees it.

The apron alone still fails at first, and this is the non-obvious half: `swift.css` sets
`.dropdown-menu { max-height: 80vh; overflow-y: auto }` globally, and **an auto-overflow box clips
its own out-of-box pseudo-elements**, so the apron is painted and then cropped away. Restore
`overflow: visible` on the megamenu panel — safe, because the inner `[data-swift-container]` owns the
scrolling:

```css
.megamenu-wrapper .megamenu.dropdown-menu { overflow: visible; max-height: none; }
.megamenu-wrapper .nav-item.dropdown > .dropdown-menu::before {
  content: ""; position: absolute; left: 0; right: 0; bottom: 100%;
  height: var(--swift-dynamic-offset, 1rem);   /* rides Swift's own inline offset variable */
}
```

Keying the apron height on `--swift-dynamic-offset` makes it track the nav row's padding rather than
hard-coding a number that goes stale the next time the row height changes. No `:has()`, no script, no
template edit. Verify with a **real pointer**: dispatch mouse moves in small steps from the trigger
through the gap into the panel and assert `.megamenu.show` survives the whole walk — the diagnostic
readout is `document.elementFromPoint()` at the mid-gap point, which must return an element inside
the item or the panel, not the grid column.

## Header height: count grid rows before hunting padding

A tall header pill that is **width-invariant** (e.g. 157px of chrome around 44px of real content, so
no breakpoint work shrinks it) is not a padding problem. Row COUNT is the dominant term: every extra
grid row on the header page costs its own row spacing plus container padding regardless of content
height, so squeezing container padding to ~2px per row buys nothing. The classic shape is the nav
and the search field each sitting in their OWN row (a `2ColumnsFlex`) beneath the logo/icons row;
the same root cause produces the ~470px mobile header (a cart icon alone in its own row).

So before writing CSS, `GET /Admin/Api/GridRowsByPageId?pageId=<header page>` and count the rows,
then look for a multi-column row with EMPTY columns sized for exactly the paragraphs that force the
extra row — empty columns come back as synthetic `id=0` placeholder paragraphs, not as nothing (see
[`paragraphs.md`](paragraphs.md)). The fix is a paragraph MOVE (`ParagraphSave` with `gridRowId` +
`gridRowColumn`) plus `GridRowDelete`: folding nav + search into the empty columns of a
`6ColumnsFlex` row took a measured pill from 157.3px to 84.6px with ZERO CSS changed. Column widths
inside the merged row are then governed by `flexibleColumns`, whose `0`/`1` semantics are inverted —
see [`admin-ui-authoring.md`](admin-ui-authoring.md).

Verify by asserting the count of `<section>` children under `[data-swift-page-header]` equals the
intended row count, and that the pill height drops **before** any stylesheet is deployed.

## Icons: opt-in, keyed on `data-nav-icon`

Icons are **not** in the default (keying them on customer href slugs breaks on every catalog).
They are an opt-in add-on keyed on a neutral `data-nav-icon="<name>"` hook set on the nav node's
CSS-class/attributes field, painted with `background-color: currentColor` via `mask-image` so each
icon inherits the nav text colour. `theme-default` ships **no custom icon set** — the mask SVGs
bind to the DW stock icons already on disk under `/Files/Images/Icons` (deployed with the Swift
design package). The `default_custom.css` core supplies the `[data-nav-icon]::before` box ready to
bind; a new icon is one `mask-image` line (pointing at a stock icon path) + the node field.

## How to verify (probes)

The Foundry gate's affordance leg runs four probes against the live storefront (proven green in
the source session); mirror them when hand-checking:

1. **Caret DOM** — every top `.nav-item.dropdown` carries `data-bs-toggle="dropdown"` AND
   `getComputedStyle(link,'::after').borderRightWidth !== '0px'`.
2. **Vertical reach (03)** — open a dropdown; `elementFromPoint(linkCenterX, (linkBottom+menuTop)/2)`
   is contained in the `.nav-item` subtree (the bridge hit-tests as the item).
3. **Open-state caret (04)** — with `aria-expanded="true"`, `::after` border-right ≠ 0 AND
   `::after` position is `static`.
4. **Horizontal reach (05)** — `menu.getBoundingClientRect().right >= link.right` for the
   longest-label item.

A synthetic click-jump masks the vertical-reach bug — verify with a real hover → move-down → click
of a submenu link, or the `elementFromPoint` midpoint probe above.
