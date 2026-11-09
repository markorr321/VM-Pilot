# Media catalogs

These XML files tell VM-Pilot **where to download Windows** and **how to
check the download**. Each one is a trimmed copy of Microsoft's own media
catalog (`products.xml`, the file the Media Creation Tool reads) for one
Windows release.

They contain **no Windows software**, only metadata: file names, sizes,
hashes and download URLs on Microsoft's delivery network.

## The files

| File | Release | `-Release` | Hash in the catalog | Rows | Source |
| ---- | ------- | ---------- | ------------------- | ---- | ------ |
| `26300.9711.261011-1601.xml` | Windows 11 26H2 | `26H2` | SHA256 | 76 | Fetched from Microsoft |
| `26200.9457.260913-0221.xml` | Windows 11 25H2 | `25H2` | SHA256 | 76 | David Segura's OSDCloud collection |
| `26100.4349.250607-1500.xml` | Windows 11 24H2 | `24H2` | SHA1 only | 76 | David Segura's OSDCloud collection |
| `19045.3803.231204-0204.xml` | Windows 10 22H2 | `Win10-22H2` | SHA1 only | 76 | David Segura's OSDCloud collection |

76 rows = 38 languages × 2 licensing channels (retail and volume).

## Why they exist

Microsoft's catalog service **only ever returns the newest release**. Today
that's 26H2. Ask it for anything else and it still hands back 26H2. Once
25H2 was superseded, its catalog stopped being available from Microsoft.

So VM-Pilot carries a snapshot per release. Without these, it could only
download the newest Windows.

## File names

```
26300.9711.261011-1601.xml
│     │    │
│     │    └── release timestamp: 2026-10-11 16:01 (yyMMdd-HHmm)
│     └─────── UBR (update build revision): the monthly patch level
└───────────── major build: which release (26300 = Windows 11 26H2)
```

The name **must** follow this pattern. VM-Pilot reads the major build and
UBR from the file name to decide which release a file belongs to and which
file is newest. A file with any other name is ignored.

The name is the build that all the ESDs inside share. Every
`<FileName>` in `26300.9711.261011-1601.xml` starts with
`26300.9711.261011-1601.`.

## What's inside

```xml
<MCT>
  <Catalogs>
    <Catalog version="2.1">
      <PublishedMedia>
        <Files>
          <File>
            <FileName>26200.9457.260913-0221.25h2_ge_release_svc_refresh_CLIENTBUSINESS_VOL_x64FRE_ar-sa.esd</FileName>
            <LanguageCode>ar-sa</LanguageCode>
            <Language>Arabic (Saudi Arabia)</Language>
            <Architecture>x64</Architecture>
            <Size>5970965227</Size>
            <Sha256>8c7e8a1d…</Sha256>
            <FilePath>http://dl.delivery.mp.microsoft.com/filestreamingservice/files/…/….esd</FilePath>
          </File>
          …
```

| Element | Used for |
| ------- | -------- |
| `FileName` | The ESD's name. Also tells retail (`CLIENTCONSUMER_RET`) from volume (`CLIENTBUSINESS_VOL`), and is the name the download is cached under in `C:\Tools\WinVHDX`. |
| `LanguageCode` | Matched against the LANGUAGE dropdown / `-OSLanguage` (e.g. `de-de`). |
| `Language` | The name shown in the LANGUAGE dropdown. |
| `Architecture` | Always `x64` here. |
| `Size` | Checked against the downloaded file before the hash, and against cached files before reusing them. |
| `Sha256` or `Sha1` | The download must match this before DISM applies it. |
| `FilePath` | Where the ESD is downloaded from. |

Two quirks worth knowing:

- **One ESD holds many editions.** The retail ESD contains Home, Pro,
  Education and others; the volume ESD contains Enterprise, Pro and others.
  The catalog doesn't say which edition you want; the builder picks it from
  inside the image by `EditionId` (`Professional` for Pro, `Core` for Home).
- **The URLs are plain `http://`.** Microsoft's delivery host doesn't answer on
  HTTPS. The hash check is what protects the download.

### How these differ from Microsoft's original

Microsoft's full `products.xml` is about 1.8 MB. These are about 50 KB
because only what VM-Pilot uses was kept:

