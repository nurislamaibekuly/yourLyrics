#include "sharelyricsexporter.h"

#include "media/artworkprovider.h"

#include <QBuffer>
#include <QClipboard>
#include <QDir>
#include <QFileInfo>
#include <QFont>
#include <QFontMetricsF>
#include <QGuiApplication>
#include <QLinearGradient>
#include <QMimeData>
#include <QPainter>
#include <QPainterPath>
#include <QProcess>
#include <QQuickItem>
#include <QQuickItemGrabResult>
#include <QQuickWindow>
#include <QRadialGradient>
#include <QRegularExpression>
#include <QSharedPointer>
#include <QStandardPaths>
#include <QTextOption>
#include <QThread>
#include <QTimer>
#include <QVariantMap>
#ifdef Q_OS_ANDROID
#include <QJniEnvironment>
#include <QJniObject>
#endif
#include <algorithm>
#include <cmath>
#include <memory>
#include <vector>

namespace {

constexpr int kCardWidth = 1024;
constexpr int kPadX = 88;
constexpr int kPadTop = 68;
constexpr int kPadBottom = 64;
constexpr int kContentWidth = kCardWidth - kPadX * 2;
constexpr int kLyricFontSize = 54;
constexpr int kLyricLineHeight = 64;
constexpr int kLyricBlockGap = 40;
constexpr int kFooterGap = 68;
constexpr int kArtworkSize = 112;
constexpr int kArtworkRadius = 18;
constexpr int kMetaGap = 34;
constexpr int kTitleFontSize = 32;
constexpr int kArtistFontSize = 30;
constexpr int kFrostBlurPad = 28;

bool containsArabic(const QString &text)
{
    for (const QChar ch : text) {
        const ushort u = ch.unicode();
        if ((u >= 0x0600 && u <= 0x06FF)
            || (u >= 0x0750 && u <= 0x077F)
            || (u >= 0x08A0 && u <= 0x08FF)
            || (u >= 0xFB50 && u <= 0xFDFF)
            || (u >= 0xFE70 && u <= 0xFEFF)) {
            return true;
        }
    }
    return false;
}

bool isRtlText(const QString &text)
{
    for (const QChar ch : text) {
        const auto dir = ch.direction();
        if (dir == QChar::DirR || dir == QChar::DirAL)
            return true;
        if (dir == QChar::DirL)
            return false;
    }
    return false;
}

QStringList wrapTextLines(const QFontMetricsF &fm, const QString &text, qreal maxWidth)
{
    const QString trimmed = text.trimmed();
    if (trimmed.isEmpty())
        return {};

    const QStringList words = trimmed.split(QRegularExpression(QStringLiteral("\\s+")),
                                            Qt::SkipEmptyParts);
    if (words.isEmpty())
        return {};

    QStringList lines;
    QString current;

    auto pushToken = [&](const QString &token) {
        if (fm.horizontalAdvance(token) <= maxWidth) {
            current = token;
            return;
        }
        QString slice;
        for (const QChar ch : token) {
            const QString next = slice + ch;
            if (!slice.isEmpty() && fm.horizontalAdvance(next) > maxWidth) {
                lines.append(slice);
                slice = QString(ch);
            } else {
                slice = next;
            }
        }
        current = slice;
    };

    for (const QString &word : words) {
        const QString candidate = current.isEmpty() ? word : (current + QLatin1Char(' ') + word);
        if (current.isEmpty()) {
            pushToken(word);
        } else if (fm.horizontalAdvance(candidate) <= maxWidth) {
            current = candidate;
        } else {
            lines.append(current);
            pushToken(word);
        }
    }
    if (!current.isEmpty())
        lines.append(current);
    return lines;
}

// Fast O(W*H) separable sliding-window box blur (3 passes closely approximate
// a true Gaussian of sigma ~= radius * sqrt(1 + 2/3) * 0.58; works on premultiplied ARGB32).
QImage fastGaussianBlur(const QImage &src, qreal sigma)
{
    if (src.isNull() || sigma <= 0.25)
        return src;

    QImage img = src.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    const int w = img.width();
    const int h = img.height();
    if (w <= 1 || h <= 1)
        return img;

    // Derive 3 integer box widths matching the target Gaussian variance.
    const double wIdeal = std::sqrt((12.0 * sigma * sigma / 3.0) + 1.0);
    int wl = static_cast<int>(std::floor(wIdeal));
    if (wl % 2 == 0)
        wl -= 1;
    wl = std::max(1, wl);
    const int wu = wl + 2;
    const double mIdeal = (12.0 * sigma * sigma - 3.0 * wl * wl - 12.0 * wl - 9.0)
                          / (-4.0 * wl - 4.0);
    const int m = std::clamp(static_cast<int>(std::round(mIdeal)), 0, 3);
    const int radii[3] = {
        ((0 < m ? wl : wu) - 1) / 2,
        ((1 < m ? wl : wu) - 1) / 2,
        ((2 < m ? wl : wu) - 1) / 2,
    };

    QImage tmp(w, h, QImage::Format_ARGB32_Premultiplied);

    for (int pass = 0; pass < 3; ++pass) {
        const int r = radii[pass];
        if (r <= 0)
            continue;
        const int div = 2 * r + 1;

        // Horizontal pass (clamp edges)
        for (int y = 0; y < h; ++y) {
            const QRgb *in = reinterpret_cast<const QRgb *>(img.constScanLine(y));
            QRgb *out = reinterpret_cast<QRgb *>(tmp.scanLine(y));
            int sa = 0, sr = 0, sg = 0, sb = 0;
            for (int k = -r; k <= r; ++k) {
                const QRgb p = in[std::clamp(k, 0, w - 1)];
                sa += qAlpha(p);
                sr += qRed(p);
                sg += qGreen(p);
                sb += qBlue(p);
            }
            for (int x = 0; x < w; ++x) {
                out[x] = qRgba(sr / div, sg / div, sb / div, sa / div);
                const QRgb pSub = in[std::clamp(x - r, 0, w - 1)];
                const QRgb pAdd = in[std::clamp(x + r + 1, 0, w - 1)];
                sa += qAlpha(pAdd) - qAlpha(pSub);
                sr += qRed(pAdd) - qRed(pSub);
                sg += qGreen(pAdd) - qGreen(pSub);
                sb += qBlue(pAdd) - qBlue(pSub);
            }
        }

        // Vertical pass (clamp edges)
        const int tmpStride = tmp.bytesPerLine() / 4;
        const int imgStride = img.bytesPerLine() / 4;
        const QRgb *tmpBase = reinterpret_cast<const QRgb *>(tmp.constBits());
        QRgb *imgBase = reinterpret_cast<QRgb *>(img.bits());
        for (int x = 0; x < w; ++x) {
            int sa = 0, sr = 0, sg = 0, sb = 0;
            for (int k = -r; k <= r; ++k) {
                const QRgb p = tmpBase[std::clamp(k, 0, h - 1) * tmpStride + x];
                sa += qAlpha(p);
                sr += qRed(p);
                sg += qGreen(p);
                sb += qBlue(p);
            }
            for (int y = 0; y < h; ++y) {
                imgBase[y * imgStride + x] = qRgba(sr / div, sg / div, sb / div, sa / div);
                const QRgb pSub = tmpBase[std::clamp(y - r, 0, h - 1) * tmpStride + x];
                const QRgb pAdd = tmpBase[std::clamp(y + r + 1, 0, h - 1) * tmpStride + x];
                sa += qAlpha(pAdd) - qAlpha(pSub);
                sr += qRed(pAdd) - qRed(pSub);
                sg += qGreen(pAdd) - qGreen(pSub);
                sb += qBlue(pAdd) - qBlue(pSub);
            }
        }
    }

    return img;
}

// Applies CSS `saturate(sat) brightness(bri)` in linear-like sRGB matching Canvas2D filter.
void applySaturateBrightness(QImage &img, float sat, float bri)
{
    img = img.convertToFormat(QImage::Format_ARGB32);
    const float invSat = 1.0f - sat;
    // W3C Filter Effects Level 1 saturate() Rec.709 matrix weights
    const float rW = 0.2126f * invSat;
    const float gW = 0.7152f * invSat;
    const float bW = 0.0722f * invSat;

    for (int y = 0; y < img.height(); ++y) {
        QRgb *row = reinterpret_cast<QRgb *>(img.scanLine(y));
        for (int x = 0; x < img.width(); ++x) {
            const QRgb p = row[x];
            const float r = qRed(p);
            const float g = qGreen(p);
            const float b = qBlue(p);
            const float nr = ((rW + sat) * r + gW * g + bW * b) * bri;
            const float ng = (rW * r + (gW + sat) * g + bW * b) * bri;
            const float nb = (rW * r + gW * g + (bW + sat) * b) * bri;
            row[x] = qRgba(std::clamp(static_cast<int>(std::lround(nr)), 0, 255),
                           std::clamp(static_cast<int>(std::lround(ng)), 0, 255),
                           std::clamp(static_cast<int>(std::lround(nb)), 0, 255),
                           qAlpha(p));
        }
    }
}

void drawBackdrop(QPainter &painter, int width, int height,
                  const QImage &backdropSnapshot, const QImage &artwork)
{
    if (!backdropSnapshot.isNull() && backdropSnapshot.width() > 0 && backdropSnapshot.height() > 0) {
        const qreal scale = std::max(static_cast<qreal>(width) / backdropSnapshot.width(),
                                     static_cast<qreal>(height) / backdropSnapshot.height());
        const qreal drawW = backdropSnapshot.width() * scale;
        const qreal drawH = backdropSnapshot.height() * scale;
        painter.setRenderHint(QPainter::SmoothPixmapTransform, true);
        painter.drawImage(QRectF((width - drawW) * 0.5, (height - drawH) * 0.5, drawW, drawH),
                          backdropSnapshot);
    } else if (!artwork.isNull()) {
        const int smallW = 64;
        const int smallH = std::max(32, static_cast<int>(std::round(64.0 * height / width)));
        QImage scaled = artwork.scaled(smallW, smallH,
                                       Qt::KeepAspectRatioByExpanding,
                                       Qt::SmoothTransformation);
        QImage cropped = scaled.copy(std::max(0, (scaled.width() - smallW) / 2),
                                     std::max(0, (scaled.height() - smallH) / 2),
                                     smallW, smallH);
        applySaturateBrightness(cropped, 1.45f, 0.85f);
        const QImage blurred = fastGaussianBlur(cropped, 6.0);
        painter.setRenderHint(QPainter::SmoothPixmapTransform, true);
        painter.drawImage(QRect(0, 0, width, height), blurred);
    } else {
        QLinearGradient grad(0, 0, width, height);
        grad.setColorAt(0.0, QColor(QStringLiteral("#3a3f4b")));
        grad.setColorAt(1.0, QColor(QStringLiteral("#1c2a44")));
        painter.fillRect(0, 0, width, height, grad);
    }

    // Exact vignette from share-image.js drawBackdropVignette()
    painter.save();
    const qreal radius = std::hypot(width, height) * 0.52;
    const qreal aspectY = static_cast<qreal>(height) / width;
    painter.translate(width * 0.5, height * 0.5);
    painter.scale(1.0, aspectY);
    QRadialGradient radial(0, 0, radius / std::max(0.1, aspectY));
    radial.setColorAt(0.0, QColor(0, 0, 0, 0));
    radial.setColorAt(0.55, QColor(0, 0, 0, 20)); // 0.08 * 255
    radial.setColorAt(1.0, QColor(0, 0, 0, 71));  // 0.28 * 255
    painter.fillRect(QRectF(-width * 0.5, -width * 0.5, width, width), radial);
    painter.restore();

    QLinearGradient vertical(0, 0, 0, height);
    vertical.setColorAt(0.0, QColor(0, 0, 0, 10)); // 0.04 * 255
    vertical.setColorAt(0.5, QColor(0, 0, 0, 0));
    vertical.setColorAt(1.0, QColor(0, 0, 0, 36)); // 0.14 * 255
    painter.fillRect(0, 0, width, height, vertical);
}

// A rectangle with continuous corners, like the ones in the app (continuous_corner.glsl).
QPainterPath smoothRect(const QRectF &r, qreal radius)
{
    const qreal k = std::min(radius, std::min(r.width(), r.height()) / (2 * 1.52866483));
    QPainterPath path;
    // Each corner in turn, from the point where its curve starts: `along` runs with the
    // side before it, `in` with the side after it.
    const auto corner = [&](QPointF at, QPointF along, QPointF in, bool first) {
        const auto point = [&](qreal back, qreal down) { return at - along * (back * k) + in * (down * k); };
        if (first)
            path.moveTo(point(1.52866483, 0));
        else
            path.lineTo(point(1.52866483, 0));
        path.cubicTo(point(1.08849323, 0), point(0.86840689, 0), point(0.63149399, 0.07491100));
        path.cubicTo(point(0.37282392, 0.16905899), point(0.16905899, 0.37282392), point(0.07491100, 0.63149399));
        path.cubicTo(point(0, 0.86840689), point(0, 1.08849323), point(0, 1.52866483));
    };
    corner(r.topRight(), {1, 0}, {0, 1}, true);
    corner(r.bottomRight(), {0, 1}, {-1, 0}, false);
    corner(r.bottomLeft(), {-1, 0}, {0, -1}, false);
    corner(r.topLeft(), {0, -1}, {1, 0}, false);
    path.closeSubpath();
    return path;
}

void drawRoundedDropShadow(QPainter &painter, const QRectF &rect, qreal cornerRadius,
                           const QColor &color, qreal blurPx, qreal offsetY)
{
    // Canvas 2D shadowBlur corresponds to Gaussian sigma = blur / 2.
    const qreal sigma = std::max(0.5, blurPx * 0.5);
    const int pad = static_cast<int>(std::ceil(sigma * 3.2)) + 2;
    const int w = static_cast<int>(std::ceil(rect.width())) + pad * 2;
    const int h = static_cast<int>(std::ceil(rect.height())) + pad * 2;

    QImage caster(w, h, QImage::Format_ARGB32_Premultiplied);
    caster.fill(Qt::transparent);
    {
        QPainter cp(&caster);
        cp.setRenderHint(QPainter::Antialiasing, true);
        cp.setPen(Qt::NoPen);
        cp.setBrush(color);
        cp.drawPath(smoothRect(QRectF(pad, pad, rect.width(), rect.height()), cornerRadius));
    }

    const QImage blurred = fastGaussianBlur(caster, sigma);
    painter.drawImage(QPointF(rect.left() - pad, rect.top() + offsetY - pad), blurred);
}

// Samples the card backdrop behind the glyphs, blurs 16px, applies saturate(180%)
// & brightness(1.26), overlays `tint`, masks through the glyph alpha, and optionally
// adds a `lighter` (CompositionMode_Plus) glow pass.
void drawFrostedText(QPainter &cardPainter, const QImage &cardCanvas,
                     const QString &text, qreal x, qreal y, const QFont &font,
                     const QColor &tint, qreal glowAlpha, qreal maxWidth)
{
    const QString content = text.trimmed();
    if (content.isEmpty())
        return;

    QFontMetricsF fm(font);
    const QString label = fm.elidedText(content, Qt::ElideRight, maxWidth);
    const int textWidth = std::max(1, static_cast<int>(std::ceil(fm.horizontalAdvance(label))));
    const int ascent = std::max(1, static_cast<int>(std::ceil(fm.ascent())));
    const int descent = std::max(1, static_cast<int>(std::ceil(fm.descent())));
    const int padX = 8;
    const int padY = 8;
    const int maskW = textWidth + padX * 2;
    const int maskH = std::max(1, ascent + descent + padY * 2);

    const int boxLeft = static_cast<int>(std::floor(x - padX));
    const int boxTop = static_cast<int>(std::lround(y - maskH * 0.5));

    // Rasterize crisp white glyph mask
    QImage maskImg(maskW, maskH, QImage::Format_ARGB32_Premultiplied);
    maskImg.fill(Qt::transparent);
    {
        QPainter mp(&maskImg);
        mp.setRenderHint(QPainter::Antialiasing, true);
        mp.setRenderHint(QPainter::TextAntialiasing, true);
        mp.setFont(font);
        mp.setPen(Qt::white);
        mp.drawText(QRectF(padX, 0, textWidth + 2, maskH),
                    Qt::AlignLeft | Qt::AlignVCenter, label);
    }

    // Extract padded backdrop patch
    const int srcX = std::clamp(boxLeft - kFrostBlurPad, 0, cardCanvas.width() - 1);
    const int srcY = std::clamp(boxTop - kFrostBlurPad, 0, cardCanvas.height() - 1);
    const int srcR = std::clamp(boxLeft + maskW + kFrostBlurPad, srcX + 1, cardCanvas.width());
    const int srcB = std::clamp(boxTop + maskH + kFrostBlurPad, srcY + 1, cardCanvas.height());
    const int patchW = maskW + kFrostBlurPad * 2;
    const int patchH = maskH + kFrostBlurPad * 2;

    QImage patch = cardCanvas.copy(srcX, srcY, srcR - srcX, srcB - srcY)
                       .scaled(patchW, patchH, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);

    // blur(16px) saturate(180%) brightness(1.26)
    patch = fastGaussianBlur(patch, 16.0);
    applySaturateBrightness(patch, 1.80f, 1.26f);

    QImage frost = patch.copy(kFrostBlurPad, kFrostBlurPad, maskW, maskH)
                       .convertToFormat(QImage::Format_ARGB32_Premultiplied);
    {
        QPainter fp(&frost);
        fp.fillRect(0, 0, maskW, maskH, tint);
        fp.setCompositionMode(QPainter::CompositionMode_DestinationIn);
        fp.drawImage(0, 0, maskImg);
    }

    cardPainter.save();
    cardPainter.drawImage(boxLeft, boxTop, frost);
    if (glowAlpha > 0.001) {
        cardPainter.setCompositionMode(QPainter::CompositionMode_Plus);
        cardPainter.setOpacity(glowAlpha);
        cardPainter.drawImage(boxLeft, boxTop, frost);
    }
    cardPainter.restore();
}

struct LyricBlock {
    QFont font;
    QStringList wrapped;
    bool alignRight = false;
    bool rtl = false;
};

} // namespace

