# Gunicorn configuration — Termux / Mobile Edition
# Usage: gunicorn -c gunicorn_conf.py server:app

import multiprocessing

# Worker configuration
# Use gevent for async SSE streaming if available; fall back to sync workers.
# On Termux, gevent's C extension may or may not be available.
try:
    import gevent  # noqa: F401
    worker_class = 'gevent'
    worker_connections = 200  # Phones have less RAM than servers
except ImportError:
    worker_class = 'sync'
    worker_connections = 50

# Mobile phones typically have 4-8 cores but limited RAM.
# Cap at 4 workers (vs 8 on a server) to avoid OOM kills by Android.
workers = min(multiprocessing.cpu_count() * 2 + 1, 4)

# Timeout for long-running requests (APK downloads/merges can take time)
timeout = 300       # 5 minutes
graceful_timeout = 30

# Server socket — binds to all interfaces so you can access from other
# devices on the same Wi-Fi (e.g. http://<phone-ip>:5000)
import os
_port = int(os.environ.get('PORT', '5000'))
bind = f'0.0.0.0:{_port}'

# Logging — goes to stdout so start-server.sh can redirect to server.log
accesslog = '-'
errorlog  = '-'
loglevel  = 'info'

# Process naming
proc_name = 'gplay-downloader'

# Security — request limits
limit_request_line   = 4096
limit_request_fields = 100

# Keep-alive is important for SSE (streaming) connections
keepalive = 65
