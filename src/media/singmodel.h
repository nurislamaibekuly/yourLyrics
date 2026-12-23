#pragma once

#include <QCryptographicHash>
#include <QNetworkAccessManager>
#include <QObject>
#include <QString>

class QNetworkReply;

// The voice model Sing mode needs on Windows and Linux. It isn't part of yourLyrics:
// it is downloaded when the user asks for it, and can be removed again. macOS has its own.
class SingModel final : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool required READ required CONSTANT)
    // There is nothing left to download.
    Q_PROPERTY(bool ready READ ready NOTIFY changed)
    Q_PROPERTY(bool downloading READ downloading NOTIFY changed)
    Q_PROPERTY(double progress READ progress NOTIFY changed)
    Q_PROPERTY(QString sizeText READ sizeText CONSTANT)

public:
    explicit SingModel(QObject *parent = nullptr);

    static bool required();
    bool ready() const { return m_ready; }
    bool downloading() const { return m_reply != nullptr; }
    double progress() const;
    QString sizeText() const;

    // Where the helper finds the model; empty if it doesn't need one.
    static QString folder();
    // Everything Sing mode keeps outside the app, for uninstalling.
    static bool removeAll();

    Q_INVOKABLE void download();
    Q_INVOKABLE void cancel();
    // Sing mode has to be off: the helper keeps the files open.
    Q_INVOKABLE void remove();

signals:
    void changed();
    void finished();
    void failed(const QString &message);

private:
    void fetchNext();
    void store();
    void stop();
    void fail(const QString &message);

    QNetworkAccessManager m_network;
    QNetworkReply *m_reply = nullptr;
    QCryptographicHash m_hash{QCryptographicHash::Sha256};
    QByteArray m_data;
    int m_index = 0;
    bool m_ready = false;
};
