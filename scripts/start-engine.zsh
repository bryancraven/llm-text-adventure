#!/bin/zsh
# Start the local tale engine. withmeta, from the login shell, injects
# MODEL_API_KEY. This script never reads or prints that value.
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LOGDIR="${HOME}/Library/Logs/Folio"
LOCKDIR="${LOGDIR}/engine.starting"
mkdir -p "$LOGDIR"

health() {
  /usr/bin/curl -sf -m 0.4 http://127.0.0.1:8787/health >/dev/null
}

if health; then
  exit 0
fi

if ! mkdir "$LOCKDIR" 2>/dev/null; then
  for _ in {1..40}; do
    if health; then
      exit 0
    fi
    sleep 0.25
  done
  exit 1
fi

if health; then
  rmdir "$LOCKDIR" 2>/dev/null || true
  exit 0
fi

nohup /bin/zsh -lic "cd $(printf '%q' "$ROOT") && withmeta python3 backend/app.py" >>"${LOGDIR}/engine.log" 2>&1 &
disown

for _ in {1..24}; do
  if health; then
    rmdir "$LOCKDIR" 2>/dev/null || true
    exit 0
  fi
  sleep 0.25
done

rmdir "$LOCKDIR" 2>/dev/null || true
exit 1
