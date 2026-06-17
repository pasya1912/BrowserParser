<#
.SYNOPSIS
    BrowserParser.ps1
    Extracts and parses browser history & bookmarks on Windows.

.DESCRIPTION
    Extracts and parses browser history & bookmarks from Chrome, Chromium, and Firefox.
    Supports:
      - Live system (default mode)   : scans C:\Users
      - Downloaded folder (--from-db): auto-read .\BrowserParser\ in current dir (or a custom path)

    If sqlite3 is present -> parse & print results to terminal.
    Otherwise            -> copy raw DB files to .\BrowserParser\

    Chrome bookmarks are parsed natively using PowerShell's built-in JSON utilities.

.EXAMPLE
    .\BrowserParser.ps1                        # Live extraction from this machine
    .\BrowserParser.ps1 --from-db             # Parse .\BrowserParser\ (downloaded)
    .\BrowserParser.ps1 --from-db D:\Backup   # Parse custom pre-collected directory
#>

# --- Argument Parsing ---
$FROM_DB = $false
$INPUT_DIR = ""

$i = 0
while ($i -lt $args.Count) {
    $arg = $args[$i]
    switch ($arg) {
        { $_ -eq "--from-db" -or $_ -eq "-f" } {
            $FROM_DB = $true
            # Optional path: --from-db <path> or just --from-db (defaults to .\BrowserParser)
            if ($i + 1 -lt $args.Count -and $args[$i+1] -notlike "-*") {
                $INPUT_DIR = $args[$i+1]
                $i++
            } else {
                $INPUT_DIR = Join-Path (Get-Location) "BrowserParser"
            }
        }
        { $_ -eq "--help" -or $_ -eq "-h" } {
            Write-Host "Usage: .\BrowserParser.ps1 [OPTIONS]"
            Write-Host ""
            Write-Host "  (no flags)          Live mode: extract browser data from this machine"
            Write-Host "  --from-db [path]    Parse a downloaded BrowserParser folder"
            Write-Host "                        <path>  optional path to the folder"
            Write-Host "                        (omit path to use .\BrowserParser\ in current directory)"
            Write-Host "                      Examples:"
            Write-Host "                        .\BrowserParser.ps1 --from-db"
            Write-Host "                        .\BrowserParser.ps1 --from-db C:\Users\User\Downloads\BrowserParser"
            Write-Host ""
            Write-Host "Expected folder structure for --from-db:"
            Write-Host "  <path>\"
            Write-Host "  ├── username1\"
            Write-Host "  │   ├── Chrome\"
            Write-Host "  │   │   ├── Default\"
            Write-Host "  │   │   │   ├── History"
            Write-Host "  │   │   │   └── Bookmarks"
            Write-Host "  │   │   └── Profile 1\"
            Write-Host "  │   │       ├── History"
            Write-Host "  │   │       └── Bookmarks"
            Write-Host "  │   └── Firefox\"
            Write-Host "  │       └── <profile>\"
            Write-Host "  │           └── places.sqlite"
            Write-Host ""
            Write-Host "  If sqlite3 is available, results are printed to terminal."
            Write-Host "  Otherwise, raw DB files are saved to .\BrowserParser\"
            exit 0
        }
        default {
            Write-Error "Unknown argument: $arg"
            Write-Host "Run '.\BrowserParser.ps1 --help' for usage."
            exit 1
        }
    }
    $i++
}

# =============================================================================
#  Detect available parsing tools
# =============================================================================
$HAS_SQLITE = $false
if (Get-Command sqlite3 -ErrorAction SilentlyContinue) {
    $HAS_SQLITE = $true
}

# =============================================================================
#  Header
# =============================================================================
Write-Host "========================================================"
Write-Host "  BrowserParser (Windows Version)"
Write-Host "========================================================"
if ($FROM_DB) {
    Write-Host "  Mode    : --from-db"
    Write-Host "  Input   : $INPUT_DIR"
} else {
    Write-Host "  Mode    : Live Extraction"
}
if ($HAS_SQLITE) {
    Write-Host "  sqlite3 : Available ✓"
    Write-Host "  Output  : Terminal (human-readable)"
} else {
    Write-Host "  sqlite3 : Not found  ✗"
    Write-Host "  Output  : Raw files saved to .\BrowserParser\"
}
Write-Host "========================================================"

