#!/bin/bash
# First-run setup wizard for the Unified Movie Library
# Guides through OAuth app registration for OneDrive and Dropbox,
# stores tokens securely, and creates required data files.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOKENS_DIR="$SCRIPT_DIR/tokens"
DATA_DIR="$SCRIPT_DIR/data"
CONFIG_FILE="$DATA_DIR/config.json"

source "$SCRIPT_DIR/lib/auth.sh"

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'
CYAN='\033[0;36m'; BOLD='\033[1m'; RESET='\033[0m'

_header() { echo; echo -e "${BOLD}${CYAN}=== $1 ===${RESET}"; echo; }
_ok()     { echo -e "${GREEN}✓${RESET} $1"; }
_warn()   { echo -e "${YELLOW}!${RESET} $1"; }
_err()    { echo -e "${RED}✗${RESET} $1"; }
_ask()    { printf "${CYAN}?${RESET} $1 "; }

# ── Dependency check ──────────────────────────────────────────────────────────
_header "Checking dependencies"

for cmd in curl jq python3; do
    if command -v "$cmd" &>/dev/null; then
        _ok "$cmd found"
    else
        _err "$cmd is required but not installed."
        echo "  Install with: sudo apt-get install $cmd"
        exit 1
    fi
done

mkdir -p "$TOKENS_DIR" "$DATA_DIR"
chmod 700 "$TOKENS_DIR"

# ── Port configuration ────────────────────────────────────────────────────────
_header "Server configuration"

default_port=8080
_ask "Port to serve on [${default_port}]: "
read -r port_input
port=${port_input:-$default_port}
if ! [[ "$port" =~ ^[0-9]+$ ]] || (( port < 1024 || port > 65535 )); then
    _warn "Invalid port, using $default_port"
    port=$default_port
fi

cat > "$CONFIG_FILE" <<EOF
{
    "port": $port,
    "sync_on_start": false
}
EOF
_ok "Config saved (port $port)"

# ── OneDrive setup ────────────────────────────────────────────────────────────
_header "OneDrive Integration (optional)"
echo "To connect OneDrive you need to register an app in Azure:"
echo "  1. Go to: https://portal.azure.com/#blade/Microsoft_AAD_RegisteredApps/ApplicationsListBlade"
echo "  2. New registration → Name: 'Movie Library' → Accounts: Personal Microsoft accounts only"
echo "  3. Add redirect URI: http://localhost:${port}/callback (type: Web)"
echo "  4. Certificates & secrets → New client secret → copy it"
echo "  5. Copy the Application (client) ID from the Overview page"
echo

_ask "Set up OneDrive now? [y/N]: "
read -r do_onedrive

if [[ "${do_onedrive,,}" == "y" ]]; then
    _ask "Azure Application (client) ID: "
    read -r od_client_id
    _ask "Azure client secret: "
    read -rs od_client_secret; echo

    if [[ -z "$od_client_id" || -z "$od_client_secret" ]]; then
        _err "Client ID and secret are required. Skipping OneDrive."
    else
        # Authorization Code flow — open browser, user pastes redirect URL
        auth_url="https://login.microsoftonline.com/consumers/oauth2/v2.0/authorize"
        auth_url+="?client_id=${od_client_id}"
        auth_url+="&response_type=code"
        auth_url+="&redirect_uri=http://localhost:${port}/callback"
        auth_url+="&scope=Files.Read+offline_access"
        auth_url+="&response_mode=query"

        echo
        echo -e "  Open this URL in your browser to authorise:"
        echo -e "  ${CYAN}${auth_url}${RESET}"
        echo
        echo "  After authorising, you'll be redirected to a page that may not load."
        echo "  Copy the FULL URL from your browser's address bar and paste it below."
        echo
        _ask "Paste the redirect URL here: "
        read -r redirect_url

        # Extract the code parameter
        code=$(printf '%s' "$redirect_url" | grep -oP '(?<=code=)[^&]+')
        if [[ -z "$code" ]]; then
            _err "Could not extract auth code from URL. Skipping OneDrive."
        else
            token_response=$(curl -sf -X POST \
                "https://login.microsoftonline.com/consumers/oauth2/v2.0/token" \
                -d "client_id=${od_client_id}" \
                -d "client_secret=${od_client_secret}" \
                -d "code=${code}" \
                -d "redirect_uri=http://localhost:${port}/callback" \
                -d "grant_type=authorization_code")

            if [[ $? -ne 0 ]] || echo "$token_response" | jq -e '.error' &>/dev/null; then
                _err "Token exchange failed: $(echo "$token_response" | jq -r '.error_description // .error')"
            else
                access_token=$(echo "$token_response" | jq -r '.access_token')
                refresh_token=$(echo "$token_response" | jq -r '.refresh_token')
                expires_in=$(echo "$token_response" | jq -r '.expires_in')
                expiry=$(( $(date +%s) + expires_in ))

                _save_token "onedrive" "$(jq -n \
                    --arg cid "$od_client_id" \
                    --arg cs "$od_client_secret" \
                    --arg at "$access_token" \
                    --arg rt "$refresh_token" \
                    --argjson ex "$expiry" \
                    '{client_id:$cid,client_secret:$cs,access_token:$at,refresh_token:$rt,expiry:$ex}')"
                _ok "OneDrive connected successfully"
            fi
        fi
    fi
