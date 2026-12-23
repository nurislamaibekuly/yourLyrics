#pragma once

#include <QQuickImageProvider>

// "image://appicon/<app id>": the icon of a music app. No image when the platform has none
// to give, and QML shows a note instead.
class AppIconProvider final : public QQuickImageProvider
{
public:
    AppIconProvider() : QQuickImageProvider(QQuickImageProvider::Image) {}
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};

#ifdef Q_OS_MACOS
QImage macAppIcon(const QString &bundleId, int side);
#endif
