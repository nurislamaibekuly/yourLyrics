cmake_minimum_required(VERSION 3.21)

project(yourLyrics VERSION 27.0.1 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_program(CCACHE_PROGRAM ccache)
if(CCACHE_PROGRAM AND NOT CMAKE_CXX_COMPILER_LAUNCHER)
    set(CMAKE_CXX_COMPILER_LAUNCHER "${CCACHE_PROGRAM}")
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS Quick Svg ShaderTools Network OPTIONAL_COMPONENTS QuickEffects Multimedia)

qt_standard_project_setup(REQUIRES 6.8)

qt_add_executable(yourLyrics
    src/main.cpp
    src/app/appsettings.cpp
    src/app/appsettings.h
    src/app/updatechecker.cpp
    src/app/updatechecker.h
    src/app/appinstaller.cpp
    src/app/appinstaller.h
    src/app/updateinstaller.cpp
    src/app/updateinstaller.h
    src/lyrics/lyriclineitem.cpp
    src/lyrics/lyriclineitem.h
    src/lyrics/lyricsparser.cpp
    src/lyrics/lyricsparser.h
    src/lyrics/lyricsprovider.cpp
    src/lyrics/lyricsprovider.h
    src/lyrics/lyricssprings.cpp
    src/lyrics/lyricssprings.h
    src/lyrics/lyricsspringengine.cpp
    src/lyrics/lyricsspringengine.h
    src/lyrics/sharelyricsexporter.cpp
    src/lyrics/sharelyricsexporter.h
    src/media/animatedartprovider.cpp
    src/media/animatedartprovider.h
    src/media/artworkprovider.cpp
    src/media/artworkprovider.h
    src/media/loudnesstap.cpp
    src/media/loudnesstap.h
    src/ui/helloimageprovider.cpp
    src/ui/helloimageprovider.h
    src/ui/motioncurves.cpp
    src/ui/motioncurves.h
    src/ui/numerictextitem.cpp
    src/ui/numerictextitem.h
    src/ui/windowcontroller.cpp
    src/ui/windowcontroller.h
)

target_include_directories(yourLyrics PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
)

# On macOS, compile the ~33 MB of bundled SF Pro fonts & PNGs into a binary
# .rcc file (<0.5s, zero Clang parsing of 165 MB C++ hex arrays) and bundle it
# in Contents/Resources/. On Android/other platforms, isolate them in a shared
# library so they are never relinked on C++ or QML edits.
if(APPLE)
    set(SHARED_ASSETS_RCC "${CMAKE_CURRENT_BINARY_DIR}/shared_assets.rcc")
    add_custom_command(
        OUTPUT "${SHARED_ASSETS_RCC}"
        COMMAND Qt6::rcc --binary "${CMAKE_CURRENT_SOURCE_DIR}/assets/shared_assets.qrc" -o "${SHARED_ASSETS_RCC}"
        DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/assets/shared_assets.qrc"
        COMMENT "Packing binary shared_assets.rcc"
    )
    add_custom_target(yourLyricsSharedAssetsBin DEPENDS "${SHARED_ASSETS_RCC}")
    add_dependencies(yourLyrics yourLyricsSharedAssetsBin)
    target_compile_definitions(yourLyrics PRIVATE YOURLYRICS_BINARY_SHARED_ASSETS=1)
    add_custom_command(TARGET yourLyrics POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory
            "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${SHARED_ASSETS_RCC}"
            "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/shared_assets.rcc"
        COMMENT "Bundling shared_assets.rcc into app resources"
    )
