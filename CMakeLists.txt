cmake_minimum_required(VERSION 3.21)

project(yourLyrics VERSION 27.3 LANGUAGES CXX)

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
    src/lyrics/artistmatch.cpp
    src/lyrics/artistmatch.h
    src/lyrics/lyricsprovider.cpp
    src/lyrics/lyricsprovider.h
    src/lyrics/lyricssprings.cpp
    src/lyrics/lyricssprings.h
    src/lyrics/lyricsspringengine.cpp
    src/lyrics/lyricsspringengine.h
    src/lyrics/sharelyricsexporter.cpp
    src/lyrics/sharelyricsexporter.h
    src/devices/devicesync.cpp
    src/devices/devicesync.h
    src/devices/lightshow.cpp
    src/devices/lightshow.h
    src/media/animatedartprovider.cpp
    src/media/animatedartprovider.h
    src/media/catalogsearch.h
    src/media/wideartprovider.cpp
    src/media/wideartprovider.h
    src/media/artworkprovider.cpp
    src/media/artworkprovider.h
    src/media/loudnesstap.cpp
    src/media/loudnesstap.h
    src/media/singmode.cpp
    src/media/singmode.h
    src/media/singmodel.cpp
    src/media/singmodel.h
    src/media/songfiles.cpp
    src/media/songfiles.h
    src/media/favorites.cpp
    src/media/favorites.h
    src/media/playhistory.cpp
    src/media/playhistory.h
    src/ui/appiconprovider.cpp
    src/ui/appiconprovider.h
    src/ui/helloimageprovider.cpp
    src/ui/helloimageprovider.h
    src/ui/motioncurves.cpp
    src/ui/motioncurves.h
    src/ui/ashcode.cpp
    src/ui/ashcode.h
    src/ui/qrcode.h
    src/ui/numerictextitem.cpp
    src/ui/numerictextitem.h
    src/ui/windowcontroller.cpp
    src/ui/windowcontroller.h
)

target_include_directories(yourLyrics PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
)

# Test builds made by scripts/insider/insider.sh.
set(YOURLYRICS_INSIDER_VERSION "" CACHE STRING "Version of an insider build, for example 27.0.2-insider.1")
set(YOURLYRICS_INSIDER_FEED "" CACHE STRING "Address of the insider builds' update list")
if(YOURLYRICS_INSIDER_VERSION AND YOURLYRICS_INSIDER_FEED)
    target_compile_definitions(yourLyrics PRIVATE
        YOURLYRICS_INSIDER_VERSION="${YOURLYRICS_INSIDER_VERSION}"
        YOURLYRICS_INSIDER_FEED="${YOURLYRICS_INSIDER_FEED}"
    )
endif()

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
            "${CMAKE_CURRENT_SOURCE_DIR}/assets/fonts/SF-Arabic-Rounded.ttf"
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
        assets/shaders/amlbg_tvos_layers.frag
        assets/shaders/amlbg_tvos_blur.frag
        assets/shaders/amlbg_tvos.frag
        assets/shaders/oldmac_layers.frag
        assets/shaders/oldmac.frag
        assets/shaders/oldmac_bar.frag
        assets/shaders/blend_text.frag
        assets/shaders/plus_lighter.frag
        assets/shaders/lyrics_blend.frag
        assets/shaders/lyrics_cutout.vert
        assets/shaders/lyrics_cutout.frag
        assets/shaders/line_blur.frag
        assets/shaders/progress_bar.frag
        assets/shaders/elastic_slider.frag
        assets/shaders/playing_bars.frag
        assets/shaders/soft_region.frag
        assets/shaders/word_sweep.vert
        assets/shaders/word_sweep.frag
        assets/shaders/solarium_glass.frag
        assets/shaders/tab_lens.frag
        assets/shaders/menu_lens.frag
        assets/shaders/artwork_mask.frag
        assets/shaders/immersive_artwork.frag
        assets/shaders/wide_artwork.frag
        assets/shaders/immersive_open.frag
        assets/shaders/immersive_glow.frag
        assets/shaders/extended_artwork.frag
        assets/shaders/numeric_text.vert
        assets/shaders/numeric_text.frag
        assets/shaders/share_pill.frag
        assets/shaders/share_stage_mask.frag
        assets/shaders/soft_shadow.frag
        assets/shaders/smooth_rect.frag
        assets/shaders/header_blur.frag
        assets/shaders/mini_blur.frag
        assets/shaders/tv_down.frag
        assets/shaders/floating_words.frag
        assets/shaders/floating_pill.frag
        assets/shaders/tv_material.frag
        assets/shaders/header_blur_composite.frag
        assets/shaders/marquee_fade.frag
        assets/shaders/cover_melt.frag
        assets/shaders/glow_sweep.frag
        assets/shaders/wave_glow.frag
        assets/shaders/ambient_drift.frag
        assets/shaders/ambient_vinyl.frag
        assets/shaders/ambient_night.frag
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
        assets/shaders/amlbg_tvos.vert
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
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-music-mic.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-music-note.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sf-sparkle.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-about.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-appearance.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-artwork.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-developer.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-devices.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-download.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-file.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-glass.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-lights.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-lyrics.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-mini.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-motion.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-looks.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-recap.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-star.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-gear.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-buttons.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-resync.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-clock.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-pencil.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-people.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-pin.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-plus.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-pronounce.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-sources.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-storage.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/sym-text.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-min.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-1.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-2.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-3.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/volume-max-4.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/ios-queue.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/music-notes.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/lyrics-lit.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/oldmac-skip.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/oldmac-play.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/oldmac-pause.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/oldmac-lyrics.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/ios-device.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/star.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/phone-play.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/phone-pause.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/phone-skip.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/phone-dots.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/star-filled.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icon.icon/Assets/icon.svg"
)

