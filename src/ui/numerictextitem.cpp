#include "numerictextitem.h"

#include <QFont>
#include <QFontMetricsF>
#include <QGuiApplication>
#include <QPainter>
#include <QQuickWindow>
#include <QSGGeometry>
#include <QSGGeometryNode>
#include <QSGMaterial>
#include <QSGMaterialShader>
#include <QSGTexture>
#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

struct NumericVertex {
    float x, y;
    float su, sv;
    float bu, bv;
    float opacity, blurMix, normY;
};

const QSGGeometry::AttributeSet &numericAttributeSet()
{
    static QSGGeometry::Attribute attrs[] = {
        QSGGeometry::Attribute::createWithAttributeType(0, 2, QSGGeometry::FloatType, QSGGeometry::PositionAttribute),
        QSGGeometry::Attribute::createWithAttributeType(1, 2, QSGGeometry::FloatType, QSGGeometry::TexCoordAttribute),
        QSGGeometry::Attribute::createWithAttributeType(2, 2, QSGGeometry::FloatType, QSGGeometry::TexCoord1Attribute),
        QSGGeometry::Attribute::createWithAttributeType(3, 3, QSGGeometry::FloatType, QSGGeometry::UnknownAttribute),
    };
    static QSGGeometry::AttributeSet set = {4, sizeof(NumericVertex), attrs};
    return set;
}

class NumericTextMaterial final : public QSGMaterial
{
public:
    NumericTextMaterial()
    {
        setFlag(Blending, true);
        setFlag(RequiresFullMatrix, true);
    }

    ~NumericTextMaterial() override
    {
        delete texture;
    }

    QSGMaterialType *type() const override
    {
        static QSGMaterialType t;
        return &t;
    }

    QSGMaterialShader *createShader(QSGRendererInterface::RenderMode) const override;

    int compare(const QSGMaterial *other) const override
    {
        const auto *o = static_cast<const NumericTextMaterial *>(other);
        if (texture != o->texture)
            return texture < o->texture ? -1 : 1;
        if (plusLighter != o->plusLighter)
            return plusLighter < o->plusLighter ? -1 : 1;
        if (color != o->color)
            return color.rgba() < o->color.rgba() ? -1 : 1;
        return 0;
    }

    QSGTexture *texture = nullptr;
    QColor color = Qt::white;
    bool plusLighter = true;
};

class NumericTextShader final : public QSGMaterialShader
{
public:
    NumericTextShader()
    {
        setShaderFileName(VertexStage, QStringLiteral(":/shaders/numeric_text.vert.qsb"));
        setShaderFileName(FragmentStage, QStringLiteral(":/shaders/numeric_text.frag.qsb"));
    }

    bool updateUniformData(RenderState &state, QSGMaterial *newMaterial, QSGMaterial *) override
    {
        auto *mat = static_cast<NumericTextMaterial *>(newMaterial);
        QByteArray *buf = state.uniformData();
        Q_ASSERT(buf->size() >= 96);

        bool changed = false;
        if (state.isMatrixDirty()) {
            const QMatrix4x4 m = state.combinedMatrix();
            std::memcpy(buf->data(), m.constData(), 64);
            changed = true;
        }
        if (state.isOpacityDirty()) {
            const float op = state.opacity();
            std::memcpy(buf->data() + 64, &op, 4);
            changed = true;
        }
        const float pl = mat->plusLighter ? 1.0f : 0.0f;
        std::memcpy(buf->data() + 68, &pl, 4);
        const float rgba[4] = {
            static_cast<float>(mat->color.redF()),
            static_cast<float>(mat->color.greenF()),
            static_cast<float>(mat->color.blueF()),
            static_cast<float>(mat->color.alphaF()),
        };
        std::memcpy(buf->data() + 80, rgba, 16);
        return true;
    }

    void updateSampledImage(RenderState &state, int binding, QSGTexture **texture,
                            QSGMaterial *newMaterial, QSGMaterial *) override
    {
        if (binding != 1)
            return;
        auto *mat = static_cast<NumericTextMaterial *>(newMaterial);
        if (mat->texture) {
            mat->texture->commitTextureOperations(state.rhi(), state.resourceUpdateBatch());
            *texture = mat->texture;
        }
    }
};

QSGMaterialShader *NumericTextMaterial::createShader(QSGRendererInterface::RenderMode) const
{
    return new NumericTextShader();
}

