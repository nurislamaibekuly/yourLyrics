#include "helloimageprovider.h"

#include <QPainter>
#include <QPointF>
#include <QSvgRenderer>
#include <QVector>

#include <algorithm>
#include <array>
#include <cmath>
#include <vector>

namespace {

// Port of hello-screen.js: the hand-lettered "hello" path and its viewBox.
constexpr const char *kHelloPathD =
    "M-293.58-104.62S-103.61-205.49-60-366.25c9.13-32.45,9-58.31,0-74-10.72-18.82-49.69-33.21-75.55,31.94"
    "-27.82,70.11-52.22,377.24-44.11,322.48s34-176.24,99.89-183.19c37.66-4,49.55,23.58,52.83,47.92a117.06"
    ",117.06,0,0,1-3,45.32c-7.17,27.28-20.47,97.67,33.51,96.86,66.93-1,131.91-53.89,159.55-84.49,31.1-36."
    "17,31.1-70.64,19.27-90.25-16.74-29.92-69.47-33-92.79,16.73C62.78-179.86,98.7-93.8,159-81.63S302.7-99"
    ".55,393.3-269.92c29.86-58.16,52.85-114.71,46.14-150.08-7.44-39.21-59.74-54.5-92.87-8.7-47,65-61.78,2"
    "66.62-34.74,308.53S416.62-58,481.52-130.31s133.2-188.56,146.54-256.23c14-71.15-56.94-94.64-88.4-47.3"
    "2C500.53-375,467.58-229.49,503.3-127a73.73,73.73,0,0,0,23.43,33.67c25.49,20.23,55.1,16,77.46,6.32a11"
    "1.25,111.25,0,0,0,30.44-19.87c37.73-34.23,29-36.71,64.58-127.53C724-284.3,785-298.63,821-259.13a71,7"
    "1,0,0,1,13.69,22.56c17.68,46,6.81,80-6.81,107.89-12,24.62-34.56,42.72-61.45,47.91-23.06,4.45-48.37-."
    "35-66.48-24.27a78.88,78.88,0,0,1-12.66-25.8c-14.75-51,4.14-88.76,11-101.41,6.18-11.39,37.26-69.61,10"
    "3.42-42.24,55.71,23.05,100.66-23.31,100.66-23.31";
constexpr double kHelloVbW = 1230.94;
constexpr double kHelloVbH = 414.57;
constexpr double kHelloTx = 311.08;
constexpr double kHelloTy = 476.02;

constexpr int kSegCount = 512;
constexpr int kChunkSize = 16;
constexpr int kChunkCount = kSegCount / kChunkSize;
constexpr double kScribbleDur = 3.55;

// Encoding ranges; hello_glass.frag decodes with the same constants.
constexpr double kPosMin = -0.25;
constexpr double kPosSpan = 1.5;
constexpr double kSdfRange = 384.0;
constexpr int kSdfSize = 512;

struct CubicBezier {
    double ax, bx, cx, ay, by, cy;
    CubicBezier(double x1, double y1, double x2, double y2)
    {
        cx = 3 * x1;
        bx = 3 * (x2 - x1) - cx;
        ax = 1 - cx - bx;
        cy = 3 * y1;
        by = 3 * (y2 - y1) - cy;
        ay = 1 - cy - by;
    }
    double sampleX(double t) const { return ((ax * t + bx) * t + cx) * t; }
    double sampleY(double t) const { return ((ay * t + by) * t + cy) * t; }
    double sampleDX(double t) const { return (3 * ax * t + 2 * bx) * t + cx; }
    double operator()(double x) const
    {
        if (x <= 0) return 0;
        if (x >= 1) return 1;
        double t = x;
        for (int i = 0; i < 6; ++i) {
            const double dx = sampleDX(t);
            if (std::abs(dx) < 1e-6) break;
            t = std::clamp(t - (sampleX(t) - x) / dx, 0.0, 1.0);
        }
        if (std::abs(sampleX(t) - x) > 1e-4) {
            double lo = 0, hi = 1;
            t = x;
            for (int i = 0; i < 12; ++i) {
                const double sx = sampleX(t);
                if (std::abs(sx - x) < 1e-5) break;
                if (sx < x) lo = t;
                else hi = t;
                t = 0.5 * (lo + hi);
            }
        }
        return sampleY(t);
    }
};

// Minimal SVG path-data flattener (M/L/H/V/C/S/Q/T/A/Z, absolute and relative)
// producing a dense polyline, so the curve can be sampled by arc length like
// SVGPathElement.getPointAtLength().
class PathFlattener
{
public:
    explicit PathFlattener(const QString &d) : m_d(d) {}