# =============================================================================
#  PRINT HELPERS — print a separator / section header to stdout
# =============================================================================
function Print-Section ($label) {
    Write-Host ""
    Write-Host "┌─────────────────────────────────────────────────────────────────────────────┐"
    if ($label.Length -gt 75) {
        $label = $label.Substring(0, 72) + "..."
    }
    $formatted = "│  {0,-75}│" -f $label
    Write-Host $formatted
    Write-Host "└─────────────────────────────────────────────────────────────────────────────┘"
}

function Print-Divider {
    Write-Host "────────────────────────────────────────────────────────────────────────────────"
}

# =============================================================================
#  PARSE & PRINT: Chrome / Chromium History
# =============================================================================
function Print-ChromeHistory ($db, $label) {
    if (-not $HAS_SQLITE) { return }

    Print-Section $label
    Write-Host ("  {0,-22}  {1,-6}  {2,-45}  {3}" -f "Date / Time", "Visits", "URL", "Title")
    Print-Divider

    # Work on a temp copy — Chrome locks the live DB
    $tmpDb = [System.IO.Path]::GetTempFileName()
    try {
        Copy-Item -Path $db -Destination $tmpDb -Force -ErrorAction SilentlyContinue
        
        $query = "SELECT datetime(last_visit_time/1000000-11644473600,'unixepoch','localtime'), visit_count, url, COALESCE(title,'(no title)') FROM urls ORDER BY last_visit_time DESC LIMIT 200;"
        
        $output = & sqlite3 -separator "|" $tmpDb $query 2>$null
        
        foreach ($line in $output) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = $line.Split('|', 4)
            if ($parts.Count -lt 4) { continue }
            
            $dt = $parts[0]
            $visits = $parts[1]
            $url = $parts[2]
            $title = $parts[3]

            $truncUrl = if ($url.Length -gt 45) { $url.Substring(0, 45) } else { $url }
            $truncTitle = if ($title.Length -gt 60) { $title.Substring(0, 60) } else { $title }

            Write-Host ("  {0,-22}  {1,-6}  {2,-45}  {3}" -f $dt, $visits, $truncUrl, $truncTitle)
        }
    }
    finally {
        if (Test-Path $tmpDb) {
            Remove-Item $tmpDb -Force -ErrorAction SilentlyContinue
        }
    }
}

# =============================================================================
#  PARSE & PRINT: Chrome / Chromium Bookmarks (Native PowerShell JSON)
# =============================================================================
function Get-ChromeBookmarksRecursive ($node, $folder, $results) {
    if ($node.type -eq "url") {
        $results.Add([PSCustomObject]@{
            Folder = $folder
            Name   = $node.name
            Url    = $node.url
        })
    }
    $name = $node.name
    if ($node.children) {
        $nextFolder = if ($name) { if ($folder) { "$folder/$name" } else { $name } } else { $folder }
        foreach ($child in $node.children) {
            Get-ChromeBookmarksRecursive $child $nextFolder $results
        }
    }
}

function Print-ChromeBookmarks ($bmFile, $label) {
    Print-Section $label
    Write-Host ("  {0,-50}  {1}" -f "Name", "URL")
    Print-Divider

    try {
        $content = Get-Content -Raw -Path $bmFile -Encoding UTF8 -ErrorAction Stop
        $data = $content | ConvertFrom-Json -ErrorAction Stop
        $results = New-Object System.Collections.Generic.List[PSCustomObject]

        if ($data.roots) {
            foreach ($prop in $data.roots.PSObject.Properties) {
                Get-ChromeBookmarksRecursive $prop.Value "" $results
            }
        }

        if ($results.Count -eq 0) {
            Write-Host "  (no bookmarks found)"
        } else {
            foreach ($bm in $results) {
                $folderPath = $bm.Folder.Trim("/")
                $prefix = if ($folderPath) { "[$folderPath] " } else { "" }
                $fullName = $prefix + $bm.Name
                $truncName = if ($fullName.Length -gt 50) { $fullName.Substring(0, 50) } else { $fullName }
                Write-Host ("  {0,-50}  {1}" -f $truncName, $bm.Url)
            }
            Write-Host ""
            Write-Host ("  Total: {0} bookmark(s)" -f $results.Count)
        }
    }
    catch {
        Write-Host ("  [WARN] Could not parse bookmarks: " + $_.Exception.Message)
    }
}