// Fast 3-pass separable sliding-window alpha blur for the pre-blurred glyph row.
QImage blurAlphaImage(const QImage &src, qreal sigma)
{
    if (src.isNull() || sigma <= 0.25)
        return src;
    QImage img = src.convertToFormat(QImage::Format_ARGB32_Premultiplied);
    const int w = img.width();
    const int h = img.height();
    if (w <= 1 || h <= 1)
        return img;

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
        for (int y = 0; y < h; ++y) {
            const QRgb *in = reinterpret_cast<const QRgb *>(img.constScanLine(y));
            QRgb *out = reinterpret_cast<QRgb *>(tmp.scanLine(y));
            int sa = 0;
            for (int k = -r; k <= r; ++k)
                sa += qAlpha(in[std::clamp(k, 0, w - 1)]);
            for (int x = 0; x < w; ++x) {
                const int a = sa / div;
                out[x] = qRgba(a, a, a, a);
                sa += qAlpha(in[std::clamp(x + r + 1, 0, w - 1)])
                    - qAlpha(in[std::clamp(x - r, 0, w - 1)]);
            }
        }
        const int tmpStride = tmp.bytesPerLine() / 4;
        const int imgStride = img.bytesPerLine() / 4;
        const QRgb *tmpBase = reinterpret_cast<const QRgb *>(tmp.constBits());
        QRgb *imgBase = reinterpret_cast<QRgb *>(img.bits());
        for (int x = 0; x < w; ++x) {
            int sa = 0;
            for (int k = -r; k <= r; ++k)
                sa += qAlpha(tmpBase[std::clamp(k, 0, h - 1) * tmpStride + x]);
            for (int y = 0; y < h; ++y) {
                const int a = sa / div;
                imgBase[y * imgStride + x] = qRgba(a, a, a, a);
                sa += qAlpha(tmpBase[std::clamp(y + r + 1, 0, h - 1) * tmpStride + x])
                    - qAlpha(tmpBase[std::clamp(y - r, 0, h - 1) * tmpStride + x]);
            }
        }
    }
    return img;
}

constexpr double kMinBlurPx = 4.0;

} // namespace

// ---- Closed-form damped harmonic oscillator ----
void NumericTextItem::solveSpring(const SpringParams &sp, double x0, double v0, double t,
                                  double &outX, double &outV)
{
    if (t <= 0.0) {
        outX = x0;
        outV = v0;
        return;
    }
    const double w0 = sp.w0;
    const double z = sp.z;
    if (z < 0.999) {
        const double a = z * w0;
        const double wd = w0 * std::sqrt(1.0 - z * z);
        const double B = (v0 + a * x0) / wd;
        const double e = std::exp(-a * t);
        const double cs = std::cos(wd * t);
        const double sn = std::sin(wd * t);
        outX = e * (x0 * cs + B * sn);
        outV = e * ((B * wd - a * x0) * cs - (a * B + x0 * wd) * sn);
    } else if (z <= 1.001) {
        const double e = std::exp(-w0 * t);
        const double B = v0 + w0 * x0;
        outX = e * (x0 + B * t);
        outV = e * (B - w0 * (x0 + B * t));
    } else {
        const double s = std::sqrt(z * z - 1.0);
        const double r1 = -w0 * (z - s);
        const double r2 = -w0 * (z + s);
        const double C2 = (v0 - r1 * x0) / (r2 - r1);
        const double C1 = x0 - C2;
        const double e1 = std::exp(r1 * t);
        const double e2 = std::exp(r2 * t);
        outX = C1 * e1 + C2 * e2;
        outV = C1 * r1 * e1 + C2 * r2 * e2;
    }
}

double NumericTextItem::Channel::sampleValue(double nowSec, double *outVel) const
{
    if (!active) {
        if (outVel) *outVel = 0.0;
        return target;
    }
    const double t = nowSec - t0;
    if (t <= 0.0) {
        const double raw = target + x0;
        const double c = std::clamp(raw, lo, hi);
        if (outVel) *outVel = (c == raw) ? v0 : 0.0;
        return c;
    }
    double x = 0.0, v = 0.0;
    solveSpring(sp, x0, v0, t, x, v);
    const double raw = target + x;
    const double c = std::clamp(raw, lo, hi);
    if (outVel) *outVel = (c == raw) ? v : 0.0;
    return c;
}

bool NumericTextItem::Channel::stepCheckSettled(double nowSec)
{
    if (!active)
        return true;
    const double t = nowSec - t0;
    if (t <= 0.0)
        return false;
    double x = 0.0, v = 0.0;
    solveSpring(sp, x0, v0, t, x, v);
    if ((std::abs(x) < eps && std::abs(v) < eps * 6.0) || t > 6.0) {
        active = false;
        x0 = 0.0;
        v0 = 0.0;
        return true;
    }
    return false;
}

