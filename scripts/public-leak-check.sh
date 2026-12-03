#!/bin/bash
# Weekly: review what is published on GitHub for internal data; notify only on findings or failure.
set -euo pipefail
REPO="$HOME/Dropbox/scripts/configs/claude"
OUT="$HOME/.claude-work/public-leak-check"
STAMP=$(date +%F)
REPORT="$OUT/$STAMP.md"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=/run/user/$(id -u)/bus}"
mkdir -p "$OUT"

notify() {
  notify-send -u critical "Public leak check" "$1"
}
trap 'notify "Run failed, see $OUT/run.log"' ERR

exec >>"$OUT/run.log" 2>&1
echo "== $(date -Is)"

git -C "$REPO" fetch -q origin
PUBLISHED=$(git -C "$REPO" rev-parse origin/main)
LAST=$(cat "$OUT/last-clean" 2>/dev/null || true)

SNAP=$(mktemp -d)
trap 'rm -rf "$SNAP"' EXIT
git -C "$REPO" archive "$PUBLISHED" | tar -x -C "$SNAP"
mkdir "$SNAP/.leak-check"

if [ -n "$LAST" ] && git -C "$REPO" merge-base --is-ancestor "$LAST" "$PUBLISHED" 2>/dev/null; then
  git -C "$REPO" diff --name-only --diff-filter=AM "$LAST" "$PUBLISHED" >"$SNAP/.leak-check/files.txt"
else
  git -C "$REPO" ls-tree -r --name-only "$PUBLISHED" >"$SNAP/.leak-check/files.txt"
fi
VENDOR='^skills/(cloudflare[^/]*|agents-sdk|solana-dev|sandbox-sdk|durable-objects|workers-best-practices|wrangler|turnstile-spin|web-perf)/|/evals/results/'
grep -vE "$VENDOR" "$SNAP/.leak-check/files.txt" >"$SNAP/.leak-check/own.txt" || true
mv "$SNAP/.leak-check/own.txt" "$SNAP/.leak-check/files.txt"
grep -rnE -f "$REPO/scripts/leak-patterns.txt" --exclude-dir=.leak-check "$SNAP" | sed "s|$SNAP/||" >"$SNAP/.leak-check/pattern-hits.txt" || true

if [ ! -s "$SNAP/.leak-check/files.txt" ] && [ ! -s "$SNAP/.leak-check/pattern-hits.txt" ]; then
  echo "nothing changed since $LAST"
  echo "$PUBLISHED" >"$OUT/last-clean"
  exit 0
fi

gh repo list marinade-finance --limit 1000 --visibility private --json name --jq '.[].name' >"$SNAP/.leak-check/private-repos.txt"

cd "$SNAP"
CLAUDE_CONFIG_DIR="$HOME/.claude-work" "$HOME/.local/bin/claude" -p --model sonnet \
  --allowedTools Read Grep Glob <"$REPO/scripts/public-leak-check.md" >"$REPORT"

head -1 "$REPORT"
if [ "$(head -1 "$REPORT")" = "CLEAN" ]; then
  echo "$PUBLISHED" >"$OUT/last-clean"
else
  notify "$(head -1 "$REPORT") — see $REPORT"
fi