qt_add_resources(yourLyrics "qml_sources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}"
    FILES
        qml/Main.qml
        qml/Theme.qml
        qml/ambient/AmbientView.qml
        qml/player/ElasticSlider.qml
        qml/player/ExtendedArtwork.qml
        qml/player/ImmersiveArtworkBlur.qml
        qml/player/ProgressiveBlur.qml
        qml/chrome/Backdrop.qml
        qml/chrome/TvBackdrop.qml
        qml/chrome/OldMacBackdrop.qml
        qml/chrome/TvInfoButton.qml
        qml/lyrics/TvLyricTime.qml
        qml/chrome/IosBottomBar.qml
        qml/chrome/LyricsPill.qml
        qml/chrome/SingControl.qml
        qml/chrome/WaveGlow.qml
        qml/chrome/MiniPlayer.qml
        qml/chrome/ResizeHandles.qml
        qml/chrome/VolumePill.qml
        qml/chrome/AirplayButton.qml
        qml/chrome/WallpaperWindows.qml
        qml/chrome/WindowChrome.qml
        qml/lyrics/FloatingLyrics.qml
        qml/lyrics/FloatingWords.qml
        qml/lyrics/LyricsColumn.qml
        qml/lyrics/LyricsSpinner.qml
        qml/lyrics/Sung.js
        qml/player/AnimatedArtworkLayer.qml
        qml/player/WideArtwork.qml
        qml/player/CoverImage.qml
        qml/player/HeldVideo.qml
        qml/player/InlineVolumeBar.qml
        qml/player/MarqueeLabel.qml
        qml/player/FavoriteButton.qml
        qml/player/MetadataMenu.qml
        qml/player/PlaybackMotion.js
        qml/player/PlayerColumn.qml
        qml/player/ProgressBar.qml
        qml/player/SweepLabel.qml
        qml/player/PlayingBars.qml
        qml/player/TransportControls.qml
        qml/solarium/GlassPillSurface.qml
        qml/solarium/LiquidGlassSlider.qml
        qml/solarium/LiquidGlassSwitch.qml
        qml/solarium/LiquidGlassTabBar.qml
        qml/solarium/LiquidGlassView.qml
        qml/solarium/MenuMorph.js
        qml/solarium/Popover.js
        qml/solarium/SoftShadow.qml
        qml/solarium/SolariumMaterials.js
        qml/solarium/SolariumSprings.js
        qml/ui/AlertView.qml
        qml/ui/AppPicture.qml
        qml/ui/BlendEffect.qml
        qml/ui/ClockDigits.qml
        qml/ui/SyncCodeCard.qml
        qml/ui/FadedText.qml
        qml/ui/GlassTabs.qml
        qml/ui/HelloScreen.qml
        qml/ui/HelloInk.qml
        qml/ui/DebugInfo.qml
        qml/ui/DebugStats.qml
        qml/ui/HelloSetup.qml
        qml/ui/SetupPreview.qml
        qml/ui/LyricsPreview.qml
        qml/ui/LyricsSheet.qml
        qml/ui/SheetGroup.qml
        qml/ui/SymbolTile.qml
        qml/ui/MenuView.qml
        qml/ui/SourceHeader.qml
        qml/ui/SettingsSheet.qml
        qml/ui/ShareLyricsSheet.qml
        qml/ui/FavoritesSheet.qml
        qml/ui/FavoritesView.qml
        qml/ui/RecapSheet.qml
        qml/ui/RecapView.qml
        qml/ui/RecapCard.qml
        qml/ui/TvBlur.qml
        qml/ui/TvSettingsView.qml
        qml/ui/SheetView.qml
        qml/ui/SmoothRect.qml
        qml/ui/SmoothRectBorder.qml
        qml/ui/UpdateCard.qml
        qml/ui/UpdateSheet.qml
        qml/installer/InstallerWindow.qml
)

