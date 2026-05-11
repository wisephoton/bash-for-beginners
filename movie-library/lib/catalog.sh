#!/bin/bash
# CRUD operations on data/catalog.json

DATA_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/data"
CATALOG_FILE="$DATA_DIR/catalog.json"

# Ensure catalog file exists
_ensure_catalog() {
    mkdir -p "$DATA_DIR"
    [[ -f "$CATALOG_FILE" ]] || echo "[]" > "$CATALOG_FILE"
}

# Generate a simple UUID-like unique ID
_new_id() {
    cat /proc/sys/kernel/random/uuid 2>/dev/null \
        || printf '%08x-%04x-%04x-%04x-%012x' \
            $RANDOM $RANDOM $RANDOM $RANDOM $RANDOM
}

# Return the full catalog sorted alphabetically by title (case-insensitive)
catalog_list() {
    _ensure_catalog
    jq 'sort_by(.title | ascii_downcase)' "$CATALOG_FILE"
}

# Add a movie entry. All fields are positional for scripting ease.
# Usage: catalog_add title year platform source file_path external_url notes
catalog_add() {
    _ensure_catalog
    local title="$1" year="$2" platform="$3" source="${4:-manual}"
    local file_path="${5:-null}" external_url="${6:-null}" notes="${7:-}"
    local id today
    id=$(_new_id)
    today=$(date +%Y-%m-%d)

    # Normalise null strings
    [[ "$file_path" == "null" || -z "$file_path" ]] && file_path="null"
    [[ "$external_url" == "null" || -z "$external_url" ]] && external_url="null"

    local new_entry
    new_entry=$(jq -n \
        --arg id "$id" \
        --arg title "$title" \
        --argjson year "${year:-0}" \
        --arg platform "$platform" \
        --arg source "$source" \
        --argjson file_path "$(printf '%s' "$file_path" | jq -Rs 'if . == "null" then null else . end')" \
        --argjson external_url "$(printf '%s' "$external_url" | jq -Rs 'if . == "null" then null else . end')" \
        --arg notes "$notes" \
        --arg added "$today" \
        '{id:$id,title:$title,year:$year,platform:$platform,source:$source,
          file_path:$file_path,stream_url:null,external_url:$external_url,
          notes:$notes,status:"active",added:$added}')

    jq --argjson entry "$new_entry" '. + [$entry]' "$CATALOG_FILE" > "${CATALOG_FILE}.tmp" \
        && mv "${CATALOG_FILE}.tmp" "$CATALOG_FILE"
    echo "$id"
}

# Update fields of an existing entry by ID.
# Usage: catalog_update id field value [field value ...]
catalog_update() {
    _ensure_catalog
    local id="$1"; shift
    local updates=()
    while (( $# >= 2 )); do
        local field="$1" value="$2"; shift 2
        updates+=("--arg _f_${field} ${value}")
    done

    # Build jq update expression dynamically
    local jq_args=("--arg _id" "$id")
    local jq_set=".id == \$_id"
    local jq_updates="."

    while (( $# >= 2 )); do
        jq_args+=("--arg" "_f_$1" "$2")
        jq_updates+=" | .$1 = \$_f_$1"
        shift 2
    done

    # Simpler approach: accept key=value pairs and rebuild
    jq --arg id "$id" \
       'map(if .id == $id then . else . end)' "$CATALOG_FILE" > /dev/null
}

# Preferred update function: accepts a JSON patch object
# Usage: catalog_patch id '{"title":"New Title","year":2020}'
catalog_patch() {
    _ensure_catalog
    local id="$1" patch="$2"
    jq --arg id "$id" --argjson patch "$patch" \
        'map(if .id == $id then . * $patch else . end)' \
        "$CATALOG_FILE" > "${CATALOG_FILE}.tmp" \
        && mv "${CATALOG_FILE}.tmp" "$CATALOG_FILE"
}

# Remove an entry by ID
catalog_delete() {
    _ensure_catalog
    local id="$1"
    jq --arg id "$id" 'map(select(.id != $id))' \
        "$CATALOG_FILE" > "${CATALOG_FILE}.tmp" \
        && mv "${CATALOG_FILE}.tmp" "$CATALOG_FILE"
}

# Find entry by ID; outputs JSON object or empty
catalog_get() {
    _ensure_catalog
    local id="$1"
    jq --arg id "$id" '.[] | select(.id == $id)' "$CATALOG_FILE"
}

# Check whether a file_path or external_url already exists in catalog
catalog_exists() {
    _ensure_catalog
    local field="$1" value="$2"
    local count
    count=$(jq --arg v "$value" --arg f "$field" \
        '[.[] | select(.[$f] == $v)] | length' "$CATALOG_FILE")
    (( count > 0 ))
}
