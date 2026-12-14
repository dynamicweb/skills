---
name: dw-swift-page-design
type: flow
group: swift
mcp: required
dynamo: true
description: 'Design and build one Swift 2 page from a screenshot, mockup, URL, or brief. Triggers: recreate a page look, campaign page, landing page. Non-triggers: whole-site rebuild -> dw-swift-migrate-site; faithful Swift 1 port -> dw-swift-upgrade.'
---

# Swift 2 Page Design

## MCP preflight

This skill drives the Dynamicweb MCP server — its steps are tool calls, and the MCP tool set plus
read/write under `Files/` is the whole surface they may use. Verify the tools are available before
starting. If a step's tool is missing, **stop at that step** and tell the user what is missing and
which admin screen performs it; do not substitute a guessed HTTP call, a file edit outside
`Files/`, or SQL. The Management API, the serializer and direct SQL are out-of-product surfaces,
owned by [`dw-data-access`](../dw-data-access/SKILL.md), and are never a step here.

Use this skill when the user wants to **build a good-looking Swift 2 page from a
reference** — either "make a page that looks like this other page" (clone/match an existing
page's style) or "build a page from this image/screenshot/mockup". You compose the page
directly with the low-level content tools and the Swift 2 design vocabulary.

**Load [dw-swift-page-blocks](../dw-swift-page-blocks) first** — it is the vocabulary (row
`DefinitionId`s, paragraph components + variants + fields, color schemes, composing a
page) and the tool reference this flow assumes. Everything below is the *procedure*; that
skill is the *catalog*.

This is for authoring ONE page (or a small handful) with design intent — modeled on a
reference page or an image. It is NOT a site import: migrating *all* the pages/content from a
URL is [dw-swift-migrate-site](../dw-swift-migrate-site) (modern re-design) or
[dw-swift-upgrade](../dw-swift-upgrade) (faithful Swift 1 port); a plain page with no
design concern needs nothing beyond the ordinary page/paragraph tools.

## Before you write — snap to THIS solution (skipping this is what produces broken pages)

**Pin every slug with `urlName`, and confirm it on the served URL.** On DW 10.28.x with MCP 0.4.4
`save_pages` persists `urlName` to `Page.PageUrlName` and it **wins over** the `menuText`-derived
slug, so decide the URL map first and pass each slug as `urlName` while `menuText` carries the human
label. What no page getter does is *project* `urlName`: `get_pages_by_ids` returns `menuText` and no
slug member, so a read-back cannot confirm the URL. **Poll the composed URL until it answers 200** —
for at least 15 seconds — before writing any cross-link to it: the slug is written immediately but the
frontend URL resolution is cached and lags the save by several seconds, so an immediate fetch answers
404 on a correct write. Writing cross-links from `menuText` — or from a page read — ships copy
whose every internal link points at a URL that does not exist.

Template paths, component names, color schemes, and field names differ per solution and are
stored **verbatim** by `save_paragraphs`/`set_paragraph_item_fields` (no auto-correction). So,
once up front:
1. Call `get_item_types`, `get_row_definitions`, `get_paragraph_templates`,
   `get_color_schemes`. From here on use **only the exact strings they return.** Names quoted
   in `dw-swift-page-blocks` are illustrative — never copy them as literal values.
   **Always pass `areaId`.** `get_row_definitions`, `get_paragraph_templates` and
   `get_layout_containers` are area-scoped: called with `areaId` omitted they answer
   `An error occurred invoking <tool>.` and nothing else. On MCP 0.4.4 that one sentence is the
   add-in's argument-validation error — a missing or misnamed required argument — **not** a
   missing tool and **not** a permission gate. The response is to re-read `tools/list` for the
   required arguments and call again, never to conclude the tool is absent or to substitute
   `get_templates` / `get_layouts`. `get_paragraph_templates` takes `itemType` **optionally**:
   omit it for the layout's un-scoped template list, pass it to scope the list to one component
   type. Its only required argument on MCP 0.4.4 is `areaId`.
   **Take every argument name from the tool's own `tools/list` input schema**, never from the
   prose around it: on MCP 0.4.4 `get_pages_by_parent_id` takes `parentId` and
   `get_item_type_fields` takes `systemName`. A wrong or missing argument **name** answers that
   same one-sentence error; an **empty result array** means the opposite — the key was right and
   the lookup matched nothing, so check the identifier value (does that item type exist?) before
   suspecting the parameter name. Both hintless shapes are catalogued in
   [`dw-swift-page-blocks`](../dw-swift-page-blocks).
2. Honour the **Field & template contracts** (in `dw-swift-page-blocks`): pass each
   `get_paragraph_templates` value unchanged — a bare file name like `CardImageTop.cshtml`,
   never a `Designs/...` path; build button fields as `{"Label":"…","Link":"…",
   "Style":"primary"}` (not `ButtonText`/`ButtonStyle`); reference only color-scheme ids that
   exist — `save_color_schemes` a brand colour FIRST if you need a new one (a made-up id
   renders a broken band).
3. Create the page **once**. Check it doesn't already exist (`get_pages_by_parent_id`, passing `parentId` + `areaId`) before
   creating; on a multilingual site build on the master layer. Re-running blindly creates
   duplicate pages.
4. **Read ONE existing well-built page as your format reference** — reached through
   `get_pages_by_parent_id`, which is the page-metadata read on MCP 0.4.4 (there is no single-page
   getter in that tool set, and no page read projects `navigationTag`; assert a navigation tag on
   the render instead) — a front page or a similar
   page in this solution. `get_paragraphs_by_page_id` then `get_item_field_values` on one
   instance of each component type you plan to use, and `get_grid_rows_by_page_id` for the
   row settings a real designer used here. Copy those value shapes verbatim. This is the
   cheapest single step in the whole flow: it hands you the heading markup convention, the
   button JSON, the option values and the row layout numbers at once, instead of discovering
   each one as a render error later.
5. **Spike one row before batching.** Build a single row containing one instance of each
   distinct component, render it (`fetch_frontend_page_html`, or fetch the page and grep for
   `Error executing template`), and only then create the remaining rows. Authoring thirty
   paragraphs before rendering one means every format mistake is paid for thirty times.

## The create order, and the one field it makes mandatory

Four calls per paragraph, in this order, each carrying its `itemType`:

1. `save_pages` — `id: 0`, `areaId`, `parentPageId`, `menuText`, `urlName`, and
   `itemType: 'Swift-v2_Page'`.
2. `save_grid_rows` — `id: 0`, `pageId`, **`container: 'Grid'`**, the `definitionId`,
   `itemType: 'Swift-v2_Row'`, `sort`.
3. `save_paragraphs` — `id: 0`, `pageId`, the real component `itemType`, the `template` variant,
   `gridRowId` from step 2 and `gridRowColumn`.
4. `set_paragraph_item_fields` — the copy, with every button field blanked (below).

**`container` on the row is load-bearing and fails silently.** A Swift 2 layout renders grid rows
by container name, so a row saved with `container` empty is stored, reads back happily, and is
placed in no layout container — every paragraph under it is absent from the render tree while the
page still answers HTTP 200 with no error markup at all. Measured on DW 10.28.x: the same page went
from 32,669 bytes with the copy missing and zero `ConverterException` to 38,751 bytes with the copy
present once the row carried `container: 'Grid'` and `itemType: 'Swift-v2_Row'`. Take the container
name from `get_layout_containers` (its `IsDefault` flag marks it) rather than assuming `Grid`. A
wrong name fails the same way as an empty one: `save_grid_rows` accepts any string, and a row under
a name the layout does not render leaves `<main>` empty with no error [dw 10.28.11 · mcp 0.6.0-beta].
Header and footer pages are not an exception: the Master renders them through the same grid, so
each needs its own row with that container, or the `<header>`/`<footer>` element renders empty.

On DW 10.28.x with MCP 0.4.4 the bare `save_paragraphs` create **does** mint the underlying item
instance — the response carries a populated `itemId` — so nothing has to be cloned first to obtain
one, and `set_paragraph_item_fields` writes straight to it.

**Blank every button field of a freshly created paragraph in that same `set_paragraph_item_fields`
call.** A bare create materialises the item type's shipped **string** defaults into its
`ButtonEditor` fields (on `Swift-v2_Text`, `FirstButton` and `SecondButton`); the runtime type of
those fields is a `ButtonData` object, so the editor throws a `ConverterException` on the raw
string and the template emits an error block where the copy should be. The page still answers
**HTTP 200** and the paragraph still reads back with the fields it was asked to write — only the
render shows it. So send `FirstButton: ""` and `SecondButton: ""` (and the equivalent button fields
of any other type created bare) alongside `Title` / `Subtitle` / `Text`, and give a button a value
only as the proper `{"Label":…,"Link":…,"Style":…}` object.

**Assert, on the fetched page, both halves — the copy present AND the error markup absent:** a
distinctive string from the `Title` or `Text` you wrote **occurs at least once**, and
`ConverterException` and `<pre class="dw-error">` occur **zero** times. The absence half alone passes
on a blank page: a paragraph that never entered the render tree emits no error either, so an
error-free 200 is not evidence the paragraph rendered. Neither half is provable from the write's
`succeeded` status.

A clone-then-rewrite chain over `copy_paragraph` is a fallback for a build where the create path
returns an empty `itemId`, nothing more. It is also what used to hide this defect: a clone inherits
the donor's already-cleared button fields, so it never renders the failure a bare create does.

## Two modes

### Mode A — Match an existing page's style ("like the About page")

You are reproducing a *look*, not necessarily the content.

1. **Read the reference.** `get_grid_rows_by_page_id` on the source → join each row to
   `get_row_definitions` for its real column layout. `get_paragraphs_by_page_id` → the
   component type, variant `Template`, column, and `ColorSchemeId` of each paragraph. Note the
   **rhythm**: the sequence of (layout → scheme → component) down the page. That rhythm IS the
   style.
2. **Reconstruct by default; clone only on an explicit duplicate.**
   - "Based on page Y", "like page Y", "in the style of Y" → reconstruct: build a **new** page
     with fresh rows/paragraphs that mirror Y's layout+scheme rhythm and carry the new copy.
     Y is read-only — never edit, move or remove anything on it.
   - `copy_page` (clones grid + paragraphs + scheme refs in one call, then edit field values)
     only when the user explicitly asks to duplicate or copy Y.
3. **Build** (reconstruct path, in the create order above — blanking the button fields in the same
   `set_paragraph_item_fields` call): `save_pages` → `save_grid_rows` (mirror the reference's
   `DefinitionId` per row, and set `ColorSchemeId` to match its banding) → `save_paragraphs`
   (same component + variant, into the right row/column) → `set_paragraph_item_fields` (the
   new copy/media/links).
4. **Carry the palette, not the copy.** Match `ColorSchemeId` per row so the banding reads the
   same; do not copy the source's text into an unrelated page.

### Mode B — Build from an image / screenshot / mockup

Be honest up front: the result is a **faithful Swift 2 interpretation of the design, not a
pixel-perfect clone.** You map what the image shows onto Swift 2's real components and grid —
you cannot invent CSS or custom layout the tools don't expose (see the ceiling in
`dw-swift-page-blocks`).