    QVector<QPointF> flatten()
    {
        QChar cmd;
        while (true) {
            skipSeparators();
            if (m_pos >= m_d.size()) break;
            const QChar c = m_d.at(m_pos);
            if (c.isLetter()) {
                cmd = c;
                ++m_pos;
                if (cmd == u'Z' || cmd == u'z') {
                    lineTo(m_start);
                    m_lastCubic = false;
                    continue;
                }
            }
            if (cmd.isNull()) break;
            const bool rel = cmd.isLower();
            const QPointF base = rel ? m_cur : QPointF();
            switch (cmd.toUpper().unicode()) {
            case 'M': {
                const QPointF p = base + QPointF(num(), num());
                m_cur = m_start = p;
                m_points.push_back(p);
                cmd = rel ? QChar(u'l') : QChar(u'L');
                m_lastCubic = false;
                break;
            }
            case 'L':
                lineTo(base + QPointF(num(), num()));
                m_lastCubic = false;
                break;
            case 'H': {
                const double x = num();
                lineTo(QPointF(rel ? m_cur.x() + x : x, m_cur.y()));
                m_lastCubic = false;
                break;
            }
            case 'V': {
                const double y = num();
                lineTo(QPointF(m_cur.x(), rel ? m_cur.y() + y : y));
                m_lastCubic = false;
                break;
            }
            case 'C': {
                const QPointF c1 = base + QPointF(num(), num());
                const QPointF c2 = base + QPointF(num(), num());
                const QPointF p = base + QPointF(num(), num());
                cubicTo(c1, c2, p);
                break;
            }
            case 'S': {
                const QPointF c1 = m_lastCubic ? 2 * m_cur - m_lastCtrl : m_cur;
                const QPointF c2 = base + QPointF(num(), num());
                const QPointF p = base + QPointF(num(), num());
                cubicTo(c1, c2, p);
                break;
            }
            case 'Q': {
                const QPointF q = base + QPointF(num(), num());
                const QPointF p = base + QPointF(num(), num());
                cubicTo(m_cur + 2.0 / 3.0 * (q - m_cur), p + 2.0 / 3.0 * (q - p), p);
                m_lastCubic = false;
                break;
            }
            case 'T': {
                const QPointF p = base + QPointF(num(), num());
                lineTo(p);
                m_lastCubic = false;
                break;
            }
            case 'A': {
                const double rx = num();
                const double ry = num();
                const double phi = num();
                const bool large = num() != 0.0;
                const bool sweep = num() != 0.0;
                const QPointF p = base + QPointF(num(), num());
                arcTo(rx, ry, phi, large, sweep, p);
                m_lastCubic = false;
                break;
            }
            default:
                return m_points;
            }
        }
        return m_points;
    }

private:
    void skipSeparators()
    {
        while (m_pos < m_d.size() && (m_d.at(m_pos).isSpace() || m_d.at(m_pos) == u','))
            ++m_pos;
    }

    double num()
    {
        skipSeparators();
        const int begin = m_pos;
        if (m_pos < m_d.size() && (m_d.at(m_pos) == u'-' || m_d.at(m_pos) == u'+'))
            ++m_pos;
        bool seenDot = false;
        while (m_pos < m_d.size()) {
            const QChar c = m_d.at(m_pos);
            if (c.isDigit()) {
                ++m_pos;
            } else if (c == u'.' && !seenDot) {
                seenDot = true;
                ++m_pos;
            } else if ((c == u'e' || c == u'E') && m_pos + 1 < m_d.size()) {
                ++m_pos;
                if (m_d.at(m_pos) == u'-' || m_d.at(m_pos) == u'+')
                    ++m_pos;
            } else {
                break;
            }
        }
        return m_d.mid(begin, m_pos - begin).toDouble();
    }

