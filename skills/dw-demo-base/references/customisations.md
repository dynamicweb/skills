# Customisations governance

## Contents

- [What the rule *actually* forbids vs. doesn't forbid](#what-the-rule-actually-forbids-vs-doesnt-forbid)
- [1. Ledger template location](#1-ledger-template-location)
- [2. Drop the template at scaffold time](#2-drop-the-template-at-scaffold-time)
- [3. Write-time preflight (mandatory)](#3-write-time-preflight-mandatory)
- [4. Approve+log row format](#4-approvelog-row-format)
- [5. Glob coverage notes](#5-glob-coverage-notes)
- [6. Cross-references](#6-cross-references)
- [7. Audit — end-of-phase verifier](#7-audit--end-of-phase-verifier)

Customisations governance for the per-demo project. Two artefacts: the per-demo `<demo>\CUSTOMISATIONS.md` ledger (template at `assets/CUSTOMISATIONS.md.template`, dropped at scaffold time) AND the write-time preflight that appends to it. The audit recipe (§7 below) is the verifier -- its output is paste-ready slide content for the demo's closing customisation-budget review.

This file is the long-form contract for **the customisations-ledger preflight**. The orchestrator's summary -- including the canonical preflight prompt -- lives in `SKILL.md` "Two guarded-writes"; see also the sister contract `references/customer-context.md` (the customer-context read-only contract) which shares the *same mental model* -- write-time preflight on a path glob -- with a single hard-abort branch instead of three.

## Never put user passwords (or any secret) in the ledger

`CUSTOMISATIONS.md` is a **git-tracked** file — it must never carry plaintext **user passwords**
(buyer / CSR / admin persona logins), API keys, or bearer tokens. Keep demo login passwords in the
**gitignored** `notes/credentials.local.md` only, and reference them from the ledger **by pointer**,
never by value — e.g. a row reason reading `buyer/CSR logins: see notes/credentials.local.md`, not the
password itself. (`notes/` is gitignored by construction in a scaffolded demo — same rule as
[`dw-demo-foldback`](../../dw-demo-foldback/references/fold-back-workflow.md) "What to scrub".) This mirrors the bearer-token storage
contract in [`mcp-setup.md`](mcp-setup.md) Step 6 (secrets live in the gitignored `notes/credentials.local.md` or a password manager, never in a Claude memory file;
pointers live in tracked files) and the cheat-sheet customer-safety rule. A plaintext password found in
the tracked ledger is an audit finding — move it to `notes/credentials.local.md` and leave a pointer.

## What the rule *actually* forbids vs. doesn't forbid

The rule forbids backend C# code under specific globs:
- `Dynamicweb.Host.Suite/Controllers/**/*.cs`
- `Dynamicweb.Host.Suite/Providers/**` (PriceProvider, PaymentProvider, etc.)
- Any `*Controller.cs`

These DO NOT count as customisations and SHIP unprompted:

| Surface | Ledger row? | Reason |
|---------|-------------|--------|
| `NotificationSubscriber` subclass | NO | Standard cross-cutting hook; in `Dynamicweb.Examples` |
| Static helper class | NO | Not in preflight glob |
| Custom item type definition (`<Prefix>_*.xml`) | NO | Content schema, not code |
| Razor template edit | NO | `.cshtml` outside preflight glob per re-skin.md §5 |
| Custom field on `AccessUser` / `EcomProducts` / `ProductGroup` | NO | Data change |
| Custom SQL helper / repository class (read-only) | NO | Not in preflight glob — but consider an MCP gap instead |

**Why this matters:** projects routinely over-interpret the rule to bar Notification subscribers, which then forces SQL backfills (`OrderCustomerNumber`, `OrderComplete=1`) that should have been runtime subscribers. The rule is conservative-by-design — the pitch beat of "low customisation budget" depends on it — but conservatism applies to Controllers/Providers, not "any code we write."

Cross-reference: [`../../dw-render-razor/references/razor-surfaces-and-pitfalls.md`](../../dw-render-razor/references/razor-surfaces-and-pitfalls.md) §1 ("cross-cutting redirects") — the `NotificationSubscriber` on `Notifications.Standard.Page.Loaded` is the canonical anon-gate / role-gate hook and does NOT trigger this preflight.

## 1. Ledger template location

The per-demo ledger lives at `<demo>\CUSTOMISATIONS.md` (solution root, **NOT** under `Dynamicweb.Host.Suite\`). The template at `assets/CUSTOMISATIONS.md.template` is dropped at scaffold time (see `references/scaffold.md` Section 6 -- at scaffold time, copy `assets/CUSTOMISATIONS.md.template` to `<demo>\CUSTOMISATIONS.md`, replacing `<demo-name>` with the actual demo folder name).

The ledger is **append-only by convention.** The audit recipe reads it; the write-time preflight appends to it on the Approve+log branch. Nothing else writes to it.

## 2. Drop the template at scaffold time

This snippet executes during a fresh scaffold flow. It is idempotent in the sense that running it twice overwrites the existing ledger -- which is fine on first scaffold and not what you want afterwards. Skip this block if `CUSTOMISATIONS.md` already exists in the working directory.

**A closing audit of a ledger that does not exist is a SKIP with a reason, not a failure.** The audit
recipe below reads `<demo>\CUSTOMISATIONS.md` and counts the files under the host's controllers
directory; on a solution scaffolded outside this skill, neither path exists, and a verification step
that closes on them reads as an assert an agent has to satisfy by inventing one. Test for both first:
when the ledger is absent, record the closing leg as **SKIPPED — no customisations ledger on this
solution** (and offer the entry-check drop below), and when the controllers directory is absent, record
the file count as zero rather than as a mismatch.

**Check for the ledger on entry, not only at scaffold.** A solution scaffolded by anything other than `references/scaffold.md` never ran this block, so the ledger is absent and the write-time preflight has nothing to append to -- the same absent-carrier-file gap the customer-context contract closes with its own entry check ([customer-context.md](customer-context.md) §6). Test for the file on first load in a demo solution and drop the template when it is missing:

```powershell
$skill = "$HOME\.claude\skills\dw-demo-base"
$demoName = Split-Path -Leaf (Get-Location)
$template = Get-Content "$skill\assets\CUSTOMISATIONS.md.template" -Raw
$ledger = $template -replace '<demo-name>', $demoName
Set-Content -Path "CUSTOMISATIONS.md" -Value $ledger -Encoding UTF8
Write-Host "Dropped CUSTOMISATIONS.md ledger for demo: $demoName"
```

For an idempotent variant that refuses to overwrite an existing ledger:

```powershell
if (Test-Path "CUSTOMISATIONS.md") {
  Write-Host "CUSTOMISATIONS.md already exists -- leaving it alone."
} else {
  $skill = "$HOME\.claude\skills\dw-demo-base"
  $demoName = Split-Path -Leaf (Get-Location)
  $template = Get-Content "$skill\assets\CUSTOMISATIONS.md.template" -Raw
  $ledger = $template -replace '<demo-name>', $demoName
  Set-Content -Path "CUSTOMISATIONS.md" -Value $ledger -Encoding UTF8
  Write-Host "Dropped CUSTOMISATIONS.md ledger for demo: $demoName"
}
```

## 3. Write-time preflight (mandatory)

Before writing any file matching the globs in Section 5, **INVOKE `AskUserQuestion`** -- the canonical prompt (exact wording + the three branch outcomes Approve+log / Refactor instead / Cancel) lives in `SKILL.md` "Two guarded-writes". Do not paraphrase it from here.

**Rationale:** Many B2B customers are fleeing heavily-customised legacy commerce/ERP stacks. The customisation budget is itself a pitch beat at the demo's closing slide -- every approved row is a deliberate trade-off; every Cancel/Refactor is a small win. (The exact slide checkpoint is project-specific; see the demo's `.planning/` for the budget review milestone.)

## 4. Approve+log row format

On Approve+log, append exactly this row format to `<demo>\CUSTOMISATIONS.md`:

```
| YYYY-MM-DD | <relative path from solution root> | controller / provider / razor / other | <one-sentence reason from the user> | <approver name> |
```

Example:

```
| 2026-08-15 | Dynamicweb.Host.Suite/Controllers/PunchOutController.cs | controller | Inbound cXML endpoint for DEMO-40 punch-out simulator. Stock providers don't expose a cXML body parser. | Justin |
```

The audit recipe (§7) reads these rows by matching `^\|\s*\d{4}-\d{2}-\d{2}` -- the date-prefix is the row marker. Rows without an ISO-8601 date in column 1 are ignored by the audit (intentional -- header rows, separator rows, and the placeholder `_(append rows here)_` row are excluded). The ledger has two tables: `## Code` first, then `## Template, translation and configuration changes (not code)`. Only rows of the Code table count; a dated row in the second table records a template copy, a translation key or a setting and is never counted as custom code.

## 5. Glob coverage notes

The preflight globs are intentional:

- `Dynamicweb.Host.Suite/Controllers/**/*.cs` -- primary target. The end-of-build audit verifies this folder contains zero `.cs` files.
- `Providers/**` -- any custom Provider class anywhere in the solution. Providers (notification, payment, shipping, integration, etc.) are a customisation-budget category in their own right.
- `*Controller.cs` -- broader catch-all. Matches `Controllers/Foo.cs`, `Areas/Admin/BarController.cs`, anywhere in the tree, even if not under a folder named `Controllers/`.

Razor files (`*.cshtml`) are **NOT** in the preflight glob. DW10 templates are conventional, not "customisations" in the pitch sense -- a Swift template override is part of normal demo-build flow, not a customisation-budget hit. If a razor IS modified for a clearly-customisation reason (e.g., hard-coded business logic in a template), it goes in `CUSTOMISATIONS.md` as a `razor` type row by user request, not by preflight. The Razor escalation ladder for Swift demos lives in `dw-demo-swift/references/re-skin.md` §Pixel-perfect escalation.

## 6. Cross-references

- The audit recipe is §7 below -- run it on demand and at end of every phase.
- The customer-context guard (`references/customer-context.md`) shares the *mental model* (write-time preflight) but uses a hard-abort branch only.
- SKILL.md's "Two guarded-writes" section is the orchestrator's summary and owns the canonical preflight prompt; this file is the long-form contract.
- `assets/CUSTOMISATIONS.md.template` is the parametric ledger (single placeholder: `<demo-name>`).

## 7. Audit — end-of-phase verifier

The audit is the verifier for the write-time preflight: it checks that the file count under `Dynamicweb.Host.Suite/Controllers/` matches the ledger row count and that the customisation budget held. Run it at **every customer-demo phase boundary** and as the **final review for the demo's closing customisation-budget slide** — the here-string output is paste-ready slide content; the format IS the slide, do not embellish (replace `<demo-name>` with the demo folder name when pasting; the recipe deliberately does not auto-substitute). Run from the solution root (one level above `Dynamicweb.Host.Suite/`):

```powershell
$controllers = Get-ChildItem -Recurse -Path "Dynamicweb.Host.Suite/Controllers/" -Filter "*Controller.cs" -ErrorAction SilentlyContinue
$controllerCount = ($controllers | Measure-Object).Count

# Only the Code table counts: stop at the heading of the second table (template, translation and
# configuration changes), whose dated rows are a record, not custom code.
$codeLines = @()
foreach ($l in (Get-Content "CUSTOMISATIONS.md" -ErrorAction SilentlyContinue)) {
  if ($l -match '^##\s.*\(not code\)') { break }
  $codeLines += $l
}
$ledgerLines = $codeLines |
  Where-Object { $_ -match '^\|\s*\d{4}-\d{2}-\d{2}' }   # date-prefixed rows only
$ledgerCount = ($ledgerLines | Measure-Object).Count

# Paste-ready output
@"
## Customisation budget -- <demo-name>

- **Rows logged in CUSTOMISATIONS.md:** $ledgerCount
- **Files under Dynamicweb.Host.Suite/Controllers/:** $controllerCount
- **Target:** $ledgerCount rows logged, 0 files under Controllers/
- **Status:** $(if ($controllerCount -eq 0) { 'TARGET MET ✓' } else { 'TARGET MISSED -- review each file' })
"@
```

Interpreting the output:

- **`TARGET MET`** (`controllerCount -eq 0`): the budget held — the demo is built entirely on stock DW10 + configuration. The win condition; the slide reads as a clean "zero customisations" pitch beat.
- **`TARGET MISSED`**: custom controllers exist — cross-reference each `Controllers\*Controller.cs` against the ledger row by row. A file with a row is a deliberate, approved trade-off ("N approved customisations, all listed in the ledger"); a file without a row was written **without preflight** — investigate before declaring the phase complete.
- **`controllerCount -eq ledgerCount` (both > 0)**: budget held to plan; acceptable for the pitch, but the win condition is still zero.

**Detection signature for a preflight bypass** (`controllerCount > ledgerCount`) — walk the difference:

```powershell
$loggedFiles = $codeLines |
  Where-Object { $_ -match '^\|\s*\d{4}-\d{2}-\d{2}' } |
  ForEach-Object {
    # Column 2 of the row, trimmed
    ($_ -split '\|')[2].Trim()
  }

$onDiskFiles = Get-ChildItem -Recurse "Dynamicweb.Host.Suite/Controllers" -Filter "*Controller.cs" -ErrorAction SilentlyContinue |
  ForEach-Object { $_.FullName -replace [regex]::Escape((Get-Location).Path + '\'), '' -replace '\\', '/' }

$missingFromLedger = $onDiskFiles | Where-Object { $loggedFiles -notcontains $_ }
if ($missingFromLedger) {
  Write-Host "Files on disk without ledger rows (preflight bypass):"
  $missingFromLedger | ForEach-Object { Write-Host "  $_" }
}
```

This is a defense-in-depth check: the convention-based preflight assumes Claude reads `SKILL.md` and follows the rule; this audit catches the residue post-hoc. The audit recipe IS the verifier for the closing customisation-budget success criterion.
