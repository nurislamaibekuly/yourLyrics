import QtQuick

// Facts about this run for Developer options: graphics backend, platform and
// a report that can be pasted into a bug report.
Item {
    id: info
    visible: false

    property string appVersion: ""

    readonly property bool openGles: GraphicsInfo.api === GraphicsInfo.OpenGL
        && GraphicsInfo.renderableType === GraphicsInfo.SurfaceFormatOpenGLES
    readonly property string graphics: {
        switch (GraphicsInfo.api) {
        case GraphicsInfo.OpenGL:
            return (openGles ? "OpenGL ES " : "OpenGL ") + GraphicsInfo.majorVersion + "." + GraphicsInfo.minorVersion
        case GraphicsInfo.Vulkan: return "Vulkan"
        case GraphicsInfo.Metal: return "Metal"
        case GraphicsInfo.Direct3D11: return "Direct3D 11"
        case GraphicsInfo.Software: return "Software"
        default: return "Unknown"
        }
    }

    function report() {
        return [
            "yourLyrics " + appVersion,
            "OS: " + Qt.platform.os + " (" + Qt.platform.pluginName + ")",
            "Qt: " + Qt.version,
            "Graphics: " + graphics,
            "Screen: " + Screen.width + "x" + Screen.height + " @" + Screen.devicePixelRatio + "x"
        ].join("\n")
    }
}