# Address of the device sync relay (server/sync). People can type their own in Settings.
set(YOURLYRICS_SYNC_SERVER "https://sync.necois.gay" CACHE STRING "Device sync server, such as https://sync.example.com")
target_compile_definitions(yourLyrics PRIVATE YOURLYRICS_SYNC_SERVER="${YOURLYRICS_SYNC_SERVER}")

# Sing mode on Windows and Linux needs ONNX Runtime. The voice model is downloaded by the app.
set(YOURLYRICS_SING_DIR "" CACHE PATH "Folder filled by scripts/fetch-sing-runtime.py")

if(ANDROID)
    target_sources(yourLyrics PRIVATE
        src/media/androidmediabackend.cpp
        src/media/androidmediabackend.h
    )
else()
    target_sources(yourLyrics PRIVATE
        src/media/mediaremotebackend.cpp
        src/media/mediaremotebackend.h
        src/media/systemvolume.cpp
        src/media/systemvolume.h
        src/media/mediasources.cpp
        src/media/mediasources.h
    )
endif()

target_sources(yourLyrics PRIVATE
    src/ui/wallpaperhost.cpp
    src/ui/wallpaperhost.h
)
if(APPLE)
    enable_language(OBJCXX)
    target_sources(yourLyrics PRIVATE src/media/systemvolume_mac.cpp
        src/ui/wallpaperhost_mac.mm src/ui/appiconprovider_mac.mm
        src/ui/controllerinput.cpp src/ui/controllerinput.h src/ui/controllerinput_mac.mm)
    target_compile_definitions(yourLyrics PRIVATE YOURLYRICS_HAVE_CONTROLLERS=1)
    set_source_files_properties(src/ui/controllerinput_mac.mm PROPERTIES
        COMPILE_OPTIONS -fobjc-arc SKIP_PRECOMPILE_HEADERS ON)
    target_link_libraries(yourLyrics PRIVATE "-framework AppKit" "-framework AudioToolbox" "-framework CoreAudio"
        "-framework GameController" "-framework IOKit" "-framework QuartzCore")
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
    # windows.h must not turn std::min and std::max into macros.
    target_compile_definitions(yourLyrics PRIVATE NOMINMAX)
    add_executable(yourLyricsLoudness vendor/windows-loudness/main.cpp)
    set_target_properties(yourLyricsLoudness PROPERTIES AUTOMOC OFF)
    target_link_libraries(yourLyricsLoudness PRIVATE ole32 uuid)
    target_link_libraries(yourLyrics PRIVATE ole32 uuid)
    add_dependencies(yourLyrics yourLyricsLoudness)

    if(YOURLYRICS_SING_DIR)
        add_executable(yourLyricsSing vendor/windows-sing/main.cpp
            vendor/sing-mode/keeping_up.h vendor/sing-mode/spleeter_model.h vendor/sing-mode/spleeter_stream.h)
        set_target_properties(yourLyricsSing PROPERTIES AUTOMOC OFF)
        target_compile_features(yourLyricsSing PRIVATE cxx_std_20)
        target_compile_definitions(yourLyricsSing PRIVATE _WIN32_WINNT=0x0A00 NTDDI_VERSION=0x0A00000B)
        target_include_directories(yourLyricsSing PRIVATE "${YOURLYRICS_SING_DIR}/include")
        target_link_libraries(yourLyricsSing PRIVATE
            "${YOURLYRICS_SING_DIR}/lib/onnxruntime.lib"
            ole32 mmdevapi avrt shell32 runtimeobject uuid user32 winmm)
        add_dependencies(yourLyrics yourLyricsSing)
        add_custom_command(TARGET yourLyricsSing POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${YOURLYRICS_SING_DIR}/lib/onnxruntime.dll" "$<TARGET_FILE_DIR:yourLyricsSing>/onnxruntime.dll"
        )
    endif()
    target_sources(yourLyrics PRIVATE
        src/media/windowsmediasession.cpp
        src/media/windowsmediasession.h
        src/media/systemvolume_win.cpp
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
        src/media/systemvolume_linux.cpp
    )
    target_link_libraries(yourLyrics PRIVATE Qt6::DBus)
    if(YOURLYRICS_SING_DIR)
        find_package(PkgConfig REQUIRED)
        pkg_check_modules(PULSE REQUIRED IMPORTED_TARGET libpulse)
        add_executable(yourLyricsSing vendor/linux-sing/main.cpp
            vendor/sing-mode/keeping_up.h vendor/sing-mode/spleeter_model.h vendor/sing-mode/spleeter_stream.h)
        set_target_properties(yourLyricsSing PROPERTIES
            AUTOMOC OFF
            BUILD_WITH_INSTALL_RPATH ON
            INSTALL_RPATH "$ORIGIN")
        target_compile_features(yourLyricsSing PRIVATE cxx_std_20)
        target_include_directories(yourLyricsSing PRIVATE "${YOURLYRICS_SING_DIR}/include")
        target_link_libraries(yourLyricsSing PRIVATE
            "${YOURLYRICS_SING_DIR}/lib/libonnxruntime.so.1" PkgConfig::PULSE pthread)
        add_dependencies(yourLyrics yourLyricsSing)
        add_custom_command(TARGET yourLyricsSing POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "${YOURLYRICS_SING_DIR}/lib/libonnxruntime.so.1" "$<TARGET_FILE_DIR:yourLyricsSing>/libonnxruntime.so.1"
        )
    endif()
