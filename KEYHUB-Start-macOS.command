#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

echo "============================================"
echo " KEYHUB Web UI - Startup Check (macOS/Linux)"
echo "============================================"
echo

have() { command -v "$1" >/dev/null 2>&1; }

confirm() {
  local prompt="$1"
  while true; do
    read -r -p "$prompt [y/n]: " yn
    case "${yn,,}" in
      y|yes) return 0 ;;
      n|no) return 1 ;;
      *) echo "Please answer y or n." ;;
    esac
  done
}

pick_port() {
  local start="${1:-5000}"
  local end="${2:-5100}"
  local p
  for ((p=start; p<=end; p++)); do
    # If lsof finds a listener, port is occupied.
    if lsof -nP -iTCP:"$p" -sTCP:LISTEN >/dev/null 2>&1; then
      continue
    fi
    echo "$p"
    return 0
  done
  return 1
}

echo "[1/5] Checking Python..."
if ! have python3; then
  echo "  [MISSING] python3 not found."
  echo "  Please install Python 3.9+ and re-run."
  echo
  read -r -p "Press Enter to close..." _
  exit 1
fi
python3 --version | sed 's/^/  [OK] /'

echo
echo "[2/5] Checking pip..."
if ! python3 -m pip --version >/dev/null 2>&1; then
  echo "  [MISSING] pip not available for python3."
  echo "  Try: python3 -m ensurepip --upgrade"
  echo
  read -r -p "Press Enter to close..." _
  exit 1
fi
python3 -m pip --version | sed 's/^/  [OK] /'

echo
echo "[3/5] Checking Flask..."
if ! python3 -c "import flask" >/dev/null 2>&1; then
  echo "  [MISSING] Flask not installed."
  if confirm "Install Flask now?"; then
    python3 -m pip install flask
  else
    echo "  Aborted. Run: python3 -m pip install flask"
    echo
    read -r -p "Press Enter to close..." _
    exit 1
  fi
fi
python3 -c "import flask; print(flask.__version__)" | sed 's/^/  [OK] Flask /'

echo
echo "[4/5] Checking project files..."
if [[ ! -f "run_keyhub_web.py" ]]; then
  echo "  [ERROR] run_keyhub_web.py not found in $(pwd)"
  echo
  read -r -p "Press Enter to close..." _
  exit 1
fi
echo "  [OK] Project files found."

echo
echo "[5/5] Selecting free port..."
if ! PORT="$(pick_port 5000 5100)"; then
  echo "  [ERROR] No free port found in range 5000-5100."
  echo "  Please stop conflicting services and try again."
  echo
  read -r -p "Press Enter to close..." _
  exit 1
fi
echo "  [OK] Using port: $PORT"

echo
echo "============================================"
echo " Starting KEYHUB Web UI..."
echo "============================================"
echo

LOG_FILE=".keyhub.start.log"
PID_FILE=".keyhub.pid"

# Clean old pid file if present (stale pid won't be trusted)
rm -f "$PID_FILE"

# Launch server in background and capture logs for diagnostics.
python3 run_keyhub_web.py --no-debug --host 127.0.0.1 --port "$PORT" >"$LOG_FILE" 2>&1 &
PID=$!
echo "$PID" > "$PID_FILE"

echo "  Waiting for server to start..."

STARTED=0
for _ in {1..40}; do
  sleep 0.25

  # Process died early -> fail loudly with logs.
  if ! kill -0 "$PID" 2>/dev/null; then
    echo
    echo "  [ERROR] KEYHUB process exited during startup (PID $PID)."
    echo "  ----- startup log ($LOG_FILE) -----"
    if [[ -f "$LOG_FILE" ]]; then
      tail -n 120 "$LOG_FILE"
    else
      echo "  (no log file found)"
    fi
    echo "  -----------------------------------"
    rm -f "$PID_FILE"
    echo
    read -r -p "Press Enter to close..." _
    exit 1
  fi

  # Probe health endpoint.
  if curl -fsS "http://127.0.0.1:${PORT}/" >/dev/null 2>&1; then
    STARTED=1
    break
  fi
done

if [[ "$STARTED" -ne 1 ]]; then
  echo
  echo "  [ERROR] KEYHUB did not become ready in time on port $PORT."
  echo "  ----- startup log ($LOG_FILE) -----"
  if [[ -f "$LOG_FILE" ]]; then
    tail -n 120 "$LOG_FILE"
  else
    echo "  (no log file found)"
  fi
  echo "  -----------------------------------"
  kill -9 "$PID" 2>/dev/null || true
  rm -f "$PID_FILE"
  echo
  read -r -p "Press Enter to close..." _
  exit 1
fi

URL="http://127.0.0.1:${PORT}"
echo "  Opening $URL ..."
if [[ "$(uname -s)" == "Darwin" ]]; then
  open "$URL" || true
else
  xdg-open "$URL" >/dev/null 2>&1 || true
fi

echo "  Done. KEYHUB is running in background (PID $PID)."
echo "  URL: $URL"
echo "  Stop: KEYHUB-Stop-macOS.command"
echo "  Startup log: $LOG_FILE"

echo

# Auto-close terminal window/tab for double-click usage (Terminal/iTerm on macOS).
osascript >/dev/null 2>&1 <<'APPLESCRIPT'
tell application "System Events"
    set frontApp to name of first application process whose frontmost is true
end tell

if frontApp is "Terminal" then
    tell application "Terminal"
        try
            if (count of windows) > 0 then close front window
        end try
    end tell
else if frontApp is "iTerm2" then
    tell application "iTerm2"
        try
            if (count of windows) > 0 then close current window
        end try
    end tell
else if frontApp is "iTerm" then
    tell application "iTerm"
        try
            if (count of windows) > 0 then close current window
        end try
    end tell
end if
APPLESCRIPT
