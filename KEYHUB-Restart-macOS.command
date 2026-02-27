#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

PID_FILE=".keyhub.pid"
HOST="127.0.0.1"
PORT="5000"
URL="http://${HOST}:${PORT}"

have() { command -v "$1" >/dev/null 2>&1; }

wait_port_down() {
  local retries=25
  while lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; do
    ((retries--)) || return 1
    sleep 0.2
  done
  return 0
}

wait_port_up() {
  local retries=50
  while ! lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; do
    ((retries--)) || return 1
    sleep 0.2
  done
  return 0
}

stop_existing() {
  if [[ -f "$PID_FILE" ]]; then
    local pid
    pid="$(tr -d '[:space:]' < "$PID_FILE" || true)"
    if [[ "$pid" =~ ^[0-9]+$ ]]; then
      echo "[INFO] Stopping KEYHUB (PID $pid)..."
      kill "$pid" 2>/dev/null || true
      sleep 0.4
      kill -9 "$pid" 2>/dev/null || true
    else
      echo "[WARN] Invalid PID in $PID_FILE: '$pid'"
    fi
    rm -f "$PID_FILE" || true
  else
    echo "[INFO] No $PID_FILE found. Will still try to free port $PORT."
  fi

  # If anything else still occupies the port, terminate it too.
  if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "[WARN] Port $PORT still in use. Releasing..."
    lsof -tiTCP:"$PORT" -sTCP:LISTEN | xargs -r kill 2>/dev/null || true
    sleep 0.4
    lsof -tiTCP:"$PORT" -sTCP:LISTEN | xargs -r kill -9 2>/dev/null || true
  fi

  if ! wait_port_down; then
    echo "[ERROR] Port $PORT is still busy after stop attempts."
    return 1
  fi
  return 0
}

start_keyhub() {
  echo "[INFO] Starting KEYHUB on ${HOST}:${PORT}..."
  python3 run_keyhub_web.py --host "$HOST" --port "$PORT" --no-debug >/dev/null 2>&1 &
  local pid=$!
  echo "$pid" > "$PID_FILE"

  if ! wait_port_up; then
    echo "[ERROR] KEYHUB failed to bind port $PORT."
    kill -9 "$pid" 2>/dev/null || true
    rm -f "$PID_FILE" || true
    return 1
  fi

  if [[ "$(uname -s)" == "Darwin" ]]; then
    open "$URL" || true
  fi

  echo "[OK] KEYHUB restarted successfully."
  echo "     PID: $pid"
  echo "     URL: $URL"
  return 0
}

echo "============================================"
echo " KEYHUB Restart (macOS)"
echo "============================================"

if ! have python3; then
  echo "[ERROR] python3 not found. Please install Python 3.9+."
  read -r -p "Press Enter to close..." _
  exit 1
fi

if [[ ! -f "run_keyhub_web.py" ]]; then
  echo "[ERROR] run_keyhub_web.py not found in $(pwd)"
  read -r -p "Press Enter to close..." _
  exit 1
fi

if ! python3 -c "import flask" >/dev/null 2>&1; then
  echo "[ERROR] Flask not installed for current python3."
  echo "        Run: python3 -m pip install flask"
  read -r -p "Press Enter to close..." _
  exit 1
fi

if ! stop_existing; then
  read -r -p "Press Enter to close..." _
  exit 1
fi

if ! start_keyhub; then
  read -r -p "Press Enter to close..." _
  exit 1
fi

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

exit 0
