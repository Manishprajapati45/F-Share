#!/usr/bin/env bash
set -u

echo "=== File-Sharing App: Phase 1 Environment Check ==="
missing=0

check_cmd() {
  local name="$1"
  local hint="$2"
  if command -v "$name" >/dev/null 2>&1; then
    printf "[OK]      %-10s -> %s\n" "$name" "$(command -v "$name")"
  else
    printf "[MISSING] %-10s -> Install: %s\n" "$name" "$hint"
    missing=1
  fi
}

check_cmd "git" "xcode-select --install"
check_cmd "python3" "brew install python@3.12"
check_cmd "flutter" "brew install --cask flutter"
check_cmd "dart" "Included with Flutter SDK"
check_cmd "docker" "brew install --cask docker (or orbstack)"

if [ -f ".env" ]; then
  echo "[OK]      .env file exists"
else
  echo "[WARN]    .env not found (run: cp .env.example .env)"
fi

if [ "$missing" -eq 0 ]; then
  echo "All core tools are installed."
else
  echo "Some tools are missing. Install them before starting Phase 2/3."
fi

exit "$missing"