ShareLyricsExporter::ShareLyricsExporter(ArtworkImageProvider *artworkProvider, QObject *parent)
    : QObject(parent)
    , m_artworkProvider(artworkProvider)
{
}

QString ShareLyricsExporter::sanitizeFilename(const QString &title, const QString &artist)
{
    QStringList parts;
    if (!title.trimmed().isEmpty())
        parts.append(title.trimmed());
    if (!artist.trimmed().isEmpty())
        parts.append(artist.trimmed());
    QString raw = parts.isEmpty() ? QStringLiteral("yourLyrics") : parts.join(QStringLiteral(" - "));
    raw.remove(QRegularExpression(QStringLiteral("[<>:\"/\\\\|?*\\x00-\\x1F]")));
    raw.replace(QRegularExpression(QStringLiteral("\\s+")), QStringLiteral(" "));
    raw = raw.trimmed();
    if (raw.isEmpty())
        raw = QStringLiteral("yourLyrics");
    if (raw.size() > 96)
        raw.truncate(96);
    return raw + QStringLiteral(".png");
}

template <typename Callback>
void ShareLyricsExporter::grabBackdropAndRun(QQuickItem *backdropItem, Callback &&cb)
{
    if (backdropItem && backdropItem->window()
        && backdropItem->width() > 0 && backdropItem->height() > 0) {
        const qreal bw = backdropItem->width();
        const qreal bh = backdropItem->height();
        const qreal s = std::min(1.0, 1024.0 / std::max(bw, bh));
        const QSize targetSize(
            std::max(64, static_cast<int>(std::round(bw * s))),
            std::max(64, static_cast<int>(std::round(bh * s))));
        QSharedPointer<QQuickItemGrabResult> grab = backdropItem->grabToImage(targetSize);
        if (grab) {
            backdropItem->window()->requestUpdate();
            auto sharedCb = std::make_shared<std::decay_t<Callback>>(std::forward<Callback>(cb));
            auto fired = std::make_shared<bool>(false);
            connect(grab.data(), &QQuickItemGrabResult::ready, this,
                    [grab, sharedCb, fired]() {
                        if (*fired)
                            return;
                        *fired = true;
                        (*sharedCb)(grab->image());
                    });
            QTimer::singleShot(1500, this, [sharedCb, fired]() {
                if (*fired)
                    return;
                *fired = true;
                (*sharedCb)(QImage());
            });
            return;
        }
    }
    cb(QImage());
}

