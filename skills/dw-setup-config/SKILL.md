---
name: dw-setup-config
type: knowledge
group: setup
mcp: none
dynamo: false
compatibility: Requires PowerShell 7.x
description: 'Configure DW10 environments and connections. Triggers: GlobalSettings, appsettings.json, environment variables, connection strings, SMTP, log retention, go-live settings. Fresh install -> dw-setup-install.'
---

# Dynamicweb 10 Configuration

## Deep reference

| Topic | Where |
|---|---|
| Tracking, Insights and health providers — which tables the Marketing widgets actually read (`Tracking*`, not `Statv2*`), the `DoNotTrackConnectionCloseHeader` empty-tracking trap, the 10.28.x cookie-write defect, `Tracking/Level` parse fallback, the `TrackingSession%` table-name resolution hazard, health providers over `/Admin/Api`, the partially-contained-DB `ContentDataHealthProvider` 500, and `GeneralLog`/`ScheduledTaskExecution` retention | [`references/tracking-insights.md`](references/tracking-insights.md) |
| The file archive is public by extension (`.xml` / `.json` are not blocked, so job-file credentials and gated asset libraries are anonymously downloadable), integrated security for `SqlProvider` activities, and the `web.config` `<location>` that unhooks the app from a configured sub-path | [`references/host-exposure-and-paths.md`](references/host-exposure-and-paths.md) |

## Configuration Files and Their Priority

Dynamicweb 10 uses a layered configuration system. All `.config` files in `/Files/` are read in **reverse alphabetical order** — files later in the alphabet win. `GlobalSettings.config` is always read last (lowest priority), so any `GlobalSettings.Database.config` or `GlobalSettings.Local.*.config` file overrides it.

| File | Location | Purpose |
|------|----------|---------|
| `appsettings.json` | App root (alongside `bin/`) | FilesPath, Database override, LogLevel |
| `appsettings.[ENV].json` | App root | Environment-specific overrides |
| `GlobalSettings.config` | `/Files/` root | All platform settings (written by admin UI) |
| `GlobalSettings.Database.config` | `/Files/` root | DB connection only — overrides GlobalSettings |
| `web.config` | Solution root (IIS only) | Environment variables, process path |
| `launchSettings.json` | Project root | VS / .NET CLI launch profiles |

### Which config surfaces reload, and which cost a restart

The reload semantics differ per file, and the difference is a restart budget:

| Surface | Reload |
|---|---|
| A product-index `.query` file | **Hot** — watched and re-read within seconds. Iterate query shapes freely; a storefront listing empties and refills on the edit alone |
| `GlobalSettings.config` (and its `GlobalSettings.*.config` overrides) | **Restart.** An ecommerce switch flipped here changes nothing at all until the app pool recycles |

So sequence a change window as: settle every `.query` shape first, for free, then spend the one
recycle on the `GlobalSettings` change.

## appsettings.json

Place in the application root (next to `bin/` and `wwwroot/`). Minimum useful file:

```json
{
  "Logging": {
    "LogLevel": {
      "Default": "Information",
      "Microsoft.AspNetCore": "Warning"
    }
  },
  "AllowedHosts": "*",
  "FilesPath": "C:\\DwSolutions\\Customer1\\Files",
  "Database": {
    "Server": "localhost",
    "UserName": "sa",
    "Password": "SuperStrOng(!)Passw0rd"
  }
}
```

- `FilesPath` — overrides the default `/wwwroot/Files` location. Use `\\` on Windows, forward slashes on Linux. The folder must exist: a missing one stops the host at startup (see Common Pitfalls).
- `Database.*` — overrides what is in `GlobalSettings.Database.config` for this environment. Useful for local dev pointing at a local SQL Server while the Files folder belongs to a shared solution.
- Create `appsettings.Development.json`, `appsettings.Production.json` etc. for environment-specific values.

## GlobalSettings.Database.config

The canonical way to store database credentials separately from `GlobalSettings.config`:

```xml
<?xml version="1.0"?>
<Globalsettings>
  <System>
    <Database>
      <UserName>myUsername</UserName>
      <Password>myPassword</Password>
      <Database>myDatabaseName</Database>
      <SQLServer>localhost</SQLServer>
      <IntegratedSecurity>False</IntegratedSecurity>
      <ConnectionString></ConnectionString>
    </Database>
  </System>
</Globalsettings>
```

For high-demand solutions add a timeout: `<ConnectionString>Connect Timeout=600</ConnectionString>`.