void NumericTextItem::Channel::to(double nextTarget, double nowSec, double delaySec, const SpringParams &spring)
{
    if (std::abs(nextTarget - target) < eps * 0.25)
        return;
    double curVel = 0.0;
    const double curVal = sampleValue(nowSec, &curVel);
    target = nextTarget;
    x0 = curVal - nextTarget;
    v0 = curVel;
    if (std::abs(x0) < eps * 0.5 && std::abs(v0) < eps * 6.0) {
        active = false;
        x0 = 0.0;
        v0 = 0.0;
        return;
    }
    sp = spring;
    t0 = nowSec + std::max(0.0, delaySec);
    active = true;
}

void NumericTextItem::Channel::snap(double v)
{
    target = v;
    x0 = 0.0;
    v0 = 0.0;
    t0 = 0.0;
    active = false;
}

void NumericTextItem::Glyph::init(QChar c, double x, double y, double s, double o, double b)
{
    ch = c;
    exiting = false;
    cx.lo = -1e6; cx.hi = 1e6; cx.eps = 0.04;   cx.snap(x);
    cy.lo = -1e6; cy.hi = 1e6; cy.eps = 0.04;   cy.snap(y);
    cs.lo = 0.05; cs.hi = 4.0; cs.eps = 0.0008; cs.snap(s);
    co.lo = 0.0;  co.hi = 1.0; co.eps = 0.002;  co.snap(o);
    cb.lo = 0.0;  cb.hi = 12.0; cb.eps = 0.02;  cb.snap(b);
}

void NumericTextItem::Glyph::go(double x, double y, double s, double o, double b,
                                double nowSec, const SpringParams &sp, double delaySec)
{
    // Critically damped, slightly snappier spring for opacity & blur so glyphs
    // become crisp and visible before the motion/scale bounce peaks, and exiting
    // glyphs never bounce back into view.
    SpringParams fadeSp;
    fadeSp.k = sp.k * 1.45;
    fadeSp.w0 = std::sqrt(fadeSp.k);
    fadeSp.z = 1.0;
    fadeSp.c = 2.0 * fadeSp.w0;

    cx.to(x, nowSec, 0.0, sp); // layout reflow: never delayed
    cy.to(y, nowSec, delaySec, sp);
    cs.to(s, nowSec, delaySec, sp);
    co.to(o, nowSec, delaySec, fadeSp);
    cb.to(b, nowSec, delaySec, fadeSp);
}

NumericTextItem::NumericTextItem(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents, true);
    m_clock.start();
}

double NumericTextItem::nowSec() const
{
    return m_clock.nsecsElapsed() * 1e-9;
}

NumericTextItem::SpringParams NumericTextItem::currentSpring() const
{
    SpringParams sp;
    sp.k = std::max(10.0, static_cast<double>(m_stiffness));
    sp.c = std::max(1.0, static_cast<double>(m_damping));
    sp.w0 = std::sqrt(sp.k);
    sp.z = sp.c / (2.0 * sp.w0);
    return sp;
}

void NumericTextItem::setText(const QString &t)
{
    if (m_text == t)
        return;
    const bool hadText = !m_text.isEmpty() && !m_glyphs.isEmpty();
    auto parseOrderValue = [](const QString &s, bool &ok) -> double {
        ok = false;
        const QString trimmed = s.trimmed();
        if (trimmed.isEmpty())
            return 0.0;
        const bool neg = trimmed.startsWith(QLatin1Char('-')) || trimmed.startsWith(QChar(0x2212)) || trimmed.startsWith(QChar(0x2013));
        const QString body = neg ? trimmed.mid(1) : trimmed;
        if (body.contains(QLatin1Char(':'))) {
            const QStringList parts = body.split(QLatin1Char(':'));
            double total = 0.0;
            for (const QString &p : parts) {
                bool pOk = false;
                const double v = p.toDouble(&pOk);
                if (!pOk)
                    return 0.0;
                total = total * 60.0 + v;
            }
            ok = true;
            return neg ? -total : total;
        }
        QString digits;
        for (const QChar ch : body) {
            if (ch.isDigit() || ch == QLatin1Char('.'))
                digits.append(ch);
        }
        const double v = digits.toDouble(&ok);
        return neg ? -v : v;
    };

    bool up = !m_countsDown;
    bool prevOk = false, nextOk = false;
    const double prevParsed = parseOrderValue(m_text, prevOk);
    const double nextParsed = parseOrderValue(t, nextOk);
    if (prevOk && nextOk && !qFuzzyCompare(prevParsed, nextParsed)) {
        up = (nextParsed > prevParsed) != m_countsDown;
    } else if (m_hasNumericValue && !qFuzzyCompare(m_numericValue, m_lastNumericValue)) {
        up = (m_numericValue > m_lastNumericValue) != m_countsDown;
    }
    applyTransition(t, up, hadText && m_animate);
    emit textChanged();
}

