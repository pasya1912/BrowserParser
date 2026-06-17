#!/bin/bash

# =============================================================================
#  BrowserParser.sh
#  Extracts and parses browser history & bookmarks from:
#    - Live system (default mode)   : scans /Users or /home
#    - Custom folder (--input mode) : parse a specific pre-collected folder
#    - Downloaded folder (--from-db): auto-read ./BrowserParser/ in current dir
#
#  If sqlite3 + python3 are present  -> parse & print results to terminal
#  If NOT present                    -> copy raw DB files to ./BrowserParser/
#
#  Usage:
#    ./BrowserParser.sh                        # Live extraction from this machine
#    ./BrowserParser.sh --input /path/to/dir  # Parse a specific folder
#    ./BrowserParser.sh --from-db             # Parse ./BrowserParser/ (downloaded)
# =============================================================================

# --- Argument Parsing ---
INPUT_DIR=""
CUSTOM_MODE=false
FROM_DB=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --input|-i)
            INPUT_DIR="$2"
            CUSTOM_MODE=true
            shift 2
            ;;
        --from-db)
            FROM_DB=true
            CUSTOM_MODE=true
            # Optional path: --from-db /some/path  OR  --from-db (defaults to ./BrowserParser/)
            if [[ -n "$2" && "$2" != --* ]]; then
                INPUT_DIR="$2"
                shift 2
            else
                INPUT_DIR="$(pwd)/BrowserParser"
                shift
            fi
            ;;
        --help|-h)
            echo "Usage: $0 [OPTIONS]"
            echo ""
            echo "  (no flags)          Live mode: extract browser data from this machine"
            echo "  --input <path>      Parse a specific pre-collected BrowserParser folder"
            echo "  --from-db [path]    Parse a downloaded BrowserParser folder"
            echo "                        <path>  optional path to the folder"
            echo "                        (omit path to use ./BrowserParser/ in current directory)"
            echo "                      Examples:"
            echo "                        $0 --from-db"
            echo "                        $0 --from-db ~/Downloads/BrowserParser"
            echo "                        $0 --from-db /Volumes/USB/BrowserParser"
            echo ""
            echo "Expected folder structure for --input / --from-db:"
            echo "  <path>/"
            echo "  ├── username1/"
            echo "  │   ├── Chrome/"
            echo "  │   │   ├── History"
            echo "  │   │   └── Bookmarks"
            echo "  │   └── Firefox/"
            echo "  │       └── <profile>/"
            echo "  │           └── places.sqlite"
            echo "  └── username2/"
            echo "      └── Chromium/"
            echo "          ├── History"
            echo "          └── Bookmarks"
            echo ""
            echo "  If sqlite3 and python3 are available, results are printed to terminal."
            echo "  Otherwise, raw DB files are saved to ./BrowserParser/"
            exit 0
            ;;
        *)
            echo "[ERROR] Unknown argument: $1"
            echo "Run '$0 --help' for usage."
            exit 1
            ;;
    esac
done

OS="$(uname)"

# =============================================================================
#  Detect available parsing tools
# =============================================================================
HAS_SQLITE=false
HAS_PYTHON=false
PYTHON_CMD=""

if command -v sqlite3 &>/dev/null; then
    HAS_SQLITE=true
fi

if command -v python3 &>/dev/null; then
    HAS_PYTHON=true
    PYTHON_CMD="python3"
elif command -v python &>/dev/null; then
    HAS_PYTHON=true
    PYTHON_CMD="python"
fi

# =============================================================================
#  Header
# =============================================================================
echo "========================================================"
echo "  BrowserParser"
echo "========================================================"
if $FROM_DB; then
    echo "  Mode    : --from-db"
    echo "  Input   : $INPUT_DIR"
elif $CUSTOM_MODE; then
    echo "  Mode    : --input"
    echo "  Input   : $INPUT_DIR"
else
    echo "  Mode    : Live Extraction"
fi
echo "  sqlite3 : $($HAS_SQLITE && echo 'Available ✓' || echo 'Not found  ✗')"
echo "  python3 : $($HAS_PYTHON && echo 'Available ✓' || echo 'Not found  ✗')"

