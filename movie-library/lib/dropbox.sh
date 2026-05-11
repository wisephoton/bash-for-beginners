#!/bin/bash
# Dropbox API helpers for video file discovery

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$LIB_DIR/auth.sh"

DROPBOX_API="https://api.dropboxapi.com/2"

VIDEO_EXTENSIONS_REGEX="\.(mp4|mkv|avi|mov|wmv|m4v|flv|webm|ts|mpg|mpeg)$"

# List all video files in the user's Dropbox (recursive).
# Outputs a JSON array of objects: {title, file_path}
dropbox_list_videos() {
    local token
    token=$(get_access_token "dropbox") || return 1

    local results="[]"
    local has_more="true"
    local cursor=""

    # First call: list_folder
    local payload='{"path":"","recursive":true,"include_media_info":false,"include_deleted":false}'
    local url="${DROPBOX_API}/files/list_folder"

    while [[ "$has_more" == "true" ]]; do
        local response
        if [[ -n "$cursor" ]]; then
            url="${DROPBOX_API}/files/list_folder/continue"
            payload="{\"cursor\":\"${cursor}\"}"
        fi

        response=$(curl -sf -X POST "$url" \
            -H "Authorization: Bearer ${token}" \
            -H "Content-Type: application/json" \
            --data "$payload")

        if [[ $? -ne 0 ]]; then
            echo "ERROR: Dropbox API request failed" >&2
            return 1
        fi

        local page_items
        page_items=$(echo "$response" | jq --arg re "$VIDEO_EXTENSIONS_REGEX" '
            [.entries[] |
            select(.[".tag"] == "file") |
            select(.name | test($re; "i")) |
            {
                title: (.name | sub("\\.[^.]+$"; "") | gsub("[._]"; " ")),
                file_path: .path_display
            }]
        ')
        results=$(echo "$results $page_items" | jq -s 'add')
        has_more=$(echo "$response" | jq -r '.has_more')
        cursor=$(echo "$response" | jq -r '.cursor // empty')
    done

    echo "$results"
}

# Get a temporary download/streaming link for a Dropbox file.
# Link is valid for 4 hours.
dropbox_stream_url() {
    local file_path="$1"
    local token
    token=$(get_access_token "dropbox") || return 1

    local response
    response=$(curl -sf -X POST \
        "${DROPBOX_API}/files/get_temporary_link" \
        -H "Authorization: Bearer ${token}" \
        -H "Content-Type: application/json" \
        --data "{\"path\":\"${file_path}\"}")

    if [[ $? -ne 0 ]]; then
        echo "ERROR: Could not get Dropbox stream URL for ${file_path}" >&2
        return 1
    fi

    echo "$response" | jq -r '.link'
}
