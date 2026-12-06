#include "artworkprovider.h"

#include <QColorSpace>
#include <QDebug>
#include <QMutexLocker>

#ifdef Q_OS_MACOS
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#endif

ArtworkImageProvider::ArtworkImageProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage ArtworkImageProvider::decodeNativeImage(const QByteArray &bytes)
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

QString ArtworkImageProvider::setArtworkBytes(const QByteArray &bytes)
{
    QImage decoded = decodeNativeImage(bytes);
    if (decoded.isNull()) {
        qWarning() << "[artwork] decode failed bytes=" << bytes.size();
        return {};
    }

    QMutexLocker locker(&m_mutex);
    const QSize sz = decoded.size();
    m_current = std::move(decoded);
    ++m_revision;
    m_history.append({m_revision, m_current});
    while (m_history.size() > 4)
        m_history.removeFirst();
    qInfo() << "[artwork] stored rev=" << m_revision << "size=" << sz << "history=" << m_history.size();
    return QStringLiteral("image://artwork/%1").arg(m_revision);
}

void ArtworkImageProvider::clear()
{
    QMutexLocker locker(&m_mutex);
    m_current = QImage();
}

QImage ArtworkImageProvider::currentImage() const
{
    QMutexLocker locker(&m_mutex);
    return m_current;
}

QImage ArtworkImageProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    QMutexLocker locker(&m_mutex);
    QImage img;
    bool ok = false;
    const quint64 rev = id.toULongLong(&ok);
    if (ok) {
        for (int i = m_history.size() - 1; i >= 0; --i) {
            if (m_history[i].first == rev) {
                img = m_history[i].second;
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
