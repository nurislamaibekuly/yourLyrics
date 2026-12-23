#include "singmodel.h"

#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>
#include <utility>

namespace {

// Deezer's Spleeter (MIT), converted to ONNX by the sherpa-onnx project. Pinned to one
// revision, and every file is checked before it is used.
#ifndef YOURLYRICS_SING_MODEL_URL
#define YOURLYRICS_SING_MODEL_URL \
    "https://huggingface.co/csukuangfj/sherpa-onnx-spleeter-2stems-fp16/resolve/93ba771920ade509f8cbd6825b1a90856c797e08/"
#endif

struct ModelFile {
    const char *source;
    const char *name;
    qint64 size;
    const char *sha256;
};
constexpr ModelFile kFiles[] = {
    {"vocals.fp16.onnx", "vocals.onnx", 19681017,
     "24cef84aedcd1fe87c0b743ef3370ad34dc1fabf6c9014d6128a75a538c7b668"},
    {"accompaniment.fp16.onnx", "music.onnx", 19681024,
     "d14cea55793cc531a5875f5f4da08207d1c5ab9292e8e0099a104eecb014fcc0"},
};
constexpr int kFileCount = int(std::size(kFiles));

// The model's declared input length is changed from 512 to 64 spectra: the network is fully
// convolutional, and a window of 1.5 seconds instead of 12 is what makes it fast enough to
// run live. 64 is written in two bytes to keep the size. Must match SpleeterStream::kFrames.
const QByteArray kLongWindow = QByteArrayLiteral("\n\x03\x08\x80\x04\n\x03\x08\x80\x08");
const QByteArray kShortWindow = QByteArrayLiteral("\n\x03\x08\xc0\x00\n\x03\x08\x80\x08");

qint64 totalSize()
{
    qint64 total = 0;
    for (const ModelFile &file : kFiles)
        total += file.size;
    return total;
}

QString storage()
{
    // Not inside "yourLyrics": on Linux that is the installed app, which updates replace.
    return QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
        + QStringLiteral("/yourLyrics-sing");
}

QString pathOf(const ModelFile &file)
{
    return SingModel::folder() + QLatin1Char('/') + QLatin1String(file.name);
}

// Files only get their final name once they are checked, so the size is enough here.
bool present(const ModelFile &file)
{
    const QFileInfo info(pathOf(file));
    return info.isFile() && info.size() == file.size;
}

bool allPresent()
{
    return std::all_of(std::begin(kFiles), std::end(kFiles), present);
}

} // namespace

SingModel::SingModel(QObject *parent)
    : QObject(parent)
    , m_ready(!required() || allPresent())
{
}

bool SingModel::required()
{
#if defined(YOURLYRICS_SING_MODEL_TEST) || defined(Q_OS_WIN) || (defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID))
    return true;
#else
    return false;
#endif
}

QString SingModel::folder()
{
    // Named after the format, so a later model never mixes with this one.
    return required() ? storage() + QStringLiteral("/spleeter-64") : QString();
}

bool SingModel::removeAll()
{
    return !required() || !QFileInfo::exists(storage()) || QDir(storage()).removeRecursively();
}

QString SingModel::sizeText() const
{
    return QStringLiteral("%1 MB").arg(qRound(double(totalSize()) / 1e6));
}

double SingModel::progress() const
{
    qint64 done = m_data.size();
    for (int i = 0; i < m_index; ++i)
        done += kFiles[i].size;
    return downloading() ? std::clamp(double(done) / double(totalSize()), 0.0, 1.0) : 0.0;
}

void SingModel::download()
{
    if (m_ready || downloading())
        return;
    m_index = 0;
    fetchNext();
}

void SingModel::fetchNext()
{
    // Whatever an earlier attempt finished stays.
    while (m_index < kFileCount && present(kFiles[m_index]))
        ++m_index;
    if (m_index >= kFileCount) {
        m_ready = true;
        qInfo() << "[sing-model] ready";
        emit changed();
        emit finished();
        return;
    }

    m_data.clear();
    m_data.reserve(kFiles[m_index].size);
    m_hash.reset();
    QNetworkRequest request(QUrl(QStringLiteral(YOURLYRICS_SING_MODEL_URL) + QLatin1String(kFiles[m_index].source)));
    request.setTransferTimeout(30000);
    QNetworkReply *reply = m_network.get(request);
    m_reply = reply;
    const auto receive = [this, reply]() {
        const QByteArray chunk = reply->readAll();
        m_hash.addData(chunk);
        m_data += chunk;
    };
    connect(reply, &QIODevice::readyRead, this, [this, receive]() {
        receive();
        if (m_data.size() > kFiles[m_index].size)
            fail(QStringLiteral("The download isn't what it should be."));
        else
            emit changed();
    });
    connect(reply, &QNetworkReply::finished, this, [this, reply, receive]() {
        if (reply->error() != QNetworkReply::NoError) {
            qWarning().noquote() << "[sing-model]" << reply->errorString();
            fail(QStringLiteral("Check your internet connection and try again."));
            return;
        }
        receive();
        m_reply = nullptr;
        reply->deleteLater();
        store();
    });
    emit changed();
}

void SingModel::store()
{
    const ModelFile &file = kFiles[m_index];
    if (m_data.size() != file.size || m_hash.result().toHex() != file.sha256
        || m_data.count(kLongWindow) != 6) {
        fail(QStringLiteral("The download was damaged. Try again."));
        return;
    }
    m_data.replace(kLongWindow, kShortWindow);
    QDir().mkpath(folder());
    QSaveFile out(pathOf(file));
    if (!out.open(QIODevice::WriteOnly) || out.write(m_data) != m_data.size() || !out.commit()) {
        qWarning().noquote() << "[sing-model]" << out.errorString();
        fail(QStringLiteral("It couldn't be saved. Check that there is enough free space."));
        return;
    }
    m_data = QByteArray();
    ++m_index;
    fetchNext();
}

void SingModel::stop()
{
    if (QNetworkReply *reply = std::exchange(m_reply, nullptr)) {
        reply->disconnect(this);
        reply->abort();
        reply->deleteLater();
    }
    m_data = QByteArray();
    m_index = 0;
}

void SingModel::cancel()
{
    if (!downloading())
        return;
    stop();
    emit changed();
}

void SingModel::fail(const QString &message)
{
    stop();
    emit changed();
    emit failed(message);
}

void SingModel::remove()
{
    if (!required())
        return;
    stop();
    if (!removeAll())
        qWarning() << "[sing-model] could not remove everything in" << storage();
    m_ready = allPresent();
    emit changed();
}
