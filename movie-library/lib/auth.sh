#!/bin/bash
# OAuth 2.0 token management for OneDrive and Dropbox

TOKENS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/tokens"

# Load a stored token field for a given platform
# Usage: _get_token_field platform field
_get_token_field() {
    local platform="$1" field="$2"
    local token_file="$TOKENS_DIR/${platform}.json"
    [[ -f "$token_file" ]] || return 1
    jq -r ".${field} // empty" "$token_file"
}

# Save updated token data to file
# Usage: _save_token platform json_string
_save_token() {
    local platform="$1" json="$2"
    local token_file="$TOKENS_DIR/${platform}.json"
    mkdir -p "$TOKENS_DIR"
    printf '%s' "$json" > "$token_file"
    chmod 600 "$token_file"
}

# Check if access token has expired (with 60s buffer)
_token_expired() {
    local platform="$1"
    local expiry
    expiry=$(_get_token_field "$platform" "expiry")
    [[ -z "$expiry" ]] && return 0
    local now
    now=$(date +%s)
    (( now >= expiry - 60 ))
}

# Refresh OneDrive access token using stored refresh token
_refresh_onedrive() {
    local client_id client_secret refresh_token
    client_id=$(_get_token_field "onedrive" "client_id")
    client_secret=$(_get_token_field "onedrive" "client_secret")
    refresh_token=$(_get_token_field "onedrive" "refresh_token")

    local response
    response=$(curl -sf -X POST \
        "https://login.microsoftonline.com/consumers/oauth2/v2.0/token" \
        -d "client_id=${client_id}" \
        -d "client_secret=${client_secret}" \
        -d "refresh_token=${refresh_token}" \
        -d "grant_type=refresh_token" \
        -d "scope=Files.Read offline_access")

    if [[ $? -ne 0 ]]; then
        echo "ERROR: Failed to refresh OneDrive token" >&2
        return 1
    fi

    local new_token new_refresh expiry
    new_token=$(echo "$response" | jq -r '.access_token')
    new_refresh=$(echo "$response" | jq -r '.refresh_token // empty')
    expiry=$(( $(date +%s) + $(echo "$response" | jq -r '.expires_in') ))

    # Keep existing refresh token if a new one wasn't issued
    [[ -z "$new_refresh" ]] && new_refresh="$refresh_token"

    _save_token "onedrive" "$(jq -n \
        --arg ct "$new_token" \
        --arg rt "$new_refresh" \
        --arg cid "$client_id" \
        --arg cs "$client_secret" \
        --argjson ex "$expiry" \
        '{client_id:$cid,client_secret:$cs,access_token:$ct,refresh_token:$rt,expiry:$ex}')"
}

# Refresh Dropbox access token using stored refresh token
_refresh_dropbox() {
    local app_key app_secret refresh_token
    app_key=$(_get_token_field "dropbox" "app_key")
    app_secret=$(_get_token_field "dropbox" "app_secret")
    refresh_token=$(_get_token_field "dropbox" "refresh_token")

    local response
    response=$(curl -sf -X POST \
        "https://api.dropboxapi.com/oauth2/token" \
        -u "${app_key}:${app_secret}" \
        -d "grant_type=refresh_token" \
        -d "refresh_token=${refresh_token}")

    if [[ $? -ne 0 ]]; then
        echo "ERROR: Failed to refresh Dropbox token" >&2
        return 1
    fi

    local new_token expiry
    new_token=$(echo "$response" | jq -r '.access_token')
    expiry=$(( $(date +%s) + $(echo "$response" | jq -r '.expires_in') ))

    _save_token "dropbox" "$(jq -n \
        --arg ak "$app_key" \
        --arg as "$app_secret" \
        --arg at "$new_token" \
        --arg rt "$refresh_token" \
        --argjson ex "$expiry" \
        '{app_key:$ak,app_secret:$as,access_token:$at,refresh_token:$rt,expiry:$ex}')"
}

# Return a valid access token, refreshing if needed
# Usage: get_access_token platform
get_access_token() {
    local platform="$1"
    local token_file="$TOKENS_DIR/${platform}.json"

    if [[ ! -f "$token_file" ]]; then
        echo "ERROR: No token file for ${platform}. Run setup.sh first." >&2
        return 1
    fi

    if _token_expired "$platform"; then
        case "$platform" in
            onedrive) _refresh_onedrive || return 1 ;;
            dropbox)  _refresh_dropbox  || return 1 ;;
            *) echo "ERROR: Unknown platform: $platform" >&2; return 1 ;;
        esac
    fi

    _get_token_field "$platform" "access_token"
}

# Check whether a platform has been configured
platform_configured() {
    local platform="$1"
    [[ -f "$TOKENS_DIR/${platform}.json" ]]
}