| Kept | Dropped |
| ---- | ------- |
| x64 | ARM64, x86 |
| Retail (`CLIENTCONSUMER_RET`) and volume (`CLIENTBUSINESS_VOL`) | China-specific and other special media |
| One row per ESD | Duplicate rows (Microsoft repeats each ESD once per edition) |
| The 7 elements above | `Edition`, `Key`, `Architecture_Loc`, `Edition_Loc`, `IsRetailOnly`, and the EULA and language sections |

The structure (`MCT/Catalogs/Catalog/PublishedMedia/Files/File`) is unchanged,
so VM-Pilot reads a trimmed snapshot and a full `products.xml` the same way.

## How VM-Pilot uses them

Code: `VMPilotMediaCatalog.ps1` in the repo root.

**1. Refresh from Microsoft.** Before every download, and in the background
when the GUI opens, VM-Pilot asks Microsoft for the current catalog:

1. POST to `https://fe3.delivery.mp.microsoft.com/UpdateMetadataService/updates/search/v1/bydeviceinfo`
   for `Windows.Products.Cab.amd64`.
2. Microsoft replies with a URL for `products.cab`, plus its size and SHA256.
3. VM-Pilot downloads the cab, checks the size and hash, unpacks it with
   `expand.exe`, and sanity-checks the XML: at least 50 ESDs, all from one
   build, each with a URL and size.
4. It saves the **full, untrimmed** XML to `C:\Tools\WinVHDX\catalogs\`,
   named the same way as these files. An existing file is never overwritten.

If Microsoft can't be reached, VM-Pilot warns and carries on with what's on
disk.

**2. Pick the newest catalog for the release.** VM-Pilot looks in two places:

- `catalogs\` here (bundled with the module, read-only)
- `C:\Tools\WinVHDX\catalogs\` (everything fetched on this PC)

It takes every file whose major build matches the release and uses the
**highest UBR**. So when Microsoft publishes `26300.9914`, the cached copy
beats the bundled `26300.9711` automatically. No module update needed.

**3. Find the row.** Within that catalog, it filters to x64, the licensing
channel (retail or volume) and the language, and takes the first match. If
nothing matches, the error lists every language that catalog does carry.

The same catalogs also drive:

- **The LANGUAGE dropdown**, built from the `LanguageCode` / `Language` pairs
  of the selected release.
- **Update available.** A parent's build record (`<parent>.vhdx.json`)
  stores the UBR it was built from. If the newest catalog for that release has
  a higher UBR, the dot turns amber.

### Release ↔ build mapping

Defined once in `$VMPilotReleases` in `VMPilotMediaCatalog.ps1`:

| Release key | Catalog build | Build DISM reports for the image |
| ----------- | ------------- | -------------------------------- |
| `26H2` | 26300 | 26300 |
| `25H2` | 26200 | 26200 |
| `24H2` | 26100 | 26100 |
| `Win10-22H2` | 19045 | **19041** |

Windows 10 22H2 is an enablement package on the 19041 base, so the image
reports 19041 even though the catalog says 19045. That's why the table has an
`ImageBuilds` entry for Windows 10, and why update checks compare only the
UBR (the `3803` in `19045.3803`), which always matches.

## Which ones will ever change

| Release | Will Microsoft publish newer media? |
| ------- | ----------------------------------- |
| 26H2 | Yes, roughly monthly, while it's the newest release. VM-Pilot picks these up on its own. |
| 25H2, 24H2 | No. Superseded; their catalogs are frozen. |
| Windows 10 22H2 | No. Final media, December 2023. Windows 10 left support in October 2025. |

## Maintenance

### When a new Windows release ships (e.g. 27H2)

Microsoft's service will start returning the new release, and the current
one (26H2) freezes. Do this **while 26H2 is still the newest**, or as soon
after as you can:

1. **Snapshot the outgoing release.** Make sure the newest 26H2 catalog is
   bundled. If `C:\Tools\WinVHDX\catalogs\` has a newer `26300.*.xml` than the
   one here, trim it (below) and replace the bundled file.
2. **Add the new release** in `VMPilotMediaCatalog.ps1`: a new row in
   `$VMPilotReleases` with its major build, `VhdxBase` and `Label`.
3. **Add it to the builder's** `[ValidateSet(...)]` for `-Release` in
   `Get-Win11VHDX.ps1`. It has to be a literal list there.
4. **Add a WINDOWS RELEASE button** in `VMPilot.GUI.ps1`, named
   `Rel<key>` with `-` written as `_`. The row has room for four releases, so
   with five you'll need to drop one or change the layout.
5. **Fetch and trim the new release's catalog** (below), and drop the file in
   here.
6. **List every file in `VM-Pilot.psd1` → `FileList`.** It doesn't matter for
   publishing (the whole folder ships) but keeps the manifest accurate.

### Fetching the current catalog by hand

```powershell
. C:\Projects\VM-Pilot\VMPilotMediaCatalog.ps1
Update-VMPilotMediaCatalog -CacheDir C:\Temp\catalog-fetch
```

That saves the full `products.xml` as `<build>.<ubr>.<timestamp>.xml` in
`C:\Temp\catalog-fetch`.

### Trimming a full catalog into a snapshot

```powershell
param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$OutDir)
$ErrorActionPreference = 'Stop'
[xml]$src = Get-Content -LiteralPath $Source -Raw
$files = @($src.MCT.Catalogs.Catalog.PublishedMedia.Files.File |
    Where-Object { $_.Architecture -eq 'x64' -and $_.FileName -match '_(CLIENTCONSUMER_RET|CLIENTBUSINESS_VOL)_x64FRE_' })
