#!/usr/bin/env bash
# Setup script for gplay-downloader - TERMUX EDITION
# Run this inside Termux on Android.

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VENV_DIR="$SCRIPT_DIR/.venv"

echo "================================================"
echo "  GPlay APK Downloader - Termux Setup"
echo "================================================"
echo ""

# ---------------------------------------------------------------------------
# [1/6] Check and install system dependencies via pkg
# ---------------------------------------------------------------------------
echo "[1/6] Checking and installing system dependencies..."

# Update package list quietly
pkg update -y -q 2>/dev/null || true

missing_deps=""

if ! command -v java &> /dev/null; then
    missing_deps="$missing_deps openjdk-17"
fi

if ! command -v apksigner &> /dev/null; then
    missing_deps="$missing_deps apksigner"
fi

if ! command -v python3 &> /dev/null; then
    missing_deps="$missing_deps python"
fi

if ! command -v curl &> /dev/null; then
    missing_deps="$missing_deps curl"
fi
if ! python3 -c "import cryptography" 2>/dev/null; then
    missing_deps="$missing_deps python-cryptography"
fi
if ! python3 -c "import psutil" 2>/dev/null; then
    missing_deps="$missing_deps python-psutil"
fi

if [ -n "$missing_deps" ]; then
    echo "  Installing:$missing_deps"
    # shellcheck disable=SC2086
    pkg install -y $missing_deps
fi

echo "  - Java:      $(java -version 2>&1 | head -1)"
echo "  - apksigner: $(which apksigner 2>/dev/null)"
echo "  - Python:    $(python3 --version)"
echo "  - curl:      $(curl --version | head -1)"

# ---------------------------------------------------------------------------
# [2/6] Python virtual environment
# ---------------------------------------------------------------------------
echo ""
echo "[2/6] Setting up Python virtual environment..."
if [ ! -d "$VENV_DIR" ]; then
    # --system-site-packages lets the venv see packages installed via `pkg`
    # (e.g. python-psutil, which can't be built from source on Android).
    python3 -m venv --system-site-packages "$VENV_DIR"
    echo "  Created: $VENV_DIR"
else
    echo "  Already exists: $VENV_DIR"
    echo "  NOTE: If you hit psutil errors, delete .venv and re-run setup."
fi

# ---------------------------------------------------------------------------
# [3/6] Python dependencies
# ---------------------------------------------------------------------------
echo ""
echo "[3/6] Installing Python dependencies..."
# shellcheck disable=SC1090
source "$VENV_DIR/bin/activate"

# Core requirements (always needed)
pip install -q -r "$SCRIPT_DIR/requirements.txt"

# Optional: gevent for async SSE — makes the server handle concurrent
# connections better, but it's a heavy C-extension build (~30-60s on phone).
echo ""
echo "  Optional: gevent (async worker for gunicorn)"
echo "  Improves concurrent download handling but takes a while to compile."
read -rp "  Install gevent? [y/N] " GEVENT_REPLY
echo ""
if [[ "$GEVENT_REPLY" =~ ^[Yy]$ ]]; then
    echo "  Building gevent (this may take a minute on phone hardware)..."
    if pip install -q gevent 2>/dev/null; then
        echo "  gevent installed successfully"
    else
        echo "  gevent build failed - server will use threading fallback (that's fine)"
    fi
else
    echo "  Skipping gevent - server will use threading fallback (fine for Termux)"
fi

echo "  Installed: $(pip list --format=freeze | wc -l) packages"

# ---------------------------------------------------------------------------
# [4/6] APKEditor.jar
# ---------------------------------------------------------------------------
echo ""
echo "[4/6] Setting up APKEditor..."
APKEDITOR_JAR="$SCRIPT_DIR/APKEditor.jar"
if [ ! -f "$APKEDITOR_JAR" ]; then
    echo "  Downloading APKEditor.jar..."
    curl -sL -o "$APKEDITOR_JAR" \
        "https://github.com/REAndroid/APKEditor/releases/download/V1.4.1/APKEditor-1.4.1.jar"
    echo "  Downloaded: $(ls -lh "$APKEDITOR_JAR" | awk '{print $5}')"
else
    echo "  Already exists: APKEditor.jar"
fi

# ---------------------------------------------------------------------------
# [5/6] Debug keystore for APK signing
# ---------------------------------------------------------------------------
echo ""
echo "[5/6] Setting up APK signing keystore..."
KEYSTORE_DIR="$HOME/.android"
KEYSTORE_FILE="$KEYSTORE_DIR/debug.keystore"

if [ ! -f "$KEYSTORE_FILE" ]; then
    mkdir -p "$KEYSTORE_DIR"
    # keytool ships with openjdk-17 in Termux
    if command -v keytool &> /dev/null; then
        keytool -genkey -v -keystore "$KEYSTORE_FILE" \
            -storepass android -alias androiddebugkey -keypass android \
            -keyalg RSA -keysize 2048 -validity 10000 \
            -dname "CN=Android Debug,O=Android,C=US" 2>/dev/null
        echo "  Created: $KEYSTORE_FILE"
    else
        echo "  keytool not found - skipping keystore creation"
        echo "  Merged APKs will be unsigned (requires 'adb install --no-verify' to install)"
    fi
else
    echo "  Already exists: $KEYSTORE_FILE"
fi

# ---------------------------------------------------------------------------
# [6/6] Wrapper scripts
# ---------------------------------------------------------------------------
echo ""
echo "[6/6] Creating wrapper scripts..."