1. **Read the image as sections, top to bottom.** For each band identify: is it a hero (big
   image + headline + CTA → `Poster`)? an intro (`Text`)? a row of repeated cards/USPs
   (→ `3Columns`/`4Columns` of `Card`/`Feature`)? image-beside-text (→ `2Columns_8-4`)? a
   quote (`Blockquote`)? an FAQ (`Accordion`)? a CTA bar (`Button`)? Map each band to a
   (layout `DefinitionId` + component + variant) from the vocabulary.
2. **Read the palette — from the area's group.** `get_color_schemes` can return the same ids in two
   groups with different colours, and `save_grid_rows` has no group member, so choose only ids that
   exist in the group `get_areas` reports as the area's `colorSchemeGroupId` (details in
   `dw-swift-page-blocks`). Pick the per-row `ColorSchemeId` that matches each band's background
   (light bands → `light`/`lightgrey1`/`lightgrey2`; dark/accent bands → `dark`/`primary`).
   If the brand colors differ from the shipped schemes, propose a `save_color_schemes` update
   **to that same group — the one `get_areas` reports as the area's `colorSchemeGroupId`** (read it
   first — saves are full overwrites) rather than forcing an approximate scheme. Writing the brand
   colour into the other group succeeds and changes nothing on the page, because the area does not
   paint from it.
