# GPlay APK Downloader (Termux Edition)

Download APKs from Google Play Store directly on your Android phone using Termux. Automatically merges split APKs (App Bundles) into single installable APKs, with optional direct install via `pm`.

## Features

- Download any free app from Google Play
- Automatic split APK merging using [APKEditor](https://github.com/REAndroid/APKEditor)
- **Direct install** on-device via `pm install` (root required)
- 23 device profiles with automatic rotation for reliable downloads
- Architecture support: ARM64 (modern phones) and ARMv7 (older phones)
- Modern dark web UI with real-time download progress and streaming activity log
- CLI tool with JSON output for scripting and automation
- Apps without splits preserve original signature
- Merged APKs are signed with debug keystore

---

## Installation

### Prerequisites

- [Termux](https://f-droid.org/en/packages/com.termux/) (F-Droid version recommended)
- Packages are installed automatically by the setup script via `pkg`

### Quick Install

```bash
git clone <repo-url> gplay-termux
cd gplay-termux
./setup.sh
```

### What the Setup Script Does

1. Installs system dependencies via `pkg`: `openjdk-17`, `apksigner`, `python`, `curl`, `python-cryptography`, `python-psutil`
2. Creates Python virtual environment with `--system-site-packages` (needed for native Termux packages like psutil)
3. Installs Python packages from `requirements.txt`
4. Optionally builds `gevent` for async server workers (takes a while to compile on phone hardware)
5. Downloads APKEditor.jar
6. Creates debug keystore for signing (`~/.android/debug.keystore`)
7. Generates wrapper scripts (`gplay`, `start-server.sh`)

---

## Web Interface

### Starting the Server

```bash
./start-server.sh             # Production mode (background)
./start-server.sh dev         # Development mode (foreground)
PORT=8080 ./start-server.sh   # Use a custom port
```

If port 5000 is already in use, the script will prompt for an alternate port. In non-interactive mode, set the `PORT` env var instead.

**Production mode** (default):
- Gunicorn with gevent async workers if available, otherwise Flask threaded fallback
- Workers capped at 4 to avoid Android OOM kills
- Disk-based temp storage (1GB default, 10min TTL)
- Uses absolute venv paths instead of `nohup` (works reliably in Termux's non-standard sessions)
- Port availability checked via Python socket (no `lsof` dependency)

**Development mode** (`dev`):
- Single-threaded Flask server with debug output
- Auto-reload on code changes
- Runs in foreground

Features:
- **Logging**: Outputs to `server.log` (rotated after 12 hours)
- **Health check**: `GET /health` for monitoring
- **Concurrency limits**: Max 10 concurrent downloads, 3 concurrent merges

### Using the Web UI

Open http://localhost:5000 in your phone's browser.

1. **Enter package name** (e.g., `com.google.android.youtube`) or use the search box
2. **Select architecture**:
   - ARM64 - Modern phones (2016+)
   - ARMv7 - Older phones
3. **Choose merge option**:
   - Checked: Single installable APK (re-signed with debug key)
   - Unchecked: ZIP with base + split APKs (original signatures)
4. **Click Download** - real-time progress shows token attempts, download, merge, and signing steps
5. **Activity Log** - collapsible terminal-style panel streams all operations in real time

> **Signature Warning**: Merged APKs are re-signed with a debug key and will NOT receive automatic updates from Google Play. Apps without splits keep their original signature.

### View Logs / Stop Server

```bash
tail -f server.log    # View logs
kill <PID>            # Stop server (PID is printed at startup)
```

---

## Command Line Interface (CLI)

### First-Time Setup

Authenticate to get an anonymous token:

```bash
./gplay auth
./gplay auth -d https://custom-dispenser.example.com  # Use custom dispenser
```

Token is saved to `~/.gplay-auth.json` and shared between CLI and web server.

### Commands

#### Search for Apps

```bash
./gplay search "youtube"
./gplay search "file manager" -l 20    # Show up to 20 results
./gplay search "spotify" --json        # JSON output for scripting
```

#### Get App Info

```bash
./gplay info com.google.android.youtube
./gplay info com.whatsapp --json
```

#### Check App Version (without downloading)

```bash
./gplay check-version com.whatsapp
./gplay check-version com.whatsapp --json
```

Uses protobuf API with HTML fallback to get the version string and version code.

#### List Available Splits

```bash
./gplay list-splits com.whatsapp
./gplay list-splits com.whatsapp --json
```

Shows all available split APKs including language splits.

#### Download APK

```bash
# Basic download (ARM64 is default)
./gplay download com.google.android.youtube

# Download and merge splits into single APK
./gplay download com.google.android.youtube -m

# Download and install directly (requires root/sudo)
./gplay download com.google.android.youtube --install

# Merge splits then install
./gplay download com.google.android.youtube -m --install

# Download for ARMv7 (older phones)
./gplay download com.google.android.youtube -a armv7

# Download for both architectures at once
./gplay download com.google.android.youtube --both-arch

# Download all language splits (en, he, fr)
./gplay download com.google.android.youtube --all-locales

# Custom output directory
./gplay download com.google.android.youtube -m -o ~/apks/

# Download specific version code
./gplay download com.google.android.youtube -v 1234567
```

#### Direct Install (`--install`)

The `--install` / `-i` flag installs APKs directly on-device using Android's package manager:

- **Single APK**: `sudo pm install -r <apk>`
- **Split APKs** (no `--merge`): `sudo pm install-create` session with `pm install-write` for each split
- **Merged APK** (with `--merge`): `sudo pm install -r` on the merged file

Requires root access:
```bash
pkg install sudo
```

Or grant Termux install permission via ADB:
```bash
adb shell pm grant com.termux android.permission.INSTALL_PACKAGES
```

### CLI Options Reference

#### Global

| Option | Description |
|--------|-------------|
| `--json` | Output results as JSON (for scripting) |

#### `auth`

| Option | Description |
|--------|-------------|
| `-d`, `--dispenser` | Custom dispenser URL |

#### `search`

| Option | Default | Description |
|--------|---------|-------------|
| `query` | (required) | Search query |
| `-l`, `--limit` | 10 | Max results |
| `--json` | | JSON output |

#### `info`, `check-version`, `list-splits`

| Option | Description |
|--------|-------------|
| `package` | Package name (required) |
| `--json` | JSON output |

#### `download`

| Option | Default | Description |
|--------|---------|-------------|
| `package` | (required) | Package name |
| `-a`, `--arch` | `arm64` | Architecture: `arm64` or `armv7` |
| `-m`, `--merge` | off | Merge split APKs into single installable APK |
| `-i`, `--install` | off | Install APK(s) after download via `pm` (requires root) |
| `-o`, `--output` | `.` | Output directory |
| `-v`, `--version` | latest | Download specific version code |
| `--both-arch` | | Download for both ARM64 and ARMv7 |
| `--all-locales` | | Download all language splits (en, he, fr) |

### Scripting Examples

```bash
# Get version as JSON and parse with jq
./gplay check-version com.whatsapp --json | jq '.version'

# Search and get package names
./gplay search "banking" --json | jq -r '.results[].package'

# Download multiple apps
for pkg in com.whatsapp com.spotify.music; do
  ./gplay download "$pkg" -m
done

# Download and install in one shot
./gplay download com.whatsapp -m --install
```

---

## API Endpoints

The web server exposes these REST and SSE endpoints:

### Core

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/` | GET | Web UI |
| `/health` | GET | Health check (system status, disk usage, worker info) |

### Authentication

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/api/auth` | POST | Get/validate cached auth token |
| `/api/auth/stream` | GET | SSE: acquire token with profile rotation |
| `/api/auth/status` | GET | Check if authenticated |

### Search & Info

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/api/search?q=<query>` | GET | Search apps (cached 6 hours) |
| `/api/info/<package>` | GET | Get app details |

### Downloads

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/api/download-info/<package>` | GET | Get download URLs (requires auth header) |
| `/api/download-info-stream/<package>` | GET | SSE: get download info with auto token rotation |
| `/api/download-merged-stream/<package>` | GET | SSE: download + merge + sign with progress |
| `/api/download-merged/<package>` | GET | Non-streaming fallback for download + merge |
| `/api/download-temp/<id>` | GET | Download temporary merged APK (auto-cleanup) |
| `/download/<package>` | GET | Proxy download for base APK |
| `/download/<package>/<split_index>` | GET | Proxy download for specific split |

### Query Parameters

| Parameter | Values | Default | Used By |
|-----------|--------|---------|---------|
| `arch` | `arm64-v8a`, `armeabi-v7a` | `arm64-v8a` | download-info-stream, download-merged-stream |
| `q` | search string | (required) | search |

### Example API Usage

```bash
# Search
curl "http://localhost:5000/api/search?q=youtube"

# Get info
curl "http://localhost:5000/api/info/com.google.android.youtube"

# Download merged APK for ARM64 (streams progress via SSE)
curl "http://localhost:5000/api/download-merged-stream/com.google.android.youtube?arch=arm64-v8a"

# Download merged APK for ARMv7
curl "http://localhost:5000/api/download-merged-stream/com.google.android.youtube?arch=armeabi-v7a"

# Health check
curl "http://localhost:5000/health"
```

---

## Device Profiles

The tool includes 23 device profiles from Aurora Store, used to authenticate with Google Play's anonymous token dispenser. Profiles are rotated automatically during token acquisition to maximize compatibility with restricted apps (e.g., banking apps like Chase).

### How It Works

- Profiles are stored in `profiles/*.properties` and loaded by `device_profiles.py`
- Each profile represents a real Android device (Pixel 9a, Galaxy S25 Ultra, Xperia 5, etc.)
- Profiles are sorted by reliability -- the most reliable ones are tried first
- The server cycles through all profiles up to 3 times before giving up
- A built-in fallback profile (Pixel 4a) is used if the `profiles/` directory is missing

### Priority Order

**ARM64** (19 profiles): Pixel 9a, Samsung F34, Xperia 5, Oppo R17, and others
**ARMv7** (4 profiles): Samsung J5 Prime, Samsung A13 5G, Realme 5 Pro, BRAVIA VU2

### Testing Profiles

```bash
python3 test_profiles.py    # Test all profiles against restricted apps
```

### Listing Profiles

```bash
python3 device_profiles.py  # Print all available profiles
```

---

## How It Works

1. **Authentication**: Gets anonymous token from Aurora Store's dispenser, rotating through device profiles for reliability
2. **Details**: Fetches app metadata (version, size, splits) via Google Play's protobuf API
3. **Purchase**: "Purchases" the free app to get download authorization
4. **Download**: Fetches base APK + config splits from Google Play CDN
5. **Merge**: Combines splits using APKEditor (proper resource table merging)
6. **Sign**: Signs merged APK with debug keystore via apksigner
7. **Deliver**: Returns single installable APK (or installs directly with `--install`)

### Split APKs Explained

Modern Android apps use App Bundles which split into:
- **Base APK**: Core app code and resources
- **Config splits**: Device-specific resources (screen density, language, CPU architecture)

This tool merges them back into a universal APK that works on any device of the target architecture.

---

## File Structure

```
gplay-termux/
├── server.py            # Flask web server with SSE endpoints
├── gplay-downloader.py  # CLI tool (with pm install support)
├── gplay                # CLI wrapper script (sources venv)
├── device_profiles.py   # Device profile loader and priority ordering
├── profiles/            # 23 Aurora Store device profiles (.properties)
├── test_profiles.py     # Profile testing utility
├── index.html           # Web UI
├── gunicorn_conf.py     # Gunicorn config (tuned for mobile hardware)
├── start-server.sh      # Server startup script (Termux edition)
├── setup.sh             # Installation script (uses pkg, not apt)
├── requirements.txt     # Python dependencies
├── APKEditor.jar        # Split APK merger (downloaded by setup)
├── server.log           # Server logs (generated, auto-rotated)
└── .venv/               # Python virtual environment (generated)
```

---

## Configuration

### Environment Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `CORS_ORIGINS` | `*` (all origins) | Comma-separated allowed origins |
| `LOG_LEVEL` | `INFO` | Logging level (`DEBUG`, `INFO`, `WARNING`, `ERROR`) |
| `PORT` | `5000` | Server port |
| `MAX_TEMP_STORAGE_MB` | `1024` | Max disk space for temp APKs (MB) |

### Server Limits (server.py)

| Setting | Value | Description |
|---------|-------|-------------|
| `MAX_CONCURRENT_DOWNLOADS` | 10 | Parallel download slots |
| `MAX_CONCURRENT_MERGES` | 3 | Parallel merge operations |
| `SSE_MAX_DURATION` | 300s (5 min) | Max time for any SSE stream |
| `MAX_PROFILE_CYCLES` | 3 | Max times to cycle through all profiles |
| `TEMP_APK_TTL` | 600s (10 min) | Temp file lifetime before cleanup |
| `MAX_TEMP_STORAGE_MB` | 1024 (1 GB) | Max disk space for temp APKs |
| `SEARCH_CACHE_TTL` | 21600s (6 hr) | Search result cache lifetime |
| `DOWNLOAD_QUEUE_TIMEOUT` | 30s | Wait time for a free download slot |

### Gunicorn Config (gunicorn_conf.py)

| Setting | Value | Description |
|---------|-------|-------------|
| `worker_class` | `gevent` (if available, else `sync`) | Async workers for SSE streaming |
| `workers` | min(CPU cores x 2 + 1, 4) | Capped at 4 to avoid Android OOM kills |
| `worker_connections` | 200 (gevent) / 50 (sync) | Tuned for phone RAM |
| `timeout` | 300s | Request timeout |
| `keepalive` | 65s | Keep-alive for SSE connections |
| `bind` | `0.0.0.0:5000` | All interfaces (accessible from other devices on same Wi-Fi) |

### Auth Cache Files

| File | Description |
|------|-------------|
| `~/.gplay-auth.json` | ARM64 auth token cache |
| `~/.gplay-auth-armv7.json` | ARMv7 auth token cache |

---

## Troubleshooting

### "Auth file not found"
Run `./gplay auth` first to get an authentication token.

### "APKEditor.jar not found"
Re-run `./setup.sh` to download APKEditor.

### psutil or cryptography import errors
These packages need native binaries and must be installed via `pkg`, not `pip`:
```bash
pkg install python-psutil python-cryptography
```
If you already have a `.venv`, delete it and re-run `./setup.sh` so it picks up the system packages.

### Server won't start
Check if the port is in use -- the start script will detect this automatically and prompt you for an alternate port. Or set one directly:
```bash
PORT=8080 ./start-server.sh
```

### Download fails repeatedly
The tool automatically rotates through device profiles when acquiring tokens. Some apps (especially banking apps) only work with specific profiles. If all profiles fail after 3 cycles, try again later -- the dispenser may be rate-limited (HTTP 429).

### App returns versionCode=0
The token's device profile isn't compatible with this app. The server will automatically try the next profile in the rotation.

### `--install` fails
Make sure `sudo` is installed for root access:
```bash
pkg install sudo
```
Or grant Termux install permission via ADB:
```bash
adb shell pm grant com.termux android.permission.INSTALL_PACKAGES
```

---

## Differences from the Linux Version

This is a fork adapted for Termux on Android:

- **Package manager**: Uses `pkg` instead of `apt`
- **Python venv**: Created with `--system-site-packages` for native Termux packages (psutil, cryptography)
- **gevent**: Optional (prompted during setup) since it requires compiling C extensions on phone
- **Gunicorn**: Workers capped at 4 (not 8) to avoid Android OOM kills; connections reduced for phone RAM
- **Temp storage**: Defaults to 1GB (not 2GB)
- **Server backgrounding**: Uses absolute venv paths + stdin redirect instead of `nohup` (Termux sessions lose venv PATH)
- **Port checking**: Uses Python socket instead of `lsof` (not available in base Termux)
- **`--install` flag**: Direct APK installation via `pm install` (not available on desktop Linux)
- **No systemd**: Use `termux-wake-lock` or Termux:Boot instead

---

## Credits

Original project by [alltechdev/gplay-apk-downloader](https://github.com/alltechdev/gplay-apk-downloader). This repo is a Termux wrapper/fork adapted to run on Android.

---

## License

MIT