else()
    add_library(yourLyricsSharedAssets SHARED
        src/app/sharedassets.cpp
        src/app/sharedassets.h
    )
    target_include_directories(yourLyricsSharedAssets PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
    )
    target_compile_definitions(yourLyricsSharedAssets PRIVATE YOURLYRICS_SHARED_ASSETS_LIB)
    target_link_libraries(yourLyricsSharedAssets PRIVATE Qt6::Core)
    qt_add_resources(yourLyricsSharedAssets "shared_assets"
        PREFIX "/shared"
        BASE "${CMAKE_CURRENT_SOURCE_DIR}/assets"
        FILES
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/SF-Pro-Display-Regular.otf"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/SF-Pro-Display-Medium.otf"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/SF-Pro-Display-Semibold.otf"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/SF-Pro-Display-Bold.otf"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/SF-Pro-Display-Heavy.otf"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/SF-Arabic.ttf"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/icon_speaker.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fallback.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/update-icon.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/dots.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/lyricson.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/lyricsoff.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/translation.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/window-close.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/window-minimize.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/window-maximize.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/window-restore.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/window-pin.png"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-filter.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-search.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-glass-clear.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-glass-clear-back.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-glass-clear-front.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-glass-tinted.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-glass-tinted-back.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-glass-tinted-front.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-chevron-left.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-xmark.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/preview/apple-park.jpg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/preview/architecture.jpg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/preview/pond.jpg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/preview/rainbow.jpg"
    )
endif()

qt_add_shaders(yourLyrics "amlbg_shaders"
    GLSL "100es,300es,330"
    PREFIX "/shaders"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/assets/shaders"
    FILES
        assets/shaders/amlbg_blur.frag
        assets/shaders/amlbg_rotate.frag
        assets/shaders/plus_lighter.frag
        assets/shaders/lyrics_blend.frag
        assets/shaders/lyrics_cutout.vert
        assets/shaders/lyrics_cutout.frag
        assets/shaders/line_blur.frag
        assets/shaders/progress_bar.frag
        assets/shaders/word_sweep.vert
        assets/shaders/word_sweep.frag
        assets/shaders/solarium_glass.frag
        assets/shaders/menu_lens.frag
        assets/shaders/artwork_mask.frag
        assets/shaders/extended_artwork.frag
        assets/shaders/numeric_text.vert
        assets/shaders/numeric_text.frag
        assets/shaders/share_pill.frag
        assets/shaders/share_stage_mask.frag
        assets/shaders/soft_shadow.frag
        assets/shaders/header_blur.frag
        assets/shaders/mini_blur.frag
        assets/shaders/header_blur_composite.frag
        assets/shaders/marquee_fade.frag
        assets/shaders/default_300es.vert
        assets/shaders/amlbg_flat.frag
)

# These need OpenGL ES 3.0 (integer maths, texel fetches).
qt_add_shaders(yourLyrics "es3_shaders"
    GLSL "300es,330"
    PREFIX "/shaders"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/assets/shaders"
    FILES
        assets/shaders/amlbg_pinch.vert
        assets/shaders/amlbg_pinch.frag
        assets/shaders/hello_glass.frag
)

file(GLOB AMLBG_MESHES "${CMAKE_CURRENT_SOURCE_DIR}/assets/amlbg/*.png")
qt_add_resources(yourLyrics "amlbg_meshes"
    PREFIX "/amlbg"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/assets/amlbg"
    FILES ${AMLBG_MESHES}
)

# Qt-only icon assets
qt_add_resources(yourLyrics "qt_assets"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/assets"
    FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/skip-arrow.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/install-folder.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/airplay.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/next.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/pause.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/play.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/previous.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/repeat.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/shuffle.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/speaker.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/pronunciation.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/translation.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/translate.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-explicit.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-min.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-1.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-2.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-3.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-4.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/ios-queue.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/ios-device.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/star.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/star-filled.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.icon/Assets/icon.svg"
)

