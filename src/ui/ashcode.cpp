#include "ashcode.h"
#include "qrcode.h"

#include <QFontMetricsF>
#include <QImage>
#include <QPainter>
#include <QRandomGenerator>
#include <QSGGeometryNode>
#include <QSGVertexColorMaterial>

#include <algorithm>
#include <cmath>

namespace {
constexpr float kSpread = 0.42f;  // part of the time between the first flake letting go and the last
constexpr int kMostFlakes = 12000; // four corners each, numbered with 16 bits
constexpr int kGrains = 3;         // flakes along one side of a module

float ramp(float from, float to, float x)
{
    const float t = std::clamp((x - from) / (to - from), 0.0f, 1.0f);
    return t * t * (3 - 2 * t);
}
}

AshCode::AshCode(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents);
    connect(this, &AshCode::changed, this, [this]() {
        m_dirty = true;
        polish();
        update();
    });
}

void AshCode::setProgress(qreal progress)
{
    if (m_progress == progress)
        return;
    m_progress = progress;
    emit progressChanged();
    update();
}

void AshCode::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    update();
}

void AshCode::updatePolish()
{
    if (m_dirty)
        rebuild();
}

// Positions are from the middle of the item.
void AshCode::rebuild()
{
    m_dirty = false;
    m_flakes.clear();
    const QrCode code(m_payload.toUtf8());
    if (code.size() == 0 || m_text.isEmpty())
        return;

    // The text, taken apart into small squares.
    constexpr float cell = 0.75f;
    QFont font(m_fontFamily);
    font.setPixelSize(int(std::lround(m_fontSize / cell)));
    font.setWeight(QFont::DemiBold);
    font.setHintingPreference(QFont::PreferNoHinting);
    font.setFeature(QFont::Tag("tnum"), 1);
    const QFontMetricsF metrics(font);
    QImage image(int(metrics.horizontalAdvance(m_text)) + 8, int(metrics.height()) + 4, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    {
        QPainter painter(&image);
        painter.setFont(font);
        painter.setPen(Qt::white);
        painter.drawText(QPointF(4, 2 + metrics.ascent()), m_text);
    }
    struct Spot { float x, y, alpha; };
    std::vector<Spot> letters, modules;
    for (int y = 0; y < image.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x)
            if (qAlpha(line[x]) > 24)
                letters.push_back({(x - image.width() / 2.0f) * cell, (y - image.height() / 2.0f) * cell, qAlpha(line[x]) / 255.0f});
    }
    const float module = float(m_codeSize) / code.size();
    m_grain = module / kGrains;
    for (int y = 0; y < code.size(); ++y)
        for (int x = 0; x < code.size(); ++x)
            if (code.dark(x, y))
                for (int i = 0; i < kGrains * kGrains; ++i)
                    modules.push_back({x * module - float(m_codeSize) / 2 + (i % kGrains) * m_grain,
                                       y * module - float(m_codeSize) / 2 + (i / kGrains) * m_grain, 1});
    if (letters.empty() || modules.empty())
        return;

    // Every flake has a place in both. Where one side has fewer, places are shared.
    QRandomGenerator random(7);
    const auto unit = [&random]() { return float(random.generateDouble()); };
    std::shuffle(letters.begin(), letters.end(), random);
    std::shuffle(modules.begin(), modules.end(), random);
    const size_t count = std::min<size_t>(kMostFlakes, std::max(letters.size(), modules.size()));
    const float half = image.width() * cell / 2;
    m_flakes.reserve(count);
    for (size_t i = 0; i < count; ++i) {
        const Spot &from = letters[i % letters.size()];
        const Spot &to = modules[i % modules.size()];
        // It burns through from the left, unevenly.
        const float along = (from.x + half) / (2 * half);
        m_flakes.push_back({from.x, from.y, i < letters.size() ? from.alpha : 0.0f, cell, to.x, to.y,
                            kSpread * std::clamp(0.78f * along + 0.22f * unit(), 0.0f, 1.0f),
                            unit() * 6.2832f, 0.35f + 0.65f * unit(), unit()});
    }
}

