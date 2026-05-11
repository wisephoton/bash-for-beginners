#!/bin/bash
# CGI: GET /cgi-bin/stream.sh?id=<catalog_id>
# Returns a JSON object with a streaming URL for the movie

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/lib/catalog.sh"
source "$SCRIPT_DIR/lib/auth.sh"
source "$SCRIPT_DIR/lib/onedrive.sh"
source "$SCRIPT_DIR/lib/dropbox.sh"

_json_response() {
    printf 'Content-Type: application/json\r\n'
    printf 'Access-Control-Allow-Origin: *\r\n'
    printf '\r\n'
    printf '%s\n' "$1"
}

_error() {
    _json_response "{\"error\":\"$1\"}"
    exit 0
}

# Parse id from QUERY_STRING (e.g. id=abc123)
# Sanitise: allow only alphanumeric and hyphens
raw_id=$(printf '%s' "${QUERY_STRING:-}" | grep -oP '(?<=id=)[A-Za-z0-9\-]+')
[[ -z "$raw_id" ]] && _error "Missing id parameter"

entry=$(catalog_get "$raw_id")
[[ -z "$entry" ]] && _error "Movie not found"

platform=$(echo "$entry" | jq -r '.platform')
file_path=$(echo "$entry" | jq -r '.file_path // empty')
external_url=$(echo "$entry" | jq -r '.external_url // empty')

case "$platform" in
    onedrive)
        if [[ -z "$file_path" ]]; then
            _error "No file path for this OneDrive entry"
        fi
        item_id=$(echo "$entry" | jq -r '.item_id // empty')
        if [[ -z "$item_id" ]]; then
            _error "No item_id stored — re-run sync to fix"
        fi
        url=$(onedrive_stream_url "$item_id") || _error "Failed to get OneDrive stream URL"
        _json_response "{\"url\":$(printf '%s' "$url" | jq -Rs '.'),\"external\":false}"
        ;;
    dropbox)
        if [[ -z "$file_path" ]]; then
            _error "No file path for this Dropbox entry"
        fi
        url=$(dropbox_stream_url "$file_path") || _error "Failed to get Dropbox stream URL"
        _json_response "{\"url\":$(printf '%s' "$url" | jq -Rs '.'),\"external\":false}"
        ;;
    netflix|amazon|google)
        if [[ -n "$external_url" ]]; then
            _json_response "{\"url\":$(printf '%s' "$external_url" | jq -Rs '.'),\"external\":true}"
        else
            _error "No external URL configured for this title"
        fi
        ;;
    *)
        _error "Unknown platform: ${platform}"
        ;;
esac
