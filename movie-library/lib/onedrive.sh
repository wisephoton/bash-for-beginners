#!/bin/bash
# Microsoft Graph API helpers for OneDrive video discovery

LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$LIB_DIR/auth.sh"

GRAPH_API="https://graph.microsoft.com/v1.0"

# Video file extensions recognised during sync
VIDEO_EXTENSIONS="mp4|mkv|avi|mov|wmv|m4v|flv|webm|ts|mpg|mpeg"

# List all video files in the user's OneDrive.
# Outputs a JSON array of objects: {title, file_path, item_id}
onedrive_list_videos() {
    local token
    token=$(get_access_token "onedrive") || return 1

    local results="[]"
    local url="${GRAPH_API}/me/drive/root/search(q='')?\$select=name,id,file,parentReference&\$top=200"

    while [[ -n "$url" && "$url" != "null" ]]; do
        local response
        response=$(curl -sf -H "Authorization: Bearer ${token}" "$url")
        if [[ $? -ne 0 ]]; then
            echo "ERROR: OneDrive API request failed" >&2
            return 1
        fi

        # Filter items that are video files by extension
        local page_items
        page_items=$(echo "$response" | jq --arg exts "$VIDEO_EXTENSIONS" '
            [.value[] |
            select(.file != null) |
            select(.name | test("\\.(" + $exts + ")$"; "i")) |
            {
                title: (.name | sub("\\.[^.]+$"; "") | gsub("[._]"; " ")),
                file_path: ((.parentReference.path // "/drive/root:") + "/" + .name
                            | sub("^/drive/root:"; "")),
                item_id: .id
            }]
        ')
        results=$(echo "$results $page_items" | jq -s 'add')
        url=$(echo "$response" | jq -r '."@odata.nextLink" // empty')
    done

    echo "$results"
}

# Get a temporary streaming URL for a OneDrive file by item ID.
# The URL is valid for a short period (~1 hour).
onedrive_stream_url() {
    local item_id="$1"
    local token
    token=$(get_access_token "onedrive") || return 1

    # Graph API returns a 302 redirect to the actual download URL.
    # We follow it and capture the final Location URL.
    local stream_url
    stream_url=$(curl -sf -w "%{url_effective}" -o /dev/null -L \
        -H "Authorization: Bearer ${token}" \
        "${GRAPH_API}/me/drive/items/${item_id}/content")

    if [[ $? -ne 0 || -z "$stream_url" ]]; then
        echo "ERROR: Could not get stream URL for item ${item_id}" >&2
        return 1
    fi

    echo "$stream_url"
}
