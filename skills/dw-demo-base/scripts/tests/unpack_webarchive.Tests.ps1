<#
.SYNOPSIS
    READ-ONLY. Hermetic Pester suite for ../unpack_webarchive.py: page and subresources
    unpacked and mapped to their URLs, colliding and hostile file names kept inside --out,
    the dry run writing nothing, and a non-archive refused.

.DESCRIPTION
    No network. Each fixture .webarchive is written to the Pester TestDrive by Python's
    plistlib in binary format, the same encoding Safari saves. Needs python (3.12+) on PATH.

.EXAMPLE
    pwsh -NoProfile -Command "Invoke-Pester ./skills/dw-demo-base/scripts/tests -Output Detailed"
#>
#Requires -Version 7.0

param()

BeforeAll {
    $script:Unpacker = Join-Path $PSScriptRoot '../unpack_webarchive.py'
    # The first interpreter that answers --version: on Windows python3 can be a store stub that does not.
    $script:Python = Get-Command python3, python -All -ErrorAction SilentlyContinue |
        Where-Object { & $_.Source --version 2>$null; $LASTEXITCODE -eq 0 } |
        Select-Object -First 1 -ExpandProperty Source
    if (-not $script:Python) { throw 'No Python 3.12+ on PATH; install it (setup preflight) and re-run.' }

    function New-WebArchive([string]$Path) {
        $code = @'
import plistlib, sys
def res(url, mime, data):
    return {"WebResourceURL": url, "WebResourceMIMEType": mime, "WebResourceData": data}
archive = {
    "WebMainResource": res("https://brand.example/en/", "text/html", b"<html>home</html>"),
    "WebSubresources": [
        res("https://brand.example/css/site.css", "text/css", b".a{color:#ED1B34}"),
        res("https://brand.example/img/logo.svg", "image/svg+xml", b"<svg/>"),
        res("https://cdn.example/other/logo.svg", "image/svg+xml", b"<svg id='2'/>"),
        res("https://brand.example/fonts/..%2F..%2Fevil.woff2", "font/woff2", b"wOF2"),
    ],
    "WebSubframeArchives": [
        {"WebMainResource": res("https://brand.example/frame", "text/html", b"<html>frame</html>")}
    ],
}
with open(sys.argv[1], "wb") as fh:
    plistlib.dump(archive, fh, fmt=plistlib.FMT_BINARY)
'@
        & $script:Python -I -c $code $Path
        $Path
    }
}

Describe 'unpack_webarchive.py' {
    BeforeEach {
        $script:Archive = New-WebArchive (Join-Path $TestDrive "home-$(Get-Random).webarchive")
        $script:Out = Join-Path $TestDrive "out-$(Get-Random)"
    }

    It 'writes nothing without --apply' {
        & $script:Python -I $script:Unpacker $script:Archive --out $script:Out | Out-Null
        $LASTEXITCODE | Should -Be 0
        Test-Path $script:Out | Should -BeFalse
    }

    It 'unpacks every resource and maps each file to its URL' {
        & $script:Python -I $script:Unpacker $script:Archive --out $script:Out --apply | Out-Null
        $LASTEXITCODE | Should -Be 0
        $map = Get-Content (Join-Path $script:Out 'urls.json') -Raw | ConvertFrom-Json
        $map.Count | Should -Be 6
        foreach ($row in $map) { Test-Path (Join-Path $script:Out $row.file) | Should -BeTrue }
        $css = $map | Where-Object url -eq 'https://brand.example/css/site.css'
        Get-Content (Join-Path $script:Out $css.file) -Raw | Should -Match 'ED1B34'
        ($map | Where-Object role -eq 'main').file | Should -Match '/en\.html$'
        ($map | Where-Object url -like '*logo.svg').file | Select-Object -Unique | Should -HaveCount 2
    }

    It 'keeps a hostile file name inside --out' {
        & $script:Python -I $script:Unpacker $script:Archive --out $script:Out --apply | Out-Null
        $LASTEXITCODE | Should -Be 0
        $root = (Resolve-Path $script:Out).Path
        Get-ChildItem -Recurse -File $root | Where-Object Name -like '*evil*' | Should -HaveCount 1
        Get-ChildItem -File $TestDrive, (Split-Path $root) | Where-Object Name -like '*evil*' | Should -HaveCount 0
    }

    It 'refuses a file that is not a web archive' {
        $bad = Join-Path $TestDrive 'not.webarchive'
        Set-Content -LiteralPath $bad -Value 'plain text'
        & $script:Python -I $script:Unpacker $bad --out $script:Out 2>$null | Out-Null
        $LASTEXITCODE | Should -Be 1
    }

    It 'refuses an --out folder that already exists' {
        New-Item -ItemType Directory $script:Out | Out-Null
        & $script:Python -I $script:Unpacker $script:Archive --out $script:Out 2>$null | Out-Null
        $LASTEXITCODE | Should -Be 1
    }
}
