#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
    cat <<'EOF'
Usage: ./scripts/build.sh <target> [options]

Targets:
  host | macos     Build the native desktop app into ./build
  android          Build the Android APK into ./build-android

Options:
  --release        Build Release (default: Debug; bundles standalone .app on macOS)
  --clean          Remove the target build directory before configuring
  --reconfigure    Force re-running CMake configure
  --run            (host) Launch the built app after building
  --install        (android) Install the built APK via adb install -r
  --abi <abi>      (android) Android ABI (default: arm64-v8a)
  -h, --help       Show this help

Environment overrides:
  QT_HOST_DIR        Path to host Qt (default: /opt/homebrew/opt/qt or ~/Qt/*/macos)
  QT_ANDROID_DIR     Path to Qt Android kit (default: latest ~/Qt/*/android_<abi>)
  ANDROID_SDK_ROOT   Path to Android SDK (default: ~/Library/Android/sdk)
  ANDROID_NDK_ROOT   Path to Android NDK (default: latest under $ANDROID_SDK_ROOT/ndk)
  JAVA_HOME          Path to JDK 17+ (auto-detected if unset)
EOF
}

TARGET="${1:-host}"
if [[ "$TARGET" == "-h" || "$TARGET" == "--help" ]]; then
    usage
    exit 0
fi
shift || true

BUILD_TYPE="Debug"
CLEAN=0
RECONFIGURE=0
RUN_AFTER=0
INSTALL_AFTER=0
ANDROID_ABI="${ANDROID_ABI:-arm64-v8a}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --release)     BUILD_TYPE="Release" ;;
        --debug)       BUILD_TYPE="Debug" ;;
        --clean)       CLEAN=1 ;;
        --reconfigure) RECONFIGURE=1 ;;
        --run)         RUN_AFTER=1 ;;
        --install)     INSTALL_AFTER=1 ;;
        --abi)
            ANDROID_ABI="${2:?--abi requires a value}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
    shift
done

detect_latest_dir() {
    local pattern="$1"
    local best=""
    # shellcheck disable=SC2086
    for d in $pattern; do
        [[ -d "$d" ]] && best="$d"
    done
    printf '%s' "$best"
}

detect_java_home() {
    if [[ -n "${JAVA_HOME:-}" && -d "$JAVA_HOME" ]]; then
        printf '%s' "$JAVA_HOME"
        return
    fi
    local candidates=(
        "/Applications/Android Studio.app/Contents/jbr/Contents/Home"
        "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
        "/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home"
        "/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home"
    )
    for c in "${candidates[@]}"; do
        if [[ -d "$c" ]]; then
            printf '%s' "$c"
            return
        fi
    done
    if command -v /usr/libexec/java_home >/dev/null 2>&1; then
        /usr/libexec/java_home -v 17+ 2>/dev/null || /usr/libexec/java_home 2>/dev/null || true
    fi
}