    void lineTo(const QPointF &p)
    {
        constexpr int steps = 16;
        for (int k = 1; k <= steps; ++k)
            m_points.push_back(m_cur + (p - m_cur) * (double(k) / steps));
        m_cur = p;
    }

    void cubicTo(const QPointF &c1, const QPointF &c2, const QPointF &p)
    {
        constexpr int steps = 96;
        const QPointF p0 = m_cur;
        for (int k = 1; k <= steps; ++k) {
            const double t = double(k) / steps;
            const double u = 1.0 - t;
            m_points.push_back(u * u * u * p0 + 3 * u * u * t * c1 + 3 * u * t * t * c2 + t * t * t * p);
        }
        m_cur = p;
        m_lastCtrl = c2;
        m_lastCubic = true;
    }

    // SVG arc, endpoint to center parameterization (SVG 1.1 appendix F.6.5).
    void arcTo(double rx, double ry, double phiDeg, bool large, bool sweep, const QPointF &p)
    {
        if (rx == 0.0 || ry == 0.0) {
            lineTo(p);
            return;
        }
        rx = std::abs(rx);
        ry = std::abs(ry);
        const double phi = phiDeg * M_PI / 180.0;
        const double cphi = std::cos(phi);
        const double sphi = std::sin(phi);
        const double dx = (m_cur.x() - p.x()) * 0.5;
        const double dy = (m_cur.y() - p.y()) * 0.5;
        const double x1p = cphi * dx + sphi * dy;
        const double y1p = -sphi * dx + cphi * dy;
        const double lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry);
        if (lambda > 1.0) {
            rx *= std::sqrt(lambda);
            ry *= std::sqrt(lambda);
        }
        const double num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p;
        const double den = rx * rx * y1p * y1p + ry * ry * x1p * x1p;
        const double coef = (large == sweep ? -1.0 : 1.0) * std::sqrt(std::max(0.0, num / std::max(den, 1e-12)));
        const double cxp = coef * rx * y1p / ry;
        const double cyp = -coef * ry * x1p / rx;
        const double cx = cphi * cxp - sphi * cyp + (m_cur.x() + p.x()) * 0.5;
        const double cy = sphi * cxp + cphi * cyp + (m_cur.y() + p.y()) * 0.5;
        auto angle = [](double ux, double uy, double vx, double vy) {
            return std::atan2(ux * vy - uy * vx, ux * vx + uy * vy);
        };
        const double ux = (x1p - cxp) / rx;
        const double uy = (y1p - cyp) / ry;
        const double vx = (-x1p - cxp) / rx;
        const double vy = (-y1p - cyp) / ry;
        const double theta1 = angle(1, 0, ux, uy);
        double dtheta = angle(ux, uy, vx, vy);
        if (!sweep && dtheta > 0) dtheta -= 2 * M_PI;
        else if (sweep && dtheta < 0) dtheta += 2 * M_PI;
        constexpr int steps = 96;
        for (int k = 1; k <= steps; ++k) {
            const double th = theta1 + dtheta * k / steps;
            m_points.push_back(QPointF(
                cx + rx * cphi * std::cos(th) - ry * sphi * std::sin(th),
                cy + rx * sphi * std::cos(th) + ry * cphi * std::sin(th)));
        }
        m_points.back() = p;
        m_cur = p;
    }

    QString m_d;
    int m_pos = 0;
    QPointF m_cur;
    QPointF m_start;
    QPointF m_lastCtrl;
    bool m_lastCubic = false;
    QVector<QPointF> m_points;
};

struct HelloCurve {
    std::array<double, (kSegCount + 1) * 2> normPts {};
    std::array<double, kSegCount + 1> cumTime {};
    std::array<double, kSegCount + 1> vertexBirthSec {};
    std::array<double, kSegCount + 1> bounceDirX {};
    std::array<double, kSegCount + 1> bounceDirY {};
};

