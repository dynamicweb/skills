# MCP Setup — `.mcp.json` + admin-UI walkthrough + verification gate

## Contents

- [Why API Key by default (not Claude.ai OAuth)](#why-api-key-by-default-not-claudeai-oauth)
- [Step 1 — Discover port from `launchSettings.json`](#step-1--discover-port-from-launchsettingsjson)
- [Step 1b — Generate `.mcp.json` at solution root (bearer placeholder)](#step-1b--generate-mcpjson-at-solution-root-bearer-placeholder)
- [Step 2 — The two-layer TLS bypass](#step-2--the-two-layer-tls-bypass)
- [Step 3 — Create the MCP configuration in DW10 admin UI (API Key)](#step-3--create-the-mcp-configuration-in-dw10-admin-ui-api-key)
- [Step 3b — Paste the bearer into `.mcp.json` and the credentials file](#step-3b--paste-the-bearer-into-mcpjson-and-the-credentials-file)
- [Step 3 (headless alternative) — create the token + MCP config without the admin UI](#step-3-headless-alternative--create-the-token--mcp-config-without-the-admin-ui)
- [Step 3 (Management API alternative): mint a key in one process; rotation stops at mint-and-store](#step-3-management-api-alternative-mint-a-key-in-one-process-rotation-stops-at-mint-and-store)
- [Autonomous/headless fallback — call `/admin/mcp` directly as JSON-RPC 2.0](#autonomousheadless-fallback--call-adminmcp-directly-as-json-rpc-20)
- [Step 4 — The MCP verification gate](#step-4--the-mcp-verification-gate)
- [Step 5 — Install Browser MCP (machine-level, do once per Windows account)](#step-5--install-browser-mcp-machine-level-do-once-per-windows-account)
- [Step 6 — Discover bearer tokens (the discover-from-project-files rule)](#step-6--discover-bearer-tokens-the-discover-from-project-files-rule)
- [Upgrade a package where it is already referenced — never through the Add-in manager](#upgrade-a-package-where-it-is-already-referenced--never-through-the-add-in-manager)
- [Triage table — when verification fails](#triage-table--when-verification-fails)

Wire MCP for the Backend MCP server — the AppStore app **Truvio Commerce MCP**, reached from Claude Code as the server `dynamicweb-commerce-mcp` — on a host running `Dynamicweb.Suite` 10.x. Install the app itself from the AppStore first ([`../../dw-extend-mcp-tools/references/backend-mcp-server.md`](../../dw-extend-mcp-tools/references/backend-mcp-server.md) §1); never pin the pre-rename `Dynamicweb.MCP` package in the host csproj. The canonical flow is **API-Key auth with a static bearer in `.mcp.json`** — five steps in **strict order**:

0. On a first-time machine, install the Browser MCP (Step 5) before anything else — Step 3 is driven through its tools.
1. Write `.mcp.json` with the discovered HTTPS port (bearer placeholder filled in Step 3b).
2. Put the two-layer TLS bypass in place (Step 2).
3. Create the MCP configuration in DW admin UI with **Authentication method = API Key** — DW10 does **not** auto-create one, and the agent drives this itself via the Browser MCP (Playwright). Step 3 is the most-missed step.
3b. Paste the plaintext API key into `.mcp.json` as the `Authorization: Bearer …` header and record it in the gitignored `notes/credentials.local.md` (or a password manager), never in a Claude memory file.
4. Verification gate.
5. When the demo shows the admin AI assistant (copy, translation or attribute suggestions), turn it on after the gate through its settings commands, with the key from a secret store: [`backend-mcp-server.md`](../../dw-extend-mcp-tools/references/backend-mcp-server.md) §6, whose last step is the assert (settings read back, one answered question, the model in the assistant's activity log).

The verification gate (Step 4) refuses to declare 'setup complete' until BOTH `claude mcp list` shows `dynamicweb-commerce-mcp ✓ Connected` AND tool discovery returns > 200 dynamicweb tools.

## Why API Key by default (not Claude.ai OAuth)

For Claude Code + a local Dynamicweb host, **default to API Key auth.** It is restart-resilient (the bearer is DB-backed and revalidated against `AccessUserToken` on every request — no interactive `/mcp` re-auth when the host bounces), has no OAuth client to register, and rides the same `AccessUserToken` model as the Management API token. Use Claude.ai OAuth only when connecting the hosted claude.ai web client (which can't read a local `.mcp.json`). The platform-level auth model (the four `McpAuthMiddleware` handlers, why DCR breaks on restart) is owned by [`../../dw-extend-mcp-tools/references/backend-mcp-server.md`](../../dw-extend-mcp-tools/references/backend-mcp-server.md) §2.

For autonomous/headless standup flows this default is load-bearing: the OAuth path's authenticate step is an interactive click (callback on `localhost:<port>`) + token mint + Claude Code restart — a hard human gate no headless workaround clears, and the single biggest blocker for unattended standup. An automation that reaches it must surface "human action required: click Authenticate, then restart Claude Code from a fresh shell" and stop, never hang waiting for tools that will not load. The API-Key flow (and its Step 3 headless alternative below) is what keeps a standup automatable end-to-end.

---

## Step 1 — Discover port from `launchSettings.json`

Run from the solution root after the first `dotnet run` (see `references/scaffold.md` Section 5):

```powershell
$ls = Get-Content "Dynamicweb.Host.Suite/Properties/launchSettings.json" -Raw | ConvertFrom-Json
$httpsUrl = $ls.profiles.PSObject.Properties |
            ForEach-Object { $_.Value.applicationUrl } |
            Where-Object { $_ -match '^https://' } |
            Select-Object -First 1
# $httpsUrl looks like "https://localhost:44312;http://localhost:5000"
$port = ($httpsUrl -split ';')[0] -replace 'https://localhost:', ''
$mcpUrl = "https://localhost:$port/admin/mcp"
Write-Host "Discovered MCP URL: $mcpUrl"
```

The regex `^https://` + `Select-Object -First 1` pins down the HTTPS profile deterministically; the `-split ';'` then `-replace` strips the protocol/host prefix to leave just the port number.

---

## Step 1b — Generate `.mcp.json` at solution root (bearer placeholder)

Continuing from the snippet above (`$mcpUrl` is in scope). Write `.mcp.json` with the URL now and the bearer as a `<MCP_API_KEY>` placeholder — the actual key is generated in Step 3 and pasted in Step 3b:

```powershell
$mcpJson = @{
  mcpServers = @{
    "dynamicweb-commerce-mcp" = @{
      type    = "http"
      url     = $mcpUrl  # from Step 1
      headers = @{
        Authorization = "Bearer <MCP_API_KEY>"
      }
    }
  }
} | ConvertTo-Json -Depth 5
$mcpJson | Set-Content -Encoding UTF8 ".mcp.json"
```

**At the same time, pre-seed `.claude/settings.local.json` with `enabledMcpjsonServers`** so the project MCP server surfaces without an interactive approval. A project-scoped `.mcp.json` server otherwise sits at "⏸ Pending approval (run `claude` to approve)" — an interactive-only gate no headless/unattended run can click through, so native tools never load. Listing the server in `enabledMcpjsonServers` clears that gate up front (the file also carries the `NODE_TLS_REJECT_UNAUTHORIZED` env layer — Layer 1 of the TLS bypass, Step 2; same file, merge the keys):

```powershell
$settings = @{
  env = @{ NODE_TLS_REJECT_UNAUTHORIZED = "0" }
  enabledMcpjsonServers = @("dynamicweb-commerce-mcp")
} | ConvertTo-Json -Depth 5
New-Item -ItemType Directory -Force -Path ".claude" | Out-Null
$settings | Set-Content -Encoding UTF8 ".claude/settings.local.json"
```

This is a friction fix, not the unattended action path: the sanctioned way to drive the server without any client approval is still direct JSON-RPC against `/admin/mcp` with the bearer (see "Autonomous/headless fallback" below). Pre-seeding surfaces the *native* tools when a fresh Claude Code session can be started; JSON-RPC is what runs when it cannot. The `assets/settings.local.json.template` ships both keys.

The skill's `assets/mcp.json.template` is the parametric source (with literal `<PORT>` and `<MCP_API_KEY>` placeholders); the snippet above is the runtime-discovered version that substitutes the actual port. Either route produces the same JSON shape:

```json
{
  "mcpServers": {
    "dynamicweb-commerce-mcp": {
      "type": "http",
      "url": "https://localhost:44312/admin/mcp",
      "headers": {
        "Authorization": "Bearer <MCP_API_KEY>"
      }
    }
  }
}
```

> **Do not commit the real key.** `.mcp.json` is project-tracked. Leave `<MCP_API_KEY>` as a literal placeholder in source control. The substituted-in version with the real bearer lives on each developer's machine only; the canonical store is the gitignored `notes/credentials.local.md` or a password manager (see Step 6).

---

## Step 2 — The two-layer TLS bypass

The MCP HTTPS handshake to `https://localhost:<PORT>/admin/mcp` requires a TLS bypass for the self-signed localhost dev cert. **Both layers must be in place before continuing** — project-only configuration is silently insufficient: the symptom is `/mcp` reporting "Authentication successful" (the OAuth handshake uses a different code path) while `claude mcp list` says "Failed to connect", the MCP HTTP requests fail with `unable to verify the first certificate`, and no tools load.

- **Layer 1 — project**: `.claude/settings.local.json` at solution root with `{"env":{"NODE_TLS_REJECT_UNAUTHORIZED":"0"}}` — already written by Step 1b above (merge the key if the file carries other settings; `assets/settings.local.json.template` is the parametric source). This layer **documents intent** and is what Claude Code's own settings reader sees for tools/scripts inside the project. It does **not** propagate reliably into the Node TLS handshake performed by the MCP transport.
- **Layer 2 — User-scope env var (the load-bearing layer)**:

  ```powershell
  [System.Environment]::SetEnvironmentVariable("NODE_TLS_REJECT_UNAUTHORIZED", "0", "User")
  $env:NODE_TLS_REJECT_UNAUTHORIZED = "0"   # current process — the dual-set pattern below
  ```

  then **close ALL Claude Code instances and reopen from a fresh PowerShell**. Node's TLS stack reads `process.env.NODE_TLS_REJECT_UNAUTHORIZED` at handshake time; a User-scope var persists and is inherited by every new process under that user — including the MCP transport Claude Code spawns.

**The dual-set env-var propagation pattern (canonical statement — `setup-checks.md` §4 keeps its check + a pointer here).** A User-scope env var set via `SetEnvironmentVariable`/`setx` is NOT visible to the currently-running Claude Code process or any already-spawned shell. Three parts: (1) set User scope (persistent for future sessions); (2) set the current-process `$env:` copy (visible to the rest of this shell, NOT to Claude Code); (3) restart Claude Code from a fresh shell. Verify re-reads with `[Environment]::GetEnvironmentVariable(name, "User")`, never `$env:NAME` — the process copy is stale after a `setx`. The pattern applies to every User-scope env-var fix in this skill.

**Why not `NODE_EXTRA_CA_CERTS` for a LOCALHOST dev cert?** The ASP.NET dev cert is a self-signed leaf, not a CA. `NODE_EXTRA_CA_CERTS` only adds **trusted CAs**, and Node will not accept a self-signed leaf cert through it, even when the fingerprint matches, and there is no public Node API to whitelist a specific leaf cert. For a self-signed leaf the bypass above is the only working method.

**On a HOSTED install with a CA-issued chain, `NODE_EXTRA_CA_CERTS` is the correct fix and the bypass is not.** A publicly-trusted host can still fail with `claude mcp list` reporting `Failed to connect - UNABLE_TO_GET_ISSUER_CERT` while system Node and the Windows stack both validate the same chain (`tls.connect` reports `authorized=true`, a plain `fetch` to `/admin/mcp` answers 200): the CA set the bundled runtime uses is the one that does not. Export the served chain's CA certs to a single PEM and point `NODE_EXTRA_CA_CERTS` at it with the same dual-set pattern above; measured, `claude mcp list` flips from `Failed to connect` to `Connected`. **Keep `NODE_TLS_REJECT_UNAUTHORIZED=0` off a hosted box**: these are servers, and the bypass disables cert validation for the whole Node process.

**A `NODE_EXTRA_CA_CERTS` path that no longer exists breaks every MCP server and nothing else.** When the PEM it names is moved or deleted (a toolbox folder reorganised, an old tree removed), Node only warns and carries on, so the site, the Management API and a plain `Invoke-WebRequest` all answer normally while every MCP server Claude Code spawns fails to connect. Check the path whenever the variable is set, at User and Machine scope: `Test-Path -LiteralPath ([Environment]::GetEnvironmentVariable('NODE_EXTRA_CA_CERTS','User')) -PathType Leaf` must be `True`. If it is not, rebuild the PEM at that path (or clear the variable when the host no longer needs it), restart Claude Code from a fresh shell, and prove the fix with a full handshake (Step 4 or [`Test-DwHostReady.ps1`](../../dw-setup-install/scripts/Test-DwHostReady.ps1) with the MCP key), not with a site that answers. The setting is read only when a session starts.

**Safe?** Yes, for localhost-only dev boxes: the bypass disables cert validation for the entire Node process, but on a dev box the only HTTPS traffic from Node is to your own `localhost:<PORT>/admin/mcp` plus outbound `npm` calls. **Never set this on a server.**

If `claude mcp list` (run later in Step 4) shows `Failed to connect`, re-verify Layer 2 — that's almost always the cause: does `[Environment]::GetEnvironmentVariable("NODE_TLS_REJECT_UNAUTHORIZED","User")` return `"0"`? Did you close ALL Claude Code instances and reopen from a fresh PowerShell? Is the `Dynamicweb.Host.Suite` host actually running on the port `.mcp.json` references? The MCP verification gate (Connected AND >200 tools, Step 4) is the **only** evidence the bypass is functioning — never declare setup complete on an intermediate signal like `/mcp` "Authentication successful".

---

## Step 3 — Create the MCP configuration in DW10 admin UI (API Key)

**Create the MCP configuration in DW admin UI** — REQUIRED. DW10 does NOT auto-create a usable MCP config when an HTTP client first connects. `/admin/mcp` will respond `401 Unauthorized` (or `200` with an empty `tools/list` for the legacy Claude.ai OAuth path) until a configuration exists.

**The agent drives this step itself via the Browser MCP** — this is a scaffold-phase bootstrap one-click, the sanctioned exception to the build-phase verification-only rule (see `references/surface-priority.md` "Scaffold phase"). Prerequisite: the Browser MCP is installed (Step 5 — machine-level and idempotent; on a first-time machine run Step 5 first). If its `mcp__playwright__browser_*` tools haven't surfaced in this session, restart Claude Code once or use the headless alternative below.

1. `browser_navigate` to `https://localhost:<port>/Admin` and log in with the demo's admin credentials (from conversation state / project files — the discover-from-project-files rule).
2. `browser_navigate` straight to `https://localhost:<port>/Admin/UI/Settings/McpConfigurationList`. In the menu it is the **Integration** group inside the **Settings** tab's own left navigation. The top-level **Integration** tab is a different screen, the Data Integration UI (activities and connections), and carries no MCP link at all; **Apps** (`/Admin/UI/Apps`) is where the add-in is installed, not configured.
3. **New configuration**, set **Access = Full access**, set **Authentication method = API Key**. Save.
4. The admin UI generates a plaintext API key and **shows it once** — read it off the page immediately (`browser_snapshot` / DOM-grep; you cannot retrieve the plaintext later, the DB only stores the hash). The prefix is **version-dependent**: on **DW 10.27.4** the MCP API key is prefixed **`mcp.<hex>`** (distinct from the Management API token, which stays `CLAUDE.<hex>`); older builds emitted a `CLAUDE.<hex>`-shaped MCP key too. Whatever prefix the admin UI displays is what you paste in Step 3b — do not assume `CLAUDE.`.

If the key wasn't captured on first display, delete the configuration and recreate it — there is no "show again" path. If browser automation can't land the flow after a few attempts, fall back to the headless alternative below; ask the user to click through it only when both routes are exhausted.

After saving, do **not** rerun `/mcp` in Claude Code yet — there's no bearer in `.mcp.json` until Step 3b. The MCP session will pick up the key on the next request after Step 3b completes.

> **Why not Claude.ai?** That auth method is for the hosted claude.ai web client and uses OAuth + Dynamic Client Registration — its session dies when the host or Claude Code restarts, forcing an interactive `/mcp` re-auth that cannot be scripted around. See the "Why API Key by default" preamble at the top of this file.

## Step 3b — Paste the bearer into `.mcp.json` and the credentials file

1. Open `.mcp.json` (created in Step 1b) and replace the literal `<MCP_API_KEY>` with the plaintext key from Step 3:

   ```jsonc
   "headers": {
     "Authorization": "Bearer CLAUDE.abc123…"   // ← paste the plaintext key here
   }
   ```

   **Locally only.** Don't commit this change — the source-controlled `.mcp.json` keeps the `<MCP_API_KEY>` placeholder. See Step 6 for the per-demo storage contract.

2. Record the key in the demo's gitignored `notes/credentials.local.md` (host URL + key + a one-line how-to-use), or in a password manager when the user keeps demo secrets there. **Never in a Claude memory file**: memory is not a credential store. See Step 6 for the token-storage contract. The credentials file is the authoritative copy; if `.mcp.json` is wiped or regenerated, re-paste from it, not from chat.

   **A key in no file at all.** When the demo's secrets live in a password manager with a command line, replace the `headers` block by a `headersHelper`: a command that prints `{"Authorization": "Bearer …"}`. The client runs it on every connect and on a 401, with the server url in `CLAUDE_CODE_MCP_SERVER_URL`, and gives it 10 seconds. `Invoke-DwDemoMcp.ps1` runs the same command. A demo whose `.mcp.json` already carries a `headersHelper` keeps it: never paste the key next to it or copy it to the credentials file.

   **When a harness guard blocks the key write, stop.** A session's credential or safety guard can refuse the write of the plaintext key into `.mcp.json` or the credentials file. That refusal is the answer for this session, not an obstacle: **do not retry the same write through another tool** (a shell `Set-Content`, `Out-File`, `echo >`, a script, a different editor tool). Routing around a guard with a shell write is a policy workaround even when the destination is the same local file and even though this file's own snippets use a shell write. The sanctioned path: tell the user the write was blocked, and ask them (`AskUserQuestion`) to paste the key into `.mcp.json` and `notes/credentials.local.md` themselves; the key is still on the confirmation screen, or they create a fresh configuration if it was already read. Then continue at item 3. The same rule holds for every credential write in this file.

3. Run `/mcp` in Claude Code (or open a fresh Claude Code shell) so the client picks up the new bearer. The connection should immediately authenticate against the DW host and `tools/list` returns the full catalog (~260 tools).

---

## Step 3 (headless alternative) — create the token + MCP config without the admin UI

Steps 3 and 3b assume the admin UI is reachable and browser tools are available. When they aren't (a fully headless build / automated provisioning / Browser MCP tools not yet surfaced in this session), create both the API token and the MCP configuration **in code** — issue the token via `TokenService.TryCreateToken`, insert the `McpConfiguration` row, and bind them through `McpConfigurationService.LinkToken` (a raw `McpConfigurationCredential` insert returns `401` — the bind must go through the service, invoked by reflection since the type is internal), then restart the host. The full recipe, the reflection snippet, and the brittleness warning are owned by [`../../dw-extend-mcp-tools/references/backend-mcp-server.md`](../../dw-extend-mcp-tools/references/backend-mcp-server.md) §4. Prefer the Playwright-driven admin-UI route (Step 3) whenever the UI is reachable.

Any such bootstrap branch added to `Program.cs` during standup (a password-set, token-mint, or MCP-link maintenance path) is **one-shot scaffolding, not a permanent feature**: once the credentials/tokens persist in the DB, re-running it is redundant at best and duplicating at worst. Before final delivery, remove these branches, rebuild, and restart the host — shipping them hands the customer live credential-minting code.

---

## Step 3 (Management API alternative): mint a key in one process; rotation stops at mint-and-store

**Version boundary:** on MCP 0.6.3 and later, do not assume the API exposes the generated key.
The measured 0.6.3 create flow hands plaintext to a short-lived admin-screen cache, and its
configuration overview has no plaintext property. For a fresh local install, use the pre-boot
SQL mint in [scripted-base-build.md](scripted-base-build.md): bearer `<PREFIX>.<secret>` hashes
as `<PREFIX>.` plus lowercase hex SHA-512 of UTF-8 `<secret>DwSecret`, with a full-access
configuration linked through `McpConfigurationCredential` before startup. Prove the key with
initialize and tools/list before attaching it. The first-read API recipe below applies only
to a version where that property was actually measured; it is not the 0.6.3 route.

When a Management API bearer is already in hand, the MCP configuration and its key can be minted over
the Management API instead of the admin UI. Two behaviours of that route decide how the procedure is
written:

- Management API `McpConfigurationCreateSave` (`POST /admin/api/McpConfigurationCreateSave`) creates the
  configuration and returns its id in `modelIdentifier`, **without the key**.
- Management API `McpConfigurationOverview` (`GET /admin/api/McpConfigurationOverview?Id=<id>`) returns
  the plaintext in `model.plaintextApiKey` on the **first read after creation only**. Every later read
  returns an empty string while `model.hasApiKey` stays `true`. A procedure that reads the overview once
  to test the key and again to store it stores the empty string, and nothing fails: the credentials-file write and
  the `.mcp.json` write both succeed and leave `Authorization: Bearer ` with no key.

**Create, capture, length-assert, store and verify in one process**, from the single captured value.
Never re-read the overview expecting the key; a configuration whose key was not captured is abandoned
and a new one is created.

```powershell
$base = $env:DW_BASE_URL
$mgmt = @{ Authorization = "Bearer $env:DW_API_TOKEN" }
$body = @{ Model = @{ name = '<configuration-name>'; allowEverything = $true } } | ConvertTo-Json
$id = (Invoke-RestMethod -Method Post -Uri "$base/admin/api/McpConfigurationCreateSave" -Headers $mgmt `
        -ContentType 'application/json' -Body $body -SkipCertificateCheck).modelIdentifier
$ov  = Invoke-RestMethod -Uri "$base/admin/api/McpConfigurationOverview?Id=$id" -Headers $mgmt -SkipCertificateCheck
$key = $ov.model.plaintextApiKey          # the one read that carries it
if ([string]::IsNullOrEmpty($key)) { throw "Configuration $id revealed no key (already read once). Create a new configuration." }
"captured key length: $($key.Length)"     # log the length, never the key
# Read back every flag you set: a create or save can answer ok and keep the old value.
if (-not $ov.model.allowEverything) { Write-Warning "allowEverything did not take on configuration $id; set access in the admin UI (Step 3)." }
# Prove the captured key authenticates BEFORE writing it anywhere.
(Invoke-WebRequest -Uri "$base/admin/api/AddinAvailable" -Headers @{ Authorization = "Bearer $key" } -SkipCertificateCheck).StatusCode
# Now write .mcp.json and notes/credentials.local.md (Step 3b, Step 6) from $key, read each back,
# and assert the stored bearer length equals $key.Length.
```

**`allowEverything` is the flag that does not take over this route.** Measured on DW 10.27.x: the create
answers `ok` with an id, the overview reads back `allowEverything: False`, and `McpConfigurationSave`
with the flag set changes nothing. **The symptom downstream is a `tools/list` that returns 0 tools on a
key that authenticates** — a `200` from `/admin/api/AddinAvailable` and an empty tool catalogue at the
same time is this, not a transport fault, so read the flag before blaming the client (Step 4b triages
`count == 0` the same way). Grant the access on the configuration in the admin UI (Step 3); on a local
install the flag is stored on the `McpConfiguration` row and a value written there is read at startup,
so an app-pool recycle is part of that write.

### Rotation stops at mint-and-store

An agent can mint and store a replacement key; whether it can revoke the old one depends on **one
thing: database reach**. Management API `McpConfigurationDelete` on the configuration that issued the
old key does not revoke it (a configuration can report `hasApiKey: false` while its key still
authenticates), an app-pool recycle does not revoke it, and no Management API query lists or deletes API
keys: every `ApiKey*` spelling answers `Unknown query`. Deleting a configuration is therefore never
reported as revocation. **What does revoke is deleting the key's `AccessUserToken` row** — the bearer is
validated against that row on every request, so the delete takes effect at once and needs no recycle.

1. Mint and store the replacement (above) and move every consumer onto it.
2. Probe the old key: `GET /admin/api/AddinAvailable` with it as the bearer. A `200` means the old key is
   still live.
2b. **When that probe answers `200` and the demo database is reachable, revoke the key yourself** — local
   installs only, and the one sanctioned rung-4 step in this file. Identify the row three ways, in this
   order of confidence: `McpConfigurationCredential.TokenId` for the configuration that issued it,
   `AccessUserTokenName` (the name typed when the configuration was created), or the key's own prefix —
   the segment **before the dot** — which is stored on the row while the secret half is not. Then:
   1. **Back the row up as an `INSERT` statement first**, so the revocation is reversible if the wrong
      token was picked. Write the backup to a gitignored path outside the skill corpus and treat it as a
      credential: it reproduces a live token row.
   2. Delete the binding rows before the token row, or the delete fails on the reference:
      `DELETE FROM McpConfigurationCredential WHERE TokenId = <id>;` then
      `DELETE FROM AccessUserToken WHERE AccessUserTokenId = <id>;`. Expect one row each; a delete that
      reports a different count means the identification was wrong — restore from the backup and re-identify.
   3. Probe again (step 3), and probe the **replacement** key too: a `200` on the new key and a `401` on
      the old one is the pair that closes the rotation.
3. The rotation is complete only when the old key answers `401` or `403` on that same probe.
4. **Only where the database is out of reach** (a hosted solution, a host whose database is not exposed to
   this session) does the rotation stop at mint-and-store: report it as **incomplete** and raise an owner
   action to delete the old key by hand in the admin UI, in the list of issued API keys
   (**Settings → System → Developer → API keys**).

Never paste a key, a row backup or a password into a session log, a ledger or a tracked file; log the
key's length, the token id and the probe status codes, which is everything the procedure needs.

---

## Autonomous/headless fallback — call `/admin/mcp` directly as JSON-RPC 2.0

Steps 1–4 wire the Dynamicweb MCP server into the **Claude Code client**, which gates a newly-configured project server behind a one-time **interactive approval prompt** ("Pending approval"). That prompt is an interactive-only gate: an autonomous or headless agent that never sees a human can wait on it forever — the tools never surface and the run stalls with no error to react to. This is the tool-side twin of the OAuth interactive-click blocker the "Why API Key by default" preamble calls out: the API-Key default clears the *auth* gate, but the client's *approval* gate is separate.

**Start with the entry script.** [`../scripts/Invoke-DwDemoMcp.ps1`](../scripts/Invoke-DwDemoMcp.ps1)
reads the site's `.mcp.json` (or `-BaseUrl` with the key in `$env:DW_MCP_TOKEN`) and lists the tools
(`-List -Filter <regex>`), prints a tool's input schema (`-Schema <tool>`) or calls one
(`-Call <tool> -Arguments '<json>'`). This is also the path for a site that came up during the
session, whose server the client never loaded. What follows is what it does underneath.

**Sanctioned fallback: the DW MCP endpoint is a plain JSON-RPC 2.0 service over HTTPS**, not a Claude-proprietary protocol. With the API-Key bearer from Step 3 in an `Authorization: Bearer …` header, the full tool surface is directly callable without the client's tool layer — issue the standard JSON-RPC handshake against `https://localhost:<port>/admin/mcp` yourself:

1. **`initialize`** — POST `{ "jsonrpc":"2.0","id":1,"method":"initialize","params":{ "protocolVersion":"…","capabilities":{},"clientInfo":{…} } }`.
2. **`tools/list`** — enumerate the catalogue (**~393 tools on DW 10.27.x**; the count grows across DW versions — the >200 gate of Step 4 still holds).
3. **`tools/call`** — `{ "jsonrpc":"2.0","id":N,"method":"tools/call","params":{ "name":"<tool>","arguments":{ … } } }`.

Send `Content-Type: application/json` (add `Accept: application/json, text/event-stream` if the endpoint negotiates SSE) and `-SkipCertificateCheck` for the localhost self-signed cert. The bearer is the same DB-backed API key the client uses, so no separate credential is needed.

**Don't hand-write this client** — `Invoke-DwMcp` / `Get-DwMcpTools` in
[`../../dw-data-access/scripts/Dw.Api.psm1`](../../dw-data-access/scripts/Dw.Api.psm1) implement
the handshake, the `mcp-session-id` header, the SSE `data:` unwrap, and `tools/list` cursor
pagination (set `$env:DW_MCP_TOKEN`, then `Connect-Dw`). The notes above stay because they are the
contract the module implements.

**Caution — this bypasses the client's approval layer.** It is a transport swap, not a licence for unreviewed writes: the guarded-writes discipline is unchanged. `tools/call` reaches the same domain services as the client-driven tools, so [`surface-priority.md`](surface-priority.md)'s build-phase rule and the round-trip verification rule apply exactly as they do through the client. Prefer the client-wired path (Steps 1–4) whenever a human can clear the one-time approval; reach for direct JSON-RPC only when the client gate genuinely can't be cleared in an unattended run.

---

## Step 4 — The MCP verification gate

The skill **refuses to declare setup complete** until BOTH conditions pass:

### 4a. Connection check

```powershell
$mcpList = claude mcp list 2>&1
if ($mcpList -notmatch 'dynamicweb-commerce-mcp.*✓.*Connected') {
  Write-Host "FAILED: claude mcp list does not show dynamicweb-commerce-mcp Connected."
  Write-Host "Work the 'Triage table — when verification fails' at the bottom of mcp-setup.md."
  throw "MCP not connected. Fix and retry."
}
Write-Host "OK: dynamicweb-commerce-mcp ✓ Connected"
```

### 4b. Tool count check (in-conversation)

The skill's verification gate ALSO requires `ToolSearch +dynamicweb` to return **> 200 tools**. Claude Code does not currently expose a CLI verb for tool count, so this check runs in conversation: ask Claude to run `ToolSearch +dynamicweb` and confirm count > 200 before declaring setup complete.

Triage rules for tool-count outcomes:

- **`count == 0`** → admin-UI MCP config (Step 3) was not created, or `.mcp.json` still has the literal `<MCP_API_KEY>` placeholder (Step 3b not done). Check both.
- **`count < 50`** (small) → admin-UI config has restrictive scope (not Full access). Re-create with `Access = Full access`.
- **`50 <= count < 200`** → unusual; likely a DW10 version where the MCP catalogue is partial. Compare the tool count against another known-good machine on the same DW10 version; consult the team.
- **`count > 200`** → gate passes; proceed to step 4 (drop guardrails) and then to the demo-type-specific path (PIM modelling via `dw-demo-pim`, or Swift baseline deserialize via [`../../dw-demo-swift/references/deserialize-flow.md`](../../dw-demo-swift/references/deserialize-flow.md)).

The conjunction (Connected AND > 200 tools) catches all three failure shapes: TLS bypass missing (Step 4a fails with "Failed to connect"), admin-UI MCP config missing (Step 4a fails with `401 Unauthorized` once the bearer is in place), and the bearer placeholder not substituted (Step 4a fails with `401 Unauthorized` even with a config in place).

---

## Step 5 — Install Browser MCP (machine-level, do once per Windows account)

The Browser MCP (`@playwright/mcp`) gives Claude first-class browser tooling — log in, navigate, click, screenshot, inspect DOM. During the scaffold phase it is the action surface for the admin-UI bootstrap one-clicks (Step 3, Step 6); during the build it is the verification surface (see `references/surface-priority.md`). Unlike the Backend MCP (Steps 1–4 above, **per-demo**), the Browser MCP is **per-machine**: install once at user scope, every Dynamicweb demo on this account inherits it.

**Ordering note:** on a first-time machine, run this step **before Step 3** — it installs the tools Step 3 is driven through. It is idempotent, so running it first costs nothing on machines that already have it. The tool surface (`mcp__playwright__browser_*`) appears only in a fresh Claude Code session; if the tools are missing mid-session, restart Claude Code once or use Step 3's headless alternative.

The full recipe + flag rationale + verification gate lives in [`references/browser-automation.md`](browser-automation.md). One-line install:

```powershell
claude mcp add --scope user playwright -- npx -y @playwright/mcp@latest --ignore-https-errors --output-dir "$env:USERPROFILE\.playwright-mcp-output"
```

`--output-dir` keeps `browser_take_screenshot` from dumping shots into the demo solution root — see browser-automation.md "Where screenshots land".

Verification gate: `claude mcp list` shows `playwright ✓ Connected`. Tool surface (`mcp__playwright__browser_*`) appears only in a **fresh** Claude Code session — see browser-automation.md Step 3 for why.

This step is idempotent — safe to skip if `claude mcp list` already shows `playwright ✓ Connected` from a prior demo build.

---

## Step 6 — Discover bearer tokens (the discover-from-project-files rule)

A Dynamicweb demo has **two** bearer tokens, both rows in `AccessUserToken`, **issued from two different admin surfaces** — do not conflate them. The Management API bearer comes from **Settings → System → Developer → Api Keys** and is `CLAUDE.<hex>`-shaped (the `CLAUDE.` prefix is visible in the list). The MCP key comes from a *separate* surface, **Settings → Integration → MCP Configurations** (`/Admin/UI/Settings/McpConfigurationList`, inside the Settings tab, not the top-level Integration tab), which issues its own `mcp.<hex>` key; its prefix is **version-dependent** — `mcp.<hex>` on DW 10.27.4+ (incl. 10.28.1), `CLAUDE.<hex>` on older builds. Use whatever prefix the admin UI displayed, not an assumed one:

| Token | Issued from | Used for |
|---|---|---|
| **MCP API key** | Admin UI `/Admin/UI/Settings/McpConfigurationList` → New (Authentication method = API Key). Captured in Step 3 of this file. | `Authorization: Bearer …` header in `.mcp.json` (Step 3b). Validated against `AccessUserTokenHash` by `McpAuthMiddleware`. |
| **Management API token** | Admin UI → Settings → System → Developer → API keys → New. Captured here in Step 6 — the agent drives the admin UI via the Browser MCP and reads the displayed key. | `Authorization: Bearer …` header on `/admin/api/...` calls. Used by Swift's [`../../dw-demo-swift/references/deserialize-flow.md`](../../dw-demo-swift/references/deserialize-flow.md) and [`../../dw-demo-swift/references/integrity-sweep.md`](../../dw-demo-swift/references/integrity-sweep.md), and by PIM admin-API calls. |

These are distinct rows with different validation paths. **`/admin/mcp` refuses a Management API key** (measured 2026-09: the MCP connection failed with a Management API key stored as the bearer, while the same key worked on `/admin/api`). **The MCP key was accepted on both surfaces.** So when a demo can hold only one credential, mint the MCP type: it is the one that serves both, and a Management API key in `.mcp.json` leaves the content-building tools dead while every Management API call still works, which looks like a transport fault. Prove a reuse on the host in hand before relying on it (a `tools/list` over the MCP key, one authenticated `/admin/api` read over the same key); never reuse a Management API key for MCP. The data-model detail (the `McpConfigurationTokenId` binding, why the validation paths differ) is owned by [`../../dw-extend-mcp-tools/references/backend-mcp-server.md`](../../dw-extend-mcp-tools/references/backend-mcp-server.md) §3.

If you don't have a Management API token in conversation state or in `notes/credentials.local.md`, create one yourself: drive the admin UI via the Browser MCP to **Settings → System → Developer → API keys → New**, and read the displayed key off the page (same scaffold-phase one-click pattern as Step 3). If the browser surface is unavailable in this session, fall back to asking:

> "I need the Management API bearer token for this Dynamicweb host. The format is `CLAUDE.<hex>`. You can find it in the admin UI under **Settings → System → Developer → API keys** (create one if none exists). Please paste the token in chat."

**Token-storage contract — where both tokens may live (same rules for each; this table is the canonical statement — other files pointer here):**

| Location | Allowed? | Why |
|---|---|---|
| Conversation state | ✅ Always | Default scope; cleared at session end. |
| The demo's gitignored `notes/credentials.local.md` | ✅ Canonical for local dev hosts | One file per demo solution, gitignored by the scaffold (`scaffold.md` §2.1), already the single home of the demo's login passwords ([`customisations.md`](customisations.md)). Record **both** tokens there, each with the host URL and a how-to-use note. |
| A password manager (the user's vault) | ✅ When the user keeps demo secrets there | The user's choice. The agent asks the user to paste when needed, unless `.mcp.json` names a `headersHelper` that reads the key (Step 3b). |
| Claude memory files (`~/.claude/projects/<encoded-cwd>/memory/`, any `MEMORY.md`) | ❌ Never | Memory is loaded into every later session's context and is not a credential store. Record a pointer there if useful ("MCP key: see notes/credentials.local.md"), never the value. |
| Env vars (User or Machine scope, e.g. `DYNAMICWEB_MGMT_API_TOKEN`) | ❌ Never | The tokens are per-demo, but env vars are machine-global — a second demo on the same machine would clobber the first. Use the demo's `notes/credentials.local.md` instead, which gives one slot per demo. |
| Project-tracked files (`.mcp.json` with substituted bearer, `Files/Serializer.config.json`, csproj, `settings.local.json`, anything inside the demo solution folder that git tracks) | ❌ Never commit | A local-only `.mcp.json` with the real bearer is fine to live on disk — but the source-controlled copy keeps the `<MCP_API_KEY>` placeholder. Don't `git add` after substitution. |
| Production hosts | ❌ Never persist outside conversation state | Different threat model — out of scope for this skill. |

If a token isn't in conversation state or `notes/credentials.local.md`, capture again via the appropriate prompt above and record it there. A harness guard that blocks that write is handled as in Step 3b: stop and ask the user to paste it, never retry through another tool.

---

## Upgrade a package where it is already referenced — never through the Add-in manager

**A package the host csproj already references is upgraded by bumping the `PackageReference` and
redeploying `bin` — installing the same package through Settings > Developer > Add-ins bricks the
whole site.** The Add-in install lands in `Files/System/AddIns/Installed/<pkg>/lib/<tfm>/`, and with
`AddIns.AllowLoad=True` the AddInManager scans that folder **in addition to** `bin`. Two assemblies
declaring the same type names make the per-base-type cache throw on the duplicate key, and because
the notification manager enumerates subscribers on every page view, storefront, `/Admin` and the
scheduled tasks all go down together — not just the feature the package provides. The Event Viewer
fills with `System.ArgumentException: An item with the same key has already been added. Key:
<Namespace>.<Type>` from `AddInManager.AddTypesToCache`, and nothing in the database records the
install: **the folder is the registry.**

- **Probe (cheap, standing):** compare the basenames of `*.dll` under
  `Files/System/AddIns/Installed/**/lib/*` against `Application/bin/*.dll` and assert the
  intersection is empty. A non-empty intersection is the defect, before the site is even loaded.
- **Recovery:** move `Files/System/AddIns/Installed/<pkg>` out of the tree and recycle. The
  storefront, `/Admin` and the next scheduled-task tick come back clean immediately.
- **Do not resolve it the other way** by deleting the assembly from `bin`: an add-in package
  typically ships only its own DLL, so any dependency the newer version introduced is then missing,
  and `bin` is the csproj build output that the next build restores anyway. The upgrade belongs in
  the csproj.

This applies to every package a host references directly — the MCP package and the Serializer engine
are the two that recur.

## Triage table — when verification fails

| Symptom | Fix |
|---|---|
| `claude mcp list` shows "Failed to connect" | Almost always the TLS bypass: the User-scope `NODE_TLS_REJECT_UNAUTHORIZED=0` env var is missing (project-level config is silently insufficient) — fix per Step 2, then fully restart Claude Code from a fresh shell. Also check: is the `Dynamicweb.Host.Suite` host actually running on the port `.mcp.json` references? |
| Every MCP server fails to connect at session start while the site, the Management API and plain HTTP tooling all answer | A `NODE_EXTRA_CA_CERTS` variable (User or Machine scope) names a PEM that no longer exists. Test the path, rebuild the PEM or clear the variable, restart Claude Code from a fresh shell, prove with a full handshake (Step 2, last paragraphs). |
| `/admin/mcp` answers `401` for a bearer that works on `/admin/api` | The stored key is a Management API key, which MCP refuses. Mint an MCP key (Step 3) and store that one; it also serves `/admin/api` (Step 6). |
| `claude mcp list` shows the server but requests fail `401 Unauthorized` despite a substituted bearer | The bearer in `.mcp.json` is not the EXACT plaintext key the admin UI displayed — check for extra whitespace or a trailing newline introduced when pasting. |
| `claude mcp list` shows the server but `ToolSearch +dynamicweb` returns 0 / 401 Unauthorized on `/admin/mcp` requests | **Three distinct causes — check in order.** (1) `.mcp.json` still has the literal `<MCP_API_KEY>` placeholder — substitute the plaintext key from the admin UI (Step 3b). (2) No MCP configuration exists on the DW side — admin UI `/Admin/UI/Settings/McpConfigurationList` → New, set **Access = Full access**, **Authentication method = API Key**, save, copy the displayed plaintext key (shown once), and paste into `.mcp.json`. (3) Stale bearer (config was deleted/regenerated since the key was last captured) — the configuration row in the admin UI is now linked to a different `AccessUserTokenId`; capture the new key and update `.mcp.json` + `notes/credentials.local.md`. |
| AppStore install of "Backend MCP" appears to do nothing — no UI confirmation, the MCP configurations menu the app is supposed to add never appears, `/admin/mcp` returns 404 | **Two distinct causes, in order of likelihood.** (1) **Host TFM is net8.** The MCP AddIn loader requires .NET 10 even though the package ships net6/net8 lib binaries. Symptom: install POST returns 200, files drop to `wwwroot/Files/System/AddIns/Installed/<package>.<ver>/lib/` (`Truvio.Commerce.MCP.*` since the rename, `Dynamicweb.MCP.*` on a host installed before it), but AddIn never registers. Fix: pin csproj `<TargetFramework>net10.0</TargetFramework>` and restart the host (verify in startup log: `Dynamicweb is running on .NET 10 or greater`). See [`../../dw-setup-install/references/install-anatomy.md`](../../dw-setup-install/references/install-anatomy.md) §2. (2) **Stuck DB update queue** (or buggy CREATE in update queue). Check `wwwroot/Files/System/Log/EventViewer/*.log` for `Update failed:.*Cannot find the object`. Recovery: `../../dw-setup-upgrade/references/db-update-recovery.md` (Mode A or B depending on triage). |
| Mid-run MCP call fails with `401 Unauthorized` after a host restart | Should be rare with API-Key auth (the bearer is DB-backed, stateless, and the host revalidates against `AccessUserToken` on every request). If it happens: the admin UI's MCP config was likely deleted/recreated, which generates a new `AccessUserTokenId` and invalidates the old plaintext key. Open the admin UI, confirm the MCP configuration still exists, and capture a fresh key if the link is broken. **Do NOT silently pivot to direct-SQL fallbacks** for create/update operations — that bypasses MCP cache invalidation AND leaves required columns unset (e.g. `EcomDetails.DetailLanguageId` defaulting to empty string, see `dw-demo-pim/references/structural-model.md` §2.10). The MCP-plugin tools (e.g. `import_product_images_from_urls`, `add_product_image`) have NO Management API endpoint backing — there is no plain-HTTP fallback that preserves their column-population guarantees. |
| Storefront AND `/Admin` both answer 500 after an add-in install, with `An item with the same key has already been added` in the Event Viewer | The package is loaded twice — once from `bin` (csproj `PackageReference`) and once from `Files/System/AddIns/Installed/`. Move the Installed folder out and recycle; upgrade by bumping the `PackageReference`. See "Upgrade a package where it is already referenced" above. |
| A tool is refused on call with `Access denied ... Required permission: none. Allowed permission: none.` while sibling tools answer | **Check the name against `tools/list` first.** A name the server does not register answers this same denial, not "unknown tool": on MCP 0.6.0 the singular by-id getters for a product, a user and a user group, and the singular shipping getter, are not registered (the skills repo lists them under `notRegisteredOn060` in `scripts/mcp-tools/0.6.0.json`), and the plural list getters (`get_products_by_ids`, `get_users_by_ids`, `get_user_groups_by_ids`, `get_shipping_methods`) replace them [mcp 0.6.0]. The `Required permission` text is whatever the tool declares and says nothing about registration ([`backend-mcp-server.md`](../../dw-extend-mcp-tools/references/backend-mcp-server.md) "The identifier-parameter convention is split"). Only a name `tools/list` does list that is still refused is a grant question: the grant is per MCP configuration (its permission preset), not per client. Check the preset in the admin UI (Settings, Integration, MCP configurations) and re-create it with `Access = Full access` when it is narrower; until then fall back to the Management API read for that entity. |
| After a start, every friendly URL answers the DW 404 while `Default.aspx?ID=<id>` answers 200 (an empty shell), paragraph templates throw `NullReferenceException` on `Model.Item`, and no item-type duplicate warning was logged at that start | Frontend initialisation was skipped, not content lost: recycle the app pool once. See [`host-lifecycle.md`](host-lifecycle.md) "After any start". |
| Mid-run MCP call fails with `MCP server "..." requires re-authorization (token expired)` | You're on the legacy Claude.ai OAuth auth method, not API Key — that's exactly the failure mode the API-Key default exists to avoid. Switch the admin UI's MCP configuration to `Authentication method = API Key`, capture the plaintext key, and update `.mcp.json` per Step 3b. After that, host restarts and Claude Code restarts no longer trigger re-auth. |