# CLI wrapper
cat > "$SCRIPT_DIR/gplay" << 'EOF'
#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/.venv/bin/activate"
python3 "$SCRIPT_DIR/gplay-downloader.py" "$@"
EOF
chmod +x "$SCRIPT_DIR/gplay"

# Server startup script (Termux edition)
# NOTE on background mode:
# We do NOT use `nohup python3 ...` because Termux's session/signal handling
# means the activated venv PATH can get lost when a process is backgrounded
# that way. Instead we use absolute paths to the venv binaries and redirect
# stdin from /dev/null ourselves — which is all nohup really does, reliably.
cat > "$SCRIPT_DIR/start-server.sh" << 'SERVEREOF'
#!/usr/bin/env bash
# GPlay APK Downloader - Server Start Script (Termux Edition)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PYTHON="$SCRIPT_DIR/.venv/bin/python3"
GUNICORN="$SCRIPT_DIR/.venv/bin/gunicorn"
DEFAULT_PORT=5000
PORT="${PORT:-$DEFAULT_PORT}"

# Port check using Python (lsof not available in base Termux)
check_port() {
    python3 - "$1" <<'PYEOF'
import socket, sys
port = int(sys.argv[1])
s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 0)
try:
    s.bind(('', port))
    s.close()
    sys.exit(1)   # Port is FREE  -> exit 1 -> bash sees "false"
except OSError:
    sys.exit(0)   # Port is IN USE -> exit 0 -> bash sees "true"
PYEOF
}

if check_port "$PORT"; then
    echo "Port $PORT is already in use."
    while true; do
        read -rp "Enter a port to start the server on (blank to cancel): " INPUT_PORT
        if [ -z "$INPUT_PORT" ]; then
            echo "Aborting start; no free port selected."
            exit 1
        fi
        if ! [[ "$INPUT_PORT" =~ ^[0-9]+$ ]]; then
            echo "Please enter a numeric port."
            continue
        fi
        PORT="$INPUT_PORT"
        if check_port "$PORT"; then
            echo "Port $PORT is also in use. Try another."
            continue
        fi
        break
    done
fi

cd "$SCRIPT_DIR"

MODE="${1:-prod}"

# Rotate log if older than 12 hours
if [ -f server.log ]; then
    if find server.log -mmin +720 2>/dev/null | grep -q .; then
        echo "Rotating old log file..."
        mv server.log "server-$(date +%Y%m%d-%H%M%S).log"
    fi
fi

if [ "$MODE" = "dev" ]; then
    echo "Starting in development mode (foreground, auto-reload)..."
    echo "Press Ctrl+C to stop."
    source "$SCRIPT_DIR/.venv/bin/activate"
    FLASK_DEBUG=true PORT="$PORT" python3 server.py

else
    # Production background mode.
    # Use absolute venv paths + explicit stdin redirect instead of nohup,
    # which can lose the venv environment in Termux's non-standard sessions.
    if [ -f "$GUNICORN" ]; then
        echo "Starting production server (gunicorn) on port $PORT..."
        echo "Tip: run 'termux-wake-lock' to keep it alive after closing Termux."
        PORT="$PORT" "$GUNICORN" -c gunicorn_conf.py \
            --bind "0.0.0.0:$PORT" server:app \
            </dev/null >>server.log 2>&1 &
        SPID=$!
        disown "$SPID"
        echo "Server started (PID: $SPID)"
    else
        echo "Starting production server (Flask threaded) on port $PORT..."
        echo "Tip: run 'termux-wake-lock' to keep it alive after closing Termux."
        PORT="$PORT" "$PYTHON" server.py \
            </dev/null >>server.log 2>&1 &
        SPID=$!
        disown "$SPID"
        echo "Server started (PID: $SPID)"
    fi

    # Give it a second then confirm it actually started
    sleep 1
    if kill -0 "$SPID" 2>/dev/null; then
        echo "Server is running on http://localhost:$PORT"
    else
        echo "WARNING: Server process exited immediately - check server.log for errors"
        tail -20 server.log
    fi

    echo ""
    echo "Logs: tail -f $SCRIPT_DIR/server.log"
    echo "Stop: kill $SPID"
fi
SERVEREOF
chmod +x "$SCRIPT_DIR/start-server.sh"

echo "  Created: gplay (CLI)"
echo "  Created: start-server.sh (Web server)"

echo ""
echo "================================================"
echo "  Setup Complete!"
echo "================================================"
echo ""
echo "IMPORTANT: Termux tips"
echo "  - Enable Termux wakelock so Android doesn't kill it:"
echo "    termux-wake-lock  (or hold notification)"
echo "  - Acquire wakelock before starting the server."
echo ""
echo "Start the web server:"
echo "  cd $SCRIPT_DIR"
echo "  ./start-server.sh            # Production (background)"
echo "  ./start-server.sh dev        # Dev mode (foreground)"
echo "  PORT=8080 ./start-server.sh  # Custom port"
echo ""
echo "Then open http://localhost:$DEFAULT_PORT in your phone's browser."
echo ""
echo "CLI usage:"
echo "  ./gplay auth                          # Get auth token"
echo "  ./gplay search 'youtube'              # Search apps"
echo "  ./gplay download com.pkg              # Download APK"
echo "  ./gplay download com.pkg --install    # Download + install via pm"
echo "  ./gplay download com.pkg -m --install # Merge splits + install"
echo ""