// Port of sampleHelloCurve() in hello-screen.js.
HelloCurve buildHelloCurve()
{
    HelloCurve curve;
    const QVector<QPointF> poly = PathFlattener(QString::fromLatin1(kHelloPathD)).flatten();

    std::vector<double> lengths(poly.size(), 0.0);
    for (int i = 1; i < poly.size(); ++i) {
        const QPointF d = poly[i] - poly[i - 1];
        lengths[i] = lengths[i - 1] + std::hypot(d.x(), d.y());
    }
    const double totalLen = lengths.empty() ? 0.0 : lengths.back();
    int seg = 1;
    for (int i = 0; i <= kSegCount; ++i) {
        const double target = (double(i) / kSegCount) * totalLen;
        while (seg < poly.size() - 1 && lengths[seg] < target)
            ++seg;
        QPointF pt = poly.isEmpty() ? QPointF() : poly.first();
        if (poly.size() > 1) {
            const double span = std::max(lengths[seg] - lengths[seg - 1], 1e-9);
            const double f = std::clamp((target - lengths[seg - 1]) / span, 0.0, 1.0);
            pt = poly[seg - 1] + (poly[seg] - poly[seg - 1]) * f;
        }
        curve.normPts[i * 2 + 0] = (pt.x() + kHelloTx) / kHelloVbW;
        curve.normPts[i * 2 + 1] = (pt.y() + kHelloTy) / kHelloVbH;
    }
    const auto &n = curve.normPts;

    std::array<double, kSegCount> rawTurn {};
    for (int i = 1; i < kSegCount; ++i) {
        const double ax = (n[i * 2] - n[(i - 1) * 2]) * kHelloVbW;
        const double ay = (n[i * 2 + 1] - n[(i - 1) * 2 + 1]) * kHelloVbH;
        const double bx = (n[(i + 1) * 2] - n[i * 2]) * kHelloVbW;
        const double by = (n[(i + 1) * 2 + 1] - n[i * 2 + 1]) * kHelloVbH;
        double la = std::hypot(ax, ay);
        double lb = std::hypot(bx, by);
        if (la == 0) la = 1;
        if (lb == 0) lb = 1;
        rawTurn[i] = std::acos(std::clamp((ax * bx + ay * by) / (la * lb), -1.0, 1.0));
    }

    constexpr int smoothR = 12;
    for (int i = 0; i < kSegCount; ++i) {
        double sum = 0, wSum = 0;
        for (int k = -smoothR; k <= smoothR; ++k) {
            const int idx = std::clamp(i + k, 0, kSegCount - 1);
            const double w = 1.0 - std::abs(k) / double(smoothR + 1);
            sum += rawTurn[idx] * w;
            wSum += w;
        }
        const double avgTurn = sum / wSum;
        curve.cumTime[i + 1] = curve.cumTime[i] + 1.0 + std::min(1.4, avgTurn * 9.5);
    }
    const double totalTimeWeight = curve.cumTime[kSegCount] != 0 ? curve.cumTime[kSegCount] : 1.0;
    for (double &t : curve.cumTime)
        t /= totalTimeWeight;

    const CubicBezier easeScribble(0.35, 0.04, 0.62, 1.0);
    for (int i = 0; i <= kSegCount; ++i) {
        const double targetP = curve.cumTime[i];
        double lo = 0, hi = 1;
        for (int iter = 0; iter < 18; ++iter) {
            const double mid = 0.5 * (lo + hi);
            if (easeScribble(mid) < targetP) lo = mid;
            else hi = mid;
        }
        curve.vertexBirthSec[i] = 0.5 * (lo + hi) * kScribbleDur;
    }

    std::array<double, kSegCount + 1> tanX {}, tanY {};
    for (int i = 0; i <= kSegCount; ++i) {
        const int i0 = std::max(0, i - 1);
        const int i1 = std::min(kSegCount, i + 1);
        const double dx = (n[i1 * 2] - n[i0 * 2]) * kHelloVbW;
        const double dy = (n[i1 * 2 + 1] - n[i0 * 2 + 1]) * kHelloVbH;
        double len = std::hypot(dx, dy);
        if (len == 0) len = 1;
        tanX[i] = dx / len;
        tanY[i] = dy / len;
    }

    std::array<double, kSegCount + 1> rawBx {}, rawBy {};
    for (int i = 0; i <= kSegCount; ++i) {
        const int iPrev = std::max(0, i - 4);
        const int iNext = std::min(kSegCount, i + 4);
        rawBx[i] = (tanX[iPrev] - tanX[iNext]) * 2.2;
        rawBy[i] = (tanY[iPrev] - tanY[iNext]) * 2.2 - 0.52;
    }

    constexpr int bounceSmoothR = 14;
    for (int i = 0; i <= kSegCount; ++i) {
        double sx = 0, sy = 0, ws = 0;
        for (int k = -bounceSmoothR; k <= bounceSmoothR; ++k) {
            const int idx = std::clamp(i + k, 0, kSegCount);
            const double w = 1.0 - std::abs(k) / double(bounceSmoothR + 1);
            sx += rawBx[idx] * w;
            sy += rawBy[idx] * w;
            ws += w;
        }
        sx /= ws;
        sy /= ws;
        const double len = std::hypot(sx, sy);
        const double gain = len > 1e-4 ? len / (len + 0.28) : 0.0;
        curve.bounceDirX[i] = len > 1e-4 ? (sx / len) * gain : 0.0;
        curve.bounceDirY[i] = len > 1e-4 ? (sy / len) * gain : -0.4;
    }
    return curve;
}