QImage ShareLyricsExporter::renderCard(const QImage &backdropSnapshot,
                                       const QVariantList &lines,
                                       const QString &title,
                                       const QString &artist,
                                       const QString &fontFamily,
                                       const QString &arabicFontFamily) const
{
    const QString baseFamily = fontFamily.trimmed().isEmpty()
        ? QStringLiteral("SF Pro Display")
        : fontFamily.trimmed();
    const QString arFamily = arabicFontFamily.trimmed().isEmpty()
        ? QStringLiteral("SF Arabic")
        : arabicFontFamily.trimmed();

    QList<LyricBlock> blocks;
    blocks.reserve(lines.size());

    for (const QVariant &item : lines) {
        const QVariantMap map = item.toMap();
        const QString text = map.value(QStringLiteral("text")).toString().trimmed();
        if (text.isEmpty())
            continue;

        const bool arabic = map.value(QStringLiteral("arabic"), containsArabic(text)).toBool();
        const bool rtl = map.value(QStringLiteral("rtl"), arabic || isRtlText(text)).toBool();
        const bool duet = map.value(QStringLiteral("duet")).toBool();

        QFont f(arabic ? arFamily : baseFamily);
        f.setPixelSize(kLyricFontSize);
        f.setWeight(QFont::ExtraBold);
        f.setStyleStrategy(QFont::PreferAntialias);

        QFontMetricsF fm(f);
        const QStringList wrapped = wrapTextLines(fm, text, kContentWidth);
        if (wrapped.isEmpty())
            continue;

        LyricBlock block;
        block.font = f;
        block.wrapped = wrapped;
        block.rtl = rtl;
        block.alignRight = (rtl && !duet) || (!rtl && duet);
        blocks.append(block);
    }

    if (blocks.isEmpty())
        return {};

    int lyricsHeight = 0;
    for (int i = 0; i < blocks.size(); ++i) {
        lyricsHeight += blocks[i].wrapped.size() * kLyricLineHeight;
        if (i + 1 < blocks.size())
            lyricsHeight += kLyricBlockGap;
    }

    const int footerY = kPadTop + lyricsHeight + kFooterGap;
    const int cardHeight = footerY + kArtworkSize + kPadBottom;

    QImage card(kCardWidth, cardHeight, QImage::Format_ARGB32_Premultiplied);
    card.fill(Qt::black);

    QImage artwork;
    if (m_artworkProvider)
        artwork = m_artworkProvider->currentImage();
    if (artwork.isNull())
        artwork = QImage(QStringLiteral(":/shared/fallback.png"));

    QPainter painter(&card);
    painter.setRenderHint(QPainter::Antialiasing, true);
    painter.setRenderHint(QPainter::TextAntialiasing, true);
    painter.setRenderHint(QPainter::SmoothPixmapTransform, true);

    drawBackdrop(painter, kCardWidth, cardHeight, backdropSnapshot, artwork);

    // Lyrics: white at 71% added onto the backdrop, so each line takes its
    // warmth from the colours behind it. Drawn on a separate layer so the
    // additive blend applies to the finished glyphs.
    QImage lyricLayer(card.size(), QImage::Format_ARGB32_Premultiplied);
    lyricLayer.fill(Qt::transparent);
    {
        QPainter lp(&lyricLayer);
        lp.setRenderHint(QPainter::Antialiasing, true);
        lp.setRenderHint(QPainter::TextAntialiasing, true);
        lp.setPen(QColor(255, 255, 255, 181));
        int cursorY = kPadTop;
        for (const LyricBlock &block : blocks) {
            lp.setFont(block.font);
            QTextOption opt;
            opt.setAlignment((block.alignRight ? Qt::AlignRight : Qt::AlignLeft) | Qt::AlignVCenter);
            opt.setTextDirection(block.rtl ? Qt::RightToLeft : Qt::LeftToRight);
            for (const QString &line : block.wrapped) {
                lp.drawText(QRectF(kPadX, cursorY, kContentWidth, kLyricLineHeight), line, opt);
                cursorY += kLyricLineHeight;
            }
            cursorY += kLyricBlockGap;
        }
    }
    painter.save();
    painter.setCompositionMode(QPainter::CompositionMode_Plus);
    painter.drawImage(0, 0, lyricLayer);
    painter.restore();

    // Two-layer Gaussian artwork drop shadows matching share-image.js
    const QRectF artRect(kPadX, footerY, kArtworkSize, kArtworkSize);
    drawRoundedDropShadow(painter, artRect, kArtworkRadius, QColor(0, 0, 0, 107), 28.0, 10.0);
    drawRoundedDropShadow(painter, artRect, kArtworkRadius, QColor(0, 0, 0, 56), 10.0, 3.0);

    // Opaque rounded caster + clipped cover artwork
    painter.save();
    painter.setClipPath(smoothRect(artRect, kArtworkRadius));
    if (!artwork.isNull()) {
        painter.fillRect(artRect, QColor(QStringLiteral("#141416")));
        const qreal scale = std::max(static_cast<qreal>(kArtworkSize) / artwork.width(),
                                     static_cast<qreal>(kArtworkSize) / artwork.height());
        const qreal dw = artwork.width() * scale;
        const qreal dh = artwork.height() * scale;
        painter.drawImage(QRectF(kPadX + (kArtworkSize - dw) * 0.5,
                                 footerY + (kArtworkSize - dh) * 0.5,
                                 dw, dh),
                          artwork);
    } else {
        painter.fillRect(artRect, QColor(QStringLiteral("#2c2c2e")));
        painter.fillRect(artRect, QColor(255, 255, 255, 41));
    }
    painter.restore();

    // Glyph-masked frosted backdrop text for title and artist (exact share-image.js params)
    const int metaX = kPadX + kArtworkSize + kMetaGap;
    const int metaMaxW = std::max(120, kCardWidth - kPadX - metaX);
    const qreal midY = footerY + kArtworkSize * 0.5;
    const QString cleanTitle = title.trimmed();
    const QString cleanArtist = artist.trimmed();
    const bool hasArtist = !cleanArtist.isEmpty();
    const qreal titleY = hasArtist ? (midY - 19.0) : midY;
    const qreal artistY = midY + 21.0;

    if (!cleanTitle.isEmpty()) {
        QFont titleFont(containsArabic(cleanTitle) ? arFamily : baseFamily);
        titleFont.setPixelSize(kTitleFontSize);
        titleFont.setWeight(QFont::Bold);
        titleFont.setStyleStrategy(QFont::PreferAntialias);
        drawFrostedText(painter, card, cleanTitle, metaX, titleY, titleFont,
                        QColor(255, 255, 255, 204), 0.0, metaMaxW);
    }

    if (hasArtist) {
        QFont artistFont(containsArabic(cleanArtist) ? arFamily : baseFamily);
        artistFont.setPixelSize(kArtistFontSize);
        artistFont.setWeight(QFont::Medium);
        artistFont.setStyleStrategy(QFont::PreferAntialias);
        drawFrostedText(painter, card, cleanArtist, metaX, artistY, artistFont,
                        QColor(255, 255, 255, 92), 0.28, metaMaxW);
    }

    painter.end();
    return card;
}

