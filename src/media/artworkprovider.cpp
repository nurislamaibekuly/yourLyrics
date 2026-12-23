#include "artworkprovider.h"

#include <QColorSpace>
#include <QDebug>
#include <QCryptographicHash>
#include <QFile>
#include <QMutexLocker>

#include <algorithm>
#include <cstdlib>

#ifdef Q_OS_MACOS
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#endif

ArtworkImageProvider::ArtworkImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage ArtworkImageProvider::decode(const QByteArray &bytes)
{
    if (bytes.isEmpty())
        return {};

    // Try Qt's built-in decoders first (JPEG, PNG, WebP) and normalize ICC
    // profiles (e.g. Display P3) to sRGB for consistent color management.
    QImage img = QImage::fromData(bytes);
    if (!img.isNull()) {
        if (img.colorSpace().isValid() && img.colorSpace() != QColorSpace::SRgb)
            img.convertToColorSpace(QColorSpace::SRgb);
        return img.convertToFormat(QImage::Format_RGBA8888_Premultiplied);
    }

#ifdef Q_OS_MACOS
    // Fallback to macOS ImageIO (natively handles TIFF, HEIC, AVIF, etc. from Apple Music)
    CFDataRef cfData = CFDataCreate(kCFAllocatorDefault,
                                    reinterpret_cast<const UInt8 *>(bytes.constData()),
                                    bytes.size());
    if (!cfData)
        return {};

    CGImageSourceRef source = CGImageSourceCreateWithData(cfData, nullptr);
    CFRelease(cfData);
    if (!source)
        return {};

    CGImageRef cgImg = CGImageSourceCreateImageAtIndex(source, 0, nullptr);
    CFRelease(source);
    if (!cgImg)
        return {};

    const size_t w = CGImageGetWidth(cgImg);
    const size_t h = CGImageGetHeight(cgImg);
    QImage out;
    if (w > 0 && h > 0 && w <= 4096 && h <= 4096) {
        out = QImage(static_cast<int>(w), static_cast<int>(h), QImage::Format_RGBA8888_Premultiplied);
        out.fill(Qt::transparent);
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef ctx = CGBitmapContextCreate(
            out.bits(), w, h, 8, out.bytesPerLine(), cs,
            static_cast<uint32_t>(kCGImageAlphaPremultipliedLast)
                | static_cast<uint32_t>(kCGBitmapByteOrder32Big));
        CGColorSpaceRelease(cs);
        if (ctx) {
            CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cgImg);
            CGContextRelease(ctx);
        } else {
            out = QImage();
        }
    }
    CGImageRelease(cgImg);
    return out;
#else
    return {};
#endif
}

const ArtworkImageProvider::Stored *ArtworkImageProvider::find(const QByteArray &hash) const
{
    for (const Stored &stored : m_history) {
        if (stored.hash == hash)
            return &stored;
    }
    return nullptr;
}

QString ArtworkImageProvider::store(const QByteArray &hash, const QImage &image, double lean)
{
    ++m_revision;
    m_history.append({m_revision, hash, image, lean});
    while (m_history.size() > 6)
        m_history.removeFirst();
    qInfo() << "[artwork] stored rev=" << m_revision << "size=" << image.size() << "history=" << m_history.size();
    return QStringLiteral("image://artwork/%1").arg(m_revision);
}

QString ArtworkImageProvider::setArtworkBytes(const QByteArray &bytes)
{
    const QByteArray hash = QCryptographicHash::hash(bytes, QCryptographicHash::Sha1);
    {
        QMutexLocker locker(&m_mutex);
        if (const Stored *stored = find(hash)) {
            m_current = stored->image;
            return QStringLiteral("image://artwork/%1").arg(stored->revision);
        }
    }
    const QImage decoded = decode(bytes);
    if (decoded.isNull()) {
        qWarning() << "[artwork] decode failed bytes=" << bytes.size();
        return {};
    }

    const double lean = leanOf(decoded);
    QMutexLocker locker(&m_mutex);
    m_current = decoded;
    return store(hash, decoded, lean);
}

