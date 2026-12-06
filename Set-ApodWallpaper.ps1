<#
.SYNOPSIS
  Sets the Windows desktop wallpaper to today's NASA Astronomy Picture of the Day.

.DESCRIPTION
  APOD moved to https://science.nasa.gov/apod/ in 2026, and api.nasa.gov now
  returns the NASA Science site logo instead of the picture. This script scrapes
  the new APOD page directly and falls back to the APOD RSS feed (which can lag
  a few days).

  Every download is validated (must be an image and larger than 30 KB) so a logo
  or error page never becomes your wallpaper. If the page layout changes again,
  a popup tells you (at most once per day). On video days the wallpaper is left
  unchanged and a popup says so.

  Optionally, -InfoWindow shows a small floating, collapsible window with the
  date, title, explanation (with its links) and credits for the current picture.
  It updates itself whenever the wallpaper changes.

  Files are kept in %LOCALAPPDATA%\APODWallpaper:
    apod-YYYY-MM-DD.jpg   downloaded images (pruned after -KeepDays)
    today.txt             title + explanation for the current picture
    today.json            the same, with links, for the info window
    window.json           info window position and collapsed state
    apod.log              one line per run (check here if something fails)

  Project: https://github.com/jevdemon/apod-wallpaper
  Version: 1.2.0   License: MIT

.EXAMPLE
  .\Set-ApodWallpaper.ps1 -Verbose         # run once now
  .\Set-ApodWallpaper.ps1 -Install         # schedule daily at 7:00 AM + at logon
  .\Set-ApodWallpaper.ps1 -Install -At 6:30AM -Style Fit
  .\Set-ApodWallpaper.ps1 -InfoWindow      # open the floating info window now
  .\Set-ApodWallpaper.ps1 -Install -InfoWindow   # ...and open it at every sign-in
  .\Set-ApodWallpaper.ps1 -TestAlert       # show the failure popup to confirm it works
  .\Set-ApodWallpaper.ps1 -Uninstall       # remove the scheduled tasks
#>
[CmdletBinding()]
param(
    [ValidateSet('Fill', 'Fit', 'Stretch', 'Center', 'Span')]
    [string]$Style = 'Fill',

    [string]$At = '7:00AM',
    [int]$KeepDays = 30,
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$InfoWindow,    # open the floating info window (with -Install: also at every sign-in)
    [switch]$TestAlert,     # show the failure popup once, to confirm it works

    [Parameter(DontShow)]
    [switch]$WindowHost     # internal: this process hosts the info window
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$TaskName = 'APOD Wallpaper'
$WinTask  = 'APOD Wallpaper Info Window'
$Dir      = Join-Path $env:LOCALAPPDATA 'APODWallpaper'
$InfoFile = Join-Path $Dir 'today.json'
$Log      = Join-Path $Dir 'apod.log'
$PageUrl  = 'https://science.nasa.gov/apod/'
$RssUrl   = 'https://science.nasa.gov/feed/apod-basic/'
$ArchiveUrl = 'https://science.nasa.gov/apod/archive/'
$MaxDaysBack = 14   # how far back to look for a photo when today's APOD is a video
$Headers  = @{ 'User-Agent' = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) APOD-Wallpaper/2.0' }
New-Item -ItemType Directory -Force -Path $Dir | Out-Null

function Write-Log([string]$Message) {
    "$(Get-Date -Format s)  $Message" | Add-Content -Path $Log -Encoding UTF8
    Write-Verbose $Message
}

# Pops a MessageBox in a separate process so the scheduled task can finish.
# At most one popup per day (unless -TestAlert), so 7 AM + logon runs don't double up.
# -Info shows a plain OK box with an info icon instead of the warning + "Open the log?" prompt.
# -Key: a popup with a different key can still appear on a day that already had one
# (used so the "showing an earlier picture" notice isn't swallowed by an earlier popup).
function Show-Alert([string]$Message, [switch]$Info, [string]$Key = '') {
    $kind = if ($Info) { 'INFO' } else { 'ALERT' }
    Write-Log "${kind}: $($Message -replace '\s+', ' ')"
    $stamp = Join-Path $Dir 'last-alert.txt'
    $value = ("$(Get-Date -Format 'yyyy-MM-dd') $Key").Trim()
    if (-not $TestAlert -and (Test-Path $stamp) -and ((Get-Content $stamp -Raw).Trim() -eq $value)) { return }
    Set-Content -Path $stamp -Value $value

    if ($Info) {
        $msg = $Message -replace "'", "''"
        $cmd = @"
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.MessageBox]::Show('$msg', 'APOD Wallpaper', 'OK', 'Information', 'Button1', 'DefaultDesktopOnly') | Out-Null
"@
    } else {
        $msg  = ($Message + "`n`nOpen the log?") -replace "'", "''"
        $logq = $Log -replace "'", "''"
        $cmd = @"
Add-Type -AssemblyName System.Windows.Forms
`$r = [System.Windows.Forms.MessageBox]::Show('$msg', 'APOD Wallpaper', 'YesNo', 'Warning', 'Button1', 'DefaultDesktopOnly')
if (`$r -eq 'Yes') { Start-Process notepad.exe '$logq' }
"@
    }
    $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cmd))
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList "-NoProfile -EncodedCommand $enc"
}

if ($TestAlert) {
    Show-Alert "This is a test of the APOD Wallpaper failure alert."
    return
}

# The info window always runs in its own hidden Windows PowerShell 5.1 process
# (STA, .NET Framework WinForms), so this call returns immediately.
function Start-InfoWindowProcess {
    $argList = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -WindowHost -Style $Style -KeepDays $KeepDays"
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList $argList
}

# ---------------------------------------------------------------- install / uninstall
if ($Uninstall) {
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $WinTask  -Confirm:$false -ErrorAction SilentlyContinue
    Write-Host "Removed scheduled tasks '$TaskName' and '$WinTask'. Images remain in $Dir."
    Write-Host "If the info window is open, right-click it and choose Exit info window."
    return
}