**Gitignore this file** — credentials must not be committed.

### `<Password>` is ciphertext bound to THIS host's `appsettings` Encryption keys

The stored `<Password>` is encrypted with the host's own `appsettings.json` `Encryption` key and IV, so
**never copy a `GlobalSettings.Database.config` between solutions**. Dropped into a host that does not
carry those keys it decrypts to garbage, the app pool cannot authenticate, and the symptoms point
everywhere except at the config: the site serves the **Setup wizard** as if the schema were missing,
while the SQL errorlog fills with `Login failed for user <user> ... Password did not match that for
the login provided`. Confirm by testing the copied value directly (`sqlcmd -U <user> -P <value>` fails
with the same login error).

Two remedies, in order:

1. **Integrated security.** Set `IntegratedSecurity=True` and grant the app pool identity access:
   `CREATE LOGIN [IIS APPPOOL\<site>] FROM WINDOWS` plus `db_owner` on the restored database. Verify
   with `sys.dm_exec_sessions` showing the app pool login on that database, and `/Admin` serving the
   DW10 login page instead of Setup.
2. Re-enter the password on the target host so it is encrypted with that host's own keys.

**Local installs only**: a hosted install's database login is managed by the host, so neither the `sqlcmd` test nor the login grant applies there.

## Programmatic Access to GlobalSettings

```csharp
// Read a setting
string value = Dynamicweb.Configuration.SystemConfiguration.Instance
    .GetValue("/Globalsettings/System/Logging/MinimumLogLevel");

// Write a setting
Dynamicweb.Configuration.SystemConfiguration.Instance
    .SetValue("/Globalsettings/System/Logging/MinimumLogLevel", "Warning");
Dynamicweb.Configuration.SystemConfiguration.Instance.Save();
```

Custom config sections can be added via a class implementing `IConfigurationProvider`.

### `GlobalSettingSave` creates ANY key you name

The Management API command `GlobalSettingSave` does not validate the key against a schema. Naming a
path that does not exist **creates** it, the save returns `status: ok`, and `GlobalSettingByKey` reads
the invented key back with the value you wrote, while the running application keeps reading the real
node. That is indistinguishable from a working save until you check the effect.

The audit flag is the worked example: the app reads
`/Globalsettings/Settings/Auditing/EnableAuditing` (the literal embedded in `Dynamicweb.Core.dll`, no
`/System` variant exists in any assembly). A write to `/Globalsettings/System/Auditing/EnableAuditing`
minted a second, dead node, so `Files/GlobalSettings.config` parsed as `[xml]` returned **two**
`//Auditing` nodes, the shipped one under `<Settings>` still `False` and the invented one under
`<System>` `True`, at the same instant. Saving the correct key edited the existing node in place, with
no duplicate appended.

```json
{"Model":{"Key":"/Globalsettings/Settings/Auditing/EnableAuditing","Value":"True"}}
```

- After any `GlobalSettingSave`, re-parse `Files/GlobalSettings.config` and assert the key resolves to
  exactly **one** node. Two nodes for the same setting is the signal that you just minted a dead
  setting at a path nothing reads, not a platform bug that appends duplicates.
- Never treat `GlobalSettingByKey` as proof a setting is applied. It echoes back a key you invented.
  Assert the **effect** instead, for auditing that is `SELECT COUNT(*) FROM Audit` increasing across a
  `ProductSave`.
  **Local installs only** for the `SELECT`: on a hosted install, assert it with `get_audits_by_query`.

## Setting the Environment

### Via ASPNETCORE_ENVIRONMENT

Set this variable to match the suffix of your `appsettings.[ENV].json` file.

**.NET CLI:**
```powershell
dotnet run --environment Production
dotnet run --launch-profile "Development"
```

**IIS (`web.config`):**
```xml
<aspNetCore processPath="dotnet" arguments="D:\DW\10.0.0\Dynamicweb.Host.dll" ...>
  <environmentVariables>
    <environmentVariable name="ASPNETCORE_ENVIRONMENT" value="Production" />
    <environmentVariable name="DW_FilesPath" value="C:\DwSolutions\Customer1\Files" />
  </environmentVariables>
</aspNetCore>
```

## Environment Variables

All Dynamicweb config keys can be set as OS/container environment variables using the `DW_` prefix. Object hierarchy is flattened with `__`:

