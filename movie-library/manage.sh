#!/bin/bash
# CLI management tool for the Movie Library catalog
#
# Usage:
#   ./manage.sh add                  Interactive: add a movie
#   ./manage.sh edit <id>            Interactive: edit a movie
#   ./manage.sh delete <id>          Delete a movie by ID
#   ./manage.sh list [platform]      List all (or filtered) movies
#   ./manage.sh import <file.csv>    Bulk import from CSV file
#   ./manage.sh sync                 Trigger cloud sync

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/catalog.sh"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'
BOLD='\033[1m'; RESET='\033[0m'

_ask() { printf "${CYAN}?${RESET} $1 "; }
_ok()  { echo -e "${GREEN}✓${RESET} $1"; }
_err() { echo -e "${YELLOW}✗${RESET} $1"; }

VALID_PLATFORMS="netflix amazon google onedrive dropbox"

_validate_platform() {
    local p="$1"
    for valid in $VALID_PLATFORMS; do
        [[ "$p" == "$valid" ]] && return 0
    done
    return 1
}

cmd="${1:-help}"

case "$cmd" in

# ── add ───────────────────────────────────────────────────────────────────────
add)
    echo -e "${BOLD}Add a movie${RESET} (leave blank to skip optional fields)"
    echo

    _ask "Title: "; read -r title
    [[ -z "$title" ]] && { _err "Title is required."; exit 1; }

    _ask "Year [0 to skip]: "; read -r year
    [[ -z "$year" ]] && year=0

    echo "  Platforms: $VALID_PLATFORMS"
    _ask "Platform: "; read -r platform
    _validate_platform "$platform" || { _err "Invalid platform '$platform'."; exit 1; }

    _ask "Watch URL [optional]: "; read -r url
    _ask "Notes [optional]: "; read -r notes

    id=$(catalog_add "$title" "$year" "$platform" "manual" "null" "${url:-null}" "${notes:-}")
    _ok "Added '$title' (ID: $id)"
    ;;

# ── edit ──────────────────────────────────────────────────────────────────────
edit)
    id="${2:-}"
    [[ -z "$id" ]] && { _err "Usage: $0 edit <id>"; exit 1; }

    entry=$(catalog_get "$id")
    [[ -z "$entry" ]] && { _err "Movie ID '$id' not found."; exit 1; }

    cur_title=$(echo "$entry" | jq -r '.title')
    cur_year=$(echo "$entry" | jq -r '.year')
    cur_platform=$(echo "$entry" | jq -r '.platform')
    cur_url=$(echo "$entry" | jq -r '.external_url // ""')
    cur_notes=$(echo "$entry" | jq -r '.notes // ""')

    echo -e "${BOLD}Editing:${RESET} $cur_title"
    echo "(Press Enter to keep current value)"
    echo

    _ask "Title [$cur_title]: "; read -r new_title
    _ask "Year [$cur_year]: "; read -r new_year
    echo "  Platforms: $VALID_PLATFORMS"
    _ask "Platform [$cur_platform]: "; read -r new_platform
    _ask "Watch URL [$cur_url]: "; read -r new_url
    _ask "Notes [$cur_notes]: "; read -r new_notes

    [[ -z "$new_title" ]]    && new_title="$cur_title"
    [[ -z "$new_year" ]]     && new_year="$cur_year"
    [[ -z "$new_platform" ]] && new_platform="$cur_platform"
    [[ -z "$new_url" ]]      && new_url="$cur_url"
    [[ -z "$new_notes" ]]    && new_notes="$cur_notes"

    _validate_platform "$new_platform" || { _err "Invalid platform '$new_platform'."; exit 1; }

    patch=$(jq -n \
        --arg t "$new_title" \
        --argjson y "${new_year}" \
        --arg p "$new_platform" \
        --arg u "$new_url" \
        --arg n "$new_notes" \
        '{title:$t,year:$y,platform:$p,external_url:$u,notes:$n}')

    catalog_patch "$id" "$patch"
    _ok "Updated '$new_title'"
    ;;

