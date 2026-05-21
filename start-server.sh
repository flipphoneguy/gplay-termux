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