qt_add_resources(yourLyrics "qml_sources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}"
    FILES
        qml/Main.qml
        qml/Theme.qml
        qml/player/ElasticSlider.qml
        qml/player/ExtendedArtwork.qml
        qml/player/ProgressiveBlur.qml
        qml/chrome/Backdrop.qml
        qml/chrome/IosBottomBar.qml
        qml/chrome/LyricsPill.qml
        qml/chrome/MiniPlayer.qml
        qml/chrome/ResizeHandles.qml
        qml/chrome/VolumePill.qml
        qml/chrome/WallpaperWindows.qml
        qml/chrome/WindowChrome.qml
        qml/lyrics/LyricsColumn.qml
        qml/lyrics/LyricsSpinner.qml
        qml/player/AnimatedArtworkLayer.qml
        qml/player/InlineVolumeBar.qml
        qml/player/MarqueeLabel.qml
        qml/player/MetadataMenu.qml
        qml/player/PlaybackMotion.js
        qml/player/PlayerColumn.qml
        qml/player/ProgressBar.qml
        qml/player/TransportControls.qml
        qml/solarium/GlassPillSurface.qml
        qml/solarium/LiquidGlassSlider.qml
        qml/solarium/LiquidGlassSwitch.qml
        qml/solarium/LiquidGlassView.qml
        qml/solarium/MenuMorph.js
        qml/solarium/SoftShadow.qml
        qml/solarium/SolariumMaterials.js
        qml/solarium/SolariumSprings.js
        qml/ui/AlertView.qml
        qml/ui/HelloScreen.qml
        qml/ui/HelloInk.qml
        qml/ui/HelloSetup.qml
        qml/ui/LyricsSheet.qml
        qml/ui/MenuView.qml
        qml/ui/SettingsSheet.qml
        qml/ui/ShareLyricsSheet.qml
        qml/ui/TvSettingsView.qml
        qml/ui/SheetView.qml
        qml/ui/UpdateCard.qml
        qml/ui/UpdateSheet.qml
        qml/installer/InstallerWindow.qml
)

if(ANDROID)
    target_sources(yourLyrics PRIVATE
        src/media/androidmediabackend.cpp
        src/media/androidmediabackend.h
    )
else()
    target_sources(yourLyrics PRIVATE
        src/media/mediaremotebackend.cpp
        src/media/mediaremotebackend.h
    )
endif()

target_sources(yourLyrics PRIVATE
    src/ui/wallpaperhost.cpp
    src/ui/wallpaperhost.h
)
if(APPLE)
    enable_language(OBJCXX)
    target_sources(yourLyrics PRIVATE src/ui/wallpaperhost_mac.mm)
    target_link_libraries(yourLyrics PRIVATE "-framework AppKit")
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND NOT ANDROID)
    # Desktop wallpaper mode: X11 via xcb, Wayland via layer-shell (both optional)
    find_package(PkgConfig QUIET)
    if(PkgConfig_FOUND)
        pkg_check_modules(XCB QUIET IMPORTED_TARGET xcb)
    endif()
    if(XCB_FOUND)
        target_link_libraries(yourLyrics PRIVATE PkgConfig::XCB)
        target_compile_definitions(yourLyrics PRIVATE YOURLYRICS_HAVE_XCB=1)
    endif()
    find_package(LayerShellQt 6 CONFIG QUIET)
    if(LayerShellQt_FOUND)
        target_link_libraries(yourLyrics PRIVATE LayerShellQt::Interface)
        target_compile_definitions(yourLyrics PRIVATE YOURLYRICS_HAVE_LAYERSHELLQT=1)
    endif()
endif()

if(WIN32)
    add_executable(yourLyricsLoudness vendor/windows-loudness/main.cpp)
    set_target_properties(yourLyricsLoudness PROPERTIES AUTOMOC OFF)
    target_link_libraries(yourLyricsLoudness PRIVATE ole32 uuid)
    add_dependencies(yourLyrics yourLyricsLoudness)
    target_sources(yourLyrics PRIVATE
        src/media/windowsmediasession.cpp
        src/media/windowsmediasession.h
        assets/windows/yourLyrics.rc
    )
    qt_add_resources(yourLyrics "windows_media_helper"
        PREFIX "/windows-media"
        BASE "${CMAKE_CURRENT_SOURCE_DIR}/vendor/windows-media"
        FILES "${CMAKE_CURRENT_SOURCE_DIR}/vendor/windows-media/smtc.ps1"
    )
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    find_package(Qt6 REQUIRED COMPONENTS DBus)
    target_sources(yourLyrics PRIVATE
        src/media/linuxmediasession.cpp
        src/media/linuxmediasession.h
    )
    target_link_libraries(yourLyrics PRIVATE Qt6::DBus)
