# 🌐 BrowserParser

> **Post-Exploitation Browser Forensics Tool**  
> Extract, parse, and read browser history & bookmarks from Chrome, Chromium, and Firefox — on **Windows**, **Linux**, and **macOS**.

🤖 *This tool was developed with the assistance of AI (Google Antigravity).*

---

## 📌 What Is This?

**BrowserParser** is a lightweight, dependency-aware post-exploitation enumeration tool designed for penetration testers and red teamers. After gaining access to a target machine, it quickly extracts browser history and bookmarks from all local user accounts without requiring any pre-installed tooling on the target.

It ships as **two standalone scripts** — no installation, no dependencies required on the target:

| Script | Platform |
|---|---|
| `BrowserParser.sh` | Linux / macOS |
| `BrowserParser.ps1` | Windows |

The tool is **smart about its environment**: if parsing tools (`sqlite3`, `python3`) are available, it parses and prints results directly to the terminal. If they are **not** available (common on stripped-down targets), it silently copies the raw database files into a portable `./BrowserParser/` folder that you can exfiltrate and parse later on your own machine.

---

## ✨ Features

### 🔍 Browser Support
- **Google Chrome** — History (SQLite) & Bookmarks (JSON)
- **Chromium** — History (SQLite) & Bookmarks (JSON)
- **Mozilla Firefox** — History & Bookmarks via `places.sqlite`

### 🖥️ Platform Coverage
- **Linux** — Scans `/home/<user>/` for all local accounts
- **macOS** — Scans `/Users/<user>/` for all local accounts
- **Windows** — Scans `C:\Users\<user>\` for all local accounts, supports multi-profile Chrome/Chromium (`Default`, `Profile 1`, etc.)

### ⚙️ Three Operation Modes

| Mode | Flag | Description |
|---|---|---|
| **Live Mode** | *(no flag)* | Extracts directly from the current machine's browser profiles |
| **Input Mode** | `--input <path>` | Parses a pre-collected folder you specify (Linux/macOS only) |
| **From-DB Mode** | `--from-db [path]` | Parses a `BrowserParser/` folder downloaded from a target |

### 🧠 Adaptive Output (No Tools? No Problem)

| Tools Available | Behavior |
|---|---|
| `sqlite3` + `python3` present | Parses and **prints results to terminal** in a formatted table |
| Tools **not** present | Copies raw DB files to `./BrowserParser/` for offline analysis |

### 🔒 Safe & Non-Destructive
- Works on **temporary copies** of live databases (avoids locking issues with running browsers)
- Skips system/default accounts (`Public`, `Default`, `Shared`, `lost+found`)
- Gracefully handles permission errors — failed files are skipped, not crashed on

### 📋 What Data Is Extracted

#### History
| Field | Description |
|---|---|
| Date / Time | Last visit timestamp (converted to local time) |
| Visit Count | Total number of times the URL was visited |
| URL | Full page URL (truncated at 45 chars in terminal view) |
| Title | Page title at time of last visit |

> Up to **200 most recent** history entries are shown per profile.

#### Bookmarks
| Field | Description |
|---|---|
| Name | Bookmark name, prefixed with its folder path (e.g., `[Work/Tools] Burp Suite`) |
| URL | Full bookmark URL |

> Chrome bookmarks are parsed natively as JSON (no `sqlite3` needed for bookmarks on Windows).

---

## 🚀 How To Use

### Prerequisites

**On the target machine** — nothing required. The script handles both scenarios.  
**On your analysis machine** (for offline `--from-db` parsing):
- `sqlite3`
- `python3` (Linux/macOS) — built into most distros

---

### Linux / macOS — `BrowserParser.sh`

#### Make it executable
```bash
chmod +x BrowserParser.sh
```

#### Live Mode — parse the current machine directly
```bash
./BrowserParser.sh
```

#### Input Mode — parse a specific pre-collected folder
```bash
./BrowserParser.sh --input /path/to/collected/BrowserParser
```

#### From-DB Mode — parse the `./BrowserParser/` folder in the current directory
```bash
./BrowserParser.sh --from-db

# Or specify a custom path:
./BrowserParser.sh --from-db ~/Downloads/BrowserParser
./BrowserParser.sh --from-db /Volumes/USB/BrowserParser
```

#### Help
```bash
./BrowserParser.sh --help
```

---

### Windows — `BrowserParser.ps1`

> **Note:** You may need to allow unsigned scripts:  
> `Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass`

#### Live Mode — parse the current machine directly
```powershell
.\BrowserParser.ps1
```

#### From-DB Mode — parse a downloaded BrowserParser folder
```powershell
.\BrowserParser.ps1 --from-db

# Or specify a custom path:
.\BrowserParser.ps1 --from-db C:\Users\User\Downloads\BrowserParser
.\BrowserParser.ps1 --from-db D:\USB\BrowserParser
```

#### Help
```powershell
.\BrowserParser.ps1 --help
```

---

### Typical Post-Exploitation Workflow

```
[Target Machine — No tools available]
1. Upload BrowserParser.sh (or .ps1) to target
2. Run it — raw DB files are saved to ./BrowserParser/
3. Exfiltrate the ./BrowserParser/ folder

[Your Attack Machine — tools available]
4. Run: ./BrowserParser.sh --from-db /path/to/downloaded/BrowserParser
5. Results are parsed and printed to your terminal
```

---

### Expected Folder Structure (for `--input` / `--from-db`)

```
BrowserParser/
├── alice/
│   ├── Chrome/
│   │   ├── History
│   │   └── Bookmarks
│   └── Firefox/
│       └── abc123.default/
│           └── places.sqlite
└── bob/
    └── Chromium/
        ├── History
        └── Bookmarks