3. **Plan, then confirm** — show the section→component map so the user can correct a mis-read
   before you write (see Confirm before writing, below, for when that is a stop and when it is
   not).
4. **Build** in the create order above: `save_pages` → `save_grid_rows` → `save_paragraphs` (real
   variant from `get_paragraph_templates`) → `set_paragraph_item_fields`, blanking the button
   fields in that same call. Use the user's
   supplied copy/images; where the image only shows lorem/placeholder, ask for the real text
   rather than baking in filler.

### Mode C — Recreate a live page from its URL

The user points at a real page ("recreate go-pakgroup.com's front page here").

1. **Get the reference screenshot FIRST, and judge on the image.** Page text proves content
   exists; it says nothing about whether the result *looks* alike, which is the actual
   requirement. Swift and most modern sites animate content in on scroll (AOS) and lazy-load
   images, so a naive full-page capture is mostly blank — force everything visible before
   shooting: add a style setting `[data-aos],.aos-init{opacity:1 !important;transform:none
   !important}`, add the `aos-animate` class to `.aos-init` elements, set every
   `img.loading='eager'`, then scroll the full height in steps. On a cookie banner, decline
   non-essential.

   **Then measure the design; don't judge it from the picture.** A 700 and an 800 heading, a
   4px and a pill corner, `#efefef` and `#f7f7f7` look alike in a screenshot and set the whole
   site's feel. Read the computed styles in the browser (`getComputedStyle`; a Truvio agent
   gets them as the `Styles` of its page-look tool): the heading font, weight and size, the body font, the
   menu's weight and case, the buttons' colours, `border-radius` and padding, the background of
   each full-width band from the top down, and the content width. Set the design system from
   those numbers **before any page**, because every row and block inherits it: typography
   weight nearest the number (700 Bold, 800 ExtraBold, 900 Black), the button shape from the
   corner (Squared / Rounded / Pill), and the seven scheme ids filled with the measured band
   colours (page background → `light`, light bands → `lightgrey1`/`lightgrey2`, dark bands →
   `dark`/`darksubtle`, brand → `primary`). Read the same numbers off your rebuilt page and
   compare them in step 6.