void NumericTextItem::setAnimate(bool a)
{
    if (m_animate == a)
        return;
    m_animate = a;
    emit animateChanged();
}

void NumericTextItem::setNumericValue(double v)
{
    if (m_hasNumericValue && qFuzzyCompare(m_numericValue, v))
        return;
    m_lastNumericValue = m_hasNumericValue ? m_numericValue : v;
    m_numericValue = v;
    m_hasNumericValue = true;
    emit numericValueChanged();
}

void NumericTextItem::setCountsDown(bool c)
{
    if (m_countsDown == c)
        return;
    m_countsDown = c;
    emit countsDownChanged();
}

void NumericTextItem::setFontFamily(const QString &f)
{
    if (m_fontFamily == f)
        return;
    m_fontFamily = f;
    m_atlasDirty = true;
    emit styleChanged();
    polish();
    update();
}

void NumericTextItem::setFontSize(qreal s)
{
    const qreal clamped = std::max<qreal>(6.0, s);
    if (qFuzzyCompare(m_fontSize, clamped))
        return;
    m_fontSize = clamped;
    m_atlasDirty = true;
    emit styleChanged();
    polish();
    update();
}

void NumericTextItem::setFontWeight(int w)
{
    if (m_fontWeight == w)
        return;
    m_fontWeight = w;
    m_atlasDirty = true;
    emit styleChanged();
    polish();
    update();
}

void NumericTextItem::setLetterSpacing(qreal spacing)
{
    if (qFuzzyCompare(1 + m_letterSpacing, 1 + spacing))
        return;
    m_letterSpacing = spacing;
    m_atlasDirty = true;
    emit styleChanged();
    polish();
    update();
}

void NumericTextItem::setProportional(bool on)
{
    if (m_proportional == on)
        return;
    m_proportional = on;
    m_atlasDirty = true;
    emit styleChanged();
    polish();
    update();
}

void NumericTextItem::setColor(const QColor &c)
{
    if (m_color == c)
        return;
    m_color = c;
    emit colorChanged();
    update();
}

void NumericTextItem::setPlusLighter(bool p)
{
    if (m_plusLighter == p)
        return;
    m_plusLighter = p;
    emit styleChanged();
    update();
}

void NumericTextItem::setTrailingAnchor(bool t)
{
    if (m_trailingAnchor == t)
        return;
    m_trailingAnchor = t;
    emit styleChanged();
    relayoutActive(false);
}

void NumericTextItem::setStiffness(qreal k)
{
    const qreal clamped = std::clamp<qreal>(k, 20.0, 2000.0);
    if (qFuzzyCompare(m_stiffness, clamped))
        return;
    m_stiffness = clamped;
    emit springChanged();
}

void NumericTextItem::setDamping(qreal c)
{
    const qreal clamped = std::clamp<qreal>(c, 1.0, 200.0);
    if (qFuzzyCompare(m_damping, clamped))
        return;
    m_damping = clamped;
    emit springChanged();
}

void NumericTextItem::setStaggerMs(qreal ms)
{
    const qreal clamped = std::clamp<qreal>(ms, 0.0, 250.0);
    if (qFuzzyCompare(m_staggerMs, clamped))
        return;
    m_staggerMs = clamped;
    emit springChanged();
}

void NumericTextItem::setDpr(qreal d)
{
    const qreal clamped = std::clamp<qreal>(d, 1.0, 4.0);
    if (qFuzzyCompare(m_dpr, clamped))
        return;
    m_dpr = clamped;
    m_atlasDirty = true;
    emit styleChanged();
    polish();
    update();
}

void NumericTextItem::snapText(const QString &text, double value)
{
    m_numericValue = value;
    m_lastNumericValue = value;
    m_hasNumericValue = true;
    applyTransition(text, true, false);
    emit numericValueChanged();
    emit textChanged();
}

void NumericTextItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (!qFuzzyCompare(newGeometry.width(), oldGeometry.width()))
        relayoutActive(false);
}

void NumericTextItem::updatePolish()
{
    if (m_atlasDirty) {
        rebuildAtlas();
        relayoutActive(false);
    }
}

void NumericTextItem::releaseResources()
{
    m_atlasTextureDirty = true;
}

// Big digits need more blur to melt away the way small ones do.
double NumericTextItem::maxBlur() const { return std::max(kMinBlurPx, m_fontSize * 0.18); }

