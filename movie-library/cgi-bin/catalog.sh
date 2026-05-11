#!/bin/bash
# CGI: GET /cgi-bin/catalog.sh
# Returns the full sorted catalog as JSON

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/lib/catalog.sh"

printf 'Content-Type: application/json\r\n'
printf 'Access-Control-Allow-Origin: *\r\n'
printf '\r\n'

catalog_list