2. **Get exact content, don't scrape.** If the source is a Dynamicweb solution, `/dwapi` is
   open and authoritative: `/dwapi/content/areas`, `/dwapi/content/pages?AreaId=<id>`, and
   **`/dwapi/content/rows/<pageId>/Desktop`** for a page's full rows → columns → paragraphs →
   item fields. Shape: `row.Columns[].Paragraph` (singular), `row.Definition.Name`,
   `paragraph.Item.Fields[]`; array order IS render order. Dump it to a file and summarise
   rather than paging it all through context. For non-Dynamicweb sources, or a whole site
   rather than one page, use [dw-swift-migrate-site](../dw-swift-migrate-site) and its
   extraction tools instead.
3. **Write the mapping before building.** Source component → target component + variant + row
   `DefinitionId` + row layout (`ContainerWidth`/`GapX`). Verify every target type exists via
   `get_item_types`. Swift v1 → v2 has no `TextAdvanced` and no `SectionHeader`; both collapse
   to `Swift-v2_Text`. Full-bleed flush tile grids need `ContainerWidth: 4` + `GapX: 0`.
   `ProductGroupGrid` shows at most five per row: six or more like tiles are a `6Columns` row
   of `Card`s (a white card on a grey band is the paragraph's own `ColorSchemeId` on a
   `lightgrey1` row). The pictures in one row of cards share one shape and margin; a line
   drawing needs room around it in the file itself, or it fills the card edge to edge.
   A video over the upload cap plays from its absolute address on the source site
   (`VideoSource.Path`). A newsletter or contact form is a real form (see the form recipe in
   `dw-swift-migrate-site`'s content-rebuild reference), never a picture of one.
4. **Media on disk**, per the bulk-media gotcha in `dw-swift-page-blocks` — never base64 dozens
   of images through `upload_file`.
5. **Links to pages that don't exist in the target** resolve to nothing. Either point them at
   the source site's absolute URLs or leave them off — say which you did.
6. Then follow the shared discipline below, and verify by re-shooting and diffing against
   step 1: the pictures band by band, and the measured numbers (band colours in order,
   heading weights, button corner).

### Header, footer and un-reproducible modules

- **Header/footer:** read the chrome the area already has: `get_areas` for the master's
  `HeaderDesktop` / `HeaderMobile` / `FooterDesktop` / `FooterMobile` link fields, then
  `get_pages_by_area_id` and `get_paragraphs_by_page_id` on the pages those fields point at, and
  reuse it. Build a missing one as a page under a parent page (not at the website's root) with
  `save_pages`, `save_grid_rows` and `save_paragraphs` (a `Swift-v2_Header` page with Logo and a
  horizontal Navigation, a `Swift-v2_Footer` page with Logo, a vertical Navigation and the
  copyright), or `copy_page` it from another Swift 2 website, and link it in the four Master
  fields with `set_item_field_values`.
- **Third-party embeds are not content.** Source pages carry blocks that are really external
  services: an unknown custom element (`<f24-form>`, `<x-*>`), a field whose entire value is a
  `<script>`, an iframe to a non-media host, a loader placeholder. Spot these at the
  **mapping** stage, not at the end.
  Then: build the **native equivalent** where one exists (a newsletter signup should become a
  real Swift form, not a picture of one); offer a native look-alike for purely **decorative**
  blocks (a `Poster` with the real copy and image); otherwise side-list it as "external
  service, not reproduced" and leave the slot empty.
  **Ask before simulating — never silently ship a look-alike.** And never let a simulation
  appear to collect data it cannot deliver: a fake newsletter or contact form that looks live
  but discards what people type costs the site real submissions and real trust. Either wire a
  genuine native form, or make it visibly a non-submitting placeholder. Same rule for anything
  implying a live integration — stock, prices, account state.

## Design discipline (both modes)

- Choose each page's sections and colour bands for its content, brand and visitors (see
  "Composing a page" in `dw-swift-page-blocks`).
- Use `3Columns` for any "three of a thing" (features, team, cards); don't stack them in a
  single column.
- Snap every component/variant/`DefinitionId` to what `get_item_types` /
  `get_paragraph_templates` / `get_row_definitions` actually return — never write a guessed
  name.
- Blank text fields you aren't using so no placeholder demo copy leaks through.
- **Use only images whose subject fits the section.** Discover the solution's media first (read
  an existing paragraph's `Image`, or the media tools) and check what each file depicts. The
  site's own brand or product photos are off-topic when the page is about something else — an
  unrelated photo is worse than none. When nothing fits, leave the slot empty and compose the
  section from components without image space (`Feature`/icon rows, `Text` in banded rows)
  rather than an image-led variant with a blank `Image`; never create an `Image` paragraph you
  can't fill. Tell the user which sections need images. (See the image + rich-text contracts
  in `dw-swift-page-blocks`.)