# ── delete ────────────────────────────────────────────────────────────────────
delete)
    id="${2:-}"
    [[ -z "$id" ]] && { _err "Usage: $0 delete <id>"; exit 1; }

    entry=$(catalog_get "$id")
    [[ -z "$entry" ]] && { _err "Movie ID '$id' not found."; exit 1; }

    title=$(echo "$entry" | jq -r '.title')
    printf "Remove '%s'? [y/N]: " "$title"
    read -r confirm
    [[ "${confirm,,}" != "y" ]] && { echo "Aborted."; exit 0; }

    catalog_delete "$id"
    _ok "Deleted '$title'"
    ;;

# ── list ──────────────────────────────────────────────────────────────────────
list)
    filter="${2:-all}"
    total=$(jq 'length' "$CATALOG_FILE" 2>/dev/null || echo 0)

    if [[ "$filter" != "all" ]]; then
        data=$(jq --arg p "$filter" \
            '[.[] | select(.platform == $p)] | sort_by(.title | ascii_downcase)' \
            "$CATALOG_FILE")
    else
        data=$(catalog_list)
    fi

    count=$(echo "$data" | jq 'length')
    echo -e "${BOLD}Library${RESET}: $count movies${filter != 'all' && echo " ($filter)" || true}"
    echo

    echo "$data" | jq -r '.[] | "\(.title) (\(.year)) — \(.platform) [\(.id)]"'
    ;;

# ── import ────────────────────────────────────────────────────────────────────
import)
    csv_file="${2:-}"
    [[ -z "$csv_file" ]] && { _err "Usage: $0 import <file.csv>"; exit 1; }
    [[ ! -f "$csv_file" ]] && { _err "File not found: $csv_file"; exit 1; }

    added=0; skipped=0; errors=0
    first=true

    while IFS=',' read -r title year platform url notes; do
        if $first; then
            first=false
            [[ "${title,,}" == "title" ]] && continue
        fi

        # Trim
        title=$(echo "$title"    | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
        year=$(echo "$year"      | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
        platform=$(echo "$platform" | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
        url=$(echo "$url"        | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
        notes=$(echo "$notes"    | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')

        [[ -z "$title" ]] && continue

        if ! _validate_platform "$platform"; then
            _err "Skipping '$title': invalid platform '$platform'"
            (( errors++ ))
            continue
        fi

        [[ "$year" =~ ^[0-9]+$ ]] || year=0

        exists=$(jq --arg t "$title" --arg p "$platform" \
            '[.[] | select(.title == $t and .platform == $p)] | length' \
            "$CATALOG_FILE" 2>/dev/null || echo 0)

        if (( exists > 0 )); then
            (( skipped++ ))
            continue
        fi

        catalog_add "$title" "$year" "$platform" "manual" "null" "${url:-null}" "${notes:-}" > /dev/null
        (( added++ ))
    done < "$csv_file"

    _ok "Import done — added: $added, skipped (duplicates): $skipped, errors: $errors"
    ;;

# ── sync ──────────────────────────────────────────────────────────────────────
sync)
    bash "$SCRIPT_DIR/sync.sh"
    ;;

# ── help ──────────────────────────────────────────────────────────────────────
*)
    echo -e "${BOLD}Movie Library CLI${RESET}"
    echo
    echo "Commands:"
    echo "  add                 Add a movie interactively"
    echo "  edit <id>           Edit a movie by ID"
    echo "  delete <id>         Delete a movie by ID"
    echo "  list [platform]     List all movies (optionally filter by platform)"
    echo "  import <file.csv>   Bulk import from CSV"
    echo "  sync                Sync OneDrive and Dropbox libraries"
    echo
    echo "Platforms: $VALID_PLATFORMS"
    ;;

esac
