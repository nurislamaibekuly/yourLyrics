cmake_minimum_required(VERSION 3.21)

project(yourLyricsQt VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.8 REQUIRED COMPONENTS Quick QuickEffects Svg)

qt_standard_project_setup(REQUIRES 6.8)

qt_add_executable(yourLyricsQt
    src/main.cpp
    src/mocknowplaying.cpp
    src/mocknowplaying.h
)

# Shared assets that already live in the Electron tree: bundled SF Pro faces,
# the traffic-light glyphs, the lyrics/translate icons and fallback artwork.
qt_add_resources(yourLyricsQt "shared_assets"
    PREFIX "/shared"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/../assets"
    FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/fonts/SF-Pro-Display-Regular.otf"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/fonts/SF-Pro-Display-Medium.otf"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/fonts/SF-Pro-Display-Semibold.otf"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/fonts/SF-Pro-Display-Bold.otf"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/fonts/SF-Pro-Display-Heavy.otf"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/fallback.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icon.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/dots.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/lyricson.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/lyricsoff.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/translation.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/window-close.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/window-minimize.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/window-maximize.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/window-restore.png"
        "${CMAKE_CURRENT_SOURCE_DIR}/../assets/icons/window-pin.png"
)

# Qt-only assets: the transport glyphs, volume icons and demo album covers.
qt_add_resources(yourLyricsQt "qt_assets"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}/assets"
    FILES
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/airplay.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/next.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/pause.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/play.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/previous.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/repeat.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/shuffle.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/speaker.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/icons/translate.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/shaders/lyrics_cutout.frag.qsb"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/shaders/lyrics_cutout.vert.qsb"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/demo/afterglow.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/demo/glasshouse.svg"
        "${CMAKE_CURRENT_SOURCE_DIR}/assets/demo/lowtide.svg"
)

qt_add_resources(yourLyricsQt "qml_sources"
    PREFIX "/"
    BASE "${CMAKE_CURRENT_SOURCE_DIR}"
    FILES
        qml/Main.qml
        qml/Theme.qml
        qml/Backdrop.qml
        qml/WindowChrome.qml
        qml/PlayerColumn.qml
        qml/MarqueeLabel.qml
        qml/ProgressBar.qml
        qml/TransportControls.qml
        qml/LyricsColumn.qml
        qml/LyricsPill.qml
        qml/VolumePill.qml
        qml/MetadataMenu.qml
        qml/ResizeHandles.qml
)

target_link_libraries(yourLyricsQt PRIVATE
    Qt6::Quick
    Qt6::QuickEffects
    Qt6::Svg
)

set_target_properties(yourLyricsQt PROPERTIES
    MACOSX_BUNDLE TRUE
    MACOSX_BUNDLE_BUNDLE_NAME "yourLyrics"
    MACOSX_BUNDLE_GUI_IDENTIFIER "com.nurislamaibekuly.yourlyrics.qt"
    MACOSX_BUNDLE_BUNDLE_VERSION "${PROJECT_VERSION}"
    MACOSX_BUNDLE_SHORT_VERSION_STRING "${PROJECT_VERSION}"
    WIN32_EXECUTABLE TRUE
)