void ArtworkImageProvider::clear()
{
    QMutexLocker locker(&m_mutex);
    m_current = QImage();
}

QString ArtworkImageProvider::setCustomArtwork(const QString &path)
{
    QImage image;
    QByteArray hash;
    if (!path.isEmpty()) {
        QFile file(path);
        if (file.open(QIODevice::ReadOnly)) {
            const QByteArray bytes = file.readAll();
            hash = QCryptographicHash::hash(bytes, QCryptographicHash::Sha1);
            image = decode(bytes);
        }
    }

    const double lean = leanOf(image);
    QMutexLocker locker(&m_mutex);
    m_custom = image;
    if (image.isNull())
        return {};
    if (const Stored *stored = find(hash))
        return QStringLiteral("image://artwork/%1").arg(stored->revision);
    return store(hash, image, lean);
}

double ArtworkImageProvider::lean(const QString &url) const
{
    bool ok = false;
    const quint64 revision = url.section(QLatin1Char('/'), -1).toULongLong(&ok);
    QMutexLocker locker(&m_mutex);
    for (const Stored &stored : m_history) {
        if (ok && stored.revision == revision)
            return stored.lean;
    }
    return 0;
}

// Beside a wide window's cover its outer columns are stretched to fill the space. A cover whose
// subject runs off one side goes against that side, so only the emptier one is stretched.
double ArtworkImageProvider::leanOf(const QImage &image)
{
    constexpr int kSize = 64;
    constexpr int kStrip = 6; // columns: about what gets stretched
    const int side = std::min(image.width(), image.height());
    if (side < kStrip)
        return 0;
    const QImage small = image.copy((image.width() - side) / 2, (image.height() - side) / 2, side, side)
                             .scaled(kSize, kSize, Qt::IgnoreAspectRatio, Qt::SmoothTransformation)
                             .convertToFormat(QImage::Format_RGB32);
    // How much there is to smear: the steps from row to row, above grain and soft gradients.
    const auto detail = [&small](int firstColumn) {
        double sum = 0;
        for (int y = 0; y + 1 < kSize; ++y) {
            const QRgb *row = reinterpret_cast<const QRgb *>(small.constScanLine(y));
            const QRgb *next = reinterpret_cast<const QRgb *>(small.constScanLine(y + 1));
            const double weight = y < kSize * 0.8 ? 1.0 : 0.5; // the shade hides the bottom
            for (int x = firstColumn; x < firstColumn + kStrip; ++x) {
                const int step = std::max({std::abs(qRed(next[x]) - qRed(row[x])),
                                           std::abs(qGreen(next[x]) - qGreen(row[x])),
                                           std::abs(qBlue(next[x]) - qBlue(row[x]))});
                sum += weight * std::max(0, step - 8);
            }
        }
        return sum / (kStrip * kSize);
    };
    const double left = detail(0);
    const double right = detail(kSize - kStrip);
    if (std::max(left, right) < std::min(left, right) * 1.9 + 0.8)
        return 0;
    return left > right ? -1 : 1;
}

QImage ArtworkImageProvider::currentImage() const
{
    QMutexLocker locker(&m_mutex);
    return m_custom.isNull() ? m_current : m_custom;
}

QImage ArtworkImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    QMutexLocker locker(&m_mutex);
    QImage img;
    bool ok = false;
    const quint64 rev = id.toULongLong(&ok);
    if (ok) {
        for (int i = m_history.size() - 1; i >= 0; --i) {
            if (m_history[i].revision == rev) {
                img = m_history[i].image;
                break;
            }
        }
    }
    if (img.isNull())
        img = m_current;
    if (img.isNull())
        img = QImage(QStringLiteral(":/shared/fallback.png"));
    if (size)
        *size = img.size();
    if (requestedSize.isValid() && !img.isNull())
        return img.scaled(requestedSize, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return img;
}
