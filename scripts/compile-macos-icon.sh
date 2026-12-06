#!/usr/bin/env bash
set -euo pipefail

ICON_BUNDLE="$1"
OUT_DIR="$2"
FALLBACK_CAR="$3"
FALLBACK_ICNS="$4"

mkdir -p "$OUT_DIR"

if command -v xcrun >/dev/null 2>&1 && xcrun --find actool >/dev/null 2>&1 && [[ -d "$ICON_BUNDLE" ]]; then
    if xcrun actool "$ICON_BUNDLE" \
        --compile "$OUT_DIR" \
        --output-format human-readable-text \
        --errors \
        --output-partial-info-plist "$OUT_DIR/icon-info.plist" \
        --app-icon icon \
        --include-all-app-icons \
        --enable-on-demand-resources NO \
        --development-region en \
        --target-device mac \
        --minimum-deployment-target 13.0 \
        --platform macosx >/dev/null 2>&1 \
        && [[ -f "$OUT_DIR/Assets.car" ]]; then
        # Ensure icon.icns exists alongside Assets.car for macOS < 26 fallback.
        if [[ ! -f "$OUT_DIR/icon.icns" && -f "$FALLBACK_ICNS" ]]; then
            cp "$FALLBACK_ICNS" "$OUT_DIR/icon.icns"
        fi
        exit 0
    fi
fi

echo "warning: actool unavailable or too old for $ICON_BUNDLE; falling back to precompiled Assets.car / icon.icns" >&2
if [[ -f "$FALLBACK_CAR" ]]; then
    cp "$FALLBACK_CAR" "$OUT_DIR/Assets.car"
fi
if [[ -f "$FALLBACK_ICNS" ]]; then
    cp "$FALLBACK_ICNS" "$OUT_DIR/icon.icns"
fi