$ids = @($files | ForEach-Object { ([regex]::Match($_.FileName, '^\d{5}\.\d+\.\d{6}-\d{4}')).Value } | Sort-Object -Unique)
if ($ids.Count -ne 1) { throw "Expected one build identity, got: $($ids -join ', ')" }

$doc  = [xml]'<MCT><Catalogs><Catalog version="2.1"><PublishedMedia><Files/></PublishedMedia></Catalog></Catalogs></MCT>'
$dest = $doc.SelectSingleNode('/MCT/Catalogs/Catalog/PublishedMedia/Files')
foreach ($g in ($files | Group-Object FileName | Sort-Object Name)) {
    $f = $g.Group[0]
    $n = $doc.CreateElement('File')
    foreach ($p in 'FileName','LanguageCode','Language','Architecture','Size','Sha1','Sha256','FilePath') {
        $v = [string]$f.$p
        if ([string]::IsNullOrWhiteSpace($v)) { continue }
        $e = $doc.CreateElement($p); $e.InnerText = $v; [void]$n.AppendChild($e)
    }
    [void]$dest.AppendChild($n)
}
$out = Join-Path $OutDir "$($ids[0]).xml"
$doc.Save($out)
"{0}: {1} files" -f (Split-Path $out -Leaf), $dest.ChildNodes.Count
```

Save it as `Trim-Catalog.ps1` (outside the repo is fine) and run:

```powershell
.\Trim-Catalog.ps1 -Source C:\Temp\catalog-fetch\26300.9914.261108-1200.xml -OutDir C:\Projects\VM-Pilot\catalogs
```

Expect 76 files. Fewer means a language or channel is missing.

### Checking a snapshot

```powershell
. C:\Projects\VM-Pilot\VMPilotMediaCatalog.ps1
Get-VMPilotMediaLanguages -Release 26H2 -CatalogDir C:\Projects\VM-Pilot\catalogs | Measure-Object   # expect 38
Get-VMPilotMediaEntry -Release 26H2 -OSActivation Retail -OSLanguage en-us -CatalogDir C:\Projects\VM-Pilot\catalogs
```

To confirm a download link still works without downloading 6 GB:

```powershell
$e = Get-VMPilotMediaEntry -Release 25H2 -OSActivation Retail -OSLanguage en-us -CatalogDir C:\Projects\VM-Pilot\catalogs
(Invoke-WebRequest $e.Url -Method Head -UseBasicParsing).StatusCode   # expect 200
```

### Rules for files in this folder

- Name it `<major>.<ubr>.<yyMMdd-HHmm>.xml`, matching the ESDs inside.
- One build per file. Never mix builds.
- Never edit a file by hand. Regenerate it from Microsoft's catalog, because
  the sizes and hashes are what make downloads trustworthy.
- Don't delete an older release's only snapshot. Microsoft can't give it
  back.

## Credit

The approach (Microsoft's `products.xml`, refreshed from the Update Metadata
Service, with a snapshot per build) follows David Segura's OSDCloud design,
and the 24H2, 25H2 and Windows 10 22H2 snapshots come from his collection of
Microsoft's catalogs. See `LICENSE` in the repo root.
