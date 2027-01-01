#pragma once

#include <QColor>
#include <QElapsedTimer>
#include <QHash>
#include <QImage>
#include <QQuickItem>
#include <QRectF>
#include <QString>
#include <QVector>

// GPU-accelerated SwiftUI `.contentTransition(.numericText())` item:
// - Closed-form damped harmonic oscillator (underdamped / critical / overdamped)
//   with exact analytic position + velocity sampling on mid-flight interruption.
// - Right-aligned place-value diff with odometer carry & per-digit stagger.
// - Single-draw-call Retina dual-atlas (crisp + pre-blurred) GPU shader with
//   vertical 22%/78% feather mask and optional additive plus-lighter output.
class NumericTextItem : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(QString text READ text WRITE setText NOTIFY textChanged)
    Q_PROPERTY(double numericValue READ numericValue WRITE setNumericValue NOTIFY numericValueChanged)
    Q_PROPERTY(bool animate READ animate WRITE setAnimate NOTIFY animateChanged)
    Q_PROPERTY(bool countsDown READ countsDown WRITE setCountsDown NOTIFY countsDownChanged)
    Q_PROPERTY(QString fontFamily READ fontFamily WRITE setFontFamily NOTIFY styleChanged)
    Q_PROPERTY(qreal fontSize READ fontSize WRITE setFontSize NOTIFY styleChanged)
    Q_PROPERTY(int fontWeight READ fontWeight WRITE setFontWeight NOTIFY styleChanged)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged)
    Q_PROPERTY(bool plusLighter READ plusLighter WRITE setPlusLighter NOTIFY styleChanged)
    Q_PROPERTY(bool trailingAnchor READ trailingAnchor WRITE setTrailingAnchor NOTIFY styleChanged)
    // Digits as wide as they are drawn instead of all the same: for a clock, not for a running count.
    Q_PROPERTY(bool proportional READ proportional WRITE setProportional NOTIFY styleChanged)
    Q_PROPERTY(qreal letterSpacing READ letterSpacing WRITE setLetterSpacing NOTIFY styleChanged)
    Q_PROPERTY(qreal stiffness READ stiffness WRITE setStiffness NOTIFY springChanged)
    Q_PROPERTY(qreal damping READ damping WRITE setDamping NOTIFY springChanged)
    Q_PROPERTY(qreal staggerMs READ staggerMs WRITE setStaggerMs NOTIFY springChanged)
    // How far a rolling digit goes, as a share of the line height.
    Q_PROPERTY(qreal travel MEMBER m_travel NOTIFY springChanged)
    Q_PROPERTY(qreal dpr READ dpr WRITE setDpr NOTIFY styleChanged)
    Q_PROPERTY(qreal contentWidth READ contentWidth NOTIFY layoutChanged)
    Q_PROPERTY(qreal contentHeight READ contentHeight NOTIFY layoutChanged)
    Q_PROPERTY(qreal verticalPad READ verticalPad NOTIFY layoutChanged)

public:
    explicit NumericTextItem(QQuickItem *parent = nullptr);

    QString text() const { return m_text; }
    void setText(const QString &t);

    double numericValue() const { return m_numericValue; }
    void setNumericValue(double v);

    bool animate() const { return m_animate; }
    void setAnimate(bool a);

    bool countsDown() const { return m_countsDown; }
    void setCountsDown(bool c);

    QString fontFamily() const { return m_fontFamily; }
    void setFontFamily(const QString &f);

    bool proportional() const { return m_proportional; }
    void setProportional(bool on);

    qreal letterSpacing() const { return m_letterSpacing; }
    void setLetterSpacing(qreal spacing);

    qreal fontSize() const { return m_fontSize; }
    void setFontSize(qreal s);

    int fontWeight() const { return m_fontWeight; }
    void setFontWeight(int w);

    QColor color() const { return m_color; }
    void setColor(const QColor &c);

    bool plusLighter() const { return m_plusLighter; }
    void setPlusLighter(bool p);

    bool trailingAnchor() const { return m_trailingAnchor; }
    void setTrailingAnchor(bool t);

    qreal stiffness() const { return m_stiffness; }
    void setStiffness(qreal k);

    qreal damping() const { return m_damping; }
    void setDamping(qreal c);

    qreal staggerMs() const { return m_staggerMs; }
    void setStaggerMs(qreal ms);

    qreal dpr() const { return m_dpr; }
    void setDpr(qreal d);

    qreal contentWidth() const { return m_contentWidth; }
    qreal contentHeight() const { return m_contentHeight; }
    qreal verticalPad() const { return m_verticalPad; }

    Q_INVOKABLE void snapText(const QString &text, double value = 0.0);

