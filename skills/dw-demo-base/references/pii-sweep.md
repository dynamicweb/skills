# PII and vendor-boilerplate sweep — a blocking pre-demo leg

> **Read this before any demo is shown, published, screenshared or handed over.** A Dynamicweb demo host —
> cloned *or* freshly built from stock Swift — routinely serves **real people's personal data** and the
> **platform vendor's own legal copy** to a customer audience. Both are live privacy and brand exposures, not
> polish items. This file owns the method; it is deliberately a method and not a checklist of names, because
> the recurring failure is a name-based checklist that reports clean.

## Contents

- [The three rules, stated once](#the-three-rules-stated-once)
- [Rule 1 — anonymisation is a whole-database string sweep, re-run after every pass](#rule-1--anonymisation-is-a-whole-database-string-sweep-re-run-after-every-pass)
- [Rule 2 — stock Swift ships the VENDOR's own PII and legal copy](#rule-2--stock-swift-ships-the-vendors-own-pii-and-legal-copy)
- [Rule 3 — a term-grep cannot find placeholder data containing none of your terms](#rule-3--a-term-grep-cannot-find-placeholder-data-containing-none-of-your-terms)
- [Rule 4 — assert a PREDICATE over the table, and re-run it AFTER the closeout gate](#rule-4--assert-a-predicate-over-the-table-and-re-run-it-after-the-closeout-gate)
- [The sweep, end to end](#the-sweep-end-to-end)
- [Removing an inherited area from a cloned host](#removing-an-inherited-area-from-a-cloned-host)
- [Cross-references](#cross-references)

## The four rules, stated once

1. **Renaming the user rows fixes nothing.** Every other layer holds an independent denormalised copy that no
   user-table edit touches. Enumerate by **scanning every string column in the database**, not by querying the
   tables you expect. Orders are the sharpest case: an order row carries its own copy of the customer
   identity — email, name, customer number — captured at order time, and does not join back to the user
   row at render time (RMAs the same). A rename therefore leaves the retired identity on every historical
   order, where it renders on the customer-centre order list and order detail — which is exactly where a
   prospect looks — while every user-table check reports clean. **So the sweep runs over the RENDERED
   corpus as each persona, not over the source tables**: the table-level check passed throughout one such
   incident and proved nothing; the signed-in render is what discriminates. Better still, have generators
   write the final identity from the start — the rename is what strands the copies.
2. **A clean clone is not a clean demo.** Stock Swift demo content ships the *platform vendor's* legal pages,
   corporate addresses and an internal author mailing list. Nothing in a normal build removes them.
3. **A vocabulary sweep cannot find what contains none of your vocabulary.** Add locale-*shaped* patterns and
   keep a rendered-page eyeball pass as a **required** step, not an optional one.
4. **Fixing a row does not fix the provisioning that made it.** Assert a predicate over the table, never a
   check keyed on an id, and re-run it after the closeout gate.

Each rule below is stated as a class of exposure. **Never quote the leaked values** into notes, commits,
tickets, transcripts or skill text — recording the class is the useful part, and copying the data forward is
itself a leak.

## Rule 1 — anonymisation is a whole-database string sweep, re-run after every pass

A brief to retire **one** real identity on an inherited demo named four user rows. The real inventory was
**nine** user rows plus content, orders, addresses, tokens and log text — and behind that sat **25 further
real people** on a presenter-visible admin screen. **Three passes were needed, and each one found a genuinely
new CLASS of exposure.**

**Why the obvious fix under-reaches:** renaming `AccessUser` reaches the user row only. The layers that hold
independent copies, none of which a user-table fix touches:

| Layer | Shape of the copy | Why a targeted query misses it |
|---|---|---|
| **User rows** | more rows than the brief names — clone leftovers, plus rows whose surname sits only in the surname column behind an unrelated display name | a display-name search finds neither |
| **Content** | a customer-facing testimonial, present in **every language layer** | one hit per layer; fixing the master leaves the others |
| **Order snapshots** | hundreds of rows carrying name/email **and postal-address columns** captured at order time | the address columns survive a name/email rename — they are a second pass |
| **Address rows** | private mailboxes and **real home street addresses** | not a name at all |
| **API-key / token labels** | a token labelled with a person's name | nothing about a token suggests PII |
| **Log / debugging text** | hundreds of rows of captured request text | legacy `ntext` columns that a naive bulk `REPLACE` silently skips |
| **JSON merge-field snapshots** | the same identities serialised one layer down inside a recipient-tags blob | invisible to any column-name heuristic |

**The method is the rule:**

1. **Enumerate by scanning EVERY string column** in the database (thousands of them) for the identity — not
   by targeted queries against the tables you predicted. The inventory above was found this way and could not
   have been found the other way.
2. **Classify each hit by SAMPLING THE VALUES, not by table name.** person / vendor-branding / infrastructure
   are three different dispositions, and the table name predicts none of them.
3. **Fix, then RE-SCAN.** Fixing one layer exposes the next — the postal-address columns only became visible
   after the name/email pass, and the JSON snapshot only after that.
4. **Search mailbox local-parts and postal addresses, not just names.** The most dangerous single row on one
   host survived the entire first sweep because the mailbox local-part contained neither the first nor the
   last name. That is not an edge case; it is the normal shape of the last surviving hit.
5. **Legacy column types must be named explicitly.** `REPLACE` refuses `ntext` as its first argument, so a
   bulk sweep silently skips exactly the tables where long strings live and then reports a clean pass —
   `CAST(… AS nvarchar(max))` inside the `REPLACE`, and assert zero remaining hits in those columns too
   ([`management-api-and-sql.md`](../../dw-data-access/references/management-api-and-sql.md) "Bulk string edits").

**Gate:** a clone-time sweep asserts **zero hits** for the configured real-person term list across **all**
string columns, with documented audit-trail exemptions named explicitly rather than assumed.

## Rule 2 — stock Swift ships the VENDOR's own PII and legal copy

**This is not clone residue — it is stock template seed data**, so it is present on demos built cleanly from
the shipped content, and nothing in a normal build removes it. Observed on a boat-builder storefront: the
site was serving the **platform vendor's corporate privacy policy verbatim**, naming the vendor's own
third-party data processors as though they were this customer's, while the backend Email-marketing screen
listed the **template authors by name on real vendor mailboxes** — on a screen the demo storyline had already
put on the presentation path.

The classes to sweep, all of them stock:

- **Legal pages** — privacy, cookie and terms copy belonging to the platform vendor, including its named
  third-party data processors and its own CRM/mail vendors. The terms page additionally carries
  **open-source software-licence boilerplate** ("Covered Code", "Licensor", warranty exclusion) on what is
  presented as a retailer.
- **Corporate addresses** — vendor office addresses seeded as user address rows.
- **An internal author mailing list** — named staff on vendor mailboxes in the email-marketing recipient
  table, including names embedded inside third-party email-preview addresses.
- **Contact blocks** — placeholder phone numbers in the vendor's home locale (see Rule 3).

**Two fixes, at two levels:**

- **Edition/layer level:** strip or neutralise vendor legal copy, corporate addresses and the author mailing
  list from the shipped demo content, so no demo inherits them again.
- **Demo level:** add a **vendor-boilerplate sweep** to the demo checklist covering privacy, cookie, terms,
  unsubscribe and the email-recipient table. The enforced form of the stock-content half is
  [`../scripts/Remove-SwiftVendorBoilerplate.ps1`](../scripts/Remove-SwiftVendorBoilerplate.ps1)
  (dry-run by default, `-Apply` to write, originals backed up; local installs only) — it rewrites
  the stock phrases by content match and then lists what remains for the manual pass.

**The de-branding nuance that works:** some vendor strings are *technically load-bearing* — the platform's
own cookies genuinely are named after the platform, and renaming them in the cookie policy makes the page a
lie. **Describe those by purpose rather than inventing false identifiers.** De-brand the marketing and legal
copy; keep technical references accurate.

**Gate:** the rendered corpus contains zero vendor-company strings outside deliberately retained technical
references, and the email-recipient table contains no vendor-domain mailboxes.

## Rule 3 — a term-grep cannot find placeholder data containing none of your terms

A vocabulary-driven sweep over the whole corpus reported **clean** while a placeholder phone number in the
vendor's home country sat on the contact block of a US company, on two live legal pages, in **all three
language layers**. It is unmistakable residue and it matches no word in any term list. It was caught only by
**looking at the rendered page**.

Add **locale-SHAPED patterns** alongside the vocabulary:

- foreign dialling codes / country prefixes that do not belong to the customer's market
- foreign postcode shapes and foreign street suffixes
- company-registration-number formats (`reg. no`, VAT/organisation-number shapes)
- currency and date formats from the wrong locale

And keep the **rendered-page eyeball pass as a required step**. The mechanical sweep and the eyeball pass
fail on disjoint sets: the sweep catches volume and hidden layers, the eyeball catches everything that
matches no pattern anyone thought to write. Neither substitutes for the other — this is the same relationship
as the mechanical detectors vs the human taste sign-off in [`visual-qa.md`](visual-qa.md).

## Rule 4 — assert a PREDICATE over the table, and re-run it AFTER the closeout gate

**Anonymising one row is not removing a person, because the fix targets a ROW and not the provisioning
that creates it.** One workstream closed a privacy gap by deactivating and anonymising a real named
person's `AccessUser` row, and recorded it as the sole surviving artifact of that family. A census a day
later found the same person back under a **new id**: same name, same real mailbox, active, backend-allowed,
created 13 minutes after the anonymisation and before the closeout gate ran. `AccessUserLastLoginOn` was
NULL and `AccessUserLoginType` was 0, so the row was not minted by that person signing in — something
re-provisioned the identity into the site.

The per-id check reports clean and is worthless: **the new row carries a new id, so every check keyed on
the old one passes.** The rule that survives this:

- **Express every privacy claim as a predicate over the TABLE, never over an id.**
  `SELECT COUNT(*) FROM AccessUser WHERE AccessUserEmail LIKE '%@<real-domain>' AND AccessUserActive = 1`
  must be `0`.
  **Local installs only** for the `SELECT`: on a hosted install, run the predicate through `search_users` on the domain and count the active hits.
- **Re-run it AFTER the closeout gate, not before it.** The window between the fix and the gate is exactly
  where a re-provision lands.
- **Deleting the new row is not the fix and re-creates the illusion** — the next provision mints the next
  id and the ledger says "fixed" again. Report the exact rows and hand the decision to the demo owner: a
  real person's login is a decision, not a sweep.

## The sweep, end to end

Run this as a **blocking leg**, not a polish item, on every demo — hardest on an inherited/cloned host.
The mechanical steps (1, 4, and the mechanical half of 6) have an enforced form —
[`../scripts/Invoke-DwPiiScan.ps1`](../scripts/Invoke-DwPiiScan.ps1) (READ-ONLY, classes and
counts only; SQL sections are local-only, the rendered/probe sections run by URL) — run it rather
than retyping the census queries. Steps 2, 3, and 5 remain yours:

1. **Enumerate** — scan every string column for the identity terms **and** the locale-shaped patterns.
2. **Classify by sampling values** — person / vendor-branding / infrastructure.
3. **Fix** — at the layer that owns each hit, not at the user table. For orders that means rewriting the
   denormalised identity on the order rows themselves, and detaching any fixture order from the live
   customer number it was denormalised onto (leave the row and its RMA foreign key intact).
4. **RE-SCAN** — a pass that finds nothing new is the first pass you may believe.
5. **Render and read** — walk the legal pages, the contact blocks, the email/marketing screens and every
   language layer with your eyes, **and crawl the signed-in surfaces as each persona**: customer-centre
   order list, order detail, Account → Orders, and the claim / RMA history. Those pages carry the
   order-time identity snapshot (rule 1) and are invisible to an anonymous crawl and to a table check
   alike. Grep the returned bodies, per persona, for every retired identity.
6. **Assert** — zero term hits across all string columns (documented exemptions only), zero vendor strings in
   the rendered corpus, zero vendor-domain mailboxes in the recipient table, zero foreign dialling codes on
   contact blocks. Every assertion is a predicate over a table, never a per-id check (rule 4).
7. **Re-assert AFTER the closeout gate**, not before it — a re-provision lands in exactly that window.
8. **Do not record the values.** Write down the classes and the counts; never the data.

**A persona rename is a superset of this problem, not a subset** — the retired identity also lives in
harnesses, generators, seeders and secret stores that will *re-publish* it on their next run. See
[`../../dw-demo-swift/references/customer-center.md`](../../dw-demo-swift/references/customer-center.md)
"Renaming a persona is a sweep, not a user edit".

## Removing an inherited area from a cloned host

A clone can carry a whole second website (area) of the source customer. Removing it is not a delete of
its pages: **item rows and cross-area shortcuts are not part of the area.** A `Page` row reaches its
content through `PageItemType` + `PageItemId` into `ItemType_<type>` tables, and deleting the page
leaves that item row behind (measured: 71 pages left 67 orphaned item rows, one holding an external
link to the source brand); a page in a kept area whose `PageShortCut` points into the removed area
leaves a dangling menu entry. The order below is the one measured on a local cloned host by SQL
[dw 10.31 · swift 2.5]. **Local installs only**; whether a Management API area delete removes item
rows and repoints shortcuts was not measured, so run checks 2 and 5 whichever surface deletes. Like every
SQL write it owes a host restart afterwards ([`cache-invalidation.md`](../../dw-data-access/references/cache-invalidation.md)).

1. **Back up the database.** *Check:* the backup file exists and restores to a scratch name.
2. **Find shortcuts from kept areas into the area**, and repoint or stop each one before any delete.
   *Check:* the dry run returns 0 rows after the fix.

   ```sql
   -- local installs only: PageShortCut is on no MCP model and no verb
   SELECT k.PageID, k.PageShortCut FROM Page k
   CROSS APPLY (SELECT SUBSTRING(k.PageShortCut, CHARINDEX('?ID=', k.PageShortCut) + 4, 20) + 'x' AS rest) r
   WHERE k.PageAreaID <> @AreaId
     AND k.PageShortCut LIKE '%?ID=%'
     AND TRY_CAST(LEFT(r.rest, PATINDEX('%[^0-9]%', r.rest) - 1) AS int)
         IN (SELECT PageID FROM Page WHERE PageAreaID = @AreaId);
   ```
3. **Count, then delete, in this order:** the `ItemType_<PageItemType>` rows by `PageItemId`, the
   paragraphs' item rows by `ParagraphItemType` + `ParagraphItemId`, the paragraphs, the grid rows,
   the page permissions, the pages, the area permission, the area. Record each count from a dry run
   before the delete. *Check:* each delete removes exactly its dry-run count.
4. **Before dropping inherited staging tables** (an ERP set from the source customer), prove nothing
   uses them: `sys.sql_expression_dependencies`, every scheduled task's settings and last and next
   run, and the strings of the add-in assemblies. *Check:* no view, procedure or enabled task names
   a table you drop.
5. **Re-run the whole-database string sweep** (the end-to-end sweep above) for the source brand and
   classify what is left. *Check:* no `Page.PageShortCut` resolves to a missing `PageID`; no row in an
   `ItemType_` table of a page or paragraph item type is absent from `Page.PageItemId` and
   `Paragraph.ParagraphItemId` for that type; the brand remains only in tracking, command-log and
   general-log rows.

## Cross-references

- [`online-mode.md`](../../dw-demo-hosted/references/online-mode.md) — the cloned-host remediation playbook; a clone is where rules 1 and 3
  bite hardest.
- [`visual-qa.md`](visual-qa.md) — the rendered-page pass this file makes mandatory, and the same
  mechanical-gate-plus-human-eyeball relationship.
- [`management-api-and-sql.md`](../../dw-data-access/references/management-api-and-sql.md) — legacy `text`/`ntext` columns that silently
  drop out of a bulk string sweep.
- [`customer-context.md`](customer-context.md) — the read-only contract on customer-supplied materials; this
  file is its mirror on the *host* side.