if $HAS_SQLITE && $HAS_PYTHON; then
    echo "  Output  : Terminal (human-readable)"
else
    echo "  Output  : Raw files saved to ./BrowserParser/"
fi
echo "========================================================"

# =============================================================================
#  PRINT HELPERS  — print a separator / section header to stdout
# =============================================================================
print_section() {
    echo ""
    echo "┌─────────────────────────────────────────────────────────────────────────────┐"
    printf  "│  %-75s│\n" "$1"
    echo "└─────────────────────────────────────────────────────────────────────────────┘"
}

print_divider() {
    echo "────────────────────────────────────────────────────────────────────────────────"
}

# =============================================================================
#  PARSE & PRINT: Chrome / Chromium History
# =============================================================================
print_chrome_history() {
    local db="$1"
    local label="$2"    # e.g. "techmac079 › Chrome › History"

    $HAS_SQLITE || return

    print_section "$label"
    printf "  %-22s  %-6s  %-45s  %s\n" "Date / Time" "Visits" "URL" "Title"
    print_divider

    # Work on a temp copy — Chrome locks the live DB
    local tmp_db
    tmp_db="$(mktemp /tmp/bp_chrome_XXXXXX.db)"
    cp "$db" "$tmp_db" 2>/dev/null

    sqlite3 "$tmp_db" \
        "SELECT
            datetime(last_visit_time/1000000-11644473600,'unixepoch','localtime'),
            visit_count,
            url,
            COALESCE(title,'(no title)')
         FROM urls
         ORDER BY last_visit_time DESC
         LIMIT 200;" \
        2>/dev/null \
    | while IFS='|' read -r dt visits url title; do
          printf "  %-22s  %-6s  %-45s  %s\n" \
              "$dt" "$visits" "${url:0:45}" "${title:0:60}"
      done

    rm -f "$tmp_db"
}

# =============================================================================
#  PARSE & PRINT: Chrome / Chromium Bookmarks
# =============================================================================
print_chrome_bookmarks() {
    local bm_file="$1"
    local label="$2"

    $HAS_PYTHON || return

    print_section "$label"
    printf "  %-50s  %s\n" "Name" "URL"
    print_divider

    "$PYTHON_CMD" - "$bm_file" <<'PYEOF'
import sys, json

def extract(node, results, folder=""):
    if node.get("type") == "url":
        results.append((folder, node.get("name",""), node.get("url","")))
    name = node.get("name","")
    for child in node.get("children", []):
        extract(child, results, folder + "/" + name if name else folder)

src = sys.argv[1]
try:
    with open(src, "r", encoding="utf-8", errors="replace") as f:
        data = json.load(f)
    results = []
    for root in data.get("roots", {}).values():
        extract(root, results)
    if not results:
        print("  (no bookmarks found)")
    for folder, name, url in results:
        label = (("[" + folder.strip("/") + "] " if folder.strip("/") else "") + name)[:50]
        print(f"  {label:<50}  {url}")
    print(f"\n  Total: {len(results)} bookmark(s)")
except Exception as e:
    print(f"  [WARN] Could not parse bookmarks: {e}")
PYEOF
}

# =============================================================================
#  PARSE & PRINT: Firefox places.sqlite
# =============================================================================
print_firefox_history() {
    local db="$1"
    local label="$2"

    $HAS_SQLITE || return

    print_section "$label"
    printf "  %-22s  %-6s  %-45s  %s\n" "Date / Time" "Visits" "URL" "Title"
    print_divider

    local tmp_db
    tmp_db="$(mktemp /tmp/bp_ff_XXXXXX.db)"
    cp "$db" "$tmp_db" 2>/dev/null

    sqlite3 "$tmp_db" \
        "SELECT
            datetime(h.visit_date/1000000,'unixepoch','localtime'),
            p.visit_count,
            p.url,
            COALESCE(p.title,'(no title)')
         FROM moz_historyvisits h
         JOIN moz_places p ON h.place_id = p.id
         ORDER BY h.visit_date DESC
         LIMIT 200;" \
        2>/dev/null \
    | while IFS='|' read -r dt visits url title; do
          printf "  %-22s  %-6s  %-45s  %s\n" \
              "$dt" "$visits" "${url:0:45}" "${title:0:60}"
      done

    rm -f "$tmp_db"
}