signals:
    void textChanged();
    void numericValueChanged();
    void animateChanged();
    void countsDownChanged();
    void styleChanged();
    void colorChanged();
    void springChanged();
    void layoutChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *) override;
    void updatePolish() override;
    void releaseResources() override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;

private:
    struct SpringParams {
        double k = 300.0;
        double c = 22.0;
        double w0 = 17.3205080757;
        double z = 0.6350852961;
    };

    struct Channel {
        double target = 0.0;
        double x0 = 0.0;
        double v0 = 0.0;
        double t0 = 0.0; // seconds on m_clock
        double lo = -1e9;
        double hi = 1e9;
        double eps = 0.04;
        bool active = false;
        SpringParams sp;

        double sampleValue(double nowSec, double *outVel = nullptr) const;
        bool stepCheckSettled(double nowSec);
        void to(double nextTarget, double nowSec, double delaySec, const SpringParams &spring);
        void snap(double v);
    };

    struct Glyph {
        QChar ch;
        bool exiting = false;
        Channel cx;
        Channel cy;
        Channel cs;
        Channel co;
        Channel cb;

        bool isActive() const {
            return cx.active || cy.active || cs.active || co.active || cb.active;
        }
        void init(QChar c, double x, double y, double s, double o, double b);
        void go(double x, double y, double s, double o, double b,
                double nowSec, const SpringParams &sp, double delaySec);
    };

    struct AtlasGlyph {
        QRectF sharpUv;
        QRectF blurUv;
        qreal advance = 0.0;
        qreal cellW = 0.0;
        qreal cellH = 0.0;
        qreal padX = 0.0;
        qreal padY = 0.0;
    };

    static void solveSpring(const SpringParams &sp, double x0, double v0, double t,
                            double &outX, double &outV);

    double nowSec() const;
    SpringParams currentSpring() const;
    void rebuildAtlas();
    double maxBlur() const;
    qreal charAdvance(QChar ch) const;
    QVector<qreal> computePositions(const QString &str, qreal &outTotal) const;
    void applyTransition(const QString &nextText, bool up, bool animate);
    void relayoutActive(bool animate);
    void scheduleFrame();

    QString m_text;
    double m_numericValue = 0.0;
    double m_lastNumericValue = 0.0;
    bool m_hasNumericValue = false;
    bool m_animate = true;
    bool m_countsDown = false;

    QString m_fontFamily = QStringLiteral("SF Pro Display");
    qreal m_fontSize = 13.0;
    bool m_proportional = false;
    qreal m_letterSpacing = 0;
    int m_fontWeight = 400;
    QColor m_color = QColor(255, 255, 255, 99);
    bool m_plusLighter = true;
    bool m_trailingAnchor = false;

    qreal m_stiffness = 210.0;
    qreal m_damping = 20.8;
    qreal m_staggerMs = 28.0;
    qreal m_travel = 0.62;
    qreal m_dpr = 2.0;

    qreal m_contentWidth = 0.0;
    qreal m_contentHeight = 16.0;
    qreal m_verticalPad = 6.0;
    qreal m_digitAdvance = 8.0;

    QElapsedTimer m_clock;
    bool m_atlasDirty = true;
    bool m_atlasTextureDirty = true;
    bool m_animating = false;

    QImage m_atlasImage;
    QHash<ushort, AtlasGlyph> m_atlasMap;

    QVector<Glyph> m_glyphs;
    QVector<Glyph> m_exiting;
};