void put16(QImage &img, int x, int y, double t, int blue = 0)
{
    const int v = qRound(std::clamp(t, 0.0, 1.0) * 65535.0);
    reinterpret_cast<QRgb *>(img.scanLine(y))[x] = qRgb(v >> 8, v & 0xff, blue);
}

double encodePos(double v) { return (v - kPosMin) / kPosSpan; }

QImage buildCurveImage()
{
    const HelloCurve curve = buildHelloCurve();
    QImage img(kSegCount + 1, 7, QImage::Format_RGB32);
    img.fill(Qt::black);
    for (int i = 0; i <= kSegCount; ++i) {
        put16(img, i, 0, encodePos(curve.normPts[i * 2 + 0]));
        put16(img, i, 1, encodePos(curve.normPts[i * 2 + 1]));
        put16(img, i, 2, (curve.bounceDirX[i] + 1.0) * 0.5);
        put16(img, i, 3, (curve.bounceDirY[i] + 1.0) * 0.5);
        put16(img, i, 4, curve.vertexBirthSec[i] / kScribbleDur);
        put16(img, i, 5, curve.cumTime[i]);
    }
    for (int c = 0; c < kChunkCount; ++c) {
        double minX = 1e9, minY = 1e9, maxX = -1e9, maxY = -1e9;
        for (int i = c * kChunkSize; i <= (c + 1) * kChunkSize; ++i) {
            minX = std::min(minX, curve.normPts[i * 2]);
            maxX = std::max(maxX, curve.normPts[i * 2]);
            minY = std::min(minY, curve.normPts[i * 2 + 1]);
            maxY = std::max(maxY, curve.normPts[i * 2 + 1]);
        }
        put16(img, c * 4 + 0, 6, encodePos(minX));
        put16(img, c * 4 + 1, 6, encodePos(minY));
        put16(img, c * 4 + 2, 6, encodePos(maxX));
        put16(img, c * 4 + 3, 6, encodePos(maxY));
    }
    return img;
}

// Felzenszwalb & Huttenlocher squared distance transform, as in hello-screen.js.
void edt1d(const float *f, int n, int *v, float *z, float *d)
{
    int k = 0;
    v[0] = 0;
    z[0] = -1e20f;
    z[1] = 1e20f;
    for (int q = 1; q < n; ++q) {
        float s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
        while (s <= z[k]) {
            --k;
            s = ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
        }
        ++k;
        v[k] = q;
        z[k] = s;
        z[k + 1] = 1e20f;
    }
    k = 0;
    for (int q = 0; q < n; ++q) {
        while (z[k + 1] < q) ++k;
        const float dx = float(q - v[k]);
        d[q] = dx * dx + f[v[k]];
    }
}

std::vector<float> edt2d(const std::vector<quint8> &mask, int w, int h)
{
    constexpr float INF = 1e12f;
    std::vector<float> grid(size_t(w) * h);
    for (size_t i = 0; i < grid.size(); ++i)
        grid[i] = mask[i] ? 0.0f : INF;
    const int maxDim = std::max(w, h);
    std::vector<float> f(maxDim), d(maxDim), z(maxDim + 1);
    std::vector<int> v(maxDim);
    for (int x = 0; x < w; ++x) {
        for (int y = 0; y < h; ++y) f[y] = grid[size_t(y) * w + x];
        edt1d(f.data(), h, v.data(), z.data(), d.data());
        for (int y = 0; y < h; ++y) grid[size_t(y) * w + x] = d[y];
    }
    for (int y = 0; y < h; ++y) {
        float *row = grid.data() + size_t(y) * w;
        for (int x = 0; x < w; ++x) f[x] = row[x];
        edt1d(f.data(), w, v.data(), z.data(), d.data());
        for (int x = 0; x < w; ++x) row[x] = std::sqrt(d[x]);
    }
    return grid;
}