else
    _warn "Skipping OneDrive. You can re-run setup.sh to add it later."
fi

# ── Dropbox setup ─────────────────────────────────────────────────────────────
_header "Dropbox Integration (optional)"
echo "To connect Dropbox you need to create an app:"
echo "  1. Go to: https://www.dropbox.com/developers/apps/create"
echo "  2. Choose 'Scoped access' → 'Full Dropbox'"
echo "  3. Name your app (e.g. 'Movie Library') → Create"
echo "  4. Permissions tab → enable: files.metadata.read, files.content.read"
echo "  5. Settings tab → add redirect URI: http://localhost:${port}/callback"
echo "  6. Note your App key and App secret"
echo

_ask "Set up Dropbox now? [y/N]: "
read -r do_dropbox

if [[ "${do_dropbox,,}" == "y" ]]; then
    _ask "Dropbox App key: "
    read -r dbx_app_key
    _ask "Dropbox App secret: "
    read -rs dbx_app_secret; echo

    if [[ -z "$dbx_app_key" || -z "$dbx_app_secret" ]]; then
        _err "App key and secret are required. Skipping Dropbox."
    else
        # PKCE + Authorization Code for Dropbox
        code_verifier=$(head -c 48 /dev/urandom | base64 | tr -d '/+=' | head -c 64)
        code_challenge=$(printf '%s' "$code_verifier" | openssl dgst -binary -sha256 | base64 | tr -d '=' | tr '/+' '_-')

        auth_url="https://www.dropbox.com/oauth2/authorize"
        auth_url+="?client_id=${dbx_app_key}"
        auth_url+="&response_type=code"
        auth_url+="&redirect_uri=http://localhost:${port}/callback"
        auth_url+="&token_access_type=offline"
        auth_url+="&code_challenge=${code_challenge}"
        auth_url+="&code_challenge_method=S256"

        echo
        echo -e "  Open this URL in your browser:"
        echo -e "  ${CYAN}${auth_url}${RESET}"
        echo
        echo "  After authorising, paste the full redirect URL below."
        echo
        _ask "Paste the redirect URL here: "
        read -r redirect_url

        code=$(printf '%s' "$redirect_url" | grep -oP '(?<=code=)[^&]+')
        if [[ -z "$code" ]]; then
            _err "Could not extract auth code. Skipping Dropbox."
        else
            token_response=$(curl -sf -X POST \
                "https://api.dropboxapi.com/oauth2/token" \
                -u "${dbx_app_key}:${dbx_app_secret}" \
                -d "code=${code}" \
                -d "grant_type=authorization_code" \
                -d "redirect_uri=http://localhost:${port}/callback" \
                -d "code_verifier=${code_verifier}")

            if [[ $? -ne 0 ]] || echo "$token_response" | jq -e '.error' &>/dev/null; then
                _err "Token exchange failed: $(echo "$token_response" | jq -r '.error_description // .error')"
            else
                access_token=$(echo "$token_response" | jq -r '.access_token')
                refresh_token=$(echo "$token_response" | jq -r '.refresh_token')
                expires_in=$(echo "$token_response" | jq -r '.expires_in // 14400')
                expiry=$(( $(date +%s) + expires_in ))

                _save_token "dropbox" "$(jq -n \
                    --arg ak "$dbx_app_key" \
                    --arg as "$dbx_app_secret" \
                    --arg at "$access_token" \
                    --arg rt "$refresh_token" \
                    --argjson ex "$expiry" \
                    '{app_key:$ak,app_secret:$as,access_token:$at,refresh_token:$rt,expiry:$ex}')"
                _ok "Dropbox connected successfully"
            fi
        fi
    fi
else
    _warn "Skipping Dropbox. You can re-run setup.sh to add it later."
fi

# ── Initialise catalog ────────────────────────────────────────────────────────
_header "Initialising catalog"

if [[ ! -f "$DATA_DIR/catalog.json" ]]; then
    echo "[]" > "$DATA_DIR/catalog.json"
    _ok "Created empty catalog"
else
    count=$(jq 'length' "$DATA_DIR/catalog.json")
    _ok "Catalog already exists ($count entries)"
fi

# ── Offer initial sync ────────────────────────────────────────────────────────
if platform_configured "onedrive" || platform_configured "dropbox"; then
    echo
    _ask "Run initial cloud sync now? [y/N]: "
    read -r do_sync
    if [[ "${do_sync,,}" == "y" ]]; then
        bash "$SCRIPT_DIR/sync.sh"
    fi
fi

# ── Done ──────────────────────────────────────────────────────────────────────
_header "Setup complete"
_ok "Run  ./server.sh  to start the web app"
echo -e "  Then open: ${CYAN}http://localhost:${port}${RESET} in your browser"
echo -e "  Or on your TV: ${CYAN}http://$(hostname -I | awk '{print $1}'):${port}${RESET}"
echo