- **Write Title/Subtitle/Eyebrow/Text as HTML, never bare strings.** These fields render raw,
  so a plain `Title` becomes tiny unstyled text glued to the next field. Use only markup the
  editor itself produces (see "Field & template contracts" in `dw-swift-page-blocks`). This is what gives the page its type hierarchy and vertical
  rhythm. **Express vertical spacing as markup** — separate `<p>` elements, or a `<br>` pair — because
  the field renders raw and a blank line between two runs of text is whitespace in the markup, not a
  gap on the page. (The write path itself is faithful: a `RichTextEditor` value round-trips byte for
  byte through `set_paragraph_item_fields` on DW 10.28.x, so this is a rendering choice rather than a
  data-loss workaround —
  [`dw-content-modelling/references/page-paragraph-writes.md`](../dw-content-modelling/references/page-paragraph-writes.md).) `Feature` icons are SVG file paths (`/Files/Images/Icons/…svg`), not `bi …` classes.

## The visual quality bar — what separates a 6/10 page from a 9–10/10 page

A page can clear every contract above and still look amateur. Apply all of these:

- **One type scale, used consistently.** The same level for the same role on every page, with
  sizes from the brand's typography. Mixing levels for the same role reads as a mistake.
- **Legible eyebrows — never washed-out grey.** If the design uses eyebrows, give them the
  scheme's text or accent colour, and set their look in the typography or a template, not with
  inline style.
