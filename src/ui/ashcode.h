#pragma once

#include <QColor>
#include <QQuickItem>

#include <vector>

// A line of text that crumbles to ash, which then settles as a QR code. progress 0 is the
// text, 1 the code; both are in the middle of the item.
class AshCode : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(QString text MEMBER m_text NOTIFY changed)
    Q_PROPERTY(QString payload MEMBER m_payload NOTIFY changed)
    Q_PROPERTY(QString fontFamily MEMBER m_fontFamily NOTIFY changed)
    Q_PROPERTY(qreal fontSize MEMBER m_fontSize NOTIFY changed)
    Q_PROPERTY(qreal codeSize MEMBER m_codeSize NOTIFY changed)
    Q_PROPERTY(QColor ink MEMBER m_ink NOTIFY changed)
    Q_PROPERTY(qreal progress READ progress WRITE setProgress NOTIFY progressChanged)

public:
    explicit AshCode(QQuickItem *parent = nullptr);
    qreal progress() const { return m_progress; }
    void setProgress(qreal progress);

signals:
    void changed();
    void progressChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void updatePolish() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;

private:
    struct Flake {
        float fromX, fromY, fromAlpha, fromSize;
        float toX, toY;
        float start, spin, reach, lift; // when it lets go, and how it drifts
    };
    void rebuild();

    QString m_text;
    QString m_payload;
    QString m_fontFamily;
    qreal m_fontSize = 26;
    qreal m_codeSize = 190;
    QColor m_ink = Qt::white;
    qreal m_progress = 0;
    std::vector<Flake> m_flakes;
    float m_grain = 2; // a flake's size as part of the code
    bool m_dirty = true;
};
