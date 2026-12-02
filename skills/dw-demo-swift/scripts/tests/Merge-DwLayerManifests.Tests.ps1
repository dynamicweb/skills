<#
.SYNOPSIS
    READ-ONLY. Hermetic Pester suite for ../Merge-DwLayerManifests.ps1: the file
    assert runs on the composed tree, so a feature layer whose manifest names a
    frame document another composed layer ships is staged, and a file no composed
    layer ships still refuses the run before anything is written.

.DESCRIPTION
    No host, no network, no Distribution checkout. Each case builds a two-layer
    fixture under TestDrive and runs the script in a child pwsh (it calls exit).

.EXAMPLE
    pwsh -NoProfile -Command "Invoke-Pester ./skills/dw-demo-swift/scripts/tests -Output Detailed"
#>
#Requires -Version 7.0

param()

BeforeAll {
    $script:Script = Join-Path $PSScriptRoot '../Merge-DwLayerManifests.ps1'

    function New-FixtureLayer([string]$Root, [string]$Name, [string]$Mode, [string[]]$Named, [string[]]$Ships) {
        $dir = Join-Path (Join-Path (Join-Path $Root 'layers') $Name) $Mode
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        foreach ($f in $Ships) {
            $p = Join-Path $dir $f
            New-Item -ItemType Directory -Force -Path (Split-Path $p -Parent) | Out-Null
            Set-Content -LiteralPath $p -Value "name: $f" -Encoding utf8NoBOM
        }
        $man = [ordered]@{
            schemaVersion = 2; mode = $Mode
            entries = @([ordered]@{ entryId = "content/area-1/$Name"; areaId = 1; files = $Named })
        }
        $man | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $dir "$Mode-manifest.json") -Encoding utf8NoBOM
    }

    function Invoke-Merge([string]$Root, [string]$Layers, [string]$Target) {
        $out = pwsh -NoProfile -File $script:Script -DistributionRoot $Root -Layer $Layers -SerializeRoot $Target -Apply 2>&1 3>$null | Out-String
        [pscustomobject]@{ Exit = $LASTEXITCODE; Output = $out }
    }
}

Describe 'Merge-DwLayerManifests file assert' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $script:Target = Join-Path $script:Root 'SerializeRoot'
        # The surface ships the area and its page; the feature's manifest names the
        # area document too, but ships only its own page.
        New-FixtureLayer $script:Root 'surface' 'merge' @('_content/Site/area.yml', '_content/Site/Home/page.yml') @('_content/Site/area.yml', '_content/Site/Home/page.yml')
        New-FixtureLayer $script:Root 'feature' 'merge' @('_content/Site/area.yml', '_content/Site/Feature/page.yml') @('_content/Site/Feature/page.yml')
    }

    It 'stages a feature layer that names a frame file another composed layer ships' {
        $r = Invoke-Merge $script:Root 'feature,surface' $script:Target
        $r.Exit | Should -Be 0 -Because $r.Output
        $man = Get-Content -Raw (Join-Path $script:Target 'merge/merge-manifest.json') | ConvertFrom-Json
        @($man.entries).Count | Should -Be 2
        foreach ($f in @($man.entries | ForEach-Object { $_.files })) {
            Join-Path (Join-Path $script:Target 'merge') $f | Should -Exist
        }
    }

    It 'refuses a file no composed layer ships, and writes nothing' {
        $r = Invoke-Merge $script:Root 'feature' $script:Target
        $r.Exit | Should -Be 1
        $r.Output | Should -Match 'feature/merge manifest names a file no composed layer stages: _content/Site/area.yml'
        $script:Target | Should -Not -Exist
    }

    It 'checks per mode: a file shipped only in the other mode does not satisfy the assert' {
        New-FixtureLayer $script:Root 'surface' 'replace' @() @('_content/Site/Only/page.yml')
        New-FixtureLayer $script:Root 'other' 'merge' @('_content/Site/Only/page.yml') @()
        $r = Invoke-Merge $script:Root 'surface,other' $script:Target
        $r.Exit | Should -Be 1
        $r.Output | Should -Match 'other/merge manifest names a file no composed layer stages: _content/Site/Only/page.yml'
    }
}
