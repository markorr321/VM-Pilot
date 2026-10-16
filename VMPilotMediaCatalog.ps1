<#
.SYNOPSIS
  Resolves Windows 11 / Windows 10 install media straight from Microsoft's
  own catalog.

.DESCRIPTION
  Dot-sourced by Get-Win11VHDX.ps1 and VMPilot.GUI.ps1. Replaces the OSD
  module dependency.

  Microsoft publishes every Windows 11 and Windows 10 ESD -- per language, edition family and
  architecture, with size, hash and a direct dl.delivery.mp.microsoft.com URL --
  in products.xml, the same catalog the Media Creation Tool reads. It ships
  inside products.cab, which Microsoft's Update Metadata Service hands out on
  request: no account, key or license involved.

  That service only ever returns the CURRENT release's catalog, so older
  releases resolve from snapshots instead:
    <module>\catalogs\       bundled with VM-Pilot (read-only)
    <WorkDir>\catalogs\      every catalog this machine has fetched
  The live fetch is best-effort. When Microsoft can't be reached the bundled
  and cached snapshots still resolve every supported release.

  Catalog files are named <build>.<ubr>.<yyMMdd-HHmm>.xml after the build
  identity inside them (e.g. 26300.9711.261011-1601.xml). For each release the
  highest <ubr> on disk wins.

  Approach courtesy of David Segura (@OSDeploy), author of OSDCloud, whose
  catalog design this follows. No OSD or OSDCloud code is included.

  The bundled snapshots are trimmed copies of Microsoft's products.xml: x64
  retail (CLIENTCONSUMER_RET) and volume (CLIENTBUSINESS_VOL) rows only, one
  row per ESD. A full products.xml parses the same way.
#>

# The single source of truth for which releases VM-Pilot supports. Keys are
# what -Release takes; the builder derives its build -> release map from here,
# and VhdxBase names the parent VHDX (see Get-VMPilotParentVhdxName).
# Windows 10 22H2 is the final Windows 10 release; its catalog media is the
# December 2023 refresh, and Windows 10 left support in October 2025.
$VMPilotReleases = [ordered]@{
    '26H2'       = @{ OS = 'Windows 11'; Build = 26300; VhdxBase = 'Win11-26H2'; Label = 'Win11 26H2' }
    '25H2'       = @{ OS = 'Windows 11'; Build = 26200; VhdxBase = 'Win11-25H2'; Label = 'Win11 25H2' }
    '24H2'       = @{ OS = 'Windows 11'; Build = 26100; VhdxBase = 'Win11-24H2'; Label = 'Win11 24H2' }
    # 22H2 is an enablement package on the 19041 base, so DISM reports the
    # applied image as 19041 even though the catalog lists 19045. ImageBuilds
    # is what the builder matches the image against. (Older 19041-family
    # media -- 20H2 / 21H1 / 21H2 -- reports 19041 too and can't be told
    # apart from the image header; the catalog only ever serves 22H2.)
    'Win10-22H2' = @{ OS = 'Windows 10'; Build = 19045; VhdxBase = 'Win10-22H2'; Label = 'Win10 22H2'; ImageBuilds = @(19041, 19045) }
}

# The release an applied image belongs to, from the build DISM reports.
function Get-VMPilotReleaseForImageBuild {
    param([Parameter(Mandatory)][int]$Build)
    $VMPilotReleases.Keys | Where-Object {
        $r = $VMPilotReleases[$_]
        $r.Build -eq $Build -or ($r.ImageBuilds -and $r.ImageBuilds -contains $Build)
    } | Select-Object -First 1
}

# Parents built in en-us keep the plain names VM-Pilot has always used
# (Win11-25H2.vhdx), so existing parents are still found. Any other language
# gets a suffix (Win11-25H2-de-de.vhdx), so languages never overwrite each
# other.
function Get-VMPilotParentVhdxName {
    param(
        [Parameter(Mandatory)][string]$Release,
        [string]$Language = 'en-us'
    )
    $base = $VMPilotReleases[$Release].VhdxBase
    if (-not $base) { throw "Unsupported release '$Release'. Supported: $($VMPilotReleases.Keys -join ', ')." }
    if ($Language -and $Language -ne 'en-us') { "$base-$($Language.ToLowerInvariant()).vhdx" } else { "$base.vhdx" }
}