- **Distinct, on-topic imagery — or none.** Never reuse the same photo twice on a page, and
  make each image *mean* its section. Verify what a file actually depicts before using it —
  generic "environment/stock" folders and the brand's own product set may both be off-topic
  for this page. When unsure, leave the slot empty and use an image-free component.
- **Force a consistent aspect ratio on every image in a grid.** Cards in a row use `.card
  h-100` so the *container* equalises, but raw images of different native ratios still make
  the grid ragged. Append a crop ratio to the image path — `…/red.jpg?r=3/2` — and use the
  SAME ratio for all cards in the row. (`?r=W/H` also works to make a wide editorial band,
  e.g. `?r=21/9`.)
- **No dead CTA bands.** A full-width banded row holding a lone button reads as an empty
  colour block. Give every CTA section a heading + one line of copy + the button — the `Text`
  component carries `FirstButton`, so a single `Text` paragraph (`Title` + short `Text` +
  `FirstButton`) is a complete CTA section. Differentiate repeated CTA labels by what they do
  ("Shop the trio", "Book the tour") rather than three identical "Learn more"/"Shop now".
- **Blank unused `Subtitle` explicitly.** A newly created `Text`/`Poster` paragraph can
  materialise a shipped `Subtitle` placeholder that leaks between the heading and body. Set
  `Subtitle` to `""` on every paragraph where you don't use it.
- **Prefer a `3Columns` row of `Card`s over a `Slider` for a small fixed set.** Repeatable
  child-item updates (Slider/Accordion children) do not reliably re-render after edit on a
  live host — get the children right at create time, or use `Card`s (full per-item control,
  differentiated CTAs, no placeholder leak) when you have ≤4 items.
- **In an image-beside-text band, make the TEXT set the row height — not the image.** A
  `2Columns` (6/6) row with a square-ish photo lets the image dictate the height, so the copy
  top-aligns and leaves a big dead gap beneath it. Three levers, apply all three: set the
  row's `VerticalAlignment: "Center"` so the text centres against the image instead of hugging
  the top; give the text the wider column (`2Columns_8-4`, or `4-8` with the image first,
  alternating sides down the page); and crop the image to a landscape ratio with `?r=4/3` (or
  `3/2`). Verify by measuring row and column heights in the browser, not by eye.
- **Match testimonial author to the portrait.** If a `Blockquote` uses an `AuthorImage`, the
  name must fit the person shown, and force a legible author colour on dark bands
  (`style="color:#<light>;"`).

A quick self-check before declaring done: open the page in a browser and read each band — is
every heading clearly larger than its body? does every image fit its section's meaning and is
it unique? does every coloured band carry content, not just a button? is any eyebrow/sub-line
hard to read? Fix what fails; those are exactly the points a visual audit marks down.

## Confirm before writing

Before the first write, state the page + where it goes, the source of the design (which
reference page, or "from the supplied image"), the section→component plan (rows with their
layout + component + scheme), and whether it will be published. For Mode B, the
section→component map IS the thing to confirm — get it right before writing.

When the client gates each write behind its own approval step (as Dynamo does), that approval
is the confirmation: put the plan in the reply and proceed to the writes — do not stop to ask
for a go-ahead or for placement. Choose the placement yourself (beside the reference page, or
under the area root) and state it in the plan.

## Verify + summary

