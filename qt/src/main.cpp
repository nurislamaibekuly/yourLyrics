#include "mocknowplaying.h"

#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QTimer>
#include <QUrl>

int main(int argc, char *argv[])
{
    QGuiApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("yourLyrics"));
    QGuiApplication::setApplicationDisplayName(QStringLiteral("yourLyrics"));
    QGuiApplication::setOrganizationName(QStringLiteral("yourLyrics"));
    QGuiApplication::setOrganizationDomain(QStringLiteral("yourlyrics.necois.fun"));
    QGuiApplication::setWindowIcon(QIcon(QStringLiteral(":/shared/icon.png")));

    MockNowPlaying nowPlaying;

    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty(QStringLiteral("playerBackend"), &nowPlaying);

    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);

    engine.load(QUrl(QStringLiteral("qrc:/qml/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return -1;

    // Development aid: render the shell to a PNG so the layout can be checked
    // on machines where screen capture is unavailable.
    const QString screenshotPath = qEnvironmentVariable("YOURLYRICS_QT_SCREENSHOT");
    if (!screenshotPath.isEmpty()) {
        QTimer::singleShot(2000, &app, [&engine, screenshotPath]() {
            if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0)))
                window->grabWindow().save(screenshotPath);
            QCoreApplication::quit();
        });
    }

    return app.exec();
}