```

On Windows, Chrome/Chromium support multiple profiles:
```
BrowserParser/
└── alice/
    └── Chrome/
        ├── Default/
        │   ├── History
        │   └── Bookmarks
        └── Profile 1/
            ├── History
            └── Bookmarks
```

---

### Example Terminal Output

```
========================================================
  BrowserParser
========================================================
  Mode    : Live Extraction
  sqlite3 : Available ✓
  python3 : Available ✓
  Output  : Terminal (human-readable)
========================================================

┌─────────────────────────────────────────────────────────────────────────────┐
│  alice  ›  Chrome  ›  History                                               │
└─────────────────────────────────────────────────────────────────────────────┘
  Date / Time             Visits  URL                                            Title
────────────────────────────────────────────────────────────────────────────────
  2026-06-17 12:34:01     42      https://github.com/                            GitHub
  2026-06-17 11:20:55     5       https://mail.google.com/mail/u/0/             Gmail
  ...
```

---

## 🗂️ Script Breakdown

### `BrowserParser.sh` (Linux / macOS)

| Section | What It Does |
|---|---|
| Argument Parsing | Handles `--input`, `--from-db`, `--help` flags |
| Tool Detection | Checks for `sqlite3` and `python3`/`python` |
| `print_chrome_history()` | Queries `urls` table from Chrome's `History` SQLite DB using Windows FILETIME conversion |
| `print_chrome_bookmarks()` | Runs embedded Python to recursively walk Chrome's JSON bookmark tree |
| `print_firefox_history()` | Queries `moz_historyvisits JOIN moz_places` from Firefox's `places.sqlite` |
| `print_firefox_bookmarks()` | Queries `moz_bookmarks JOIN moz_places` from Firefox's `places.sqlite` |
| `process_browser_folder()` | Routes a browser folder to print or fallback-copy mode |
| Custom/From-DB Mode | Walks a pre-collected `username/browser/` directory tree |
| Live Mode | Scans `/Users` (macOS) or `/home` (Linux), iterates all user accounts |
| `backup_file()` | Safely copies raw DB files to `./BrowserParser/` when tools are absent |

### `BrowserParser.ps1` (Windows)

| Section | What It Does |
|---|---|
| Argument Parsing | Handles `--from-db`, `--help` flags |
| Tool Detection | Checks for `sqlite3` in PATH |
| `Print-ChromeHistory` | Queries Chrome's `History` DB via `sqlite3` external binary |
| `Get-ChromeBookmarksRecursive` | Native PowerShell recursive JSON walker for Chrome bookmarks |
| `Print-ChromeBookmarks` | Parses Chrome `Bookmarks` JSON using `ConvertFrom-Json` — **no sqlite3 needed** |
| `Print-FirefoxHistory` | Queries Firefox `places.sqlite` via `sqlite3` |
| `Print-FirefoxBookmarks` | Queries Firefox `moz_bookmarks` via `sqlite3` |
| `Process-BrowserFolder` | Handles multi-profile Chrome/Chromium, routes to print or copy mode |
| From-DB Mode | Walks a pre-collected `username/browser/` directory tree |
| Live Mode | Scans `C:\Users`, skips `Public`/`Default`/`All Users` accounts |

---

## 📁 Output Files (Fallback Mode)

When `sqlite3` / `python3` are not available on the target, raw files are saved:

```
./BrowserParser/
└── <username>/
    ├── Chrome/
    │   ├── History        ← SQLite database
    │   └── Bookmarks      ← JSON file
    ├── Chromium/
    │   ├── History
    │   └── Bookmarks
    └── Firefox/
        └── <profile>/
            └── places.sqlite
```

Transfer this directory to your machine and run:
```bash
./BrowserParser.sh --from-db ./BrowserParser
```

---

## 🤝 Contributing

Contributions are welcome! Here's how to get involved:

### Ideas for Contributions
- 🦁 **Add browser support** — Brave, Edge, Opera, Vivaldi, Tor Browser
- 🔑 **Saved Passwords / Login Data** — Chrome stores credentials in `Login Data` (SQLite)
- 🍪 **Cookie extraction** — Chrome's `Cookies` SQLite database
- 📤 **Output formats** — Add CSV, JSON, or HTML report export
- 🔍 **Download history** — Chrome's `History` DB also contains a `downloads` table
- 🗓️ **Date filtering** — Add `--since` / `--after` flags to filter results by date range
- 🐧 **Snap/Flatpak paths** — Add support for browsers installed via Snap or Flatpak on Linux
- 🧪 **Tests** — Add sample database fixtures and automated tests

### How to Contribute

1. Fork the repository
2. Create a feature branch
   ```bash
   git checkout -b feature/add-brave-support
   ```
3. Make your changes
4. Test on both Linux and Windows if applicable
5. Submit a Pull Request with a clear description of what was changed and why

### Reporting Issues

If you find a bug or have a feature request, please open an issue and include:
- OS and version
- Browser version tested against
- The command you ran
- Any error output

---

## ⚠️ Disclaimer

This tool is intended for **authorized penetration testing, red team engagements, and forensic analysis only**. Do not use this tool against systems you do not own or have explicit written permission to test. The authors are not responsible for any misuse.

---

## 📄 License

This project is provided as-is for educational and authorized security testing purposes.