# =============================================================================
#  PARSE & PRINT: Firefox Bookmarks
# =============================================================================
print_firefox_bookmarks() {
    local db="$1"
    local label="$2"

    $HAS_SQLITE || return

    print_section "$label"
    printf "  %-50s  %s\n" "Name" "URL"
    print_divider

    local tmp_db
    tmp_db="$(mktemp /tmp/bp_ff_bm_XXXXXX.db)"
    cp "$db" "$tmp_db" 2>/dev/null

    sqlite3 "$tmp_db" \
        "SELECT COALESCE(b.title, p.title, '(no title)'), p.url
         FROM moz_bookmarks b
         JOIN moz_places p ON b.fk = p.id
         WHERE b.type = 1
         ORDER BY b.dateAdded DESC;" \
        2>/dev/null \
    | while IFS='|' read -r title url; do
          printf "  %-50s  %s\n" "${title:0:50}" "$url"
      done

    rm -f "$tmp_db"
}


# =============================================================================
#  process_browser_folder
#    If sqlite3+python3 exist  -> print parsed data to terminal
#    Otherwise                 -> copy raw files to $fallback_dir
# =============================================================================
process_browser_folder() {
    local username="$1"
    local browser="$2"
    local browser_dir="$3"
    local fallback_dir="$4"   # only used when tools are missing

    [ -d "$browser_dir" ] || return

    if $HAS_SQLITE && $HAS_PYTHON; then
        # ---- PRINT MODE ----
        case "$browser" in
            Chrome|Chromium)
                local history_db="$browser_dir/History"
                local bookmarks_file="$browser_dir/Bookmarks"

                if [ -f "$history_db" ]; then
                    print_chrome_history "$history_db" \
                        "$username  ›  $browser  ›  History"
                fi
                if [ -f "$bookmarks_file" ]; then
                    print_chrome_bookmarks "$bookmarks_file" \
                        "$username  ›  $browser  ›  Bookmarks"
                fi
                ;;

            Firefox)
                for profile_dir in "$browser_dir"/*/; do
                    [ -d "$profile_dir" ] || continue
                    local profile_name
                    profile_name=$(basename "$profile_dir")
                    local places_db="$profile_dir/places.sqlite"
                    if [ -f "$places_db" ]; then
                        print_firefox_history "$places_db" \
                            "$username  ›  Firefox  ›  $profile_name  ›  History"
                        print_firefox_bookmarks "$places_db" \
                            "$username  ›  Firefox  ›  $profile_name  ›  Bookmarks"
                    fi
                done
                ;;
        esac

    else
        # ---- FALLBACK: save raw files ----
        mkdir -p "$fallback_dir"
        case "$browser" in
            Chrome|Chromium)
                [ -f "$browser_dir/History"   ] && cp "$browser_dir/History"   "$fallback_dir/History"
                [ -f "$browser_dir/Bookmarks" ] && cp "$browser_dir/Bookmarks" "$fallback_dir/Bookmarks"
                ;;
            Firefox)
                for profile_dir in "$browser_dir"/*/; do
                    [ -d "$profile_dir" ] || continue
                    local profile_name
                    profile_name=$(basename "$profile_dir")
                    local places_db="$profile_dir/places.sqlite"
                    if [ -f "$places_db" ]; then
                        mkdir -p "$fallback_dir/$profile_name"
                        cp "$places_db" "$fallback_dir/$profile_name/places.sqlite"
                    fi
                done
                ;;
        esac
        echo "  [SAVED] $username/$browser raw files -> $fallback_dir"
    fi
}