QSGNode *AshCode::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    if (m_flakes.empty() || m_progress <= 0) {
        delete old;
        return nullptr;
    }
    auto *node = static_cast<QSGGeometryNode *>(old);
    const int count = int(m_flakes.size());
    if (!node) {
        node = new QSGGeometryNode;
        auto *geometry = new QSGGeometry(QSGGeometry::defaultAttributes_ColoredPoint2D(), 0, 0);
        geometry->setDrawingMode(QSGGeometry::DrawTriangles);
        geometry->setVertexDataPattern(QSGGeometry::StreamPattern);
        node->setGeometry(geometry);
        node->setFlag(QSGNode::OwnsGeometry);
        auto *material = new QSGVertexColorMaterial;
        material->setFlag(QSGMaterial::Blending);
        node->setMaterial(material);
        node->setFlag(QSGNode::OwnsMaterial);
    }
    QSGGeometry *geometry = node->geometry();
    if (geometry->vertexCount() != count * 4) {
        geometry->allocate(count * 4, count * 6);
        quint16 *index = geometry->indexDataAsUShort();
        for (int i = 0; i < count; ++i)
            for (int corner : {0, 1, 2, 2, 1, 3})
                *index++ = quint16(i * 4 + corner);
        geometry->markIndexDataDirty();
    }

    const float midX = float(width()) / 2, midY = float(height()) / 2;
    const float progress = float(m_progress);
    const float inkR = m_ink.redF(), inkG = m_ink.greenF(), inkB = m_ink.blueF();
    auto *vertex = geometry->vertexDataAsColoredPoint2D();
    for (const Flake &f : m_flakes) {
        const float t = std::clamp((progress - f.start) / (1 - kSpread), 0.0f, 1.0f);
        // Hangs in the air first, then settles gently.
        const float way = ramp(0.18f, 1.0f, t) * (2 - ramp(0.18f, 1.0f, t));
        const float air = std::sin(3.14159f * std::pow(t, 0.75f));
        const float sway = f.spin + t * 5.0f;
        const float x = f.fromX + (f.toX - f.fromX) * way + air * f.reach * (26 + 16 * std::sin(sway));
        const float y = f.fromY + (f.toY - f.fromY) * way - air * (12 + 46 * f.lift) + air * 9 * std::cos(sway * 1.3f);
        const float speck = 0.9f + 0.9f * f.lift;
        const float size = t <= 0 ? f.fromSize
            : f.fromSize + (speck - f.fromSize) * ramp(0, 0.2f, t) + (m_grain - speck) * ramp(0.72f, 1, t);
        // Ink, then grey ash, then the black of the code.
        const float ash = ramp(0.02f, 0.25f, t), set = ramp(0.62f, 0.92f, t);
        const float grey = 0.46f + 0.22f * f.lift;
        const auto shade = [&](float ink) { return (ink + (grey - ink) * ash) * (1 - set) + 0.05f * set; };
        const float alpha = f.fromAlpha + (1 - f.fromAlpha) * ramp(0.05f, 0.4f, t);
        const auto byte = [alpha](float v) { return uchar(std::clamp(v * alpha, 0.0f, 1.0f) * 255 + 0.5f); };
        const uchar r = byte(shade(inkR)), g = byte(shade(inkG)), b = byte(shade(inkB)), a = byte(1);
        const float left = midX + x, top = midY + y;
        (vertex++)->set(left, top, r, g, b, a);
        (vertex++)->set(left + size, top, r, g, b, a);
        (vertex++)->set(left, top + size, r, g, b, a);
        (vertex++)->set(left + size, top + size, r, g, b, a);
    }
    node->markDirty(QSGNode::DirtyGeometry);
    return node;
}