void NumericTextItem::rebuildAtlas()
{
    m_atlasDirty = false;
    m_atlasMap.clear();

    QFont font(m_fontFamily);
    font.setPixelSize(static_cast<int>(std::lround(m_fontSize)));
    font.setWeight(static_cast<QFont::Weight>(std::clamp(m_fontWeight, 100, 900)));
    if (m_proportional) {
        // The clock's font holds every weight in one file. Asked for a weight by name, Qt
        // would thicken the thin one instead.
        font.setWeight(QFont::Normal);
        font.setVariableAxis("wght", float(m_fontWeight));
        font.setVariableAxis("opsz", 80.0f);
    }
    font.setHintingPreference(QFont::PreferNoHinting);
    font.setStyleStrategy(QFont::PreferAntialias);

    const QFontMetricsF fm(font);
    const qreal lineH = std::max<qreal>(m_fontSize, std::ceil(fm.height()));
    const qreal ascent = fm.ascent();

    // Tabular digit advance: max advance across '0'..'9' so rolling digits never jitter horizontally.
    qreal maxDigitAdv = 0.0;
    for (char c = '0'; c <= '9'; ++c)
        maxDigitAdv = std::max(maxDigitAdv, fm.horizontalAdvance(QChar(c)));
    m_digitAdvance = std::max<qreal>(4.0, maxDigitAdv) + m_letterSpacing;

    // Characters rasterized into the dual (crisp + blurred) glyph atlas.
    // Big text is a clock: without the rest, the texture still fits on every phone.
    const QString kCharset = m_fontSize > 40 ? QStringLiteral("0123456789:.") : QStringLiteral("0123456789:-,./+ \u2013");
    const qreal dpr = m_dpr;
    const int padCss = static_cast<int>(std::ceil(maxBlur() * 2.2)) + 2; // room for blur(4px) halo
    const int padPx = static_cast<int>(std::ceil(padCss * dpr));
    const int cellHPx = static_cast<int>(std::ceil(lineH * dpr)) + padPx * 2;
    const int gapPx = 2;

    QVector<int> cellWidthsPx;
    QVector<qreal> advances;
    cellWidthsPx.reserve(kCharset.size());
    advances.reserve(kCharset.size());

    int totalW = gapPx;
    for (const QChar ch : kCharset) {
        const qreal adv = ch.isDigit() && !m_proportional ? m_digitAdvance : fm.horizontalAdvance(ch) + m_letterSpacing;
        const int cw = std::max(4, static_cast<int>(std::ceil(adv * dpr))) + padPx * 2;
        advances.append(adv);
        cellWidthsPx.append(cw);
        totalW += cw + gapPx;
    }

    const int rowH = cellHPx + gapPx;
    const int atlasW = std::max(16, totalW);
    const int atlasH = std::max(16, rowH * 2 + gapPx);

    QImage sharpRow(atlasW, rowH, QImage::Format_ARGB32_Premultiplied);
    sharpRow.fill(Qt::transparent);

    QFont hiFont = font;
    hiFont.setPixelSize(static_cast<int>(std::lround(m_fontSize * dpr)));

    {
        QPainter p(&sharpRow);
        p.setRenderHint(QPainter::Antialiasing, true);
        p.setRenderHint(QPainter::TextAntialiasing, true);
        p.setFont(hiFont);
        p.setPen(Qt::white);

        int cursorX = gapPx;
        for (int i = 0; i < kCharset.size(); ++i) {
            const QChar ch = kCharset[i];
            const int cw = cellWidthsPx[i];
            const qreal adv = advances[i];
            // Center each digit within tabular advance box, and every character in its spacing.
            const qreal glyphW = fm.horizontalAdvance(ch);
            const qreal centerOffPx = (adv - glyphW) * 0.5 * dpr;
            const qreal drawX = cursorX + padPx + centerOffPx;
            // Between digits a colon belongs halfway up them, not on the ground.
            const qreal lift = m_proportional && ch == QLatin1Char(':')
                ? fm.tightBoundingRect(QStringLiteral(":")).center().y() - fm.tightBoundingRect(QStringLiteral("0")).center().y()
                : 0.0;
            const qreal drawBaselineY = padPx + (ascent - lift) * dpr;
            p.drawText(QPointF(drawX, drawBaselineY), QString(ch));

            AtlasGlyph ag;
            ag.advance = adv;
            ag.cellW = cw / dpr;
            ag.cellH = cellHPx / dpr;
            ag.padX = padPx / dpr;
            ag.padY = padPx / dpr;
            const qreal u0 = static_cast<qreal>(cursorX) / atlasW;
            const qreal u1 = static_cast<qreal>(cursorX + cw) / atlasW;
            ag.sharpUv = QRectF(u0, 0.0, u1 - u0, static_cast<qreal>(cellHPx) / atlasH);
            ag.blurUv = QRectF(u0, static_cast<qreal>(rowH) / atlasH, u1 - u0, static_cast<qreal>(cellHPx) / atlasH);
            m_atlasMap.insert(ch.unicode(), ag);

            cursorX += cw + gapPx;
        }
    }

    // Pre-blur row 1 (sigma ~= 2.0 * dpr matches CSS filter: blur(4px))
    const QImage blurRow = blurAlphaImage(sharpRow, 1.9 * dpr * maxBlur() / kMinBlurPx);

    QImage combined(atlasW, atlasH, QImage::Format_ARGB32_Premultiplied);
    combined.fill(Qt::transparent);
    {
        QPainter p(&combined);
        p.drawImage(0, 0, sharpRow);
        p.drawImage(0, rowH, blurRow);
    }

    m_atlasImage = std::move(combined);
    m_atlasTextureDirty = true;

    const qreal newPad = std::ceil(lineH * 0.75);
    const bool heightChanged = !qFuzzyCompare(m_contentHeight, lineH) || !qFuzzyCompare(m_verticalPad, newPad);
    m_contentHeight = lineH;
    m_verticalPad = newPad;
    setImplicitHeight(m_contentHeight + m_verticalPad * 2.0);
    if (heightChanged)
        emit layoutChanged();
}