if ($Install) {
    $argList = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass " +
               "-File `"$PSCommandPath`" -Style $Style -KeepDays $KeepDays"
    $action  = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argList

    $daily   = New-ScheduledTaskTrigger -Daily -At $At
    $logon   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $logon.Delay = 'PT1M'   # give Wi-Fi a minute to connect after sign-in

    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -RunOnlyIfNetworkAvailable `
                  -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                  -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    $principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" `
                  -LogonType Interactive -RunLevel Limited

    try {
        Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $daily, $logon `
            -Settings $settings -Principal $principal `
            -Description 'Sets the desktop wallpaper to NASA APOD' -Force | Out-Null
        Write-Host "Scheduled '$TaskName': daily at $At and at logon. Running it once now..."
    } catch {
        Write-Warning "Could not register the task: $($_.Exception.Message)"
        Write-Warning "If it says access denied, rerun -Install from an elevated PowerShell."
        return
    }

    # The info window task is (re)created only when -InfoWindow is given, so
    # running -Install again without it turns the window off at sign-in.
    if ($InfoWindow) {
        $winArgs   = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -WindowHost -Style $Style -KeepDays $KeepDays"
        $winAction = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $winArgs
        $winLogon  = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
        $winLogon.Delay = 'PT30S'
        # ExecutionTimeLimit 0 = no limit; the window stays open until you close it.
        $winSettings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
                         -ExecutionTimeLimit (New-TimeSpan -Seconds 0)
        try {
            Register-ScheduledTask -TaskName $WinTask -Action $winAction -Trigger $winLogon `
                -Settings $winSettings -Principal $principal `
                -Description 'Shows the floating APOD info window at sign-in' -Force | Out-Null
            Write-Host "Scheduled '$WinTask': opens at sign-in. Opening it now..."
            Start-InfoWindowProcess
        } catch {
            Write-Warning "Could not register the info window task: $($_.Exception.Message)"
        }
    } else {
        Unregister-ScheduledTask -TaskName $WinTask -Confirm:$false -ErrorAction SilentlyContinue
    }
}
elseif ($InfoWindow -and -not $WindowHost) {
    Start-InfoWindowProcess
    return
}

# ---------------------------------------------------------------- wallpaper API
if (-not ('ApodWallpaper.Native' -as [type])) {
    Add-Type -Namespace ApodWallpaper -Name Native -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
public static extern bool SystemParametersInfo(int uiAction, int uiParam, string pvParam, int fWinIni);
'@
}

function Set-Wallpaper([string]$Path, [string]$Style) {
    $styleMap = @{ Fill = '10'; Fit = '6'; Stretch = '2'; Center = '0'; Span = '22' }
    $key = 'HKCU:\Control Panel\Desktop'
    Set-ItemProperty -Path $key -Name WallpaperStyle -Value $styleMap[$Style]
    Set-ItemProperty -Path $key -Name TileWallpaper  -Value '0'
    # SPI_SETDESKWALLPAPER = 20; SPIF_UPDATEINIFILE | SPIF_SENDCHANGE = 3
    if (-not [ApodWallpaper.Native]::SystemParametersInfo(20, 0, $Path, 3)) {
        throw "SystemParametersInfo failed (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))"
    }
}

# ---------------------------------------------------------------- helpers
function ConvertFrom-Html([string]$s) {
    if (-not $s) { return '' }
    $s = [regex]::Replace($s, '<[^>]+>', '')
    ([System.Net.WebUtility]::HtmlDecode($s) -replace '\s+', ' ').Trim()
}