# =============================================================================
#  CUSTOM FOLDER MODE  --  parse a pre-collected BrowserParser folder
# =============================================================================
if $CUSTOM_MODE; then

    if [ ! -d "$INPUT_DIR" ]; then
        echo "[ERROR] Input directory not found: $INPUT_DIR"
        exit 1
    fi

    echo ""
    echo "Scanning: $INPUT_DIR"
    echo "--------------------------------------------------------"

    found_users=0
    for user_path in "$INPUT_DIR"/*/; do
        [ -d "$user_path" ] || continue
        username=$(basename "$user_path")
        found_users=$((found_users + 1))

        for browser in Chrome Chromium Firefox; do
            browser_dir="$user_path/$browser"
            [ -d "$browser_dir" ] || continue
            process_browser_folder \
                "$username" \
                "$browser" \
                "$browser_dir" \
                "$(pwd)/BrowserParser/$username/$browser"
        done
    done

    echo ""
    print_divider
    if [ "$found_users" -eq 0 ]; then
        echo "[WARN] No user folders found in: $INPUT_DIR"
        echo "       Make sure the folder follows the expected structure."
        echo "       Run '$0 --help' to see the expected layout."
    else
        if $HAS_SQLITE && $HAS_PYTHON; then
            echo "Done. All results printed above."
        else
            echo "Done. Raw files saved to: $(pwd)/BrowserParser/"
            echo "Install sqlite3 and python3 to enable terminal output."
        fi
    fi
    exit 0
fi

# =============================================================================
#  LIVE EXTRACTION MODE  --  copy & parse files from the current machine
# =============================================================================
TARGET_DIR="$(pwd)/BrowserParser"

# --- Safe Copy Function (used only when tools are missing) ---
backup_file() {
    local user=$1
    local browser=$2
    local src_path=$3
    local dest_subpath=$4

    if [ ! -f "$src_path" ] || [ ! -r "$src_path" ]; then
        return
    fi

    local dest_path="$TARGET_DIR/$user/$browser/$dest_subpath"
    mkdir -p "$(dirname "$dest_path")"
    cp "$src_path" "$dest_path" 2>/dev/null

    if [ $? -eq 0 ]; then
        echo "[SAVED RAW] $browser/$dest_subpath  →  $TARGET_DIR/$user/$browser/"
    else
        echo "[FAILED] $src_path (Permission denied)"
    fi
}

# --- Determine Base Home Directory ---
if [ "$OS" = "Darwin" ]; then
    BASE_DIR="/Users"
elif [ "$OS" = "Linux" ]; then
    BASE_DIR="/home"
else
    echo "Unsupported OS. Please run on macOS or Linux."
    exit 1
fi

echo ""
echo "Scanning users in $BASE_DIR..."
echo "--------------------------------------------------------"

for user_path in "$BASE_DIR"/*; do
    if [ ! -d "$user_path" ] || [ ! -x "$user_path" ]; then continue; fi

    username=$(basename "$user_path")
    if [ "$username" = "Shared" ] || [ "$username" = "lost+found" ]; then continue; fi

    if $HAS_SQLITE && $HAS_PYTHON; then
        # -------------------------------------------------------------
        #  PARSING TOOLS EXIST: Parse directly from system, print to terminal
        # -------------------------------------------------------------
        if [ "$OS" = "Darwin" ]; then
            # Chrome
            ch_hist="$user_path/Library/Application Support/Google/Chrome/Default/History"
            ch_bm="$user_path/Library/Application Support/Google/Chrome/Default/Bookmarks"
            [ -f "$ch_hist" ] && print_chrome_history "$ch_hist" "$username  ›  Chrome  ›  History"
            [ -f "$ch_bm" ]   && print_chrome_bookmarks "$ch_bm" "$username  ›  Chrome  ›  Bookmarks"

            # Chromium
            crm_hist="$user_path/Library/Application Support/Chromium/Default/History"
            crm_bm="$user_path/Library/Application Support/Chromium/Default/Bookmarks"
            [ -f "$crm_hist" ] && print_chrome_history "$crm_hist" "$username  ›  Chromium  ›  History"
            [ -f "$crm_bm" ]   && print_chrome_bookmarks "$crm_bm" "$username  ›  Chromium  ›  Bookmarks"

            # Firefox
            for ff_dir in "$user_path/Library/Application Support/Firefox/Profiles/"*; do
                if [ -d "$ff_dir" ]; then
                    profile_name=$(basename "$ff_dir")
                    places_db="$ff_dir/places.sqlite"
                    if [ -f "$places_db" ]; then
                        print_firefox_history "$places_db" "$username  ›  Firefox  ›  $profile_name  ›  History"
                        print_firefox_bookmarks "$places_db" "$username  ›  Firefox  ›  $profile_name  ›  Bookmarks"
                    fi
                fi
            done

        elif [ "$OS" = "Linux" ]; then
            # Chrome
            ch_hist="$user_path/.config/google-chrome/Default/History"
            ch_bm="$user_path/.config/google-chrome/Default/Bookmarks"
            [ -f "$ch_hist" ] && print_chrome_history "$ch_hist" "$username  ›  Chrome  ›  History"
            [ -f "$ch_bm" ]   && print_chrome_bookmarks "$ch_bm" "$username  ›  Chrome  ›  Bookmarks"

            # Chromium
            crm_hist="$user_path/.config/chromium/Default/History"
            crm_bm="$user_path/.config/chromium/Default/Bookmarks"
            [ -f "$crm_hist" ] && print_chrome_history "$crm_hist" "$username  ›  Chromium  ›  History"
            [ -f "$crm_bm" ]   && print_chrome_bookmarks "$crm_bm" "$username  ›  Chromium  ›  Bookmarks"

            # Firefox
            for ff_dir in "$user_path/.mozilla/firefox/"*; do
                if [ -d "$ff_dir" ]; then
                    profile_name=$(basename "$ff_dir")
                    places_db="$ff_dir/places.sqlite"
                    if [ -f "$places_db" ]; then
                        print_firefox_history "$places_db" "$username  ›  Firefox  ›  $profile_name  ›  History"
                        print_firefox_bookmarks "$places_db" "$username  ›  Firefox  ›  $profile_name  ›  Bookmarks"
                    fi
                fi
            done
        fi
    else
        # -------------------------------------------------------------
        #  TOOLS DO NOT EXIST: Save raw DB files to BrowserParser folder
        # -------------------------------------------------------------
        mkdir -p "$TARGET_DIR"
        if [ "$OS" = "Darwin" ]; then
            backup_file "$username" "Chrome"   "$user_path/Library/Application Support/Google/Chrome/Default/History"    "History"
            backup_file "$username" "Chrome"   "$user_path/Library/Application Support/Google/Chrome/Default/Bookmarks"  "Bookmarks"
            backup_file "$username" "Chromium" "$user_path/Library/Application Support/Chromium/Default/History"         "History"
            backup_file "$username" "Chromium" "$user_path/Library/Application Support/Chromium/Default/Bookmarks"       "Bookmarks"
            for ff_dir in "$user_path/Library/Application Support/Firefox/Profiles/"*; do
                if [ -d "$ff_dir" ]; then
                    profile_name=$(basename "$ff_dir")
                    backup_file "$username" "Firefox" "$ff_dir/places.sqlite" "$profile_name/places.sqlite"
                fi
            done

        elif [ "$OS" = "Linux" ]; then
            backup_file "$username" "Chrome"   "$user_path/.config/google-chrome/Default/History"    "History"
            backup_file "$username" "Chrome"   "$user_path/.config/google-chrome/Default/Bookmarks"  "Bookmarks"
            backup_file "$username" "Chromium" "$user_path/.config/chromium/Default/History"         "History"
            backup_file "$username" "Chromium" "$user_path/.config/chromium/Default/Bookmarks"       "Bookmarks"
            for ff_dir in "$user_path/.mozilla/firefox/"*; do
                if [ -d "$ff_dir" ]; then
                    profile_name=$(basename "$ff_dir")
                    backup_file "$username" "Firefox" "$ff_dir/places.sqlite" "$profile_name/places.sqlite"
                fi
            done
        fi
    fi
done

echo ""
print_divider
if $HAS_SQLITE && $HAS_PYTHON; then
    echo "Done. All results printed above directly from live browser profiles."
    echo "(No raw files saved since parsing was successful.)"
else
    echo "Done. Raw files saved to: $TARGET_DIR"
    echo "Transfer this directory to a machine with 'sqlite3' and 'python3' to parse."
fi