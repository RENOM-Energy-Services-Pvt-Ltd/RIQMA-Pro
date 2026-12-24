#!/usr/bin/env bash
set -euo pipefail

FLUTTER_VERSION="3.38.4"
FLUTTER_DIR="${HOME}/flutter"

if ! command -v flutter >/dev/null 2>&1; then
  if [ ! -x "${FLUTTER_DIR}/bin/flutter" ]; then
    echo "[setup] Installing Flutter ${FLUTTER_VERSION} into ${FLUTTER_DIR}..."
    git clone --depth 1 --branch "${FLUTTER_VERSION}" https://github.com/flutter/flutter.git "${FLUTTER_DIR}"
  fi
  export PATH="${FLUTTER_DIR}/bin:${PATH}"
  if ! grep -q 'flutter/bin' "${HOME}/.bashrc" 2>/dev/null; then
    echo 'export PATH="$HOME/flutter/bin:$PATH"' >> "${HOME}/.bashrc"
  fi
  if [ -w /usr/local/bin ] || command -v sudo >/dev/null 2>&1; then
    ln -sf "${FLUTTER_DIR}/bin/flutter" /usr/local/bin/flutter 2>/dev/null || sudo ln -sf "${FLUTTER_DIR}/bin/flutter" /usr/local/bin/flutter 2>/dev/null || true
    ln -sf "${FLUTTER_DIR}/bin/dart" /usr/local/bin/dart 2>/dev/null || sudo ln -sf "${FLUTTER_DIR}/bin/dart" /usr/local/bin/dart 2>/dev/null || true
  fi
fi

flutter --version
flutter pub get

if [ -f functions/package.json ] && command -v npm >/dev/null 2>&1; then
  echo "[setup] Installing Cloud Functions dependencies..."
  (cd functions && npm ci --no-audit --no-fund || npm install --no-audit --no-fund)
fi
