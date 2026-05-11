#!/bin/bash
# CGI: POST /cgi-bin/edit_movie.sh
# Body: JSON {id, title?, year?, platform?, external_url?, notes?, status?}
# Updates an existing entry and returns the updated object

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

body=$(head -c 8192)

id=$(printf '%s' "$body" | jq -r '.id // empty')
[[ -z "$id" ]] && _error "id is required"

# Sanitise id: alphanumeric + hyphens only
id=$(printf '%s' "$id" | grep -oP '^[A-Za-z0-9\-]+')
[[ -z "$id" ]] && _error "Invalid id"

entry=$(catalog_get "$id")
[[ -z "$entry" ]] && _error "Movie not found"

# Build patch object from provided fields (omit fields not supplied)
patch=$(printf '%s' "$body" | jq '
    del(.id) |
    with_entries(
        select(.key | IN("title","year","platform","external_url","notes","status"))
    )')

# Validate platform if present
if echo "$patch" | jq -e '.platform' > /dev/null 2>&1; then
    platform=$(echo "$patch" | jq -r '.platform')
    case "$platform" in
        netflix|amazon|google|onedrive|dropbox) ;;
        *) _error "Invalid platform" ;;
    esac
fi

catalog_patch "$id" "$patch"
updated=$(catalog_get "$id")
_json_response "$updated"
