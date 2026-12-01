# Pre-demo check: every surface the demo uses, not the storefront alone

Run this before every live demo or recording, and again after anything that can take a dependency
away from a running host: a host or VM restart, a machine reinstall, a database restore, a licence
change. It takes a few minutes and is read-only apart from the one form submission and, where the demo
has them, the reset and story-dates scripts of §3.

## Contents

- [Why the storefront is not enough](#why-the-storefront-is-not-enough)
- [1. Storefront, admin and MCP in one run](#1-storefront-admin-and-mcp-in-one-run)
- [2. Mail: the listener, then one real form submission](#2-mail-the-listener-then-one-real-form-submission)
- [3. Story dates and the rehearsal reset](#3-story-dates-and-the-rehearsal-reset)
- [Reading the result](#reading-the-result)

## Why the storefront is not enough

A storefront that answers 200 proves the web server and the frontend, nothing else. Two failures leave
it answering while the demo is already broken:

- **The licence is gone.** After a machine reinstall or a lapsed trial, the storefront keeps serving
  while `/Admin/` and `/admin/mcp` both answer `302` to `/admin/license`. The back-office half of the
  demo is lost and every MCP client fails. Seen on several hosts on the same day after one reinstall.
  Installing the licence again restores the admin and MCP at once; clients that poll MCP resume by
  themselves.
- **The mail target is gone.** A demo host that sends its mail to a local listener (`127.0.0.1:25`, the
  usual offline setting, see [`dw-setup-config`](../../dw-setup-config/SKILL.md) "SMTP") loses that
  listener when the machine is reinstalled. Every page renders; the first form that sends mail ends on
  an exception, in front of the audience.

## 1. Storefront, admin and MCP in one run

Run the host readiness harness with the demo's MCP key, so the handshake and tool count run too:

```powershell
pwsh -NoProfile -File ../../dw-setup-install/scripts/Test-DwHostReady.ps1 `
    -BaseUrl "https://<demo-host>" -McpToken $env:DW_MCP_TOKEN -OutFile notes/pre-demo-check.md
```

[`Test-DwHostReady.ps1`](../../dw-setup-install/scripts/Test-DwHostReady.ps1) reports the storefront,
`/admin` licensed (not landing on `/admin/license`), the `/admin/mcp` gate, the MCP `initialize`
handshake, a tool count above 200 and two data reads. Without the MCP key the handshake rows are
skipped, which is not a pass: the check is incomplete until they ran.

`admin licensed` failing with the storefront passing is the licence case above. Install the licence
(the trial step in [`scaffold.md`](scaffold.md) §3 on a local host), then run the harness again; do
not start the demo on the first green storefront.

## 2. Mail: the listener, then one real form submission

Read the mail server the host sends to (`/Globalsettings/System/MailServer/Server` and its port, or
Settings > System > Web and HTTP > SMTP), then prove something accepts mail there:

```powershell
$smtpHost = '127.0.0.1'; $smtpPort = 25          # what the host's settings name
$c = [System.Net.Sockets.TcpClient]::new()
try {
    $c.Connect($smtpHost, $smtpPort)
    $banner = [System.IO.StreamReader]::new($c.GetStream()).ReadLine()
    "SMTP listener: $banner"                     # expect a line starting with 220
} catch { "NO SMTP listener on ${smtpHost}:${smtpPort}: $($_.Exception.Message)" }
finally { $c.Dispose() }
```

A listener alone is not the proof. Submit one real form the demo uses (a contact, quote or request
form; the one in the storyline when there is one) through the browser, and assert:

- the page lands on the form's receipt or thank-you page, not on an error;
- the message reached the listener (its log or drop folder) or the form's own submission list.

**A listener started by hand does not survive a reboot.** A small SMTP sink run from a shell for one
session is gone after the next restart, and the check above is the only thing that notices. Register
the sink as a service or a start-up task on a demo machine, or run this check after every restart.

## 3. Story dates and the rehearsal reset

Both scripts are written during the build (canonical flow steps 5 and 6 in [`../SKILL.md`](../SKILL.md)),
right after the story data is seeded and before the first walkthrough, and run on the morning of every
rehearsal and of the demo. A demo whose story quotes no relative dates and places no orders on camera
needs neither: say so in `DEMO-PLAN.md`.

**Story dates.** A plan that tells its story relative to today ("placed 3 days ago", "due in 20 days",
"ready for pickup") rots within a week of a build that seeded fixed dates. The dates live in several
places, and the script owns all of them:

| Where the date lives | How the script writes it |
|---|---|
| `EcomOrders.OrderDate` / `OrderCompletedDate` | `SQL`, written LAST, then the `OrderService` flush ([`dw-data-access`](../../dw-data-access/SKILL.md) `recipes-commerce-orders.md` "Backdating an order"); no MCP tool or Management API member writes them. Local installs only |
| order field values, JSON-valued fields included | MCP `bulk_set_order_field_values` |
| files the story shows (staged JSON, dates printed in sample PDFs) | the files directly |

- `-Today` (default now) computes every date from the plan's days-ago column: delivery and pickup dates
  on working days, payment due dates moved off weekends. `-DryRun` prints old and new.
- `-Check` compares the database, the files and the order service's own read (MCP `get_orders_by_ids`)
  with the computed dates and exits 1 with the list.
- A future date the presenter says aloud and the plan fixes is checked, never rewritten: fail when it is
  less than 14 days ahead.
- A nightly date-shifting scheduled task is not this step: it silently moves dates the presenter quotes.

Measured on DW 10.30.8: `-Today <today + 7> -Check` exited 1 listing every story date that was off; a
plain run, then `-Check`, exited 0. Six runs over two days needed no application-pool recycle.

**Rehearsal reset.** Every rehearsal that places the story order leaves an order, carts and lower stock
behind, and ad-hoc clean-ups each carry their own idea of "seeded". Define the story start once (the
seeded order ids, no carts, the plan's stock table, a committed baseline JSON of the seeded orders'
values with the dates left out) and make one script return to it:

1. Refuse while a non-seeded order or cart changed in the last few minutes (someone is mid-checkout)
   unless `-Force`; `-DryRun` lists what it would remove.
2. Remove every cart that is not seeded with MCP `delete_order {id, hardDelete: true}`, and every
   non-seeded order with `delete_order {id, force: true}` (a soft delete; the platform refuses a hard
   delete of a completed order whose capture is not cancelled). To remove the soft-deleted rows too,
   local installs only, by SQL, never touching a seeded id:

   ```sql
   -- per non-seeded order id, after the soft delete
   DELETE FROM EcomOrderDebuggingInfo              WHERE OrderDebuggingInfoOrderId = '<id>';
   DELETE FROM EcomOrderLines                      WHERE OrderLineOrderId = '<id>';
   DELETE FROM EcomOrderContextAccessUserRelation  WHERE OrderContextAccessUserOrderId = '<id>';
   DELETE FROM EcomOrders                          WHERE OrderId = '<id>';
   ```

3. Set stock back to the plan's table with MCP `set_product_stock`, never to a snapshot of an
   already-touched database.
4. Restore the seeded orders' values from the baseline JSON.
5. Flush the order, product, stock and stock-unit service caches (`GetServiceCaches` names them; the
   SQL deletes owe the `OrderService` flush), then run the story-dates script and its `-Check`.
6. Print one line: `RESET OK: <n> change(s)` with the order, cart, order-line and stock counts, or the
   list of what is off, and exit 0 or 1.

Measured on DW 10.30.8: after a placed story order, a split into two saved carts and lowered stock, the
reset printed `RESET OK: 7 change(s)`, a second run `RESET OK: 0 change(s)`, and the next story order
placed on the first try.

## Reading the result

The host is ready for the demo when every harness row passes with the MCP key given, the form
submission ended on its receipt page, and, where the demo has them, the reset printed `RESET OK` and the
story-dates `-Check` exited 0. Anything else is a stop: fix it and run the check again. Write
the harness report and the form result into the demo's `notes/` so the next session can see when the
host was last proven.