endif()

target_link_libraries(yourLyrics PRIVATE
    Qt6::Quick
    Qt6::Svg
    Qt6::Network
)
if(NOT APPLE)
    target_link_libraries(yourLyrics PRIVATE yourLyricsSharedAssets)
endif()

target_precompile_headers(yourLyrics PRIVATE
    <QColor>
    <QElapsedTimer>
    <QHash>
    <QImage>
    <QJsonArray>
    <QJsonDocument>
    <QJsonObject>
    <QNetworkAccessManager>
    <QNetworkReply>
    <QObject>
    <QPointer>
    <QQmlEngine>
    <QQuickItem>
    <QQuickWindow>
    <QString>
    <QTimer>
    <QUrl>
    <QVariant>
    <QVector>
)

if(NOT ANDROID)
    target_compile_definitions(yourLyrics PRIVATE
        YOURLYRICS_DEV_QML_DIR="${CMAKE_CURRENT_SOURCE_DIR}/qml"
    )
endif()

if(TARGET Qt6::QuickEffects)
    target_link_libraries(yourLyrics PRIVATE Qt6::QuickEffects)
endif()

if(TARGET Qt6::Multimedia)
    target_link_libraries(yourLyrics PRIVATE Qt6::Multimedia)
    target_compile_definitions(yourLyrics PRIVATE HAVE_QT_MULTIMEDIA=1)
endif()

if(ANDROID)
    # A two-part version such as 27.0 leaves the patch number empty.
    if(NOT PROJECT_VERSION_PATCH)
        set(PROJECT_VERSION_PATCH 0)
    endif()
    math(EXPR ANDROID_VERSION_CODE "${PROJECT_VERSION_MAJOR} * 10000 + ${PROJECT_VERSION_MINOR} * 100 + ${PROJECT_VERSION_PATCH}")
    set_target_properties(yourLyrics PROPERTIES
        QT_ANDROID_PACKAGE_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/android"
        QT_ANDROID_PACKAGE_NAME "com.nurislamaibekuly.yourlyrics"
        QT_ANDROID_APP_NAME "yourLyrics"
        QT_ANDROID_MIN_SDK_VERSION 28
        QT_ANDROID_TARGET_SDK_VERSION 36
        QT_ANDROID_COMPILE_SDK_VERSION 36
        QT_ANDROID_VERSION_NAME "${PROJECT_VERSION}"
        QT_ANDROID_VERSION_CODE "${ANDROID_VERSION_CODE}"
    )
endif()

