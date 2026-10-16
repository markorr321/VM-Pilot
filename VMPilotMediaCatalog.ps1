<#
.SYNOPSIS
  Resolves Windows 11 install media straight from Microsoft's own catalog.

.DESCRIPTION
  Dot-sourced by Get-Win11VHDX.ps1. Replaces the OSD module dependency.

  Microsoft publishes every Windows 11 ESD -- per language, edition family and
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

# Release -> major build. The single source of truth for which releases
# VM-Pilot supports; the builder derives its build -> release map from this.
$VMPilotReleaseBuilds = [ordered]@{
    '26H2' = 26300
    '25H2' = 26200
    '24H2' = 26100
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

    $major = $VMPilotReleaseBuilds[$Release]
    if (-not $major) { throw "Unsupported release '$Release'. Supported: $($VMPilotReleaseBuilds.Keys -join ', ')." }

    # Newest snapshot for this release across every catalog folder.
    $catalog = Get-ChildItem -Path $CatalogDir -Filter '*.xml' -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $VMPilotCatalogNamePattern -and [int]$Matches.Major -eq $major } |
        Sort-Object { [int](($_.Name -split '\.')[1]) } -Descending |
        Select-Object -First 1
    if (-not $catalog) {
        throw "No media catalog for Windows 11 $Release (build $major) in: $($CatalogDir -join '; '). Check internet connectivity, or supply your own media with -PickIso."
    }

    $channel = if ($OSActivation -eq 'Retail') { 'CLIENTCONSUMER_RET' } else { 'CLIENTBUSINESS_VOL' }
    [xml]$xml = Get-Content -LiteralPath $catalog.FullName -Raw
    $rows = @($xml.MCT.Catalogs.Catalog.PublishedMedia.Files.File | Where-Object {
        $_.Architecture -eq 'x64' -and "$($_.FileName)" -match "_${channel}_x64FRE_"
    })
    $entry = $rows | Where-Object { $_.LanguageCode -eq $OSLanguage } | Select-Object -First 1
    if (-not $entry) {
        $langs = ($rows.LanguageCode | Sort-Object -Unique) -join ', '
        throw "Windows 11 $Release $OSActivation has no '$OSLanguage' media. Available languages: $langs."
    }

    $build = ([regex]::Match($entry.FileName, '^\d{5}\.\d+')).Value
    [pscustomobject]@{
        Name     = "Windows 11 $Release x64 $OSActivation $OSLanguage ($build)"
        FileName = [string]$entry.FileName
        Url      = [string]$entry.FilePath
        Size     = [long]$entry.Size
        # 26200+ catalogs publish SHA256; 26100 (24H2) publishes only SHA1.
        Sha256   = [string]$entry.Sha256
        Sha1     = [string]$entry.Sha1
        Catalog  = $catalog.FullName
    }
}
