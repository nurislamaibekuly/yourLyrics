#include "wideartprovider.h"

#include "catalogsearch.h"
#include "songfiles.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QPointer>
#include <QSaveFile>
#include <QStandardPaths>
#include <QThread>
#include <QUrl>

#include <algorithm>
#include <array>
#include <cmath>
#include <random>
#include <vector>

namespace {

constexpr qint64 kMaxCacheBytes = 150LL * 1024 * 1024;
constexpr qint64 kMissingDays = 14;
constexpr int kBannerWidth = 4320;
constexpr int kBannerHeight = 1080;
// The subject is always in the middle; the far sides only matter to very wide windows.
constexpr int kKeptWidth = 2800;

QString cacheDir()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation)
        + QStringLiteral("/wide-photos");
    QDir().mkpath(dir);
    return dir;
}

void pruneCache()
{
    qint64 total = 0;
    const QFileInfoList files = QDir(cacheDir()).entryInfoList({QStringLiteral("*.jpg")}, QDir::Files, QDir::Time);
    for (const QFileInfo &file : files) {
        total += file.size();
        if (total > kMaxCacheBytes)
            QFile::remove(file.absoluteFilePath());
    }
}

// Photos first: the other banners often have the album's name written on them.
QUrl bannerUrl(const QJsonObject &attributes)
{
    const QJsonObject art = attributes.value(QStringLiteral("editorialArtwork")).toObject();
    for (const char *kind : {"subscriptionHero", "bannerUber"}) {
        const QJsonObject banner = art.value(QLatin1String(kind)).toObject();
        const double height = banner.value(QStringLiteral("height")).toDouble();
        if (height < 700 || banner.value(QStringLiteral("width")).toDouble() / height < 1.7)
            continue;
        QString url = banner.value(QStringLiteral("url")).toString();
        url.replace(QStringLiteral("{w}"), QString::number(kBannerWidth));
        url.replace(QStringLiteral("{h}"), QString::number(kBannerHeight));
        url.replace(QStringLiteral("{c}"), QStringLiteral("sr"));
        url.replace(QStringLiteral("{f}"), QStringLiteral("jpg"));
        const QUrl parsed(url);
        if (parsed.scheme() == QLatin1String("https") && parsed.host().endsWith(QLatin1String(".mzstatic.com")))
            return parsed;
    }
    return {};
}

} // namespace

