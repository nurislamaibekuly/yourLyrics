import QtQuick

// A layer effect that blends dimmed text with what is behind it.
ShaderEffect {
    vertexShader: "qrc:/shaders/default_300es.vert.qsb"
    fragmentShader: "qrc:/shaders/blend_text.frag.qsb"
}
