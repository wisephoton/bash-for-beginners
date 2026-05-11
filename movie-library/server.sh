#!/bin/bash
# Starts the Movie Library web server using Python 3's CGI-capable HTTP server.
# Serves static files from web/ and executes cgi-bin/ scripts.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_DIR="$SCRIPT_DIR/data"
CONFIG_FILE="$DATA_DIR/config.json"

# Read configured port (default 8080)
if [[ -f "$CONFIG_FILE" ]]; then
    PORT=$(jq -r '.port // 8080' "$CONFIG_FILE")
else
    PORT=8080
fi

# Verify setup has been run
if [[ ! -f "$DATA_DIR/catalog.json" ]]; then
    echo "Catalog not found. Please run setup.sh first."
    exit 1
fi

# Ensure cgi-bin scripts are executable
chmod +x "$SCRIPT_DIR"/cgi-bin/*.sh

# Detect local IP for TV/phone access hint
LOCAL_IP=$(hostname -I 2>/dev/null | awk '{print $1}' || echo "your-machine-ip")

echo "========================================"
echo "  My Movie Library"
echo "========================================"
echo "  Laptop / phone:  http://localhost:${PORT}"
echo "  Smart TV / LAN:  http://${LOCAL_IP}:${PORT}"
echo "  Press Ctrl+C to stop"
echo "========================================"
echo

# Python CGI server: serves files from web/ directory with cgi-bin support.
# We create a small Python launcher so both static and CGI paths work correctly.
python3 - <<PYEOF
import http.server, os, sys

os.chdir("${SCRIPT_DIR}")

class Handler(http.server.CGIHTTPRequestHandler):
    # Serve index.html from web/ for the root path
    def do_GET(self):
        if self.path == "/" or self.path == "":
            self.path = "/web/index.html"
        super().do_GET()

    # Log to stderr so it doesn't corrupt CGI output
    def log_message(self, fmt, *args):
        print(fmt % args, file=sys.stderr)

Handler.cgi_directories = ["/cgi-bin"]

server = http.server.HTTPServer(("0.0.0.0", ${PORT}), Handler)
try:
    server.serve_forever()
except KeyboardInterrupt:
    print("\nServer stopped.", file=sys.stderr)
PYEOF
