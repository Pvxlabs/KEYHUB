#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"

PID_FILE=".keyhub.pid"

is_keyhub_python_pid() {
  local pid="$1"
  [[ "$pid" =~ ^[0-9]+$ ]] || return 1
  local cmd
  cmd="$(ps -p "$pid" -o command= 2>/dev/null || true)"
  [[ -n "$cmd" ]] || return 1
  [[ "$cmd" == *"python"* && "$cmd" == *"run_keyhub_web.py"* ]]
}

kill_pid_if_exists() {
  local pid="$1"
  if kill -0 "$pid" 2>/dev/null; then
    kill -9 "$pid" 2>/dev/null || true
    return 0
  fi
  return 1
}

echo "[INFO] Stopping KEYHUB..."

stopped_any=0

# 1) Preferred: stop by PID file when valid.
if [[ -f "$PID_FILE" ]]; then
  PID="$(tr -d '[:space:]' < "$PID_FILE" || true)"
  if [[ "$PID" =~ ^[0-9]+$ ]]; then
    if is_keyhub_python_pid "$PID"; then
      if kill_pid_if_exists "$PID"; then
        echo "[OK] Stopped KEYHUB by pid file (PID $PID)."
        stopped_any=1
      else
        echo "[WARN] PID file points to non-running PID: $PID"
      fi
    else
      echo "[WARN] PID file does not look like KEYHUB process: $PID"
    fi
  else
    echo "[WARN] Invalid PID content in $PID_FILE: '$PID'"
  fi
else
  echo "[INFO] $PID_FILE not found."
fi

# 2) Fallback: kill any lingering KEYHUB python runner processes.
#    Handles stale/missing PID file cases.
fallback_pids="$(ps ax -o pid= -o command= \
  | awk '/python/ && /run_keyhub_web.py/ && $0 !~ /awk/ {print $1}')"

if [[ -n "${fallback_pids//[[:space:]]/}" ]]; then
  while IFS= read -r p; do
    [[ -n "$p" ]] || continue
    if kill_pid_if_exists "$p"; then
      echo "[OK] Stopped fallback KEYHUB process (PID $p)."
      stopped_any=1
    fi
  done <<< "$fallback_pids"
fi

# 3) Best-effort: if port 5000 still has listeners from KEYHUB launcher leftovers,
#    try to terminate python listeners that reference KEYHUB.
port_pids="$(lsof -nP -iTCP:5000 -sTCP:LISTEN -t 2>/dev/null | sort -u || true)"
if [[ -n "${port_pids//[[:space:]]/}" ]]; then
  while IFS= read -r p; do
    [[ -n "$p" ]] || continue
    cmd="$(ps -p "$p" -o command= 2>/dev/null || true)"
    if [[ "$cmd" == *"python"* && "$cmd" == *"KEYHUB"* ]]; then
      if kill_pid_if_exists "$p"; then
        echo "[OK] Stopped KEYHUB-related port listener (PID $p)."
        stopped_any=1
      fi
    fi
  done <<< "$port_pids"
fi

rm -f "$PID_FILE" || true

if [[ "$stopped_any" -eq 1 ]]; then
  echo "[INFO] KEYHUB stopped."
else
  echo "[INFO] No running KEYHUB process found."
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
