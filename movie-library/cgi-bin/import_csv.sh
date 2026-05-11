#!/bin/bash
# CGI: POST /cgi-bin/import_csv.sh
# Body: raw CSV text (title,year,platform,external_url,notes)
# Imports multiple movies; skips duplicates; returns a summary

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

csv_data=$(head -c 524288)  # 512 KB limit
[[ -z "$csv_data" ]] && _error "No CSV data received"

added=0
skipped=0
errors=0
error_msgs=()

# Process CSV line by line; skip header row
first_line=true
while IFS=',' read -r title year platform external_url notes; do
    # Skip header if it literally says "title"
    if $first_line; then
        first_line=false
        [[ "${title,,}" == "title" ]] && continue
    fi

    # Trim whitespace and quotes
    title=$(echo "$title" | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
    year=$(echo "$year" | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
    platform=$(echo "$platform" | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
    external_url=$(echo "$external_url" | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')
    notes=$(echo "$notes" | sed 's/^[[:space:]"]*//;s/[[:space:]"]*$//')

    [[ -z "$title" ]] && continue

    # Validate platform
    case "$platform" in
        netflix|amazon|google|onedrive|dropbox) ;;
        *)
            (( errors++ ))
            error_msgs+=("\"Row '${title}': invalid platform '${platform}'\"")
            continue
            ;;
    esac

    # Validate year
    if ! [[ "$year" =~ ^[0-9]+$ ]]; then
        year=0
    fi

    # Check duplicate by title+platform
    exists_count=$(jq --arg t "$title" --arg p "$platform" \
        '[.[] | select(.title == $t and .platform == $p)] | length' \
        "$CATALOG_FILE" 2>/dev/null || echo 0)

    if (( exists_count > 0 )); then
        (( skipped++ ))
        continue
    fi

    catalog_add "$title" "$year" "$platform" "manual" "null" "$external_url" "$notes" > /dev/null
    (( added++ ))

done <<< "$csv_data"

errors_json=$(printf '%s\n' "${error_msgs[@]}" | paste -sd,)
_json_response "{\"added\":${added},\"skipped\":${skipped},\"errors\":${errors},\"error_details\":[${errors_json}]}"