// Port of buildIconSdfTexture() in hello-screen.js.
QImage buildIconSdfImage()
{
    const int size = kSdfSize;
    QImage coverage(size, size, QImage::Format_ARGB32_Premultiplied);
    coverage.fill(Qt::transparent);
    QSvgRenderer svg(QStringLiteral(":/icon.icon/Assets/icon.svg"));
    if (svg.isValid()) {
        const QSizeF natural = svg.viewBoxF().size();
        const double aspect = natural.height() > 0 ? natural.width() / natural.height() : 24.0 / 30.0;
        const double drawH = size * 0.72;
        const double drawW = drawH * aspect;
        const double ox = (size - drawW) * 0.5;
        const double oy = (size - drawH) * 0.5 + size * 0.03;
        QPainter painter(&coverage);
        painter.setRenderHint(QPainter::Antialiasing);
        painter.setRenderHint(QPainter::SmoothPixmapTransform);
        svg.render(&painter, QRectF(ox, oy, drawW, drawH));
    }

    const int n = size * size;
    std::vector<quint8> inside(n), outside(n);
    std::vector<float> alpha(n);
    for (int y = 0; y < size; ++y) {
        const QRgb *row = reinterpret_cast<const QRgb *>(coverage.constScanLine(y));
        for (int x = 0; x < size; ++x) {
            const int a = qAlpha(row[x]);
            const int i = y * size + x;
            alpha[i] = a / 255.0f;
            inside[i] = a >= 128 ? 1 : 0;
            outside[i] = a < 128 ? 1 : 0;
        }
    }
    const std::vector<float> distToInside = edt2d(inside, size, size);
    const std::vector<float> distToOutside = edt2d(outside, size, size);
    std::vector<float> sd(n);
    for (int i = 0; i < n; ++i) {
        float dist = inside[i] ? -distToOutside[i] : distToInside[i];
        if (alpha[i] > 0.0f && alpha[i] < 1.0f) dist = 0.5f - alpha[i];
        sd[i] = dist;
    }
    auto sampleSd = [&](int x, int y) {
        return sd[size_t(std::clamp(y, 0, size - 1)) * size + std::clamp(x, 0, size - 1)];
    };

    QImage img(size, size, QImage::Format_RGB32);
    for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
            const float gx = (sampleSd(x + 1, y - 1) + 2 * sampleSd(x + 1, y) + sampleSd(x + 1, y + 1))
                           - (sampleSd(x - 1, y - 1) + 2 * sampleSd(x - 1, y) + sampleSd(x - 1, y + 1));
            const float gy = (sampleSd(x - 1, y + 1) + 2 * sampleSd(x, y + 1) + sampleSd(x + 1, y + 1))
                           - (sampleSd(x - 1, y - 1) + 2 * sampleSd(x, y - 1) + sampleSd(x + 1, y - 1));
            double turn = std::atan2(double(gy), double(gx)) / (2.0 * M_PI);
            if (turn < 0) turn += 1.0;
            const int angle = int(std::lround(turn * 256.0)) & 0xff;
            put16(img, x, y, (sd[size_t(y) * size + x] + kSdfRange) / (2.0 * kSdfRange), angle);
        }
    }
    return img;
}

} // namespace

HelloImageProvider::HelloImageProvider()
    : QQuickImageProvider(QQmlImageProviderBase::Image)
{
}

QImage HelloImageProvider::requestImage(const QString &id, QSize *size, const QSize &)
{
    QImage image;
    if (id == QLatin1String("curve")) {
        static const QImage curve = buildCurveImage();
        image = curve;
    } else if (id == QLatin1String("icon-sdf")) {
        static const QImage sdf = buildIconSdfImage();
        image = sdf;
    }
    if (size)
        *size = image.size();
    return image;
}