qreal NumericTextItem::charAdvance(QChar ch) const
{
    const auto it = m_atlasMap.constFind(ch.unicode());
    if (it != m_atlasMap.constEnd())
        return it->advance;
    return m_digitAdvance;
}

QVector<qreal> NumericTextItem::computePositions(const QString &str, qreal &outTotal) const
{
    QVector<qreal> widths;
    widths.reserve(str.size());
    qreal total = 0.0;
    for (const QChar ch : str) {
        const qreal w = charAdvance(ch);
        widths.append(w);
        total += w;
    }
    outTotal = total;

    const qreal boxW = std::max(width(), total);
    qreal x = m_trailingAnchor ? (boxW - total) : 0.0;
    QVector<qreal> pos;
    pos.reserve(str.size());
    for (qreal w : widths) {
        pos.append(x);
        x += w;
    }
    return pos;
}

void NumericTextItem::relayoutActive(bool animate)
{
    if (m_atlasDirty)
        rebuildAtlas();
    if (m_glyphs.isEmpty())
        return;

    QString cur;
    cur.reserve(m_glyphs.size());
    for (const auto &g : m_glyphs)
        cur.append(g.ch);

    qreal total = 0.0;
    const QVector<qreal> pos = computePositions(cur, total);
    if (!qFuzzyCompare(m_contentWidth, total)) {
        m_contentWidth = total;
        setImplicitWidth(total);
        emit layoutChanged();
    }

    const double now = nowSec();
    const SpringParams sp = currentSpring();
    for (int i = 0; i < m_glyphs.size(); ++i) {
        if (animate)
            m_glyphs[i].cx.to(pos[i], now, 0.0, sp);
        else
            m_glyphs[i].cx.snap(pos[i]);
    }
    if (animate)
        scheduleFrame();
    else
        update();
}

void NumericTextItem::applyTransition(const QString &nextText, bool up, bool animate)
{
    if (m_atlasDirty)
        rebuildAtlas();

    qreal newTotal = 0.0;
    const QVector<qreal> pos = computePositions(nextText, newTotal);
    const bool widthChanged = !qFuzzyCompare(m_contentWidth, newTotal);
    m_contentWidth = newTotal;
    setImplicitWidth(newTotal);
    if (widthChanged)
        emit layoutChanged();

    m_text = nextText;

    if (!animate || m_glyphs.isEmpty()) {
        m_glyphs.clear();
        m_exiting.clear();
        m_glyphs.reserve(nextText.size());
        for (int i = 0; i < nextText.size(); ++i) {
            Glyph g;
            g.init(nextText[i], pos[i], 0.0, 1.0, 1.0, 0.0);
            m_glyphs.append(g);
        }
        m_animating = false;
        update();
        return;
    }

    const double now = nowSec();
    const SpringParams sp = currentSpring();
    const double travel = m_contentHeight * m_travel;
    const double enterY = up ? travel : -travel;
    const double exitY = -enterY;
    const double staggerSec = m_staggerMs * 0.005;

    const int oL = m_glyphs.size();
    const int nL = nextText.size();
    const int maxL = std::max(oL, nL);

    // Place-value diff aligned from the right (odometer carry):
    // find highest place `h` whose character changed, appeared, or disappeared.
    int highestChanged = -1;
    for (int p = maxL - 1; p >= 0; --p) {
        const QChar oc = (p < oL) ? m_glyphs[oL - 1 - p].ch : QChar();
        const QChar nc = (p < nL) ? nextText[nL - 1 - p] : QChar();
        if (oc != nc) {
            highestChanged = p;
            break;
        }
    }

    if (highestChanged < 0) {
        relayoutActive(true);
        return;
    }

    QVector<Glyph> nextGlyphs(nL);
    for (int p = maxL - 1; p >= 0; --p) {
        const int oi = oL - 1 - p;
        const int ni = nL - 1 - p;
        const bool hasOld = (p < oL);
        const bool hasNew = (p < nL);

        // Unchanged high places OR unchanged non-digit separators (e.g. ':' in 1:59 -> 2:00) stay put.
        if (hasOld && hasNew && (p > highestChanged || (!m_glyphs[oi].ch.isDigit() && m_glyphs[oi].ch == nextText[ni]))) {
            Glyph g = m_glyphs[oi];
            g.exiting = false;
            g.go(pos[ni], 0.0, 1.0, 1.0, 0.0, now, sp, 0.0);
            nextGlyphs[ni] = g;
            continue;
        }

        const double delay = p * staggerSec; // least-significant digit first
        if (hasOld) {
            Glyph g = m_glyphs[oi];
            g.exiting = true;
            g.go(g.cx.target, exitY, 0.4, 0.0, maxBlur(), now, sp, delay);
            m_exiting.append(g);
        }
        if (hasNew) {
            Glyph g;
            g.init(nextText[ni], pos[ni], enterY, 0.4, 0.0, maxBlur());
            g.go(pos[ni], 0.0, 1.0, 1.0, 0.0, now, sp, delay);
            nextGlyphs[ni] = g;
        }
    }

    m_glyphs = std::move(nextGlyphs);
    scheduleFrame();
}