# =============================================================================
#  PARSE & PRINT: Firefox places.sqlite
# =============================================================================
function Print-FirefoxHistory ($db, $label) {
    if (-not $HAS_SQLITE) { return }

    Print-Section $label
    Write-Host ("  {0,-22}  {1,-6}  {2,-45}  {3}" -f "Date / Time", "Visits", "URL", "Title")
    Print-Divider

    $tmpDb = [System.IO.Path]::GetTempFileName()
    try {
        Copy-Item -Path $db -Destination $tmpDb -Force -ErrorAction SilentlyContinue
        
        $query = "SELECT datetime(h.visit_date/1000000,'unixepoch','localtime'), p.visit_count, p.url, COALESCE(p.title,'(no title)') FROM moz_historyvisits h JOIN moz_places p ON h.place_id = p.id ORDER BY h.visit_date DESC LIMIT 200;"
        
        $output = & sqlite3 -separator "|" $tmpDb $query 2>$null
        
        foreach ($line in $output) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = $line.Split('|', 4)
            if ($parts.Count -lt 4) { continue }
            
            $dt = $parts[0]
            $visits = $parts[1]
            $url = $parts[2]
            $title = $parts[3]

            $truncUrl = if ($url.Length -gt 45) { $url.Substring(0, 45) } else { $url }
            $truncTitle = if ($title.Length -gt 60) { $title.Substring(0, 60) } else { $title }

            Write-Host ("  {0,-22}  {1,-6}  {2,-45}  {3}" -f $dt, $visits, $truncUrl, $truncTitle)
        }
    }
    finally {
        if (Test-Path $tmpDb) {
            Remove-Item $tmpDb -Force -ErrorAction SilentlyContinue
        }
    }
}

# =============================================================================
#  PARSE & PRINT: Firefox Bookmarks
# =============================================================================
function Print-FirefoxBookmarks ($db, $label) {
    if (-not $HAS_SQLITE) { return }

    Print-Section $label
    Write-Host ("  {0,-50}  {1}" -f "Name", "URL")
    Print-Divider

    $tmpDb = [System.IO.Path]::GetTempFileName()
    try {
        Copy-Item -Path $db -Destination $tmpDb -Force -ErrorAction SilentlyContinue
        
        $query = "SELECT COALESCE(b.title, p.title, '(no title)'), p.url FROM moz_bookmarks b JOIN moz_places p ON b.fk = p.id WHERE b.type = 1 ORDER BY b.dateAdded DESC;"
        
        $output = & sqlite3 -separator "|" $tmpDb $query 2>$null
        
        foreach ($line in $output) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            $parts = $line.Split('|', 2)
            if ($parts.Count -lt 2) { continue }
            
            $title = $parts[0]
            $url = $parts[1]

            $truncTitle = if ($title.Length -gt 50) { $title.Substring(0, 50) } else { $title }

            Write-Host ("  {0,-50}  {1}" -f $truncTitle, $url)
        }
    }
    finally {
        if (Test-Path $tmpDb) {
            Remove-Item $tmpDb -Force -ErrorAction SilentlyContinue
        }
    }
}