endif()

target_link_libraries(yourLyrics PRIVATE
    Qt6::Quick
    Qt6::Svg
    Qt6::Network
)
if(NOT APPLE)
    target_link_libraries(yourLyrics PRIVATE yourLyricsSharedAssets)
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND NOT ANDROID)
    # The packaged app has to find its asset library in its own folder.
    set_target_properties(yourLyrics PROPERTIES BUILD_RPATH "$ORIGIN")
endif()

# Game controllers. The Mac has Apple's framework; Windows and Linux get SDL, linked in
# with nothing but its controller part.
option(YOURLYRICS_BUILD_CONTROLLER_CHECK "Test the SDL controller input with virtual controllers" OFF)
set(YOURLYRICS_USE_SDL OFF)
if(WIN32 OR (CMAKE_SYSTEM_NAME STREQUAL "Linux" AND NOT ANDROID))
    set(YOURLYRICS_USE_SDL ON)
endif()
function(yourlyrics_add_sdl)
    include(FetchContent)
    if(POLICY CMP0135)
        cmake_policy(SET CMP0135 NEW)
    endif()
    set(CMAKE_AUTOMOC OFF)
    set(SDL_SHARED OFF)
    set(SDL_STATIC ON)
    set(SDL_TEST_LIBRARY OFF)
    set(SDL_INSTALL OFF)
    set(SDL_UNINSTALL OFF)
    foreach(part AUDIO VIDEO GPU RENDER CAMERA HAPTIC POWER SENSOR DIALOG TRAY)
        set(SDL_${part} OFF)
    endforeach()
    # Without a window part, SDL on Linux wants to hear that this is on purpose.
    set(SDL_UNIX_CONSOLE_BUILD ON)
    set(SDL_VIRTUAL_JOYSTICK ${YOURLYRICS_BUILD_CONTROLLER_CHECK})
    FetchContent_Declare(SDL3
        URL https://github.com/libsdl-org/SDL/releases/download/release-3.4.22/SDL3-3.4.22.tar.gz
        URL_HASH SHA256=60311d7eb782ba4db8dcf29c01c25e04071973a464a31dd96016dcdbe3ec9427
    )
    FetchContent_MakeAvailable(SDL3)
endfunction()
if(YOURLYRICS_USE_SDL OR YOURLYRICS_BUILD_CONTROLLER_CHECK)
    yourlyrics_add_sdl()