void NumericTextItem::scheduleFrame()
{
    m_animating = true;
    update();
}

QSGNode *NumericTextItem::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    if (m_atlasImage.isNull() || (m_glyphs.isEmpty() && m_exiting.isEmpty())) {
        delete oldNode;
        return nullptr;
    }

    const double now = nowSec();
    bool anyActive = false;

    for (auto &g : m_glyphs) {
        g.cx.stepCheckSettled(now);
        g.cy.stepCheckSettled(now);
        g.cs.stepCheckSettled(now);
        g.co.stepCheckSettled(now);
        g.cb.stepCheckSettled(now);
        if (g.isActive())
            anyActive = true;
    }

    for (int i = m_exiting.size() - 1; i >= 0; --i) {
        auto &g = m_exiting[i];
        g.cx.stepCheckSettled(now);
        g.cy.stepCheckSettled(now);
        g.cs.stepCheckSettled(now);
        g.co.stepCheckSettled(now);
        g.cb.stepCheckSettled(now);
        if (!g.isActive()) {
            m_exiting.removeAt(i);
        } else {
            anyActive = true;
        }
    }

    auto *node = static_cast<QSGGeometryNode *>(oldNode);
    NumericTextMaterial *mat = nullptr;
    if (!node) {
        node = new QSGGeometryNode();
        auto *geom = new QSGGeometry(numericAttributeSet(), 0, 0);
        geom->setDrawingMode(QSGGeometry::DrawTriangles);
        geom->setVertexDataPattern(QSGGeometry::StreamPattern);
        geom->setIndexDataPattern(QSGGeometry::StreamPattern);
        node->setGeometry(geom);
        node->setFlag(QSGNode::OwnsGeometry);

        mat = new NumericTextMaterial();
        node->setMaterial(mat);
        node->setFlag(QSGNode::OwnsMaterial);
        m_atlasTextureDirty = true;
    } else {
        mat = static_cast<NumericTextMaterial *>(node->material());
    }

    if (m_atlasTextureDirty && window()) {
        delete mat->texture;
        mat->texture = window()->createTextureFromImage(m_atlasImage, QQuickWindow::TextureHasAlphaChannel);
        if (mat->texture) {
            mat->texture->setFiltering(QSGTexture::Linear);
            mat->texture->setHorizontalWrapMode(QSGTexture::ClampToEdge);
            mat->texture->setVerticalWrapMode(QSGTexture::ClampToEdge);
        }
        m_atlasTextureDirty = false;
        node->markDirty(QSGNode::DirtyMaterial);
    }

    if (mat->color != m_color || mat->plusLighter != m_plusLighter) {
        mat->color = m_color;
        mat->plusLighter = m_plusLighter;
        node->markDirty(QSGNode::DirtyMaterial);
    }

    // Count visible glyphs before allocating so geom->allocate() is called exactly once
    // (calling allocate() again after writing vertices reallocates uninitialized memory).
    auto isVisibleGlyph = [&](const Glyph &g) -> bool {
        return m_atlasMap.contains(g.ch.unicode()) && static_cast<float>(g.co.sampleValue(now)) > 0.002f;
    };
    int visibleCount = 0;
    for (const auto &g : m_exiting) {
        if (isVisibleGlyph(g))
            ++visibleCount;
    }
    for (const auto &g : m_glyphs) {
        if (isVisibleGlyph(g))
            ++visibleCount;
    }

    QSGGeometry *geom = node->geometry();
    geom->allocate(visibleCount * 4, visibleCount * 6);
    auto *verts = static_cast<NumericVertex *>(geom->vertexData());
    quint16 *indices = geom->indexDataAsUShort();

    const qreal itemH = std::max<qreal>(1.0, height() > 0.0 ? height() : (m_contentHeight + m_verticalPad * 2.0));
    const qreal baseY = (itemH - m_contentHeight) * 0.5;
    int q = 0;

    auto emitGlyph = [&](const Glyph &g) {
        const auto it = m_atlasMap.constFind(g.ch.unicode());
        if (it == m_atlasMap.constEnd())
            return;
        const float op = static_cast<float>(g.co.sampleValue(now));
        if (op <= 0.002f)
            return;

        const AtlasGlyph &ag = *it;
        const double x = g.cx.sampleValue(now);
        const double y = g.cy.sampleValue(now);
        const double s = g.cs.sampleValue(now);
        const double blurPx = g.cb.sampleValue(now);
        float blurMix = static_cast<float>(std::clamp(blurPx / maxBlur(), 0.0, 1.0));
        // Half blurred is a sharp digit inside its own glow, which shows when it's big.
        if (m_fontSize > 40)
            blurMix = 1.0f - std::pow(1.0f - blurMix, 4.0f);

        // Transform origin: 50% width, 55% height (matching CSS transform-origin: 50% 55%)
        const double ox = x + ag.advance * 0.5;
        const double oy = baseY + y + m_contentHeight * 0.55;

        const double unscaledX0 = x - ag.padX;
        const double unscaledY0 = baseY + y - ag.padY;
        const double unscaledX1 = unscaledX0 + ag.cellW;
        const double unscaledY1 = unscaledY0 + ag.cellH;

        const float x0 = static_cast<float>(ox + (unscaledX0 - ox) * s);
        const float y0 = static_cast<float>(oy + (unscaledY0 - oy) * s);
        const float x1 = static_cast<float>(ox + (unscaledX1 - ox) * s);
        const float y1 = static_cast<float>(oy + (unscaledY1 - oy) * s);

        const float ny0 = static_cast<float>(y0 / itemH);
        const float ny1 = static_cast<float>(y1 / itemH);

        const float su0 = static_cast<float>(ag.sharpUv.left());
        const float sv0 = static_cast<float>(ag.sharpUv.top());
        const float su1 = static_cast<float>(ag.sharpUv.right());
        const float sv1 = static_cast<float>(ag.sharpUv.bottom());

        const float bu0 = static_cast<float>(ag.blurUv.left());
        const float bv0 = static_cast<float>(ag.blurUv.top());
        const float bu1 = static_cast<float>(ag.blurUv.right());
        const float bv1 = static_cast<float>(ag.blurUv.bottom());

        const int vBase = q * 4;
        verts[vBase + 0] = {x0, y0, su0, sv0, bu0, bv0, op, blurMix, ny0};
        verts[vBase + 1] = {x1, y0, su1, sv0, bu1, bv0, op, blurMix, ny0};
        verts[vBase + 2] = {x1, y1, su1, sv1, bu1, bv1, op, blurMix, ny1};
        verts[vBase + 3] = {x0, y1, su0, sv1, bu0, bv1, op, blurMix, ny1};

        const int iBase = q * 6;
        indices[iBase + 0] = static_cast<quint16>(vBase + 0);
        indices[iBase + 1] = static_cast<quint16>(vBase + 1);
        indices[iBase + 2] = static_cast<quint16>(vBase + 2);
        indices[iBase + 3] = static_cast<quint16>(vBase + 0);
        indices[iBase + 4] = static_cast<quint16>(vBase + 2);
        indices[iBase + 5] = static_cast<quint16>(vBase + 3);
        ++q;
    };

    if (visibleCount > 0) {
        for (const auto &g : m_exiting)
            emitGlyph(g);
        for (const auto &g : m_glyphs)
            emitGlyph(g);
    }

    node->markDirty(QSGNode::DirtyGeometry);

    m_animating = anyActive;
    if (anyActive) {
        const bool canTick =
#ifdef Q_OS_ANDROID
            QGuiApplication::applicationState() == Qt::ApplicationActive;
#else
            true;
#endif
        if (canTick)
            QMetaObject::invokeMethod(this, &QQuickItem::update, Qt::QueuedConnection);
    }

    return node;
}
