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
# The precompiled catalog is only usable if it was made from this icon.json.
# A stale one would win over icon.icns, so leave an empty file in its place.
if [[ -f "$FALLBACK_CAR" ]]; then
    if [[ "$(shasum -a 256 "$ICON_BUNDLE/icon.json" | cut -d' ' -f1)" == "$(cat "$FALLBACK_CAR.source" 2>/dev/null)" ]]; then
        cp "$FALLBACK_CAR" "$OUT_DIR/Assets.car"
    else
        : > "$OUT_DIR/Assets.car"
    fi
fi
if [[ -f "$FALLBACK_ICNS" ]]; then
    cp "$FALLBACK_ICNS" "$OUT_DIR/icon.icns"
fi