| OS Env Var | appsettings key | Purpose |
|-----------|----------------|---------|
| `DW_FilesPath` | `FilesPath` | Override Files folder path |
| `DW_Database__Server` | `Database.Server` | DB server hostname |
| `DW_Database__UserName` | `Database.UserName` | DB username |
| `DW_Database__Password` | `Database.Password` | DB password |
| `DW_Database__Database` | `Database.Database` | DB name |

**Docker example:**
```dockerfile
ENV DW_FilesPath=/data/Files
ENV DW_Database__Server=sql-server
ENV DW_Database__UserName=sa
ENV DW_Database__Password=MyStr0ngPass!
ENV ASPNETCORE_ENVIRONMENT=Production
```

## Admin UI Configuration Surfaces

Access via **Settings** in the Dynamicweb admin:

| Admin Path | What it controls |
|-----------|-----------------|
| Settings > System > Global Settings | `DisableDebug`, general platform switches |
| Settings > System > Web and HTTP > SMTP | SMTP server, port, credentials |
| Settings > System > Log Retention | Auto-cleanup for `Files/System/Logs` and DB log tables |
| Settings > System > System Information | Shows Bin path, release ring on cloud |
| Settings > Developer > OAuth Clients / API Keys | Headless/API authentication |
| Website Settings > Domain and URL | Domain, noindex/nofollow flags |

### SMTP

Cloud default: `smtp.dynamicweb-cms.com`. On Azure App Service, check **"Do not use SMTP pickup directory"** and use an external SMTP relay — the pickup directory is not supported on App Service.

**Point `/Globalsettings/System/MailServer/Server` at a reachable SMTP service on every host,
including an offline dev or demo box** (`127.0.0.1` works on Windows with the IIS SMTP feature).
Mail-dependent sign-in is **disabled, not degraded, when the send throws**: a magic-link token is not
committed unless the send succeeds. With an unreachable server the user gets an `EmailException`
stack trace rendered onto the sign-in page, Dynamicweb still saves a correct, fully formed message
with a real one-time URL — and opening that URL, immediately and well inside its expiry, returns the
sign-in form with `MfaVerificationFailed`. It reads as "magic link is broken in Dynamicweb" and it is
"mail is down". Changing that one setting makes the identical link redeem first time.

Where the token has to be read out of the platform rather than an inbox, note that the location moves
with the outcome:

| Send outcome | Where the message is |
|---|---|
| **Failed** | `Files/System/Log/EmailHandler/<timestamp>_<guid>.eml`, logged as "The message was saved for reference" — a complete message whose link does **not** work |
| **Succeeded** | No copy is written at all; the message is wherever the SMTP service put it. With an unroutable recipient on a Windows host that is the service's Badmail folder, which quotes the original verbatim |

So an acceptance criterion of "the outgoing mail is visible in the mail log" is satisfiable on a host
where the link provably does not work. Assert the sign-in, not the mail.

## Dynamicweb Cloud Control Files

Place these files in `/Files/System/CloudHosting/` to trigger platform operations:

| File | Effect |
|------|--------|
| `changeversion.txt` containing `R1` through `R4` | Switch release ring |
| `recycle.txt` | Recycle the application pool |
| `restart.txt` | Full application restart |
| `BackupRestoreDB/backup.txt` | Trigger database bacpac export |

