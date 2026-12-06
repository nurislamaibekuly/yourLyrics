#include "mocknowplaying.h"

#include <QTimer>

#include <algorithm>

namespace {

// Helper to build a timed word-by-word line with optional sustained final word
// (duration >= 1.5s triggers Apple Music's per-glyph emphasis & glow flourish).
MockNowPlaying::LyricLine makeTimedLine(double start,
                                        const QStringList &tokens,
                                        const QVector<double> &durations,
                                        const QString &voice = QString(),
                                        double bgStart = -1.0,
                                        const QStringList &bgTokens = {},
                                        const QVector<double> &bgDurations = {},
                                        bool bgBefore = false)
{
    MockNowPlaying::LyricLine line;
    line.time = start;
    line.voice = voice;
    double cursor = start;
    QString joined;
    for (int i = 0; i < tokens.size(); ++i) {
        const QString raw = tokens[i];
        const QString withSpace = (i + 1 < tokens.size()) ? (raw + QLatin1Char(' ')) : raw;
        const double dur = (i < durations.size()) ? durations[i] : 0.42;
        line.words.append({withSpace, cursor, cursor + dur});
        joined += withSpace;
        cursor += dur;
    }
    line.end = cursor;
    line.text = joined;

    if (bgStart >= 0.0 && !bgTokens.isEmpty()) {
        double bgCursor = bgStart;
        QString bgJoined;
        for (int i = 0; i < bgTokens.size(); ++i) {
            const QString raw = bgTokens[i];
            const QString withSpace = (i + 1 < bgTokens.size()) ? (raw + QLatin1Char(' ')) : raw;
            const double dur = (i < bgDurations.size()) ? bgDurations[i] : 0.38;
            line.backgroundWords.append({withSpace, bgCursor, bgCursor + dur});
            bgJoined += withSpace;
            bgCursor += dur;
        }
        line.backgroundText = bgJoined;
        line.backgroundBefore = bgBefore;
        line.end = std::max(line.end, bgCursor);
    }
    return line;
}

MockNowPlaying::Track makeAfterglow()
{
    return {
        QStringLiteral("Afterglow"),
        QStringLiteral("Mira Vale"),
        QStringLiteral("Night Bloom"),
        QStringLiteral("Apple Music"),
        QStringLiteral("qrc:/shared/fallback.png"),
        118.0,
        {
            makeTimedLine(0.3,  {"Streetlights", "blur", "into", "gold"},
                                {0.65, 0.48, 0.42, 1.85},
                                QString(), 2.1, {"blur", "into", "gold"}, {0.42, 0.36, 0.85}),
            makeTimedLine(4.1,  {"We're", "running", "on", "an", "afterglow"},
                                {0.42, 0.55, 0.30, 0.28, 1.75}),
            makeTimedLine(7.8,  {"Every", "shadow", "learns", "to", "glow"},
                                {0.48, 0.56, 0.46, 0.32, 1.90},
                                QString(), 9.7, {"learns", "to", "glow"}, {0.44, 0.32, 0.90}),
            makeTimedLine(11.8, {"Hold", "the", "moment,", "let", "it", "flow"},
                                {0.50, 0.28, 0.62, 0.38, 0.30, 1.85}),
            // 9-second instrumental interlude between 15.73s and 24.8s -> breathing dots!
            makeTimedLine(24.8, {"The", "city", "breathes", "in", "slow", "motion"},
                                {0.30, 0.52, 0.64, 0.32, 1.35, 1.20},
                                QString(), 27.5, {"in", "slow", "motion"}, {0.32, 0.52, 0.85}),
            makeTimedLine(29.6, {"Waves", "of", "colour", "cross", "the", "ocean"},
                                {0.62, 0.26, 0.54, 0.48, 0.28, 1.65}),
            makeTimedLine(33.8, {"Nothing", "here", "needs", "a", "name"},
                                {0.58, 0.42, 0.48, 0.26, 1.95}),
            makeTimedLine(37.9, {"We", "are", "sparks", "inside", "the", "flame"},
                                {0.36, 0.32, 0.62, 0.54, 0.28, 1.90},
                                QString(), 40.0, {"inside", "the", "flame"}, {0.45, 0.30, 0.95}),
            makeTimedLine(42.2, {"Afterglow,", "don't", "let", "me", "go"},
                                {1.25, 0.44, 0.42, 0.38, 2.10}),
            makeTimedLine(47.0, {"Keep", "the", "night", "in", "stereo"},
                                {0.48, 0.30, 1.40, 0.32, 1.55}),
            makeTimedLine(51.4, {"Every", "heartbeat", "turns", "to", "light"},
                                {0.48, 0.68, 0.48, 0.30, 1.85}),
            makeTimedLine(55.6, {"Fade", "into", "the", "afterglow"},
                                {1.35, 0.55, 0.32, 2.20}),
        },
    };
}

QVector<MockNowPlaying::LyricLine> glasshouseLines()
{
    return {
        makeTimedLine(0.3,  {"Build", "me", "a", "room", "made", "of", "light"},
                            {0.46, 0.34, 0.24, 0.56, 0.42, 0.28, 1.85}, QStringLiteral("v1")),
        makeTimedLine(4.5,  {"Every", "wall", "a", "window"},
                            {0.52, 1.35, 0.26, 1.45}, QStringLiteral("v2")),
        makeTimedLine(8.3,  {"I", "can", "see", "the", "whole", "skyline"},
                            {0.30, 0.32, 0.48, 0.26, 0.52, 1.65}, QStringLiteral("v1")),
        makeTimedLine(12.0, {"Floating", "in", "the", "middle"},
                            {0.72, 0.30, 0.28, 1.60}, QStringLiteral("v2")),
        makeTimedLine(15.2, {"If", "it", "all", "comes", "crashing", "down"},
                            {0.28, 0.26, 0.46, 0.42, 0.66, 1.90}, QStringLiteral("v1")),
        makeTimedLine(19.5, {"We'll", "be", "standing", "in", "the", "sound"},
                            {0.44, 0.32, 0.64, 0.30, 0.28, 1.95}, QStringLiteral("v2")),
        makeTimedLine(23.8, {"Glasshouse,", "glasshouse"},
                            {1.45, 1.85}, QStringLiteral("v1")),
        makeTimedLine(27.5, {"Nothing", "left", "to", "hide", "now"},
                            {0.58, 0.46, 0.32, 1.35, 1.50}, QStringLiteral("v2")),
        makeTimedLine(32.1, {"Let", "the", "morning", "find", "us", "here"},
                            {0.38, 0.28, 0.62, 0.48, 0.34, 1.80}, QStringLiteral("v1")),
        makeTimedLine(36.4, {"Crystal", "bright", "and", "clear"},
                            {0.64, 1.30, 0.32, 1.95}, QStringLiteral("v2")),
    };
}

QVector<MockNowPlaying::LyricLine> lowTideLines()
{
    return {
        makeTimedLine(0.3,  {"Low", "tide,", "silver", "sand"},
                            {0.55, 1.25, 0.62, 1.75}),
        makeTimedLine(4.8,  {"Your", "shadow", "in", "my", "hand"},
                            {0.42, 0.62, 0.30, 0.34, 1.85}),
        makeTimedLine(8.6,  {"Everything", "the", "water", "kept"},
                            {0.82, 0.28, 0.56, 1.60}),
        makeTimedLine(12.2, {"Washed", "up", "while", "we", "slept"},
                            {0.54, 0.34, 0.46, 0.32, 1.90}),
        makeTimedLine(16.0, {"Take", "the", "long", "way", "home"},
                            {0.48, 0.28, 1.20, 0.46, 1.95}),
        makeTimedLine(20.7, {"Leave", "the", "radio", "on"},
                            {0.52, 0.28, 0.68, 1.80}),
        makeTimedLine(24.3, {"Moonlight,", "beautiful"},
                            {1.45, 1.85}),
        makeTimedLine(28.0, {"Every", "wave", "a", "quiet", "drum"},
                            {0.48, 0.58, 0.24, 0.62, 1.75}),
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
        QStringLiteral("qrc:/shared/fallback.png"),
        96.0,
        glasshouseLines(),
    };
    Track lowTide{
        QStringLiteral("Low Tide"),
        QStringLiteral("Juniper North"),
        QStringLiteral("Coastline"),
        QStringLiteral("Apple Music"),
        QStringLiteral("qrc:/shared/fallback.png"),
        84.0,
        lowTideLines(),
    };

    m_tracks = {makeAfterglow(), glasshouse, lowTide};
    m_clock.start();
    loadTrack(0, true);

    auto *timer = new QTimer(this);
    timer->setInterval(33);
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

double MockNowPlaying::livePosition() const
{
    if (!m_playing)
        return m_position;
    const double elapsed = static_cast<double>(m_clock.nsecsElapsed()) / 1e9;
    return std::min(duration(), m_position + elapsed);
}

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
    m_position = livePosition();
    m_playing = false;
    emit positionChanged();
    emit playingChanged();
}

void MockNowPlaying::next()
{
    loadTrack((m_index + 1) % m_tracks.size(), m_playing);
}

void MockNowPlaying::previous()
{
    if (livePosition() > 3.0) {
        seek(0.0);
        return;
    }
    loadTrack((m_index + m_tracks.size() - 1) % m_tracks.size(), m_playing);
}

void MockNowPlaying::seek(double seconds)
{
    const double clamped = std::clamp(seconds, 0.0, duration());
    m_clock.restart();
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
        QVariantList wordsList;
        wordsList.reserve(line.words.size());
        for (const auto &w : line.words) {
            wordsList.append(QVariantMap{
                {QStringLiteral("text"), w.text},
                {QStringLiteral("time"), w.time},
                {QStringLiteral("end"), w.end},
            });
        }
        QVariantMap map{
            {QStringLiteral("time"), line.time},
            {QStringLiteral("end"), line.end},
            {QStringLiteral("text"), line.text},
            {QStringLiteral("words"), wordsList},
        };
        if (!line.voice.isEmpty())
            map.insert(QStringLiteral("voice"), line.voice);
        if (!line.backgroundText.isEmpty() || !line.backgroundWords.isEmpty()) {
            QVariantList bgList;
            bgList.reserve(line.backgroundWords.size());
            for (const auto &bw : line.backgroundWords) {
                bgList.append(QVariantMap{
                    {QStringLiteral("text"), bw.text},
                    {QStringLiteral("time"), bw.time},
                    {QStringLiteral("end"), bw.end},
                });
            }
            map.insert(QStringLiteral("backgroundText"), line.backgroundText);
            map.insert(QStringLiteral("backgroundWords"), bgList);
            map.insert(QStringLiteral("backgroundBefore"), line.backgroundBefore);
        }
        m_lyrics.append(map);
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
