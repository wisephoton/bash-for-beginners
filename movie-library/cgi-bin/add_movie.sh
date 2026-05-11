#!/bin/bash
# CGI: POST /cgi-bin/add_movie.sh
# Body: JSON {title, year, platform, external_url, notes}
# Adds a manual movie entry and returns the new catalog entry as JSON

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/lib/catalog.sh"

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

[[ "$REQUEST_METHOD" != "POST" ]] && _error "POST required"

# Read body (limit to 8KB to prevent abuse)
body=$(head -c 8192)

# Validate and extract fields using jq
title=$(printf '%s' "$body" | jq -r '.title // empty')
year=$(printf '%s' "$body" | jq -r '.year // 0')
platform=$(printf '%s' "$body" | jq -r '.platform // empty')
external_url=$(printf '%s' "$body" | jq -r '.external_url // empty')
notes=$(printf '%s' "$body" | jq -r '.notes // empty')

[[ -z "$title" ]] && _error "title is required"
[[ -z "$platform" ]] && _error "platform is required"

# Validate platform
case "$platform" in
    netflix|amazon|google|onedrive|dropbox) ;;
    *) _error "Invalid platform. Use: netflix, amazon, google, onedrive, dropbox" ;;
esac

# Validate year is numeric
if ! [[ "$year" =~ ^[0-9]+$ ]]; then
    year=0
fi

new_id=$(catalog_add "$title" "$year" "$platform" "manual" "null" "$external_url" "$notes")
entry=$(catalog_get "$new_id")
_json_response "$entry"