void ShareLyricsExporter::copyImage(QQuickItem *backdropItem,
                                    const QVariantList &lines,
                                    const QString &title,
                                    const QString &artist,
                                    const QString &fontFamily,
                                    const QString &arabicFontFamily)
{
    grabBackdropAndRun(backdropItem, [this, lines, title, artist, fontFamily, arabicFontFamily](const QImage &snap) {
        const QImage card = renderCard(snap, lines, title, artist, fontFamily, arabicFontFamily);
        if (card.isNull()) {
            emit copyFinished(false);
            return;
        }
#if defined(Q_OS_ANDROID)
        const QString defaultName = sanitizeFilename(title, artist);
        const QJniObject ctx = QNativeInterface::QAndroidApplication::context();
        auto *worker = QThread::create([this, card, defaultName, ctx]() {
            QByteArray pngBytes;
            QBuffer buf(&pngBytes);
            buf.open(QIODevice::WriteOnly);
            const bool encoded = card.save(&buf, "PNG");
            bool ok = false;
            if (encoded && !pngBytes.isEmpty() && ctx.isValid()) {
                QJniEnvironment env;
                jbyteArray arr = env->NewByteArray(static_cast<jsize>(pngBytes.size()));
                if (arr) {
                    env->SetByteArrayRegion(arr, 0, static_cast<jsize>(pngBytes.size()),
                                            reinterpret_cast<const jbyte *>(pngBytes.constData()));
                    QJniObject jName = QJniObject::fromString(defaultName);
                    ok = QJniObject::callStaticMethod<jboolean>(
                        "com/nurislamaibekuly/yourlyrics/ShareImageHelper",
                        "copyImageToClipboard",
                        "(Landroid/content/Context;[BLjava/lang/String;)Z",
                        ctx.object(), arr, jName.object<jstring>());
                    env->DeleteLocalRef(arr);
                }
            }
            QMetaObject::invokeMethod(this, [this, ok]() {
                emit copyFinished(ok);
            }, Qt::QueuedConnection);
        });
        connect(worker, &QThread::finished, worker, &QObject::deleteLater);
        worker->start();
#else
        if (QClipboard *cb = QGuiApplication::clipboard()) {
            QByteArray pngBytes;
            QBuffer buf(&pngBytes);
            buf.open(QIODevice::WriteOnly);
            card.save(&buf, "PNG");

            auto *mime = new QMimeData();
            mime->setImageData(card);
            if (!pngBytes.isEmpty())
                mime->setData(QStringLiteral("image/png"), pngBytes);
            cb->setMimeData(mime);
            emit copyFinished(true);
            return;
        }
        emit copyFinished(false);
#endif
    });
}