if(APPLE)
    target_link_libraries(yourLyrics PRIVATE
        "-framework CoreFoundation"
        "-framework CoreGraphics"
        "-framework ImageIO"
    )
    set(ICON_COMPILED_DIR "${CMAKE_CURRENT_BINARY_DIR}/icon_compiled")
    set(ICON_ASSETS_CAR "${ICON_COMPILED_DIR}/Assets.car")
    set(ICON_ICNS "${ICON_COMPILED_DIR}/icon.icns")
    add_custom_command(
        OUTPUT "${ICON_ASSETS_CAR}" "${ICON_ICNS}"
        COMMAND bash "${CMAKE_CURRENT_SOURCE_DIR}/scripts/compile-macos-icon.sh"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.icon"
            "${ICON_COMPILED_DIR}"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/Assets.car"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.icns"
        DEPENDS
            "${CMAKE_CURRENT_SOURCE_DIR}/scripts/compile-macos-icon.sh"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.icon/icon.json"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.icon/Assets/icon.svg"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/Assets.car"
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.icns"
        COMMENT "Compiling assets/icon.icon into Assets.car and icon.icns"
    )
    add_custom_target(yourLyricsMacIcon DEPENDS "${ICON_ASSETS_CAR}" "${ICON_ICNS}")
    add_dependencies(yourLyrics yourLyricsMacIcon)
    add_custom_command(TARGET yourLyrics POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E make_directory
            "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${ICON_ASSETS_CAR}"
            "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/Assets.car"
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "${ICON_ICNS}"
            "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/icon.icns"
        COMMENT "Bundling Assets.car and icon.icns into yourLyrics.app"
    )
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/vendor/mediaremote-adapter")
        add_custom_command(TARGET yourLyrics POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor"
            COMMAND ${CMAKE_COMMAND} -E copy_directory
                "${CMAKE_CURRENT_SOURCE_DIR}/vendor/mediaremote-adapter"
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/mediaremote-adapter"
            COMMENT "Bundling mediaremote-adapter into app resources"
        )
    endif()
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/vendor/loudness-tap/build/loudness-tap")
        add_custom_command(TARGET yourLyrics POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/loudness-tap"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${CMAKE_CURRENT_SOURCE_DIR}/vendor/loudness-tap/build/loudness-tap"
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/loudness-tap/loudness-tap"
            COMMENT "Bundling loudness-tap helper into app resources"
        )
    endif()
endif()

set_target_properties(yourLyrics PROPERTIES
    MACOSX_BUNDLE TRUE
    MACOSX_BUNDLE_INFO_PLIST "${CMAKE_CURRENT_SOURCE_DIR}/Info.plist.in"
    MACOSX_BUNDLE_BUNDLE_NAME "yourLyrics"
    MACOSX_BUNDLE_GUI_IDENTIFIER "com.nurislamaibekuly.yourlyrics"
    MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}"
    MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}"
    WIN32_EXECUTABLE TRUE
)

# Opt-in native UI regression runner; normal builds contain no test harness.
option(YOURLYRICS_BUILD_UI_CHECKS "Build the Qt application with native UI checks" OFF)
if(YOURLYRICS_BUILD_UI_CHECKS)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    target_sources(yourLyrics PRIVATE tests/uichecks.cpp)
    target_link_libraries(yourLyrics PRIVATE Qt6::Test)
    set_source_files_properties(src/main.cpp PROPERTIES COMPILE_DEFINITIONS "main=yourLyricsApplicationMain")
endif()

option(YOURLYRICS_BUILD_MPRIS_CHECK "Test the Linux media backend against a fake player" OFF)
if(YOURLYRICS_BUILD_MPRIS_CHECK)
    find_package(Qt6 REQUIRED COMPONENTS DBus Test)
    add_executable(yourLyricsMprisCheck
        tests/mprischeck.cpp
        src/media/linuxmediasession.cpp
        src/media/linuxmediasession.h
    )
    target_include_directories(yourLyricsMprisCheck PRIVATE src/media)
    target_link_libraries(yourLyricsMprisCheck PRIVATE Qt6::DBus Qt6::Network Qt6::Test)
    enable_testing()
    add_test(NAME MprisCheck COMMAND yourLyricsMprisCheck)
endif()

# Re-sign the bundle ad hoc after every build. Relinking re-signs only the
# executable, which breaks a bundle that was signed before and macOS then
# kills it at launch ("Code Signature Invalid"). Added last so it runs after
# every other POST_BUILD step that copies files into the bundle.
if(APPLE AND NOT IOS)
    add_custom_command(TARGET yourLyrics POST_BUILD
        COMMAND codesign --force --deep --sign - "$<TARGET_BUNDLE_DIR:yourLyrics>"
        COMMENT "Ad hoc signing yourLyrics.app"
        VERBATIM
    )
endif()
