#pragma once

#include <QString>
#include <QTimer>

#include <functional>
#include <utility>

// Keeps the previous cover for a while when a new song has none yet. Players often send
// the title first and the cover a moment later, and showing the placeholder in between flashes.
class ArtworkHold final
{
public:
    static constexpr int kHoldMs = 10000;

    explicit ArtworkHold(std::function<void()> expired)
    {
        m_timer.setSingleShot(true);
        m_timer.setInterval(kHoldMs);
        QObject::connect(&m_timer, &QTimer::timeout, &m_timer, [this, expired = std::move(expired)]() {
            m_url.clear();
            expired();
        });
    }

    // The held cover, or empty when nothing is held.
    const QString &url() const { return m_url; }

    // shown is the cover on screen before a change, current the song's own one after it.
    void update(const QString &shown, const QString &current, bool newSong)
    {
        if (!current.isEmpty()) {
            m_timer.stop();
            m_url.clear();
        } else if (!shown.isEmpty() && (newSong || m_url.isEmpty())) {
            m_url = shown;
            m_timer.start();
        }
    }

private:
    QTimer m_timer;
    QString m_url;
};
