#include "appiconprovider.h"

#include <QIcon>
#include <QUrl>

QImage AppIconProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const QString app = QUrl::fromPercentEncoding(id.toUtf8());
    const int side = requestedSize.width() > 0 ? qMin(requestedSize.width(), 512) : 128;
    QImage image;
#if defined(Q_OS_MACOS)
    image = macAppIcon(app, side);
#elif defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // Most players name their icon after themselves, some with a suffix or reversed domain.
    for (const QString &name : {app, app.toLower(), app + QStringLiteral("-client"), app.section(QLatin1Char('.'), -1)}) {
        if (QIcon::hasThemeIcon(name)) {
            image = QIcon::fromTheme(name).pixmap(side, side).toImage();
            break;
        }
    }
#endif
    if (size)
        *size = image.size();
    return image;
}