$VMPilotCatalogNamePattern = '^(?<Major>\d{5})\.(?<Ubr>0|[1-9]\d*)\.(?<Stamp>\d{6}-\d{4})\.xml$'

function Update-VMPilotMediaCatalog {
    <#
      Fetches the current products.cab from Microsoft, verifies it against the
      size and SHA256 the metadata service published, and saves the extracted
      products.xml to $CacheDir under its build identity. Returns the saved
      path, or $null (with a warning) on any failure -- never throws, because
      the snapshots on disk are a complete fallback.
    #>
    param([Parameter(Mandatory)][string]$CacheDir)

    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('vmpilot-catalog-' + [guid]::NewGuid())
    try {
        New-Item -ItemType Directory -Force $CacheDir | Out-Null
        New-Item -ItemType Directory -Force $tmp      | Out-Null

        # OSVersion only has to be a plausible Windows 11 client; the service
        # returns the current release's catalog whatever value is sent.
        $body = @{
            Products         = 'PN=Windows.Products.Cab.amd64&V=0.0.0.0'
            DeviceAttributes = 'DUScan=1;OSVersion=10.0.26100.1'
        } | ConvertTo-Json -Compress
        $resp = Invoke-RestMethod -Method Post -ContentType 'application/json' -TimeoutSec 30 -Body $body `
            -Uri 'https://fe3.delivery.mp.microsoft.com/UpdateMetadataService/updates/search/v1/bydeviceinfo'

        $cab = @(@($resp)[0].FileLocations | Where-Object { $_.FileName -eq 'products.cab' })
        if ($cab.Count -ne 1) { throw "metadata service returned $($cab.Count) products.cab records; expected one" }
        $cab = $cab[0]

        # The cab URL itself is plain http, so its integrity rests entirely on
        # this size + digest, which arrived over HTTPS.
        $expectedDigest = [Convert]::FromBase64String([string]$cab.Digest)
        if ($expectedDigest.Length -ne 32) { throw 'metadata service returned a non-SHA256 digest' }

        $cabPath = Join-Path $tmp 'products.cab'
        Invoke-WebRequest -Uri $cab.Url -OutFile $cabPath -TimeoutSec 60 -UseBasicParsing
        if ((Get-Item $cabPath).Length -ne [long]$cab.Size) {
            throw "products.cab is $((Get-Item $cabPath).Length) bytes; Microsoft published $($cab.Size)"
        }
        $actual = (Get-FileHash -Path $cabPath -Algorithm SHA256).Hash
        if ($actual -ne [BitConverter]::ToString($expectedDigest).Replace('-', '')) {
            throw 'products.cab failed its SHA256 check'
        }

        $xmlPath = Join-Path $tmp 'products.xml'
        $expandOut = & (Join-Path $env:SystemRoot 'System32\expand.exe') $cabPath $xmlPath 2>&1
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path $xmlPath)) { throw "expand.exe failed: $expandOut" }

        # Sanity-check before it can shadow a good snapshot: a real catalog has
        # dozens of ESDs, all from one build, each with a URL and size.
        [xml]$xml = Get-Content -LiteralPath $xmlPath -Raw
        $esds = @($xml.MCT.Catalogs.Catalog.PublishedMedia.Files.File | Where-Object { "$($_.FileName)" -like '*.esd' })
        if ($esds.Count -lt 50) { throw "catalog lists only $($esds.Count) ESDs" }
        $ids = @($esds | ForEach-Object {
            if (-not $_.FilePath -or -not $_.Size) { throw "catalog row '$($_.FileName)' has no URL or size" }
            ([regex]::Match($_.FileName, '^\d{5}\.\d+\.\d{6}-\d{4}')).Value
        } | Sort-Object -Unique)
        if ($ids.Count -ne 1 -or -not $ids[0]) { throw "catalog spans $($ids.Count) build identities; expected one" }

        $dest = Join-Path $CacheDir "$($ids[0]).xml"
        if (-not (Test-Path $dest)) {
            Move-Item -LiteralPath $xmlPath -Destination $dest
            Write-Host "Saved new media catalog: $dest"
        }
        $dest
    } catch {
        Write-Warning "Could not refresh Microsoft's media catalog ($($_.Exception.Message)) - using the catalogs already on disk."
        $null
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

# x64 rows for one release + channel from the newest catalog on disk for that
# release. Shared by the media lookup and the language list.
function Get-VMPilotCatalogRows {
    param(
        [Parameter(Mandatory)][string]$Release,
        [Parameter(Mandatory)][ValidateSet('Retail','Volume')][string]$OSActivation,
        [Parameter(Mandatory)][string[]]$CatalogDir
    )

    $rel = $VMPilotReleases[$Release]
    if (-not $rel) { throw "Unsupported release '$Release'. Supported: $($VMPilotReleases.Keys -join ', ')." }

    # Newest snapshot for this release across every catalog folder.
    $catalog = Get-ChildItem -Path $CatalogDir -Filter '*.xml' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $VMPilotCatalogNamePattern -and [int]$Matches.Major -eq $rel.Build } |
        Sort-Object { [int](($_.Name -split '\.')[1]) } -Descending |
        Select-Object -First 1
    if (-not $catalog) {
        throw "No media catalog for $($rel.OS) $Release (build $($rel.Build)) in: $($CatalogDir -join '; '). Check internet connectivity, or supply your own media with -PickIso."
    }

    $channel = if ($OSActivation -eq 'Retail') { 'CLIENTCONSUMER_RET' } else { 'CLIENTBUSINESS_VOL' }
    [xml]$xml = Get-Content -LiteralPath $catalog.FullName -Raw
    $rows = @($xml.MCT.Catalogs.Catalog.PublishedMedia.Files.File | Where-Object {
        $_.Architecture -eq 'x64' -and "$($_.FileName)" -match "_${channel}_x64FRE_"
    })
    [pscustomobject]@{ Catalog = $catalog; Rows = $rows }
}

function Get-VMPilotMediaLanguages {
    <#
      The languages Microsoft publishes for a release, as Code (en-us) and
      Name (English (United States)), sorted by name. Feeds the GUI's
      LANGUAGE list, so it always matches what can actually be downloaded.
    #>
    param(
        [Parameter(Mandatory)][string]$Release,
        [ValidateSet('Retail','Volume')][string]$OSActivation = 'Retail',
        [Parameter(Mandatory)][string[]]$CatalogDir
    )
    (Get-VMPilotCatalogRows -Release $Release -OSActivation $OSActivation -CatalogDir $CatalogDir).Rows |
        Group-Object LanguageCode |
        ForEach-Object { [pscustomobject]@{ Code = $_.Name; Name = [string]$_.Group[0].Language } } |
        Sort-Object Name
}

function Get-VMPilotMediaEntry {
    <#
      Finds the ESD for a release / activation channel / language in the
      newest catalog on disk for that release. Throws with the valid choices
      when nothing matches.
    #>
    param(
        [Parameter(Mandatory)][string]$Release,
        [Parameter(Mandatory)][ValidateSet('Retail','Volume')][string]$OSActivation,
        [Parameter(Mandatory)][string]$OSLanguage,
        [Parameter(Mandatory)][string[]]$CatalogDir
    )

    $rel    = $VMPilotReleases[$Release]
    $found  = Get-VMPilotCatalogRows -Release $Release -OSActivation $OSActivation -CatalogDir $CatalogDir
    $rows   = $found.Rows
    $entry  = $rows | Where-Object { $_.LanguageCode -eq $OSLanguage } | Select-Object -First 1
    if (-not $entry) {
        $langs = ($rows.LanguageCode | Sort-Object -Unique) -join ', '
        throw "$($rel.OS) $Release $OSActivation has no '$OSLanguage' media. Available languages: $langs."
    }
    $catalog = $found.Catalog

    $build = ([regex]::Match($entry.FileName, '^\d{5}\.\d+')).Value
    [pscustomobject]@{
        Name     = "$($rel.Label) x64 $OSActivation $OSLanguage ($build)"
        FileName = [string]$entry.FileName
        Url      = [string]$entry.FilePath
        Size     = [long]$entry.Size
        # 26200+ catalogs publish SHA256; 26100 (24H2) and 19045 (Windows 10
        # 22H2) publish only SHA1.
        Sha256   = [string]$entry.Sha256
        Sha1     = [string]$entry.Sha1
        Catalog  = $catalog.FullName
    }
}