# =============================================================================
#  process_browser_folder
#    If sqlite3 exists -> print parsed data to terminal
#    Otherwise         -> copy raw files to $fallbackDir
# =============================================================================
function Process-BrowserFolder ($username, $browser, $browserDir, $fallbackDir) {
    if (-not (Test-Path $browserDir)) { return }

    if ($browser -eq "Chrome" -or $browser -eq "Chromium") {
        # Find subdirectories that have History or Bookmarks (profiles like Default, Profile 1, etc.)
        $profiles = Get-ChildItem -Path $browserDir -Directory -ErrorAction SilentlyContinue | Where-Object {
            (Test-Path (Join-Path $_.FullName "History")) -or (Test-Path (Join-Path $_.FullName "Bookmarks"))
        }

        $profileList = New-Object System.Collections.Generic.List[System.IO.DirectoryInfo]
        if ($profiles) {
            foreach ($p in $profiles) { $profileList.Add($p) }
        }

        # Check if browserDir itself contains History or Bookmarks
        if ((Test-Path (Join-Path $browserDir "History")) -or (Test-Path (Join-Path $browserDir "Bookmarks"))) {
            $profileList.Add((Get-Item $browserDir))
        }

        # Deduplicate
        $uniqueProfiles = $profileList | Group-Object FullName | ForEach-Object { $_.Group[0] }

        foreach ($p in $uniqueProfiles) {
            $profileName = $p.Name
            if ($p.FullName -eq $browserDir) {
                $profileName = "Default"
            }

            $historyDb = Join-Path $p.FullName "History"
            $bookmarksFile = Join-Path $p.FullName "Bookmarks"

            if ($HAS_SQLITE) {
                # ---- PRINT MODE ----
                if (Test-Path $historyDb) {
                    Print-ChromeHistory $historyDb "$username  ›  $browser  ›  $profileName  ›  History"
                }
                if (Test-Path $bookmarksFile) {
                    Print-ChromeBookmarks $bookmarksFile "$username  ›  $browser  ›  $profileName  ›  Bookmarks"
                }
            } else {
                # ---- FALLBACK: save raw files ----
                $destDir = Join-Path $fallbackDir $profileName
                New-Item -ItemType Directory -Path $destDir -Force -ErrorAction SilentlyContinue | Out-Null
                
                # Check for history file and copy
                if (Test-Path $historyDb) {
                    Copy-Item -Path $historyDb -Destination (Join-Path $destDir "History") -Force -ErrorAction SilentlyContinue
                }
                # Check for bookmarks file and copy/parse
                # NOTE: Chrome bookmarks are JSON, so we CAN parse them natively even without sqlite3!
                if (Test-Path $bookmarksFile) {
                    # Print the bookmarks using native JSON parsing!
                    Print-ChromeBookmarks $bookmarksFile "$username  ›  $browser  ›  $profileName  ›  Bookmarks"
                    # Still back up the raw file for completeness
                    Copy-Item -Path $bookmarksFile -Destination (Join-Path $destDir "Bookmarks") -Force -ErrorAction SilentlyContinue
                }
                Write-Host "  [SAVED RAW] $username/$browser/$profileName files -> $destDir"
            }
        }
    }
    elseif ($browser -eq "Firefox") {
        # Firefox profiles are subdirectories under the main profile directory
        $profiles = Get-ChildItem -Path $browserDir -Directory -ErrorAction SilentlyContinue
        foreach ($p in $profiles) {
            $profileName = $p.Name
            $placesDb = Join-Path $p.FullName "places.sqlite"
            
            if (Test-Path $placesDb) {
                if ($HAS_SQLITE) {
                    # ---- PRINT MODE ----
                    Print-FirefoxHistory $placesDb "$username  ›  Firefox  ›  $profileName  ›  History"
                    Print-FirefoxBookmarks $placesDb "$username  ›  Firefox  ›  $profileName  ›  Bookmarks"
                } else {
                    # ---- FALLBACK: save raw files ----
                    $destDir = Join-Path $fallbackDir $profileName
                    New-Item -ItemType Directory -Path $destDir -Force -ErrorAction SilentlyContinue | Out-Null
                    Copy-Item -Path $placesDb -Destination (Join-Path $destDir "places.sqlite") -Force -ErrorAction SilentlyContinue
                    Write-Host "  [SAVED RAW] $username/Firefox/$profileName places.sqlite -> $destDir"
                }
            }
        }
    }
}

