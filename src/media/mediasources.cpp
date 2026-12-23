#include "mediasources.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>

MediaSources::MediaSources(QObject *parent)
    : QObject(parent)
{
    const QString folder = QDir::cleanPath(QCoreApplication::applicationDirPath()
                                           + QStringLiteral("/../Resources/vendor/media-sources"));
    const QString script = folder + QStringLiteral("/media-sources.pl");
    m_library = folder + QStringLiteral("/media-sources.dylib");
    if (QFileInfo::exists(script) && QFileInfo::exists(m_library))
        m_script = script;
    m_restart.setSingleShot(true);
    m_restart.setInterval(1000);
    connect(&m_restart, &QTimer::timeout, this, &MediaSources::update);
    m_linger.setSingleShot(true);
    m_linger.setInterval(2000);
    connect(&m_linger, &QTimer::timeout, this, &MediaSources::quit);
}

MediaSources::~MediaSources()
{
    stop();
}

void MediaSources::stop()
{
    m_watching = false;
    m_followed.clear();
    m_restart.stop();
    quit();
}

void MediaSources::quit()
{
    m_linger.stop();
    m_output.clear();
    QProcess *process = m_process;
    m_process = nullptr;
    if (!process)
        return;
    // It ends by itself once its input closes.
    process->disconnect(this);
    connect(process, &QProcess::finished, process, &QObject::deleteLater);
    process->closeWriteChannel();
    QTimer::singleShot(1000, process, &QProcess::kill);
}

void MediaSources::setWatching(bool watching)
{
    if (m_watching == watching)
        return;
    m_watching = watching;
    write(watching ? "watch 1" : "watch 0");
    update();
}

void MediaSources::follow(const QString &id)
{
    if (m_followed == id)
        return;
    m_followed = id;
    write("follow " + id.toUtf8());
    update();
}

void MediaSources::repeat()
{
    if (!m_followed.isEmpty())
        write("follow " + m_followed.toUtf8());
}

void MediaSources::send(const QString &id, const QString &command)
{
    write("send " + id.toUtf8() + ' ' + command.toUtf8());
}

void MediaSources::seek(const QString &id, qint64 micros)
{
    write("seek " + id.toUtf8() + ' ' + QByteArray::number(micros));
}

void MediaSources::write(const QByteArray &line)
{
    if (m_process)
        m_process->write(line + '\n');
}

void MediaSources::update()
{
    if (!supported() || (!m_watching && m_followed.isEmpty())) {
        m_restart.stop();
        // The picker closes just before the app chosen in it is followed.
        if (m_process && !m_linger.isActive())
            m_linger.start();
        return;
    }
    m_linger.stop();
    if (m_process || m_restart.isActive())
        return;

    m_output.clear();
    m_startedAt = QDateTime::currentMSecsSinceEpoch();
    m_process = new QProcess(this);
    connect(m_process, &QProcess::readyReadStandardOutput, this, &MediaSources::read);
    connect(m_process, &QProcess::readyReadStandardError, this, [this]() {
        qWarning().noquote() << "[sources]" << QString::fromUtf8(m_process->readAllStandardError().trimmed().left(500));
    });
    const auto ended = [this]() {
        if (!m_process)
            return;
        m_process->disconnect(this);
        m_process->deleteLater();
        m_process = nullptr;
        // Give up when it cannot even stay up for a moment.
        const bool quick = QDateTime::currentMSecsSinceEpoch() - m_startedAt < 3000;
        m_quickExits = quick ? m_quickExits + 1 : 0;
        if (m_quickExits >= 3)
            m_failed = true;
        else
            m_restart.start();
        emit lost();
    };
    connect(m_process, &QProcess::finished, this, ended);
    connect(m_process, &QProcess::errorOccurred, this, [ended](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            ended();
    });
    m_process->start(QStringLiteral("/usr/bin/perl"), {m_script, m_library});
    if (m_watching)
        write("watch 1");
    if (!m_followed.isEmpty())
        write("follow " + m_followed.toUtf8());
}

void MediaSources::read()
{
    m_output.append(m_process->readAllStandardOutput());
    for (qsizetype end = m_output.indexOf('\n'); end >= 0; end = m_output.indexOf('\n')) {
        const QJsonObject line = QJsonDocument::fromJson(m_output.first(end)).object();
        m_output.remove(0, end + 1);
        const QString type = line.value(QStringLiteral("type")).toString();
        if (type == QLatin1String("sources")) {
            emit sourcesChanged(line.value(QStringLiteral("sources")).toArray().toVariantList());
        } else if (type == QLatin1String("song")) {
            // A line about the app followed before this one may still be on its way.
            const QString id = line.value(QStringLiteral("id")).toString();
            if (id == m_followed)
                emit songChanged(id, line.value(QStringLiteral("payload")).toObject());
        }
        if (!m_process)
            return;
    }
}