void ShareLyricsExporter::saveImage(QQuickItem *backdropItem,
                                    const QVariantList &lines,
                                    const QString &title,
                                    const QString &artist,
                                    const QString &fontFamily,
                                    const QString &arabicFontFamily)
{
    grabBackdropAndRun(backdropItem, [this, lines, title, artist, fontFamily, arabicFontFamily](const QImage &snap) {
        const QImage card = renderCard(snap, lines, title, artist, fontFamily, arabicFontFamily);
        if (card.isNull()) {
            emit saveFinished(false, false, QStringLiteral("Could not create the image. Try again."));
            return;
        }

        const QString defaultName = sanitizeFilename(title, artist);

#if defined(Q_OS_ANDROID)
        const QJniObject ctx = QNativeInterface::QAndroidApplication::context();
        auto *worker = QThread::create([this, card, defaultName, ctx]() {
            QByteArray pngBytes;
            QBuffer buf(&pngBytes);
            buf.open(QIODevice::WriteOnly);
            const bool encoded = card.save(&buf, "PNG");
            bool ok = false;
            if (encoded && !pngBytes.isEmpty() && ctx.isValid()) {
                QJniEnvironment env;
                jbyteArray arr = env->NewByteArray(static_cast<jsize>(pngBytes.size()));
                if (arr) {
                    env->SetByteArrayRegion(arr, 0, static_cast<jsize>(pngBytes.size()),
                                            reinterpret_cast<const jbyte *>(pngBytes.constData()));
                    QJniObject jName = QJniObject::fromString(defaultName);
                    ok = QJniObject::callStaticMethod<jboolean>(
                        "com/nurislamaibekuly/yourlyrics/ShareImageHelper",
                        "saveImageToGallery",
                        "(Landroid/content/Context;[BLjava/lang/String;)Z",
                        ctx.object(), arr, jName.object<jstring>());
                    env->DeleteLocalRef(arr);
                }
            }
            QMetaObject::invokeMethod(this, [this, ok]() {
                if (ok)
                    emit saveFinished(true, false, QStringLiteral("Saved to Pictures/yourLyrics"));
                else
                    emit saveFinished(false, false, QStringLiteral("Could not save the image."));
            }, Qt::QueuedConnection);
        });
        connect(worker, &QThread::finished, worker, &QObject::deleteLater);
        worker->start();
#else
        auto *worker = QThread::create([this, card, defaultName]() {
            QString savePath;
            QString escapedName = defaultName;
            escapedName.replace(QLatin1Char('\\'), QStringLiteral("\\\\"))
                       .replace(QLatin1Char('"'), QStringLiteral("\\\""));

#if defined(Q_OS_MACOS)
            QProcess proc;
            const QString script = QStringLiteral(
                "POSIX path of (choose file name with prompt \"Save Lyrics Card\" default name \"%1\")")
                .arg(escapedName);
            proc.start(QStringLiteral("/usr/bin/osascript"), {QStringLiteral("-e"), script});
            if (proc.waitForFinished(120000) && proc.exitCode() == 0)
                savePath = QString::fromUtf8(proc.readAllStandardOutput()).trimmed();
#elif defined(Q_OS_WIN)
            QProcess proc;
            const QString ps = QStringLiteral(
                "Add-Type -AssemblyName System.Windows.Forms; "
                "$d = New-Object System.Windows.Forms.SaveFileDialog; "
                "$d.Filter = 'PNG Image (*.png)|*.png'; "
                "$d.FileName = '%1'; "
                "if ($d.ShowDialog() -eq 'OK') { Write-Output $d.FileName }")
                .arg(QString(defaultName).replace(QLatin1Char('\''), QStringLiteral("''")));
            proc.start(QStringLiteral("powershell"),
                       {QStringLiteral("-NoProfile"), QStringLiteral("-STA"), QStringLiteral("-Command"), ps});
            if (proc.waitForFinished(120000) && proc.exitCode() == 0)
                savePath = QString::fromUtf8(proc.readAllStandardOutput()).trimmed();
#else
            QProcess proc;
            const QString defaultPath = QDir(QStandardPaths::writableLocation(QStandardPaths::PicturesLocation))
                .filePath(defaultName);
            proc.start(QStringLiteral("zenity"),
                       {QStringLiteral("--file-selection"), QStringLiteral("--save"),
                        QStringLiteral("--confirm-overwrite"),
                        QStringLiteral("--filename=") + defaultPath,
                        QStringLiteral("--file-filter=PNG images | *.png")});
            if (proc.waitForFinished(120000) && proc.exitCode() == 0)
                savePath = QString::fromUtf8(proc.readAllStandardOutput()).trimmed();
#endif

            if (savePath.isEmpty()) {
                QMetaObject::invokeMethod(this, [this]() {
                    emit saveFinished(false, true, QString());
                }, Qt::QueuedConnection);
                return;
            }

            if (!savePath.endsWith(QStringLiteral(".png"), Qt::CaseInsensitive))
                savePath += QStringLiteral(".png");

            const bool saved = card.save(savePath, "PNG");
            const QString fileName = QFileInfo(savePath).fileName();
            QMetaObject::invokeMethod(this, [this, saved, fileName]() {
                if (saved)
                    emit saveFinished(true, false, QStringLiteral("Saved %1").arg(fileName));
                else
                    emit saveFinished(false, false, QStringLiteral("Could not create the image. Try again."));
            }, Qt::QueuedConnection);
        });
        connect(worker, &QThread::finished, worker, &QObject::deleteLater);
        worker->start();
#endif
    });
}