bool WideArtProvider::removeSpatialLabel(QImage &image)
{
    if (image.width() != kBannerWidth || image.height() != kBannerHeight)
        return false;
    // Always the same box in the same place: 32% of the picture plus a constant grey.
    constexpr int left = 1389, right = 1910, top = 39, bottom = 178, radius = 24;
    constexpr double keep = 0.32, grey = 35.4, brightest = keep * 255 + grey;
    image = image.convertToFormat(QImage::Format_RGB32);

    double error = 0;
    int count = 0;
    auto compare = [&](int xIn, int yIn, int xOut, int yOut) {
        const QRgb in = image.pixel(xIn, yIn), out = image.pixel(xOut, yOut);
        error += std::abs(qRed(in) - (qRed(out) * keep + grey)) + std::abs(qGreen(in) - (qGreen(out) * keep + grey))
            + std::abs(qBlue(in) - (qBlue(out) * keep + grey));
        count += 3;
    };
    for (int y = top + radius; y <= bottom - radius; ++y) {
        compare(left + 5, y, left - 5, y);
        compare(right - 5, y, right + 5, y);
    }
    for (int x = left + radius; x <= right - radius; ++x) {
        compare(x, top + 5, x, top - 5);
        compare(x, bottom - 5, x, bottom + 5);
    }
    int white = 0, checked = 0;
    for (int y = top + 20; y <= bottom - 20; ++y)
        for (int x = left + 140; x <= right - 25; ++x, ++checked)
            white += qGray(image.pixel(x, y)) > 215;
    const double lettering = double(white) / checked;
    if (error / count > 14.0 || lettering < 0.06 || lettering > 0.4)
        return false;

    // Work on the box with a margin that is known to be untouched.
    constexpr int margin = 8;
    const int x0 = left - margin, y0 = top - margin;
    const int w = right - left + 1 + 2 * margin, h = bottom - top + 1 + 2 * margin;
    std::vector<std::array<float, 3>> area(size_t(w) * h);
    std::vector<char> unknown(size_t(w) * h, 0);
    for (int y = 0; y < h; ++y) {
        for (int x = 0; x < w; ++x) {
            const size_t i = size_t(y) * w + x;
            const QRgb p = image.pixel(x0 + x, y0 + y);
            area[i] = {float(qRed(p)), float(qGreen(p)), float(qBlue(p))};
            // Signed distance to the rounded box, negative inside.
            const double qx = std::abs(x0 + x - (left + right) / 2.0) - ((right - left + 1) / 2.0 - radius);
            const double qy = std::abs(y0 + y - (top + bottom) / 2.0) - ((bottom - top + 1) / 2.0 - radius);
            const double distance = std::hypot(std::max(qx, 0.0), std::max(qy, 0.0)) + std::min(std::max(qx, qy), 0.0) - radius;
            if (distance > 1.5)
                continue;
            if (distance > -2.0) {
                unknown[i] = 1;
                continue;
            }
            // Brighter than the box can be: the lettering, with the soft rim around it.
            if (std::max({qRed(p), qGreen(p), qBlue(p)}) > brightest + 9) {
                for (int dy = -6; dy <= 6; ++dy)
                    for (int dx = -6; dx <= 6; ++dx)
                        if (dx * dx + dy * dy <= 38 && x + dx >= 0 && x + dx < w && y + dy >= 0 && y + dy < h)
                            unknown[size_t(y + dy) * w + x + dx] = 1;
            }
            for (float &channel : area[i])
                channel = std::clamp(float((channel - grey) / keep), 0.0f, 255.0f);
        }
    }
    // Fills the unknown pixels smoothly from their surroundings.
    auto fill = [w, h](std::vector<std::array<float, 3>> &pixels, const std::vector<char> &missing, int passes) {
        std::array<double, 3> mean{};
        size_t known = 0;
        for (size_t i = 0; i < pixels.size(); ++i)
            if (!missing[i]) { for (int c = 0; c < 3; ++c) mean[c] += pixels[i][c]; ++known; }
        for (size_t i = 0; i < pixels.size(); ++i)
            if (missing[i]) for (int c = 0; c < 3; ++c) pixels[i][c] = float(mean[c] / std::max<size_t>(1, known));
        for (int pass = 0; pass < passes; ++pass)
            for (int y = 1; y < h - 1; ++y)
                for (int x = 1; x < w - 1; ++x) {
                    const size_t i = size_t(y) * w + x;
                    if (!missing[i]) continue;
                    for (int c = 0; c < 3; ++c) {
                        const float around = (pixels[i - 1][c] + pixels[i + 1][c] + pixels[i - w][c] + pixels[i + w][c]) * 0.25f;
                        pixels[i][c] += 1.9f * (around - pixels[i][c]);
                    }
                }
    };
    fill(area, unknown, 80);

    // On a plain background the recovered box still shows faintly: there the whole box is
    // filled from its rim, with the picture's own grain.
    std::vector<std::array<float, 3>> plain(area);
    std::vector<char> box(area.size(), 0);
    for (int y = margin - 2; y < h - margin + 2; ++y)
        for (int x = margin - 2; x < w - margin + 2; ++x)
            box[size_t(y) * w + x] = 1;
    fill(plain, box, 260);
    double worst = 0;
    constexpr int cell = 20;
    for (int cy = margin; cy + cell <= h - margin; cy += cell)
        for (int cx = margin; cx + cell <= w - margin; cx += cell) {
            double difference = 0;
            for (int y = cy; y < cy + cell; ++y)
                for (int x = cx; x < cx + cell; ++x) {
                    const size_t i = size_t(y) * w + x;
                    for (int c = 0; c < 3; ++c) difference += area[i][c] - plain[i][c];
                }
            worst = std::max(worst, std::abs(difference) / (cell * cell * 3));
        }
    if (worst < 14.0) {
        double grain = 0;
        int samples = 0;
        for (int y : {top - 20, bottom + 20})
            for (int x = left; x <= right; ++x, ++samples)
                grain += std::abs(qGray(image.pixel(x, y)) - (qGray(image.pixel(x - 1, y)) + qGray(image.pixel(x + 1, y))) / 2.0);
        // The mean distance from two neighbours is about a normal spread for noise.
        std::minstd_rand random(1);
        std::normal_distribution<float> noise(0.0f, std::max(0.01f, float(grain / samples)));
        for (size_t i = 0; i < area.size(); ++i)
            if (box[i]) { const float n = noise(random); for (int c = 0; c < 3; ++c) area[i][c] = plain[i][c] + n; }
    }
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            const auto &p = area[size_t(y) * w + x];
            auto level = [](float v) { return std::clamp(int(std::lround(v)), 0, 255); };
            image.setPixel(x0 + x, y0 + y, qRgb(level(p[0]), level(p[1]), level(p[2])));
        }
    return true;
}

WideArtProvider::WideArtProvider(QObject *parent)
    : QObject(parent)
{
    m_giveUp.setSingleShot(true);
    m_giveUp.setInterval(6000);
    connect(&m_giveUp, &QTimer::timeout, this, [this] { setUrl({}); });
}

WideArtProvider::~WideArtProvider()
{
    cancel();
    for (QThread *thread : std::as_const(m_threads)) {
        thread->disconnect(this);
        // One stuck in a download is left to the process exit.
        if (thread->wait(1500))
            delete thread;
    }
}

