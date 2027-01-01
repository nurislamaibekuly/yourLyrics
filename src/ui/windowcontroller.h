#pragma once

#include <QElapsedTimer>
#include <QObject>
#include <QHash>
#include <QPointer>
#include <QRect>
#include <QWindow>

class WindowController final : public QObject {
    Q_OBJECT
public:
    using QObject::QObject;
    ~WindowController() override { setKeepAwake(false); }
    // Stops the screen from dimming or sleeping while on.
    Q_INVOKABLE void setKeepAwake(bool awake);
    Q_INVOKABLE void applyStyle(QWindow *window, const QString &style);
    Q_INVOKABLE bool beginResize(QWindow *window, int edges, const QPointF &globalPosition);
    Q_INVOKABLE bool beginMove(QWindow *window, const QPointF &globalPosition);
    Q_INVOKABLE void updateDrag(const QPointF &globalPosition);
    Q_INVOKABLE void endDrag();
    // Keeps the window square while its edges are dragged the system's own way.
    Q_INVOKABLE void keepSquare(QWindow *window);
    static QRect resizedGeometry(const QRect &start, Qt::Edges edges, const QPoint &delta,
                                 const QSize &minimum, const QSize &maximum);
    // The iPhone a window dragged from one phone size to another shape should become. Pulled
    // well out of shape it turns over, otherwise it grows or shrinks the way it stands.
    // seen: the window really had that shape, and one wider than tall has to stay so.
    static QSize phoneSize(const QSize &dragged, const QSize &was, const QSize &minimum, const QSize &area,
                           bool seen = false);
protected:
    bool eventFilter(QObject *object, QEvent *event) override;
private:
    struct State {
        bool portrait = false;
        bool restoring = false;
        bool initialized = false;
        bool shadowQueued = false;
        quint64 shadowRequest = 0;
        QRect desktop;
        Qt::WindowStates desktopState;
        quint64 generation = 0;
        bool shapeQueued = false;
        QSize phone;      // the last phone size it had
        QSize shapedFrom; // what it was last corrected from, and when
        QElapsedTimer shapedAt;
    };
    void shapeSoon(QWindow *window);
    void shapePhone(QWindow *window);
    void refreshShadowSoon(QWindow *window);
    void finishStyle(QWindow *window, const QString &style, quint64 generation);
    QHash<QWindow *, State> m_states;
    QPointer<QWindow> m_dragWindow;
    QRect m_dragStart;
    QPoint m_dragOrigin;
    bool m_awake = false;
    quint32 m_awakeId = 0;
    Qt::Edges m_dragEdges;
};
