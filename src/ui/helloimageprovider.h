#pragma once

#include <QQuickImageProvider>

// Static data textures for the first-launch Hello screen's Liquid Glass shader
// (qml/ui/HelloScreen.qml, assets/shaders/hello_glass.frag):
//
//   image://hello/curve     513x7 table of the sampled "hello" stroke: base
//                           vertices, bounce directions, birth times, pacing
//                           and per-chunk bounds, 16 bits per value in R/G.
//   image://hello/icon-sdf  512x512 signed distance field of the app icon:
//                           distance in R/G (16 bits), gradient angle in B.
//
// Values are packed into 8-bit RGB (alpha stays opaque) so the shader can read
// them exactly with texelFetch on every graphics backend.
class HelloImageProvider : public QQuickImageProvider
{
public:
    HelloImageProvider();

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
