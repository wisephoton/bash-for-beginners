#!/bin/bash
# Sync video files from OneDrive and Dropbox into the unified catalog.
# Auto-adds newly discovered files; marks removed files as 'missing'.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/auth.sh"
source "$SCRIPT_DIR/lib/catalog.sh"
source "$SCRIPT_DIR/lib/onedrive.sh"
source "$SCRIPT_DIR/lib/dropbox.sh"

GREEN='\033[0;32m'; YELLOW='\033[1;33m'; CYAN='\033[0;36m'; RESET='\033[0m'

_ok()   { echo -e "${GREEN}✓${RESET} $1"; }
_info() { echo -e "${CYAN}→${RESET} $1"; }
_warn() { echo -e "${YELLOW}!${RESET} $1"; }

added=0
marked_missing=0

# ── OneDrive sync ─────────────────────────────────────────────────────────────
if platform_configured "onedrive"; then
    _info "Scanning OneDrive for video files…"
    videos=$(onedrive_list_videos) || { _warn "OneDrive scan failed, skipping."; videos="[]"; }

    count=$(echo "$videos" | jq 'length')
    _info "Found $count video files in OneDrive"

    while IFS= read -r item; do
        item_id=$(echo "$item" | jq -r '.item_id')
        file_path=$(echo "$item" | jq -r '.file_path')
        title=$(echo "$item" | jq -r '.title')

        if ! catalog_exists "file_path" "$file_path"; then
            new_id=$(catalog_add "$title" "0" "onedrive" "auto" "$file_path" "null" "")
            # Store item_id for later stream URL lookup
            catalog_patch "$new_id" "{\"item_id\":\"${item_id}\"}"
            (( added++ ))
        fi
    done < <(echo "$videos" | jq -c '.[]')

    # Mark files that have been removed from OneDrive
    known_paths=$(echo "$videos" | jq -r '.[].file_path')
    while IFS= read -r entry; do
        entry_path=$(echo "$entry" | jq -r '.file_path')
        entry_id=$(echo "$entry" | jq -r '.id')
        if ! echo "$known_paths" | grep -qF "$entry_path"; then
            catalog_patch "$entry_id" '{"status":"missing"}'
            _warn "Marked missing: $entry_path"
            (( marked_missing++ ))
        fi
    done < <(jq -c '.[] | select(.platform == "onedrive" and .source == "auto")' \
                  "$CATALOG_FILE" 2>/dev/null || true)
else
    _warn "OneDrive not configured. Run setup.sh to connect it."
fi

# ── Dropbox sync ──────────────────────────────────────────────────────────────
if platform_configured "dropbox"; then
    _info "Scanning Dropbox for video files…"
    videos=$(dropbox_list_videos) || { _warn "Dropbox scan failed, skipping."; videos="[]"; }

    count=$(echo "$videos" | jq 'length')
    _info "Found $count video files in Dropbox"

    while IFS= read -r item; do
        file_path=$(echo "$item" | jq -r '.file_path')
        title=$(echo "$item" | jq -r '.title')

        if ! catalog_exists "file_path" "$file_path"; then
            catalog_add "$title" "0" "dropbox" "auto" "$file_path" "null" "" > /dev/null
            (( added++ ))
        fi
    done < <(echo "$videos" | jq -c '.[]')

    # Mark missing files
    known_paths=$(echo "$videos" | jq -r '.[].file_path')
    while IFS= read -r entry; do
        entry_path=$(echo "$entry" | jq -r '.file_path')
        entry_id=$(echo "$entry" | jq -r '.id')
        if ! echo "$known_paths" | grep -qF "$entry_path"; then
            catalog_patch "$entry_id" '{"status":"missing"}'
            _warn "Marked missing: $entry_path"
            (( marked_missing++ ))
        fi
    done < <(jq -c '.[] | select(.platform == "dropbox" and .source == "auto")' \
                  "$CATALOG_FILE" 2>/dev/null || true)
else
    _warn "Dropbox not configured. Run setup.sh to connect it."
fi

# Re-sort catalog
_info "Sorting catalog alphabetically…"
jq 'sort_by(.title | ascii_downcase)' "$CATALOG_FILE" > "${CATALOG_FILE}.tmp" \
    && mv "${CATALOG_FILE}.tmp" "$CATALOG_FILE"

_ok "Sync complete — added: $added, marked missing: $marked_missing"