**Address the page by a measured prefix, not a derived one.** Before the first fetch, confirm the
storefront prefix by fetching a page that certainly exists under each candidate and keeping the one
that answers 200: the live prefix is the area culture as a path segment (`en-US` → `/en-us/`), and
the area's url name is commonly decorative, so a URL built from it 404s and reads like a failed
publish. Every verify URL and every URL written into page copy comes from that measurement
([`dw-swift-building`](../dw-swift-building/SKILL.md) Core Rules).

**Fetch the rendered page** with `fetch_frontend_page_html` and read it — confirm it shows
real content, NOT raw `{"Label":…}` JSON, overlapping/garbled text, or "the selected option no
longer exist". Reading back the stored structure is **not enough**: a page with perfectly
valid rows and paragraphs still renders broken if one `Template` path, button value, or scheme
id is wrong (that exact failure looks fine in `get_paragraphs_by_page_id`). If the render is
broken, find the offending field (almost always a bad `Template` path or button shape), fix
it, and re-fetch.

Also check the page is not merely *valid* but *designed* — these render fine structurally yet
look broken/boring, and each maps to a contract in `dw-swift-page-blocks`:
- **Headings the same size as body, or a title run into the next text** ("Free
  deliveryFree shipping…") → that field holds a bare string; rewrite it as the editor would:
  choose the heading level the role needs (H1–H6 in the element menu) and a style in the style
  menu (`dw-h1`–`dw-h6`), normally the matching one (`<h2 class="dw-h2">`), or another level's
  when it should look different. The size comes from the typography, never from other classes in
  the field.
- **A flat color block where a hero should be, or text-only cards** → the `Image` field is
  blank; assign a media file that fits the section, or switch to an image-free component and
  list the section as needing an image.
- **A USP/feature with no icon** → `Icon` is a CSS class string, not an SVG file path.
The published page is best inspected by rendering it in a browser (e.g. open its URL) — the
title-size and missing-image problems are obvious visually but invisible in the stored JSON.

**Four defects clear every check above and still ship a broken page**, because each needs a
measurement rather than a read: horizontal overflow at phone widths, a control that is present and
styled but sits under a card's stretched row link so clicks land on the anchor, an anchor coloured by
its row's *declared* colour scheme rather than by the background the page actually paints, and a row
that renders nothing while still paying its spacing. When the page is designed rather than merely
valid, run the browser leg in
[`dw-swift-building/references/layout-verification.md`](../dw-swift-building/references/layout-verification.md)
— it names the probe for each and the offender-reporting shape that makes a failure attributable.
Three rules from it are worth carrying even without the probes: measure overflow as
`innerWidth === requested` **and** `body.scrollWidth === innerWidth`; measure **both** auth states,
because Swift's mobile header renders a wider control when nobody is signed in; and adjudicate
overflow by measurement, never from a full-page capture.

Then read the structure back (`get_grid_rows_by_page_id` + `get_paragraphs_by_page_id`) and
confirm rows/components/schemes match the plan. If publishing, that is a separate write —
propose it as its own step. Report: rows + components created, color schemes used per band,
the render-check result, anything the image asked for that Swift 2 can't express (and what you
did instead), any copy still needed, and which sections need images. Nothing silent.

## Recovery

- Write fails on item-type/schema validation → re-read `get_item_type_fields` (`systemName`) for that
  component and fix the field name; never invent placeholder values to satisfy a required
  field.
- A row renders structureless → its `DefinitionId` was omitted or wrong; re-set it via
  `save_grid_rows`.
- The look is off after build → check each row's `ColorSchemeId` (the look lives on the row,
  not the page).

## Out of scope

Custom CSS/JS, bespoke layouts the grid can't express, per-column spacing/offsets (not
settable — see the ceiling in `dw-swift-page-blocks`), product-list/detail design (PIM-driven),
and whole-site import ([dw-swift-migrate-site](../dw-swift-migrate-site) /
[dw-swift-upgrade](../dw-swift-upgrade)). When the design needs something past the
ceiling, say so and offer the closest Swift 2 composition instead of pretending.
