#!/bin/bash
# CGI: POST /cgi-bin/delete_movie.sh
# Body: JSON {id}
# Removes a movie entry from the catalog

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

body=$(head -c 1024)
id=$(printf '%s' "$body" | jq -r '.id // empty')
[[ -z "$id" ]] && _error "id is required"

id=$(printf '%s' "$id" | grep -oP '^[A-Za-z0-9\-]+')
[[ -z "$id" ]] && _error "Invalid id"

entry=$(catalog_get "$id")
[[ -z "$entry" ]] && _error "Movie not found"

catalog_delete "$id"
_json_response '{"success":true}'