endif()
if(YOURLYRICS_USE_SDL)
    target_sources(yourLyrics PRIVATE
        src/ui/controllerinput.cpp src/ui/controllerinput.h src/ui/controllerinput_sdl.cpp)
    target_compile_definitions(yourLyrics PRIVATE YOURLYRICS_HAVE_CONTROLLERS=1)
    target_link_libraries(yourLyrics PRIVATE SDL3::SDL3-static)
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
    # For choosing a file with the system's picker.
    if(NOT TARGET Qt6::CorePrivate)
        find_package(Qt6 REQUIRED COMPONENTS CorePrivate)
    endif()
    target_link_libraries(yourLyrics PRIVATE Qt6::CorePrivate)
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
    if(NOT IOS)
        enable_language(OBJCXX)
        add_executable(yourLyricsLoudnessTap vendor/loudness-tap/main.mm vendor/loudness-common/analyzer.h)
        set_target_properties(yourLyricsLoudnessTap PROPERTIES
            OUTPUT_NAME loudness-tap
            RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/loudness-tap"
            AUTOMOC OFF
            OBJCXX_STANDARD 20
        )
        target_compile_options(yourLyricsLoudnessTap PRIVATE -fobjc-arc -O2 -mmacosx-version-min=14.2)
        target_link_options(yourLyricsLoudnessTap PRIVATE -mmacosx-version-min=14.2)
        target_link_libraries(yourLyricsLoudnessTap PRIVATE
            "-framework Accelerate" "-framework AppKit" "-framework CoreAudio" "-framework Foundation")
        add_dependencies(yourLyrics yourLyricsLoudnessTap)
        add_custom_command(TARGET yourLyrics POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/loudness-tap"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:yourLyricsLoudnessTap>"
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/loudness-tap/loudness-tap"
            COMMENT "Bundling loudness-tap helper into app resources"
        )
        # Lists the apps that play music. A library, because the system's perl loads it.
        enable_language(OBJC)
        add_library(yourLyricsMediaSources MODULE vendor/media-sources/main.m)
        set_target_properties(yourLyricsMediaSources PROPERTIES
            OUTPUT_NAME media-sources
            PREFIX ""
            SUFFIX ".dylib"
            LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/media-sources"
            AUTOMOC OFF
        )
        target_compile_options(yourLyricsMediaSources PRIVATE -fobjc-arc -O2 -Wall)
        target_link_libraries(yourLyricsMediaSources PRIVATE
            "-framework CoreServices" "-framework Foundation")
        add_dependencies(yourLyrics yourLyricsMediaSources)
        add_custom_command(TARGET yourLyrics POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/media-sources"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:yourLyricsMediaSources>"
                "${CMAKE_CURRENT_SOURCE_DIR}/vendor/media-sources/media-sources.pl"
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/media-sources"
            COMMENT "Bundling media-sources helper into app resources"
        )
        add_executable(yourLyricsSingMode vendor/sing-mode/main.mm
            vendor/sing-mode/auto_mix.h vendor/sing-mode/quiet_player.h vendor/sing-mode/vocal_filter.h)
        set_target_properties(yourLyricsSingMode PROPERTIES
            OUTPUT_NAME sing-mode
            RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/sing-mode"
            AUTOMOC OFF
            OBJCXX_STANDARD 20
        )
        target_compile_options(yourLyricsSingMode PRIVATE -fobjc-arc -mmacosx-version-min=14.2)
        target_link_options(yourLyricsSingMode PRIVATE -mmacosx-version-min=14.2)
        target_link_libraries(yourLyricsSingMode PRIVATE
            "-framework AppKit" "-framework AudioToolbox" "-framework CoreAudio" "-framework CoreServices"
            "-framework Foundation")
        add_dependencies(yourLyrics yourLyricsSingMode)
        add_custom_command(TARGET yourLyrics POST_BUILD
            COMMAND ${CMAKE_COMMAND} -E make_directory
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/sing-mode"
            COMMAND ${CMAKE_COMMAND} -E copy_if_different
                "$<TARGET_FILE:yourLyricsSingMode>"
                "$<TARGET_BUNDLE_CONTENT_DIR:yourLyrics>/Resources/vendor/sing-mode/sing-mode"
            COMMENT "Bundling sing-mode helper into app resources"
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

if(YOURLYRICS_BUILD_CONTROLLER_CHECK)
    find_package(Qt6 REQUIRED COMPONENTS Test)
    add_executable(yourLyricsControllerCheck
        tests/controllercheck.cpp
        src/ui/controllerinput.cpp
        src/ui/controllerinput.h
        src/ui/controllerinput_sdl.cpp
    )
    target_include_directories(yourLyricsControllerCheck PRIVATE src/ui)
    target_link_libraries(yourLyricsControllerCheck PRIVATE Qt6::Gui Qt6::Test SDL3::SDL3-static)
    enable_testing()
    add_test(NAME ControllerCheck COMMAND yourLyricsControllerCheck)
    set_tests_properties(ControllerCheck PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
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