# apod-2026-october-25-some-title  ->  2026-10-25
function Get-DateFromSlug([string]$url) {
    $m = [regex]::Match($url, 'apod-(\d{4})-([a-z]+)-(\d{1,2})-', 'IgnoreCase')
    if (-not $m.Success) { return $null }
    try {
        [datetime]::ParseExact("$($m.Groups[1].Value) $($m.Groups[2].Value) $($m.Groups[3].Value)",
            'yyyy MMMM d', [Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
    } catch { $null }
}

# 2026-12-05 -> "December 5, 2026" (for messages)
function Format-ApodDate([string]$d) {
    try {
        [datetime]::ParseExact($d, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture).ToString(
            'MMMM d, yyyy', [Globalization.CultureInfo]::InvariantCulture)
    } catch { $d }
}

# The page shows a resized rendition (?w=1200...). Try the full-size original first.
function Get-ImageCandidates([string]$url) {
    $decoded = [System.Net.WebUtility]::HtmlDecode($url)
    $bare    = $decoded -replace '\?.*$', ''
    $list    = @()
    if ($bare -match '/content/dam/science/') {
        $list += ($bare -replace '/content/dam/science/', '/dynamicimage/assets/science/')
    }
    $list += $bare
    $list += $decoded
    $list | Select-Object -Unique
}

function Get-NodeText($n) { if ($n -is [Xml.XmlNode]) { $n.InnerText } else { "$n" } }

# Turns an HTML fragment into plain text plus link ranges, for the info window's
# LinkLabels: @{ Text = '...'; Links = @( @{ Start; Length; Url }, ... ) }
# <br> and paragraph breaks become newlines; other tags are dropped.
function ConvertTo-LinkText([string]$Html) {
    $sb    = New-Object System.Text.StringBuilder
    $links = New-Object System.Collections.Generic.List[object]
    if (-not $Html) { return [pscustomobject]@{ Text = ''; Links = @() } }

    $addText = {
        param([string]$raw)
        $t = [System.Net.WebUtility]::HtmlDecode([regex]::Replace($raw, '<[^>]+>', ''))
        foreach ($c in $t.ToCharArray()) {
            if ($c -eq "`n") {
                while ($sb.Length -gt 0 -and $sb[$sb.Length - 1] -eq ' ') { $sb.Length = $sb.Length - 1 }
                [void]$sb.Append("`n")
            } elseif ($c -eq ' ') {
                if ($sb.Length -gt 0 -and $sb[$sb.Length - 1] -ne ' ' -and $sb[$sb.Length - 1] -ne "`n") { [void]$sb.Append(' ') }
            } else {
                [void]$sb.Append($c)
            }
        }
    }

    $h = $Html -replace '\s+', ' '
    $h = [regex]::Replace($h, '</p>\s*<p[^>]*>', "`n`n", 'IgnoreCase')
    $h = [regex]::Replace($h, '<br\s*/?>', "`n", 'IgnoreCase')

    $pos = 0
    foreach ($m in [regex]::Matches($h, '<a\s[^>]*?href\s*=\s*["'']([^"'']*)["''][^>]*>(.*?)</a>', 'IgnoreCase, Singleline')) {
        & $addText $h.Substring($pos, $m.Index - $pos)
        $inner = $m.Groups[2].Value
        if ($inner -match '^\s') { & $addText ' ' }
        $start = $sb.Length
        & $addText $inner.Trim()
        $len = $sb.Length - $start
        $url = $null
        try {
            $u = New-Object Uri ([Uri]'https://science.nasa.gov/'), ([System.Net.WebUtility]::HtmlDecode($m.Groups[1].Value))
            if ($u.Scheme -in 'http', 'https') { $url = $u.AbsoluteUri }
        } catch { }
        if ($len -gt 0 -and $url) { $links.Add([pscustomobject]@{ Start = $start; Length = $len; Url = $url }) }
        if ($inner -match '\s$') { & $addText ' ' }
        $pos = $m.Index + $m.Length
    }
    & $addText $h.Substring($pos)

    $text = $sb.ToString().TrimEnd()
    $kept = foreach ($l in $links) {
        if ($l.Start -ge $text.Length) { continue }
        $l.Length = [Math]::Min($l.Length, $text.Length - $l.Start)
        $l
    }
    [pscustomobject]@{ Text = $text; Links = @($kept) }
}

# Title, date, explanation and credit from the APOD page. Works on image and
# video days: the title is the last <h2> before "Explanation:", and the Date and
# Credit rows come from the table that follows it.
function Get-ApodText([string]$html) {
    $k = [regex]::Match($html, '<(strong|b)>\s*Explanation:\s*</\1>', 'IgnoreCase')
    if (-not $k.Success) { return $null }
    $before = $html.Substring(0, $k.Index)
    $after  = $html.Substring($k.Index + $k.Length)
    $hero   = $before.LastIndexOf('hds-media-detail-hero')   # the APOD block; skips site-wide headings
    if ($hero -ge 0) { $before = $before.Substring($hero) }

    # Main page puts the title in <h2>, single-day pages in <h1>.
    $hs    = [regex]::Matches($before, '<h([12])[^>]*>(.+?)</h\1>', 'IgnoreCase, Singleline')
    $title = if ($hs.Count) { ConvertFrom-Html $hs[$hs.Count - 1].Groups[2].Value } else { '' }

    $explHtml = [regex]::Match($after, '^(.+?)(?:<(?:strong|b)>\s*Tomorrow|</p>|$)', 'IgnoreCase, Singleline').Groups[1].Value
    $explHtml = ($explHtml -replace '(?:\s|<br\s*/?>)+$', '').Trim()

    $credit = [regex]::Match($after, '>\s*Credit[^<]{0,30}</th>\s*<td[^>]*>(.+?)</td>', 'IgnoreCase, Singleline').Groups[1].Value
    $credit = ($credit -replace '\s+', ' ').Trim()

    $date = $null
    $d = [regex]::Match($after, '>\s*Date:?\s*</th>\s*<td[^>]*>\s*([^<]+?)\s*</td>', 'IgnoreCase, Singleline')
    if ($d.Success) {
        try {
            $date = [datetime]::ParseExact(($d.Groups[1].Value -replace '\s+', ' '), 'MMMM d, yyyy',
                        [Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
        } catch { }
    }

    [pscustomobject]@{
        Date = $date; Title = $title; Article = $PageUrl
        Explanation = (ConvertFrom-Html $explHtml); ExplanationHtml = $explHtml; CreditHtml = $credit
        Source = 'science.nasa.gov/apod'
    }
}

# Writes today.json for the info window (temp file + rename, so the window
# never reads a half-written file).
function Save-ApodInfo($apod, [switch]$IsVideo, [string]$Note = '', [string]$NoteUrl = '') {
    $explHtml = if ($apod.ExplanationHtml) { $apod.ExplanationHtml } else { [System.Net.WebUtility]::HtmlEncode($apod.Explanation) }
    $json = [pscustomobject]@{
        Date = $apod.Date; Title = $apod.Title; Article = $apod.Article
        ExplanationHtml = $explHtml; CreditHtml = "$($apod.CreditHtml)"
        IsVideo = [bool]$IsVideo; Note = $Note; NoteUrl = $NoteUrl
        Source = $apod.Source; Updated = (Get-Date -Format s)
    } | ConvertTo-Json
    $tmp = "$InfoFile.part"
    Set-Content -Path $tmp -Value $json -Encoding UTF8
    Move-Item -Force $tmp $InfoFile
}

# ---------------------------------------------------------------- APOD sources
function Get-ApodFromPage {
    $html = (Invoke-WebRequest -Uri $PageUrl -UseBasicParsing -Headers $Headers -TimeoutSec 30).Content
    $script:PageHasVideo = $html -match '<iframe[^>]+(?:youtube|vimeo)|<video[\s>]'
    $text = Get-ApodText $html
    $script:PageText = $text

    # Main picture: <a href=".../image-article/apod-YYYY-month-DD-..."><img ... src="https://assets.science.nasa.gov/...">
    $m = [regex]::Match($html,
        '<a[^>]+href="(https://science\.nasa\.gov/image-article/apod-[^"]+)"[^>]*>\s*<img[^>]+?\bsrc="(https://assets\.science\.nasa\.gov/[^"]+)"',
        'IgnoreCase, Singleline')
    if (-not $m.Success) {
        Write-Log 'Page: no linked APOD image found (video day or page layout changed)'
        return $null
    }

    $article = $m.Groups[1].Value
    if ($text -and $text.Title) {
        $title = $text.Title
    } else {
        $rest  = $html.Substring($m.Index + $m.Length)
        $title = ConvertFrom-Html ([regex]::Match($rest, '<h2[^>]*>(.+?)</h2>', 'IgnoreCase, Singleline').Groups[1].Value)
    }
    # The page's Date row is the real APOD date; the URL slug is the original's date on rerun days.
    $date = if ($text -and $text.Date) { $text.Date } else { Get-DateFromSlug $article }
    if (-not $date) { $date = Get-Date -Format 'yyyy-MM-dd' }

    [pscustomobject]@{
        Date = $date; Title = $title; Article = $article
        Explanation     = $(if ($text) { $text.Explanation } else { '' })
        ExplanationHtml = $(if ($text) { $text.ExplanationHtml } else { '' })
        CreditHtml      = $(if ($text) { $text.CreditHtml } else { '' })
        Candidates = @(Get-ImageCandidates $m.Groups[2].Value); Source = 'science.nasa.gov/apod'
    }
}

# Newest-first list of archive entries. The heading carries the real APOD date
# ("APOD: 2026 December 5 - ..."), which differs from the URL slug on rerun days.
function Get-ApodArchiveList {
    $html = (Invoke-WebRequest -Uri $ArchiveUrl -UseBasicParsing -Headers $Headers -TimeoutSec 30).Content
    $pattern = '<a href="(https://science\.nasa\.gov/image-article/[^"]+)"[^>]*class="hds-content-item-heading"[^>]*>\s*<div[^>]*>(.+?)</div>'
    foreach ($m in [regex]::Matches($html, $pattern, 'IgnoreCase, Singleline')) {
        $d = [regex]::Match((ConvertFrom-Html $m.Groups[2].Value), 'APOD:\s*(\d{4})\s+([A-Za-z]+)\s+(\d{1,2})')
        if (-not $d.Success) { continue }
        try {
            $date = [datetime]::ParseExact("$($d.Groups[1].Value) $($d.Groups[2].Value) $($d.Groups[3].Value)",
                        'yyyy MMMM d', [Globalization.CultureInfo]::InvariantCulture).ToString('yyyy-MM-dd')
        } catch { continue }
        [pscustomobject]@{ Date = $date; Url = $m.Groups[1].Value }
    }
}

# Reads one day's APOD page. Returns $null for a video day (or a page with no image).
function Get-ApodFromArticle($entry) {
    $html = (Invoke-WebRequest -Uri $entry.Url -UseBasicParsing -Headers $Headers -TimeoutSec 30).Content
    $k = [regex]::Match($html, '<(strong|b)>\s*Explanation:', 'IgnoreCase')
    if (-not $k.Success) { Write-Log "Archive: no explanation on $($entry.Url)"; return $null }
    $start = $html.LastIndexOf('hds-media-detail-hero', $k.Index)
    if ($start -lt 0) { $start = [Math]::Max(0, $k.Index - 20000) }
    $hero = $html.Substring($start, $k.Index - $start)

    if ($hero -match '<video[\s>]|<iframe[^>]+(?:youtube|vimeo)') {
        Write-Log "Archive: $($entry.Date) is a video"
        return $null
    }
    $full = [regex]::Match($hero, '<a[^>]+href="(https://assets\.science\.nasa\.gov/[^"]+\.(?:jpe?g|png|gif))"', 'IgnoreCase')
    $img  = [regex]::Match($hero, '<img[^>]+?\bsrc="(https://assets\.science\.nasa\.gov/[^"]+)"', 'IgnoreCase, Singleline')
    if (-not $full.Success -and -not $img.Success) {
        Write-Log "Archive: no image on $($entry.Date) page"
        return $null
    }
    $candidates = @()
    if ($full.Success) { $candidates += Get-ImageCandidates $full.Groups[1].Value }
    if ($img.Success)  { $candidates += Get-ImageCandidates $img.Groups[1].Value }

    $text = Get-ApodText $html
    [pscustomobject]@{
        Date = $entry.Date; Title = $text.Title; Article = $entry.Url
        Explanation = $text.Explanation; ExplanationHtml = $text.ExplanationHtml; CreditHtml = $text.CreditHtml
        Candidates = @($candidates | Select-Object -Unique); Source = 'APOD archive'
    }
}

# Most recent APOD before $Before (yyyy-MM-dd) that is a photo, or $null.
function Get-LatestApodPhoto([string]$Before) {
    $checked = 0
    foreach ($entry in Get-ApodArchiveList) {
        if ($entry.Date -ge $Before) { continue }
        if (++$checked -gt $MaxDaysBack) { break }
        try   { $apod = Get-ApodFromArticle $entry }
        catch { Write-Log "Archive: couldn't read $($entry.Url): $($_.Exception.Message)"; continue }
        if ($apod) { return $apod }
    }
    $null
}

function Get-ApodFromRss {
    $items = @(Invoke-RestMethod -Uri $RssUrl -Headers $Headers -TimeoutSec 30)
    foreach ($item in $items) {
        $hd = Get-NodeText $item.hdurl
        if (-not $hd) { continue }   # video entries may have no image
        $link = Get-NodeText $item.link
        return [pscustomobject]@{
            Date = (Get-DateFromSlug $link); Title = (Get-NodeText $item.title)
            Explanation = (ConvertFrom-Html (Get-NodeText $item.explanation)); Article = $link
            ExplanationHtml = (Get-NodeText $item.explanation); CreditHtml = ''
            Candidates = @(Get-ImageCandidates $hd); Source = 'RSS feed'
        }
    }
    $null
}

# Downloads the first candidate that is really an image; returns the path or throws.
function Save-ApodImage($apod) {
    foreach ($url in $apod.Candidates) {
        $ext = [IO.Path]::GetExtension(([uri]$url).AbsolutePath)
        if ($ext -notmatch '^\.(jpe?g|png|gif|bmp)$') { $ext = '.jpg' }
        $file = Join-Path $Dir ("apod-{0}{1}" -f $apod.Date, $ext)
        if ((Test-Path $file) -and (Get-Item $file).Length -gt 30KB) { return $file }

        $tmp = "$file.part"
        try {
            $resp = Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -Headers $Headers -TimeoutSec 180 -PassThru
            $type = "$($resp.Headers['Content-Type'])"
            $len  = (Get-Item $tmp).Length
            if ($type -like 'image/*' -and $len -gt 30KB) {
                Move-Item -Force $tmp $file
                Write-Log "Downloaded $url ($([math]::Round($len / 1KB)) KB)"
                return $file
            }
            Write-Log "Rejected $url (type '$type', $len bytes)"
        } catch {
            Write-Log "Download failed $url : $($_.Exception.Message)"
        }
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    }
    throw "None of the candidate URLs returned a valid image"
}

# ---------------------------------------------------------------- info window
# A small borderless window (no taskbar button, not in Alt+Tab) showing today.json.
# It stays at the bottom of the z-order, below all other windows, like a desktop
# widget. Click the caption bar to expand or collapse it; drag the caption to move
# it. The X collapses it to the caption bar rather than closing it; right-click >
# Exit info window closes it. Position and collapsed state go in window.json.
# It re-reads today.json every 15 seconds, so it follows the daily wallpaper run.
function Start-InfoWindow {
    # Needs Windows PowerShell 5.1 in STA mode; relaunch that way if run otherwise.
    if ($PSVersionTable.PSEdition -ne 'Desktop' -or
        [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        Start-InfoWindowProcess
        return
    }
    $created = $false
    $mutex = New-Object System.Threading.Mutex($true, 'Local\APODWallpaperInfoWindow', [ref]$created)
    if (-not $created) { Write-Verbose 'The info window is already open.'; return }
    try   { Show-InfoWindow }
    catch { Write-Log "Info window error: $($_.Exception.Message)" }
    finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
}

function Show-InfoWindow {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    if (-not ('ApodWallpaper.InfoForm' -as [type])) {
        Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
namespace ApodWallpaper {
    public class InfoForm : Form {
        // WS_EX_TOOLWINDOW: no taskbar button, not listed in Alt+Tab
        protected override CreateParams CreateParams {
            get { CreateParams cp = base.CreateParams; cp.ExStyle |= 0x80; return cp; }
        }

        [StructLayout(LayoutKind.Sequential)]
        struct WINDOWPOS { public IntPtr hwnd, hwndInsertAfter; public int x, y, cx, cy; public uint flags; }

        // Keep the window at the bottom of the z-order, like a desktop widget: every
        // z-order change (including activation when clicked) is redirected to HWND_BOTTOM.
        protected override void WndProc(ref Message m) {
            const int WM_WINDOWPOSCHANGING = 0x46;
            const uint SWP_NOZORDER = 0x4;
            if (m.Msg == WM_WINDOWPOSCHANGING && m.LParam != IntPtr.Zero) {
                WINDOWPOS wp = (WINDOWPOS)Marshal.PtrToStructure(m.LParam, typeof(WINDOWPOS));
                if ((wp.flags & SWP_NOZORDER) == 0) {
                    wp.hwndInsertAfter = new IntPtr(1);   // HWND_BOTTOM
                    Marshal.StructureToPtr(wp, m.LParam, false);
                }
            }
            base.WndProc(ref m);
        }

        public void SendToBottom() {
            // HWND_BOTTOM; SWP_NOSIZE | SWP_NOMOVE | SWP_NOACTIVATE
            SetWindowPos(Handle, new IntPtr(1), 0, 0, 0, 0, 0x1 | 0x2 | 0x10);
        }

        [DllImport("user32.dll")]
        static extern bool SetWindowPos(IntPtr hWnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
    }
    public static class WinApi {
        [DllImport("user32.dll")] public static extern bool ReleaseCapture();
        [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, int msg, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    }
}
'@
    }
    [void][ApodWallpaper.WinApi]::SetProcessDPIAware()
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $g = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
    $scale = $g.DpiX / 96
    $g.Dispose()
    function Px([double]$n) { [int][Math]::Round($n * $scale) }

    $black  = [System.Drawing.Color]::Black
    $white  = [System.Drawing.Color]::White
    $cyan   = [System.Drawing.Color]::FromArgb(0, 255, 255)
    $silver = [System.Drawing.Color]::FromArgb(200, 200, 200)
    $font   = 'Segoe UI'
    $glyphs = 'Segoe UI Symbol'
    $arrowDown  = [string][char]0x25BE
    $arrowRight = [string][char]0x25B8
    $cross      = [string][char]0x2715

    $settingsFile = Join-Path $Dir 'window.json'
    $set = $null
    if (Test-Path $settingsFile) { try { $set = Get-Content $settingsFile -Raw | ConvertFrom-Json } catch { } }

    $width = Px 330
    $pad   = Px 8
    $contentWidth = $width - 2 - 2 * $pad - [System.Windows.Forms.SystemInformation]::VerticalScrollBarWidth

    $ui = @{ Collapsed = [bool]($set -and $set.Collapsed); Stamp = [datetime]::MinValue; Article = $PageUrl }
    $script:InfoUi = $ui

    # ---- controls
    $form = New-Object ApodWallpaper.InfoForm
    $form.Text            = 'APOD'
    $form.FormBorderStyle = 'None'
    $form.ShowInTaskbar   = $false
    $form.MaximizeBox     = $false
    $form.StartPosition   = 'Manual'
    $form.BackColor       = [System.Drawing.Color]::FromArgb(90, 90, 90)   # 1px border
    $form.Padding         = New-Object System.Windows.Forms.Padding(1)
    $form.Width           = $width
    $form.TopMost         = $false
    $ui.Form = $form

    $inner = New-Object System.Windows.Forms.Panel
    $inner.Dock = 'Fill'; $inner.BackColor = $black
    $form.Controls.Add($inner)

    $header = New-Object System.Windows.Forms.Panel
    $header.Dock = 'Top'; $header.Height = Px 28; $header.BackColor = $black
    $ui.Header = $header

    $caption = New-Object System.Windows.Forms.Label
    $caption.Dock = 'Fill'; $caption.Text = 'APOD'
    $caption.Font = New-Object System.Drawing.Font($font, 9, [System.Drawing.FontStyle]::Bold)
    $caption.ForeColor = $white; $caption.TextAlign = 'MiddleLeft'; $caption.UseMnemonic = $false
    $caption.Padding = New-Object System.Windows.Forms.Padding($pad, 0, 0, 0)
    $caption.Cursor = [System.Windows.Forms.Cursors]::Hand

    $toggle = New-Object System.Windows.Forms.Label
    $toggle.Dock = 'Right'; $toggle.Width = Px 24; $toggle.TextAlign = 'MiddleCenter'
    $toggle.Font = New-Object System.Drawing.Font($glyphs, 10); $toggle.ForeColor = $cyan
    $toggle.Cursor = [System.Windows.Forms.Cursors]::Hand
    $ui.Toggle = $toggle

    $close = New-Object System.Windows.Forms.Label
    $close.Dock = 'Right'; $close.Width = Px 24; $close.TextAlign = 'MiddleCenter'; $close.Text = $cross
    $close.Font = New-Object System.Drawing.Font($glyphs, 8); $close.ForeColor = $silver
    $close.Cursor = [System.Windows.Forms.Cursors]::Hand
    $ui.Close = $close

    $tips = New-Object System.Windows.Forms.ToolTip
    $tips.SetToolTip($caption, 'Click to expand or collapse. Drag to move.')
    $tips.SetToolTip($toggle,  'Expand or collapse')
    $tips.SetToolTip($close,   'Collapse to this bar (right-click > Exit to close)')

    $header.Controls.AddRange(@($caption, $close, $toggle))
    $caption.BringToFront()   # dock the Fill control last

    $body = New-Object System.Windows.Forms.Panel
    $body.Dock = 'Fill'; $body.AutoScroll = $true; $body.BackColor = $black
    $ui.Body = $body

    $flow = New-Object System.Windows.Forms.FlowLayoutPanel
    $flow.FlowDirection = 'TopDown'; $flow.WrapContents = $false
    $flow.AutoSize = $true; $flow.AutoSizeMode = 'GrowAndShrink'
    $flow.Location = New-Object System.Drawing.Point($pad, 0)
    $flow.BackColor = $black
    $body.Controls.Add($flow)
    $ui.Flow = $flow

    $inner.Controls.AddRange(@($body, $header))
    $body.BringToFront()

    function New-InfoLabel([switch]$Link, [float]$Size, [System.Drawing.FontStyle]$FontStyle = 'Regular', $Color = $white) {
        $l = if ($Link) { New-Object System.Windows.Forms.LinkLabel } else { New-Object System.Windows.Forms.Label }
        $l.AutoSize    = $true
        $l.MaximumSize = New-Object System.Drawing.Size($contentWidth, 0)
        $l.Margin      = New-Object System.Windows.Forms.Padding(0, 0, 0, (Px 6))
        $l.Font        = New-Object System.Drawing.Font($font, $Size, $FontStyle)
        $l.ForeColor   = $Color
        $l.BackColor   = $black
        $l.UseMnemonic = $false   # show "&" as-is
        if ($Link) {
            $l.LinkColor = $cyan; $l.VisitedLinkColor = $cyan; $l.ActiveLinkColor = $white
            $l.LinkBehavior = 'AlwaysUnderline'
            $l.add_LinkClicked({
                param($sender, $e)
                $url = "$($e.Link.LinkData)"
                if ($url -match '^https?://') { Start-Process $url }
            })
        }
        $flow.Controls.Add($l)
        $l
    }
    $dateLbl   = New-InfoLabel -Size 9 -Color $silver
    $titleLbl  = New-InfoLabel -Link -Size 13
    $noteLbl   = New-InfoLabel -Link -Size 9 -FontStyle Italic -Color $silver
    $explLbl   = New-InfoLabel -Link -Size 9.5
    $creditLbl = New-InfoLabel -Link -Size 8.5 -Color $silver
    $dateLbl.Margin = New-Object System.Windows.Forms.Padding(0, (Px 2), 0, (Px 2))

    function Set-LinkText($label, $lt, [string]$prefix = '') {
        $label.Text = $prefix + $lt.Text
        $label.Links.Clear()   # setting Text adds one link covering everything
        foreach ($l in $lt.Links) { [void]$label.Links.Add($prefix.Length + $l.Start, $l.Length, $l.Url) }
    }

    # ---- behavior
    $saveSettings = {
        $f = $script:InfoUi.Form
        [pscustomobject]@{
            Left = $f.Left; Top = $f.Top; Collapsed = $script:InfoUi.Collapsed
        } | ConvertTo-Json | Set-Content -Path $settingsFile -Encoding UTF8
    }

    $relayout = {
        $u = $script:InfoUi
        $u.Toggle.Text = if ($u.Collapsed) { $arrowRight } else { $arrowDown }
        $u.Close.Visible = -not $u.Collapsed
        if ($u.Collapsed) {
            $u.Body.Visible = $false
            $u.Form.Height  = $u.Header.Height + 2
        } else {
            $u.Body.Visible = $true
            $u.Flow.PerformLayout()
            $max = [int]([System.Windows.Forms.Screen]::FromControl($u.Form).WorkingArea.Height * 0.75)
            $u.Form.Height = [Math]::Min($u.Header.Height + $u.Flow.Height + $pad + 2, $max)
        }
    }

    $toggleCollapse = {
        $script:InfoUi.Collapsed = -not $script:InfoUi.Collapsed
        & $relayout
        & $saveSettings
    }

    $loadInfo = {
        $u = $script:InfoUi
        if (-not (Test-Path $InfoFile)) {
            $dateLbl.Text = ''
            $titleLbl.Text = 'No picture yet'; $titleLbl.Links.Clear()
            $noteLbl.Visible = $false; $creditLbl.Visible = $false
            $explLbl.Text = 'Run Set-ApodWallpaper.ps1 once, and the details for the current picture will appear here.'
            $explLbl.Links.Clear()
            & $relayout
            return
        }
        try {
            $d = Get-Content $InfoFile -Raw -Encoding UTF8 | ConvertFrom-Json
            $u.Stamp = (Get-Item $InfoFile).LastWriteTimeUtc
        } catch {
            Write-Log "Info window could not read today.json: $($_.Exception.Message)"
            return
        }
        $u.Article = if ($d.Article) { $d.Article } else { $PageUrl }

        try {
            $dateLbl.Text = [datetime]::ParseExact($d.Date, 'yyyy-MM-dd',
                              [Globalization.CultureInfo]::InvariantCulture).ToString('d')
        } catch { $dateLbl.Text = "$($d.Date)" }

        $titleLbl.Text = if ($d.Title) { $d.Title } else { 'APOD' }
        $titleLbl.Links.Clear()
        [void]$titleLbl.Links.Add(0, $titleLbl.Text.Length, $u.Article)

        $noteLbl.Visible = [bool]($d.IsVideo -or $d.Note)
        if ($d.Note) {
            $link  = 'Watch the video'
            $start = $d.Note.LastIndexOf($link)
            $links = if ($start -ge 0 -and $d.NoteUrl) { @([pscustomobject]@{ Start = $start; Length = $link.Length; Url = $d.NoteUrl }) } else { @() }
            Set-LinkText $noteLbl ([pscustomobject]@{ Text = $d.Note; Links = $links })
        }
        elseif ($d.IsVideo) {
            $note = "Today's APOD is a video, so the wallpaper wasn't changed. Watch it"
            Set-LinkText $noteLbl ([pscustomobject]@{
                Text  = $note
                Links = @([pscustomobject]@{ Start = $note.IndexOf('Watch it'); Length = 8; Url = $u.Article }) })
        }

        Set-LinkText $explLbl (ConvertTo-LinkText $d.ExplanationHtml)

        $creditLbl.Visible = [bool]$d.CreditHtml
        if ($d.CreditHtml) { Set-LinkText $creditLbl (ConvertTo-LinkText $d.CreditHtml) 'Credit: ' }

        $u.Body.AutoScrollPosition = New-Object System.Drawing.Point(0, 0)
        & $relayout
    }

    $drag = {
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            [void][ApodWallpaper.WinApi]::ReleaseCapture()
            # WM_NCLBUTTONDOWN on HTCAPTION: let Windows move the window
            [void][ApodWallpaper.WinApi]::SendMessage($script:InfoUi.Form.Handle, 0xA1, [IntPtr]2, [IntPtr]::Zero)
        }
    }
    $dateLbl.add_MouseDown($drag)

    # Caption bar: a click toggles collapsed/expanded; moving past the system drag
    # threshold with the button down moves the window instead.
    $caption.add_MouseDown({
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            $script:InfoUi.Down = [System.Windows.Forms.Control]::MousePosition
        }
    })
    $caption.add_MouseMove({
        param($sender, $e)
        $down = $script:InfoUi.Down
        if ($null -eq $down -or $e.Button -ne [System.Windows.Forms.MouseButtons]::Left) { return }
        $p  = [System.Windows.Forms.Control]::MousePosition
        $ds = [System.Windows.Forms.SystemInformation]::DragSize
        if ([Math]::Abs($p.X - $down.X) -gt $ds.Width -or [Math]::Abs($p.Y - $down.Y) -gt $ds.Height) {
            $script:InfoUi.Down = $null
            & $drag $sender $e
        }
    })
    $caption.add_MouseUp({
        param($sender, $e)
        if ($null -ne $script:InfoUi.Down -and $e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            $script:InfoUi.Down = $null
            & $toggleCollapse
        }
    })
    $toggle.add_Click({ & $toggleCollapse })
    # The X only collapses the window to its caption bar; Exit is in the right-click menu.
    $close.add_Click({ if (-not $script:InfoUi.Collapsed) { & $toggleCollapse } })
    $form.add_Shown({ & $relayout; $script:InfoUi.Form.SendToBottom() })   # re-measure once handles exist
    $form.add_ResizeEnd({ & $saveSettings })
    $form.add_FormClosing({ try { & $saveSettings } catch { } })

    # ---- right-click menu
    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $miToggle = $menu.Items.Add('Collapse')
    $miToggle.add_Click({ & $toggleCollapse })
    [void]$menu.Items.Add('-')
    $menu.Items.Add("Open today's APOD page").add_Click({ Start-Process $script:InfoUi.Article })
    $menu.Items.Add('Update wallpaper now').add_Click({
        # Prefer the scheduled task so the -Style/-KeepDays chosen at -Install are used.
        if (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue) {
            Start-ScheduledTask -TaskName $TaskName
        } else {
            Start-Process powershell.exe -WindowStyle Hidden -ArgumentList `
                "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Style $Style -KeepDays $KeepDays"
        }
    })
    $menu.Items.Add('Open picture folder').add_Click({ Start-Process explorer.exe $Dir })
    [void]$menu.Items.Add('-')
    $menu.Items.Add('Exit info window').add_Click({ $script:InfoUi.Form.Close() })
    $menu.add_Opening({ $miToggle.Text = if ($script:InfoUi.Collapsed) { 'Expand' } else { 'Collapse' } })
    foreach ($c in @($form, $inner, $header, $caption, $toggle, $body, $flow) + @($flow.Controls)) {
        $c.ContextMenuStrip = $menu
    }

    # Pick up the daily run's new today.json without restarting.
    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 15000
    $timer.add_Tick({
        if ((Test-Path $InfoFile) -and (Get-Item $InfoFile).LastWriteTimeUtc -ne $script:InfoUi.Stamp) { & $loadInfo }
    })

    # ---- position: saved spot if it's still on a screen, else top-right of the primary screen
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $loc = New-Object System.Drawing.Point(($wa.Right - $width - (Px 24)), ($wa.Top + (Px 24)))
    if ($set -and $null -ne $set.Left -and $null -ne $set.Top) {
        $probe = New-Object System.Drawing.Point(([int]$set.Left + (Px 20)), ([int]$set.Top + (Px 10)))
        if ([System.Windows.Forms.Screen]::AllScreens | Where-Object { $_.WorkingArea.Contains($probe) }) {
            $loc = New-Object System.Drawing.Point([int]$set.Left, [int]$set.Top)
        }
    }
    $form.Location = $loc

    & $loadInfo
    $timer.Start()
    Write-Log 'Info window opened'
    [System.Windows.Forms.Application]::Run($form)
    $timer.Stop(); $timer.Dispose()
    Write-Log 'Info window closed'
}

if ($WindowHost) {
    Start-InfoWindow
    return
}

# ---------------------------------------------------------------- main
try {
    $apod  = $null
    $alert = $null
    $script:PageHasVideo = $false
    $script:PageText     = $null

    try   { $apod = Get-ApodFromPage }
    catch {
        Write-Log "Page scrape failed: $($_.Exception.Message)"
        $alert = "Couldn't read the APOD page:`n$($_.Exception.Message)"
    }

    $videoNotice = $null
    if (-not $apod -and -not $alert -and $script:PageHasVideo) {
        # Today's APOD is a video: walk back through the archive to the newest photo.
        $video = $script:PageText
        $videoDate  = if ($video -and $video.Date) { $video.Date } else { Get-Date -Format 'yyyy-MM-dd' }
        $videoTitle = if ($video -and $video.Title) { " ('$($video.Title)')" } else { '' }
        Write-Log "Today's APOD ($videoDate) is a video; looking for the most recent photo"
        try   { $apod = Get-LatestApodPhoto -Before $videoDate }
        catch { Write-Log "Archive failed: $($_.Exception.Message)" }

        if ($apod) {
            $shown = Format-ApodDate $apod.Date
            $videoNotice = [pscustomobject]@{
                Popup = "Today's Astronomy Picture of the Day ($(Format-ApodDate $videoDate))$videoTitle is a video.`n`n" +
                        "Your wallpaper and the info window show the most recent picture instead, from ${shown}:`n$($apod.Title)"
                Note  = "Today's APOD ($(Format-ApodDate $videoDate)) is a video. Showing the picture from $shown. Watch the video"
                Url   = $PageUrl
                Key   = "video:$videoDate"
            }
        } else {
            if ($video) {
                $video.Date = $videoDate
                try   { Save-ApodInfo $video -IsVideo }
                catch { Write-Log "Could not write today.json: $($_.Exception.Message)" }
            }
            Show-Alert -Info "Today's Astronomy Picture of the Day is a video, and no picture was found in the last $MaxDaysBack days of the archive, so your current desktop wallpaper will stay the same."
            exit 0
        }
    }
    if (-not $apod -and -not $alert) {
        $alert = "Today's APOD page has no image where the script expects one.`nNASA may have changed the page layout again."
    }

    if (-not $apod) {
        Write-Log 'Falling back to RSS feed'
        try   { $apod = Get-ApodFromRss }
        catch { Write-Log "RSS failed: $($_.Exception.Message)" }
    }
    if (-not $apod) {
        Show-Alert "$alert`n`nThe RSS fallback had nothing either, so the wallpaper was not changed."
        exit 1
    }

    $file = Save-ApodImage $apod

    "$($apod.Title)`r`n$($apod.Date)`r`n$($apod.Article)`r`n`r`n$($apod.Explanation)" |
        Set-Content -Path (Join-Path $Dir 'today.txt') -Encoding UTF8

    Set-Wallpaper -Path $file -Style $Style
    try {
        if ($videoNotice) { Save-ApodInfo $apod -Note $videoNotice.Note -NoteUrl $videoNotice.Url }
        else              { Save-ApodInfo $apod }
    } catch { Write-Log "Could not write today.json: $($_.Exception.Message)" }
    Write-Log "Set wallpaper: $($apod.Date) '$($apod.Title)' via $($apod.Source)"
    if ($videoNotice) { Show-Alert -Info $videoNotice.Popup -Key $videoNotice.Key }
    if ($alert) {
        Show-Alert "$alert`n`nUsed the RSS feed instead ($($apod.Date): $($apod.Title)), which may be a few days old."
    }

    Get-ChildItem -Path $Dir -Filter 'apod-*' |
        Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$KeepDays) -and $_.FullName -ne $file } |
        Remove-Item -Force
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    Show-Alert "APOD Wallpaper failed:`n$($_.Exception.Message)"
    exit 1
}
