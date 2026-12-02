#include "mocknowplaying.h"

#include <QTimer>

#include <algorithm>

namespace {

MockNowPlaying::Track makeAfterglow()
{
    return {
        QStringLiteral("Afterglow"),
        QStringLiteral("Mira Vale"),
        QStringLiteral("Night Bloom"),
        QStringLiteral("Apple Music"),
        QStringLiteral("qrc:/demo/afterglow.svg"),
        198.0,
        {
            {0.0, QStringLiteral("Streetlights blur into gold")},
            {14.0, QStringLiteral("We're running on an afterglow")},
            {29.0, QStringLiteral("Every shadow learns to glow")},
            {44.0, QStringLiteral("Hold the moment, let it flow")},
            {62.0, QStringLiteral("The city breathes in slow motion")},
            {80.0, QStringLiteral("Waves of colour cross the ocean")},
            {99.0, QStringLiteral("Nothing here needs a name")},
            {117.0, QStringLiteral("We are sparks inside the flame")},
            {136.0, QStringLiteral("Afterglow, don't let me go")},
            {154.0, QStringLiteral("Keep the night in stereo")},
            {172.0, QStringLiteral("We are sparks inside the flame")},
            {188.0, QStringLiteral("Afterglow")},
        },
    };
}

QVector<MockNowPlaying::LyricLine> glasshouseLines()
{
    return {
        {0.0, QStringLiteral("Build me a room made of light")},
        {16.0, QStringLiteral("Every wall a window")},
        {33.0, QStringLiteral("I can see the whole skyline")},
        {51.0, QStringLiteral("Floating in the middle")},
        {70.0, QStringLiteral("If it all comes crashing down")},
        {89.0, QStringLiteral("We'll be standing in the sound")},
        {108.0, QStringLiteral("Glasshouse, glasshouse")},
        {126.0, QStringLiteral("Nothing left to hide now")},
        {145.0, QStringLiteral("Let the morning find us here")},
        {164.0, QStringLiteral("Crystal bright and clear")},
        {185.0, QStringLiteral("Glasshouse, glasshouse")},
        {207.0, QStringLiteral("Nothing left to hide now")},
    };
}

QVector<MockNowPlaying::LyricLine> lowTideLines()
{
    return {
        {0.0, QStringLiteral("Low tide, silver sand")},
        {15.0, QStringLiteral("Your shadow in my hand")},
        {31.0, QStringLiteral("Everything the water kept")},
        {48.0, QStringLiteral("Washed up while we slept")},
        {66.0, QStringLiteral("Take the long way home")},
        {84.0, QStringLiteral("Leave the radio on")},
        {102.0, QStringLiteral("Low tide, let it pull")},
        {121.0, QStringLiteral("Moonlight, beautiful")},
        {141.0, QStringLiteral("Every wave a quiet drum")},
        {160.0, QStringLiteral("Telling us to come")},
        {178.0, QStringLiteral("Low tide")},
    };
}

} // namespace

MockNowPlaying::MockNowPlaying(QObject *parent)
    : QObject(parent)
{
    Track glasshouse{
        QStringLiteral("Glasshouse"),
        QStringLiteral("The Paper Moons"),
        QStringLiteral("Open Rooms"),
        QStringLiteral("Spotify"),
        QStringLiteral("qrc:/demo/glasshouse.svg"),
        224.0,
        glasshouseLines(),
    };
    Track lowTide{
        QStringLiteral("Low Tide"),
        QStringLiteral("Juniper North"),
        QStringLiteral("Coastline"),
        QStringLiteral("Apple Music"),
        QStringLiteral("qrc:/demo/lowtide.svg"),
        186.0,
        lowTideLines(),
    };

    m_tracks = {makeAfterglow(), glasshouse, lowTide};
    m_clock.start();
    loadTrack(0, true);

    auto *timer = new QTimer(this);
    timer->setInterval(80);
    timer->setTimerType(Qt::PreciseTimer);
    connect(timer, &QTimer::timeout, this, &MockNowPlaying::tick);
    timer->start();
}

QString MockNowPlaying::title() const { return m_tracks.at(m_index).title; }
QString MockNowPlaying::artist() const { return m_tracks.at(m_index).artist; }
QString MockNowPlaying::album() const { return m_tracks.at(m_index).album; }
QString MockNowPlaying::source() const { return m_tracks.at(m_index).source; }
QString MockNowPlaying::artwork() const { return m_tracks.at(m_index).artwork; }
QVariantList MockNowPlaying::lyrics() const { return m_lyrics; }
double MockNowPlaying::position() const { return m_position; }
double MockNowPlaying::duration() const { return m_tracks.at(m_index).duration; }
bool MockNowPlaying::playing() const { return m_playing; }
bool MockNowPlaying::controlsAvailable() const { return true; }
double MockNowPlaying::volume() const { return m_volume; }

void MockNowPlaying::togglePlay()
{
    if (m_playing)
        pause();
    else
        play();
}

void MockNowPlaying::play()
{
    if (m_playing)
        return;
    m_playing = true;
    m_clock.restart();
    emit playingChanged();
}

void MockNowPlaying::pause()
{
    if (!m_playing)
        return;
    m_playing = false;
    emit playingChanged();
}

void MockNowPlaying::next()
{
    loadTrack((m_index + 1) % m_tracks.size(), m_playing);
}

void MockNowPlaying::previous()
{
    // Match the usual transport feel: restart the current song unless we are
    // already near its beginning, then move to the previous track.
    if (m_position > 3.0) {
        seek(0.0);
        return;
    }
    loadTrack((m_index + m_tracks.size() - 1) % m_tracks.size(), m_playing);
}

void MockNowPlaying::seek(double seconds)
{
    const double clamped = std::clamp(seconds, 0.0, duration());
    if (qFuzzyCompare(m_position + 1.0, clamped + 1.0))
        return;
    m_position = clamped;
    emit positionChanged();
}

void MockNowPlaying::setVolume(double fraction)
{
    const double clamped = std::clamp(fraction, 0.0, 1.0);
    if (qFuzzyCompare(m_volume + 1.0, clamped + 1.0))
        return;
    m_volume = clamped;
    emit volumeChanged();
}

QString MockNowPlaying::formatTime(double seconds) const
{
    const int whole = std::max(0, static_cast<int>(seconds));
    return QStringLiteral("%1:%2").arg(whole / 60).arg(whole % 60, 2, 10, QLatin1Char('0'));
}

void MockNowPlaying::loadTrack(int index, bool keepPlaying)
{
    m_index = index;
    m_position = 0.0;
    m_lyrics.clear();
    for (const auto &line : m_tracks.at(m_index).lyrics) {
        m_lyrics.append(QVariantMap{
            {QStringLiteral("time"), line.time},
            {QStringLiteral("text"), line.text},
        });
    }
    m_playing = keepPlaying;
    m_clock.restart();
    emit trackChanged();
    emit positionChanged();
    emit playingChanged();
}

void MockNowPlaying::tick()
{
    const double elapsed = static_cast<double>(m_clock.restart()) / 1000.0;
    if (!m_playing)
        return;
    m_position += elapsed;
    if (m_position >= duration()) {
        loadTrack((m_index + 1) % m_tracks.size(), true);
        return;
    }
    emit positionChanged();
}