void WideArtProvider::cancel()
{
    ++m_request;
    if (m_cancelled)
        m_cancelled->store(true, std::memory_order_release);
    m_cancelled.reset();
}

void WideArtProvider::setUrl(const QString &url)
{
    m_giveUp.stop();
    if (m_url == url)
        return;
    m_url = url;
    emit urlChanged();
}

void WideArtProvider::request(const QString &titleRaw, const QString &artistRaw, const QString &albumRaw,
                              double durationSeconds, bool enabled)
{
    const QString title = titleRaw.trimmed(), artist = artistRaw.trimmed(), album = albumRaw.trimmed();
    // Their own cover isn't replaced by the album's picture.
    if (!enabled || title.isEmpty() || artist.isEmpty() || title == QLatin1String("No song playing")
        || !SongFiles::path(QStringLiteral("artwork"), title, artist).isEmpty()
        || !SongFiles::path(QStringLiteral("animated"), title, artist).isEmpty()) {
        cancel();
        m_key.clear();
        setUrl({});
        return;
    }

    const QString key = QString::fromLatin1(QCryptographicHash::hash(
        (artist + QLatin1Char('\x1f') + (album.isEmpty() ? title + QStringLiteral("\x1fsong") : album)).toLower().toUtf8(),
        QCryptographicHash::Sha1).toHex());
    if (key == m_key)
        return;
    cancel();
    m_key = key;

    const QString picture = cacheDir() + QLatin1Char('/') + key + QStringLiteral(".jpg");
    const QString missing = cacheDir() + QLatin1Char('/') + key + QStringLiteral(".none");
    if (QFileInfo(picture).size() > 4096) {
        setUrl(QUrl::fromLocalFile(picture).toString());
        return;
    }
    const QFileInfo none(missing);
    if (none.exists() && none.lastModified().daysTo(QDateTime::currentDateTime()) < kMissingDays) {
        setUrl({});
        return;
    }
    if (!m_url.isEmpty())
        m_giveUp.start();

    m_cancelled = std::make_shared<std::atomic<bool>>(false);
    QPointer<WideArtProvider> self(this);
    QThread *worker = QThread::create([self, request = m_request, cancelled = m_cancelled,
                                       title, artist, album, durationSeconds, picture, missing] {
        bool answered = true;
        QUrl source;
        QStringList tried;
        for (int step = 0; step < Catalog::albumSteps && source.isEmpty() && tried.size() < 6; ++step) {
            const auto albums = Catalog::findAlbums(step, title, artist, album, durationSeconds, &answered, cancelled);
            for (const Catalog::Album &candidate : albums) {
                if (cancelled->load(std::memory_order_acquire))
                    return;
                if (tried.contains(candidate.id) || tried.size() >= 6)
                    continue;
                tried.append(candidate.id);
                QJsonObject attributes = candidate.attributes;
                if (attributes.isEmpty()) {
                    int status = 0;
                    attributes = Catalog::albumAttributes(candidate.id, &status, cancelled);
                    answered = answered && (status == 200 || status == 404);
                }
                if (Catalog::sameAlbum(attributes, album, artist))
                    source = bannerUrl(attributes);
                if (!source.isEmpty())
                    break;
            }
            // Its editions are known and have no photo: looking elsewhere finds the same ones.
            if (!tried.isEmpty() && step > 0)
                break;
        }
        bool saved = false;
        if (!source.isEmpty()) {
            QImage image = QImage::fromData(Catalog::download(source, 24 * 1024 * 1024, cancelled));
            if (cancelled->load(std::memory_order_acquire))
                return;
            if (!image.isNull()) {
                removeSpatialLabel(image);
                const int width = std::min(image.width(), kKeptWidth);
                image = image.copy((image.width() - width) / 2, 0, width, image.height());
                QSaveFile out(picture);
                saved = out.open(QIODevice::WriteOnly) && image.save(&out, "JPG", 93) && out.commit();
            }
        } else if (answered && !cancelled->load(std::memory_order_acquire)) {
            QFile none(missing);
            if (none.open(QIODevice::WriteOnly | QIODevice::Truncate))
                none.write("\n");
        }
        if (saved)
            pruneCache();
        qInfo() << "[wide-art]" << title << "albums" << tried.size() << "found" << !source.isEmpty() << "saved" << saved;
        if (cancelled->load(std::memory_order_acquire) || !self)
            return;
        const QString url = saved ? QUrl::fromLocalFile(picture).toString() : QString();
        QMetaObject::invokeMethod(self.data(), [self, request, url] {
            if (self && request == self->m_request)
                self->setUrl(url);
        }, Qt::QueuedConnection);
    });
    m_threads.append(worker);
    connect(worker, &QThread::finished, this, [this, worker] {
        m_threads.removeAll(worker);
        worker->deleteLater();
    });
    worker->start();
}