**Ring order, since it reads backwards:** R0 is the *newest*: the current milestone under its
30-day soak, for demo, test and local development only. R1 is current, R2 current+1, R3 current+2,
R4 current+3. Milestones are cut monthly and move through the rings first-in first-out, one step
per month, so a higher ring number is an older, longer-settled build. The .NET 10 move is an opt-in
rollout per ring with multi-targeted packages. Policy of record:
[Dynamicweb release policy](https://doc.dynamicweb.dev/documentation/fundamentals/dw10release/releasepolicy.html).
`changeversion.txt` is the ring pin and nothing else; use `recycle.txt` or `restart.txt` to
restart, never a rewrite of this file.

## Multi-Tenant / IIS Folder Structure

```
Drive:\
  Dynamicweb\
    DW10\
      bin\                            ← shared application binaries
    DW10 Solutions\
      solution1.yourdomain.com\
        web.config                    ← points bin path at DW10\bin
        wwwroot\
          Files\
            GlobalSettings.Database.config
      solution2.yourdomain.com\
        ...
```

## Host Request-Pipeline Options

These are host options, not Dynamicweb settings: they live in `web.config` (or `Program.cs`) next
to the solution, and every change owes an application restart. Nothing inside the product reaches
them.

### `AllowSynchronousIO` — what it unblocks, and why it is rarely the answer

ASP.NET Core disallows synchronous IO on the request stream by default. Any code path that writes
the response through a synchronous `Stream.Write` therefore throws
`Synchronous operations are disallowed` under the in-process IIS host. The Dynamicweb response
member built on that path is `Response.BinaryWrite(byte[])`, called from a Razor template.

Enabling it is a host edit:

```xml
<!-- web.config, under <system.webServer> for the in-process module -->
<aspNetCore ...>
  <handlerSettings>
    <handlerSetting name="allowSynchronousIO" value="true" />
  </handlerSettings>
</aspNetCore>
```

or, in `Program.cs`, `services.Configure<IISServerOptions>(o => o.AllowSynchronousIO = true)`.

Either way: the edit is outside `/Files/`, it needs an application restart, and it relaxes a
platform-wide protection for one call site. Prefer the template-side shape that needs no host
change — inline the bytes into the authorised response as a base64 `data:` URI on an
`<a download="…">` — and keep this option for a host you own and have measured.

## Go-Live Checklist

1. **`DisableDebug` = `true`** — Settings > System > Global Settings. Required for production performance.
2. **noindex/nofollow off** — Website Settings > Domain and URL. Defaults to `true` during setup; must be unchecked before launch.
3. **Log retention configured** — without it, `Files/System/Log` grows unboundedly.
4. **License type** — Development and Staging licenses will not run on public domains. A Live license is required.
5. **SMTP relay verified** — send a test email from the admin before go-live.
6. **`GlobalSettings.Database.config` in place and gitignored** — no DB credentials in version control.
7. **IIS app pool: `LoadUserProfile = true`** — required for Windows auth scenarios.
8. **File-archive exposure enumerated** — anonymously request every extension you ship under `/Files`
   and record what answers 200. Integration job files carry integrated security rather than a
   connection string (grep them as UTF-16LE), and any asset library that is meant to be gated is
   moved off the web root or put behind an authenticated handler. See "The file archive is public by
   extension" above.

## Recommended .gitignore Entries

```gitignore
*.license
GlobalSettings.*.config
GlobalSettings.Local.*.config
appsettings.*.json
!appsettings.json
/Files/System/Log
/Files/System/Diagnostics
/Files/System/Indexes
Templates/Designs/**/_parsed
```

## Common Pitfalls

**Missing Files folder** — when `FilesPath` (or the default `wwwroot/Files`) points at a folder that does not exist, the host does not start: it throws `DirectoryNotFoundException` at startup, before any request reaches the Setup Guide. Create the folder or fix the path.

**Setup Guide redirect loop** — the host starts but keeps sending you to the Setup Guide: (a) bad DB credentials in `GlobalSettings.Database.config`, or (b) DB found but schema not applied. Verify each in that order.

**Config hierarchy confusion** — if a setting change in the admin UI has no effect, check whether a higher-priority `.config` file (alphabetically later) is overriding it.

**Backslash escaping** — `FilesPath` in `appsettings.json` on Windows requires double-backslash: `"C:\\DwSolutions\\Files"`.

**Azure scale-out** — Dynamicweb does not support horizontal scale-out (multiple instances). Only scale-up is supported.

## Scripts (scripts/)

| Script | Reads / writes | What it does |
|---|---|---|
| [Test-DwFileArchiveExposure.ps1](scripts/Test-DwFileArchiveExposure.ps1) | Read-only | Performs go-live checklist item 8: one anonymous, cookie-free, bearer-free request per archive path, reporting SERVED / EXPECTED / BLOCKED. The default path set is the one measured on a stock 10.28.x install (the job folder, the item XML, the serializer config, a blocked-extension control, and the legacy Data Integration job runner). An undeclared 200 fails the run; `-ExpectServed` turns an exposure that cannot be closed into a declared caveat. Self-contained — it imports nothing, because a bundle shipping this skill does not ship `dw-data-access` |

```powershell
pwsh -NoProfile -File scripts/Test-DwFileArchiveExposure.ps1 -BaseUrl "https://<host>"
```

The rule it enforces, and the two rules it cannot check (the UTF-16LE false-clean grep, the doubled
`Files\Files` root), are in
[`references/host-exposure-and-paths.md`](references/host-exposure-and-paths.md).

## Next Steps

- **Installing a new solution?** See [dw-setup-install](../dw-setup-install)
- **Upgrading to a new version?** See [dw-setup-upgrade](../dw-setup-upgrade)
- **Adding custom config sections in code?** See [dw-extend-csharp-api](../dw-extend-csharp-api)