build_host() {
    local build_dir="$ROOT_DIR/build"
    local qt_prefix="${QT_HOST_DIR:-}"
    if [[ -z "$qt_prefix" ]]; then
        if [[ -d "/opt/homebrew/opt/qt" ]]; then
            qt_prefix="/opt/homebrew/opt/qt"
        elif [[ -d "/usr/local/opt/qt" ]]; then
            qt_prefix="/usr/local/opt/qt"
        else
            qt_prefix="$(detect_latest_dir "$HOME/Qt/*/macos")"
        fi
    fi

    if [[ -z "$qt_prefix" || ! -d "$qt_prefix" ]]; then
        echo "Error: Could not find host Qt. Set QT_HOST_DIR." >&2
        exit 1
    fi

    if [[ "$CLEAN" -eq 1 ]]; then
        rm -rf "$build_dir"
    fi

    if [[ ! -f "$build_dir/CMakeCache.txt" || "$RECONFIGURE" -eq 1 ]]; then
        echo "==> Configuring host ($BUILD_TYPE) with Qt at $qt_prefix"
        local cmake_args=(
            -S "$ROOT_DIR" -B "$build_dir" -G Ninja
            -DCMAKE_BUILD_TYPE="$BUILD_TYPE"
            -DCMAKE_PREFIX_PATH="$qt_prefix"
        )
        if [[ "$qt_prefix" == /opt/homebrew/* ]]; then
            cmake_args+=(-DCMAKE_OSX_ARCHITECTURES=arm64)
        fi
        cmake "${cmake_args[@]}"
    fi

    echo "==> Building host target in $build_dir"
    cmake --build "$build_dir" --parallel

    local app_bundle="$build_dir/yourLyricsQt.app"
    local app_bin="$app_bundle/Contents/MacOS/yourLyricsQt"
    if [[ -x "$app_bin" ]]; then
        if [[ "$BUILD_TYPE" == "Release" && -x "$qt_prefix/bin/macdeployqt" ]]; then
            echo "==> Bundling Qt frameworks into $app_bundle (standalone)"
            local deploy_args=(-qmldir="$ROOT_DIR/qml")
            if [[ -d "/opt/homebrew/lib" ]]; then
                deploy_args+=(-libpath=/opt/homebrew/lib)
            elif [[ -d "/usr/local/lib" ]]; then
                deploy_args+=(-libpath=/usr/local/lib)
            fi
            "$qt_prefix/bin/macdeployqt" "$app_bundle" "${deploy_args[@]}"
            codesign --force --deep --sign - "$app_bundle"
        fi
        echo "==> Built: $app_bundle"
        if [[ "$RUN_AFTER" -eq 1 ]]; then
            echo "==> Launching $app_bin"
            exec "$app_bin"
        fi
    else
        echo "==> Build complete in $build_dir"
    fi
}

build_android() {
    local build_dir="$ROOT_DIR/build-android"
    local qt_abi_dir="${ANDROID_ABI//-/_}"

    local qt_android="${QT_ANDROID_DIR:-}"
    if [[ -z "$qt_android" ]]; then
        qt_android="$(detect_latest_dir "$HOME/Qt/*/android_${qt_abi_dir}")"
    fi
    if [[ -z "$qt_android" || ! -d "$qt_android" ]]; then
        echo "Error: Could not find Qt Android kit (android_${qt_abi_dir}). Set QT_ANDROID_DIR." >&2
        exit 1
    fi

    # Match the Qt host tools to the same Qt version as the Android kit when available.
    local qt_ver_dir
    qt_ver_dir="$(dirname "$qt_android")"
    local qt_host="${QT_HOST_DIR:-}"
    if [[ -z "$qt_host" ]]; then
        if [[ -d "$qt_ver_dir/macos" ]]; then
            qt_host="$qt_ver_dir/macos"
        elif [[ -d "/opt/homebrew/opt/qt" ]]; then
            qt_host="/opt/homebrew/opt/qt"
        fi
    fi

    local sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-$HOME/Library/Android/sdk}}"
    if [[ ! -d "$sdk" ]]; then
        echo "Error: Android SDK not found at $sdk. Set ANDROID_SDK_ROOT." >&2
        exit 1
    fi

    local ndk="${ANDROID_NDK_ROOT:-${ANDROID_NDK_HOME:-}}"
    if [[ -z "$ndk" ]]; then
        ndk="$(detect_latest_dir "$sdk/ndk/*")"
    fi
    if [[ -z "$ndk" || ! -d "$ndk" ]]; then
        echo "Error: Android NDK not found under $sdk/ndk. Set ANDROID_NDK_ROOT." >&2
        exit 1
    fi

    local java_home
    java_home="$(detect_java_home)"
    if [[ -z "$java_home" || ! -d "$java_home" ]]; then
        echo "Error: JDK not found. Set JAVA_HOME." >&2
        exit 1
    fi

    export ANDROID_SDK_ROOT="$sdk"
    export ANDROID_HOME="$sdk"
    export ANDROID_NDK_ROOT="$ndk"
    export JAVA_HOME="$java_home"
    export PATH="$JAVA_HOME/bin:$sdk/platform-tools:$PATH"

    if [[ "$CLEAN" -eq 1 ]]; then
        rm -rf "$build_dir"
    fi

    local qt_cmake="$qt_android/bin/qt-cmake"
    if [[ ! -x "$qt_cmake" ]]; then
        echo "Error: qt-cmake not found at $qt_cmake" >&2
        exit 1
    fi

    local deploy_type="${QT_ANDROID_DEPLOYMENT_TYPE:-Debug}"
    if [[ -n "${QT_ANDROID_KEYSTORE_PATH:-}" && "$BUILD_TYPE" == "Release" ]]; then
        deploy_type="Release"
    fi

    if [[ ! -f "$build_dir/CMakeCache.txt" || "$RECONFIGURE" -eq 1 ]] \
        || ! grep -q "QT_ANDROID_DEPLOYMENT_TYPE:.*=${deploy_type}$" "$build_dir/CMakeCache.txt" 2>/dev/null; then
        echo "==> Configuring Android ($ANDROID_ABI, $BUILD_TYPE, deploy=$deploy_type)"
        echo "    Qt Android : $qt_android"
        echo "    Qt Host    : ${qt_host:-auto}"
        echo "    Android SDK: $sdk"
        echo "    Android NDK: $ndk"
        echo "    JAVA_HOME  : $java_home"

        local extra_args=()
        if [[ -n "$qt_host" && -d "$qt_host" ]]; then
            extra_args+=("-DQT_HOST_PATH=$qt_host")
        fi

        "$qt_cmake" -S "$ROOT_DIR" -B "$build_dir" -G Ninja \
            -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
            -DQT_ANDROID_DEPLOYMENT_TYPE="$deploy_type" \
            -DANDROID_ABI="$ANDROID_ABI" \
            -DANDROID_SDK_ROOT="$sdk" \
            -DANDROID_NDK="$ndk" \
            "${extra_args[@]}"
    fi

    echo "==> Building Android APK in $build_dir"
    cmake --build "$build_dir" --target apk --parallel

    local apk_subdir="debug"
    local apk_name="android-build-debug.apk"
    if [[ "$deploy_type" == "Release" ]]; then
        apk_subdir="release"
        apk_name="android-build-release-signed.apk"
    fi
    local apk_path="$build_dir/android-build/build/outputs/apk/$apk_subdir/$apk_name"
    if [[ ! -f "$apk_path" ]]; then
        apk_path="$(find "$build_dir/android-build/build/outputs/apk" -name '*.apk' 2>/dev/null | head -n 1 || true)"
    fi

    if [[ -n "$apk_path" && -f "$apk_path" ]]; then
        echo "==> APK ready: $apk_path"
        if [[ "$INSTALL_AFTER" -eq 1 ]]; then
            echo "==> Installing APK via adb"
            adb install -r "$apk_path"
        fi
    else
        echo "==> Android build finished in $build_dir"
    fi
}

case "$TARGET" in
    host|macos|desktop) build_host ;;
    android)            build_android ;;
    *)
        echo "Unknown target: $TARGET" >&2
        usage >&2
        exit 1
        ;;
esac