# =============================================================================
#  FROM-DB MODE -- parse a pre-collected BrowserParser folder
# =============================================================================
if ($FROM_DB) {
    if (-not (Test-Path $INPUT_DIR -PathType Container)) {
        Write-Error "Input directory not found: $INPUT_DIR"
        exit 1
    }

    Write-Host ""
    Write-Host "Scanning pre-collected files in: $INPUT_DIR"
    Write-Host "--------------------------------------------------------"

    $foundUsers = 0
    $userPaths = Get-ChildItem -Path $INPUT_DIR -Directory -ErrorAction SilentlyContinue
    foreach ($userPath in $userPaths) {
        $username = $userPath.Name
        $foundUsers++

        foreach ($browser in @("Chrome", "Chromium", "Firefox")) {
            $browserDir = Join-Path $userPath.FullName $browser
            if (Test-Path $browserDir -PathType Container) {
                $fallbackDest = Join-Path (Get-Location) "BrowserParser\$username\$browser"
                Process-BrowserFolder $username $browser $browserDir $fallbackDest
            }
        }
    }

    Write-Host ""
    Print-Divider
    if ($foundUsers -eq 0) {
        Write-Host "[WARN] No user folders found in: $INPUT_DIR"
        Write-Host "       Make sure the folder follows the expected structure."
        Write-Host "       Run '.\BrowserParser.ps1 --help' to see the expected layout."
    } else {
        if ($HAS_SQLITE) {
            Write-Host "Done. All results printed above."
        } else {
            $destPath = Join-Path (Get-Location) "BrowserParser"
            Write-Host "Done. Raw files saved/updated in: $destPath"
            Write-Host "Install sqlite3 to enable history database terminal output."
        }
    }
    exit 0
}

# =============================================================================
#  LIVE EXTRACTION MODE -- copy & parse files from the current machine
# =============================================================================
$TARGET_DIR = Join-Path (Get-Location) "BrowserParser"
$BASE_DIR = "C:\Users"

Write-Host ""
Write-Host "Scanning users in $BASE_DIR..."
Write-Host "--------------------------------------------------------"

if (Test-Path $BASE_DIR) {
    $userPaths = Get-ChildItem -Path $BASE_DIR -Directory -ErrorAction SilentlyContinue
    foreach ($userPath in $userPaths) {
        $username = $userPath.Name
        # Exclude standard system/default accounts
        if ($username -eq "Public" -or $username -eq "Default" -or $username -eq "Default User" -or $username -eq "All Users") {
            continue
        }

        # Browser data paths under Windows User directories
        $chromeUserData   = Join-Path $userPath.FullName "AppData\Local\Google\Chrome\User Data"
        $chromiumUserData = Join-Path $userPath.FullName "AppData\Local\Chromium\User Data"
        $firefoxProfiles  = Join-Path $userPath.FullName "AppData\Roaming\Mozilla\Firefox\Profiles"

        if (Test-Path $chromeUserData) {
            Process-BrowserFolder $username "Chrome" $chromeUserData (Join-Path $TARGET_DIR "$username\Chrome")
        }
        if (Test-Path $chromiumUserData) {
            Process-BrowserFolder $username "Chromium" $chromiumUserData (Join-Path $TARGET_DIR "$username\Chromium")
        }
        if (Test-Path $firefoxProfiles) {
            Process-BrowserFolder $username "Firefox" $firefoxProfiles (Join-Path $TARGET_DIR "$username\Firefox")
        }
    }
}

Write-Host ""
Print-Divider
if ($HAS_SQLITE) {
    Write-Host "Done. All results printed above directly from live browser profiles."
    Write-Host "(No raw files saved since parsing was successful.)"
} else {
    Write-Host "Done. Raw files saved to: $TARGET_DIR"
    Write-Host "Transfer this directory to a machine with 'sqlite3' to parse."
}
