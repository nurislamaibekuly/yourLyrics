#include "app/appsettings.h"
#ifndef YOURLYRICS_BINARY_SHARED_ASSETS
#include "app/sharedassets.h"
#endif
#include "lyrics/lyriclineitem.h"
#include "lyrics/lyricsspringengine.h"
#include "media/animatedartprovider.h"
#include "media/artworkprovider.h"
#include "media/loudnesstap.h"
#ifdef Q_OS_ANDROID
#include "media/androidmediabackend.h"
#include <QJniObject>
#else
#include "media/mediaremotebackend.h"
#endif
#include "media/mocknowplaying.h"
#include "ui/motioncurves.h"
#include "ui/windowcontroller.h"

#include <QColorSpace>
#include <QDateTime>
#include <QDebug>
#include <QFile>
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QMutex>
#include <QMutexLocker>
#include <QPlatformSurfaceEvent>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickWindow>
#include <QResource>
#include <QSurfaceFormat>
#include <QTextStream>
#include <QTimer>
#include <QUrl>

#include <cstdio>
#include <memory>

namespace {
QMutex g_logMutex;
QFile g_logFile;

void appMessageHandler(QtMsgType type, const QMessageLogContext &ctx, const QString &msg)
{
    Q_UNUSED(ctx);
    const char *level = "INFO";
    switch (type) {
    case QtDebugMsg: level = "DBG "; break;
    case QtInfoMsg: level = "INFO"; break;
    case QtWarningMsg: level = "WARN"; break;
    case QtCriticalMsg: level = "CRIT"; break;
    case QtFatalMsg: level = "FATL"; break;
    }
    const QString line = QStringLiteral("[%1] [%2] %3\n")
        .arg(QDateTime::currentDateTime().toString(QStringLiteral("HH:mm:ss.zzz")),
             QLatin1String(level),
             msg);
    const QByteArray utf8 = line.toUtf8();
    QMutexLocker locker(&g_logMutex);
    std::fwrite(utf8.constData(), 1, static_cast<size_t>(utf8.size()), stderr);
    std::fflush(stderr);
    if (g_logFile.isOpen()) {
        g_logFile.write(utf8);
        g_logFile.flush();
    }
}
} // namespace

int main(int argc, char *argv[])
{
#ifndef Q_OS_ANDROID
    // Tag the Metal swapchain as sRGB so wide-gamut macOS displays
    // color-manage the graded backdrop consistently.
    QSurfaceFormat surfaceFormat = QSurfaceFormat::defaultFormat();
    surfaceFormat.setColorSpace(QColorSpace::SRgb);
    surfaceFormat.setAlphaBufferSize(8);
    QSurfaceFormat::setDefaultFormat(surfaceFormat);

    g_logFile.setFileName(QStringLiteral("/tmp/yourlyrics-qt.log"));
    g_logFile.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text);
    qInstallMessageHandler(appMessageHandler);
#else
    // Use Vulkan on Android with the synchronous 'basic' scenegraph render loop
    // so VkSwapchainKHR teardown/recreation stays synchronized with Android's
    // SurfaceView destroy/recreate lifecycle on app background/resume.
    qputenv("QSG_RHI_BACKEND", "vulkan");
    qputenv("QSG_RENDER_LOOP", "basic");
    qputenv("QSG_INFO", "1");
    // Use Qt's FFmpeg media backend on Android — the legacy 'android' backend
    // uses GL_TEXTURE_EXTERNAL_OES and crashes under Vulkan. Disable MediaCodec
    // HW decoding & GPU texture conversion so FFmpeg outputs standard software
    // YUV420P frames instead of broken single-channel (pure red) Vulkan textures.
    qputenv("QT_MEDIA_BACKEND", "ffmpeg");
    qputenv("QT_FFMPEG_DECODING_HW_DEVICE_TYPES", ",");
    qputenv("QT_DISABLE_HW_TEXTURES_CONVERSION", "1");
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Vulkan);
#endif

#ifndef YOURLYRICS_BINARY_SHARED_ASSETS
    initSharedAssets();
#endif
    QGuiApplication app(argc, argv);
#ifdef YOURLYRICS_BINARY_SHARED_ASSETS
    QResource::registerResource(QCoreApplication::applicationDirPath() + QStringLiteral("/../Resources/shared_assets.rcc"));
#endif
    qInfo() << "[app] Starting yourLyricsQt" << "Qt" << qVersion();
    QGuiApplication::setApplicationName(QStringLiteral("yourLyrics"));
    QGuiApplication::setApplicationDisplayName(QStringLiteral("yourLyrics"));
    QGuiApplication::setOrganizationName(QStringLiteral("yourLyrics"));
    QGuiApplication::setOrganizationDomain(QStringLiteral("yourlyrics.necois.fun"));
    QGuiApplication::setWindowIcon(QIcon(QStringLiteral(":/shared/icon.png")));

    qmlRegisterType<LyricLineItem>("YourLyrics", 1, 0, "LyricLineItem");

    auto *artworkProvider = new ArtworkImageProvider();

    const bool forceMock = qEnvironmentVariableIsSet("YOURLYRICS_QT_MOCK")
        || qEnvironmentVariableIsSet("YOURLYRICS_QT_SEEK")
        || qEnvironmentVariableIsSet("YOURLYRICS_QT_PAUSED");
#ifdef Q_OS_ANDROID
    const bool useAndroidMedia = !forceMock;
    std::unique_ptr<AndroidMediaBackend> androidMedia;
#else
    const bool useMediaRemote = !forceMock && MediaRemoteBackend::isAdapterAvailable();
    std::unique_ptr<MediaRemoteBackend> mediaRemote;
#endif
    std::unique_ptr<MockNowPlaying> mockNowPlaying;
    QObject *backend = nullptr;
    LoudnessTap loudnessTap;

#ifdef Q_OS_ANDROID
    if (useAndroidMedia) {
        androidMedia = std::make_unique<AndroidMediaBackend>(artworkProvider);
        androidMedia->start();
        loudnessTap.start();
        backend = androidMedia.get();
    } else {
#else
    if (useMediaRemote) {
        mediaRemote = std::make_unique<MediaRemoteBackend>(artworkProvider);
        QObject::connect(mediaRemote.get(), &MediaRemoteBackend::trackChanged, &loudnessTap, [&mediaRemote, &loudnessTap]() {
            loudnessTap.setTargetBundleId(mediaRemote->source());
        });
        mediaRemote->start();
        loudnessTap.start();
        backend = mediaRemote.get();
    } else {
#endif
        mockNowPlaying = std::make_unique<MockNowPlaying>();
        const QString seekEnv = qEnvironmentVariable("YOURLYRICS_QT_SEEK");
        if (!seekEnv.isEmpty()) {
            bool ok = false;
            const double sec = seekEnv.toDouble(&ok);
            if (ok)
                mockNowPlaying->seek(sec);
        }
        if (qEnvironmentVariableIsSet("YOURLYRICS_QT_PAUSED"))
            mockNowPlaying->pause();
        backend = mockNowPlaying.get();
    }

    AppSettings appSettings;
    MotionCurves motionCurves;
    WindowController windowController;
    LyricsSpringEngine lyricsEngine;
    lyricsEngine.setLineBlur(appSettings.lineBlur());
    lyricsEngine.setLineScale(appSettings.lineScale());
    lyricsEngine.setEnhancedLineContrast(appSettings.enhancedLineContrast());
    lyricsEngine.setLineFadeTransition(appSettings.lineFadeTransition());
    lyricsEngine.setFadeCompletedLines(appSettings.fadeCompletedLines());
    lyricsEngine.setAccelerateFill(appSettings.accelerateFill());

    loudnessTap.setEnabled(appSettings.backdropPulse());
    loudnessTap.setGain(appSettings.loudnessGain());

    QObject::connect(&appSettings, &AppSettings::lineBlurChanged, &lyricsEngine, [&appSettings, &lyricsEngine]() {
        lyricsEngine.setLineBlur(appSettings.lineBlur());
    });
    QObject::connect(&appSettings, &AppSettings::lineScaleChanged, &lyricsEngine, [&appSettings, &lyricsEngine]() {
        lyricsEngine.setLineScale(appSettings.lineScale());
    });
    QObject::connect(&appSettings, &AppSettings::enhancedLineContrastChanged, &lyricsEngine, [&appSettings, &lyricsEngine]() {
        lyricsEngine.setEnhancedLineContrast(appSettings.enhancedLineContrast());
    });
    QObject::connect(&appSettings, &AppSettings::lineFadeTransitionChanged, &lyricsEngine, [&appSettings, &lyricsEngine]() {
        lyricsEngine.setLineFadeTransition(appSettings.lineFadeTransition());
    });
    QObject::connect(&appSettings, &AppSettings::fadeCompletedLinesChanged, &lyricsEngine, [&appSettings, &lyricsEngine]() {
        lyricsEngine.setFadeCompletedLines(appSettings.fadeCompletedLines());
    });
    QObject::connect(&appSettings, &AppSettings::accelerateFillChanged, &lyricsEngine, [&appSettings, &lyricsEngine]() {
        lyricsEngine.setAccelerateFill(appSettings.accelerateFill());
    });
    QObject::connect(&appSettings, &AppSettings::backdropPulseChanged, &loudnessTap, [&appSettings, &loudnessTap]() {
        loudnessTap.setEnabled(appSettings.backdropPulse());
    });
    QObject::connect(&appSettings, &AppSettings::loudnessGainChanged, &loudnessTap, [&appSettings, &loudnessTap]() {
        loudnessTap.setGain(appSettings.loudnessGain());
    });

    AnimatedArtProvider animatedArtProvider;

    // Declare engine AFTER context objects so QML tears down before they are destroyed.
    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("artwork"), artworkProvider);

    engine.rootContext()->setContextProperty(QStringLiteral("appSettings"), &appSettings);
    engine.rootContext()->setContextProperty(QStringLiteral("playerBackend"), backend);
    engine.rootContext()->setContextProperty(QStringLiteral("motionCurves"), &motionCurves);
    engine.rootContext()->setContextProperty(QStringLiteral("windowController"), &windowController);
    engine.rootContext()->setContextProperty(QStringLiteral("lyricsEngine"), &lyricsEngine);
    engine.rootContext()->setContextProperty(QStringLiteral("loudnessTap"), &loudnessTap);
    engine.rootContext()->setContextProperty(QStringLiteral("animatedArtProvider"), &animatedArtProvider);
#ifdef HAVE_QT_MULTIMEDIA
    engine.rootContext()->setContextProperty(QStringLiteral("hasMultimedia"), true);
#else
    engine.rootContext()->setContextProperty(QStringLiteral("hasMultimedia"), false);
#endif

    QObject::connect(
        &engine,
        &QQmlApplicationEngine::objectCreationFailed,
        &app,
        []() { QCoreApplication::exit(-1); },
        Qt::QueuedConnection);

    QUrl mainQmlUrl(QStringLiteral("qrc:/qml/Main.qml"));
#ifdef YOURLYRICS_DEV_QML_DIR
    if (!qEnvironmentVariableIsSet("YOURLYRICS_USE_QRC")) {
        const QString devMain = QStringLiteral(YOURLYRICS_DEV_QML_DIR "/Main.qml");
        if (QFile::exists(devMain))
            mainQmlUrl = QUrl::fromLocalFile(devMain);
    }
#endif
    engine.load(mainQmlUrl);
    if (engine.rootObjects().isEmpty())
        return -1;

#ifdef Q_OS_ANDROID
    // Keep Vulkan scenegraph/graphics non-persistent on Android so swapchain
    // resources release cleanly when Android destroys the SurfaceView on
    // backgrounding and rebuild cleanly on resume (without hide/show cycling).
    auto hideAndroidStatusBar = []() {
        QJniObject ctx = QNativeInterface::QAndroidApplication::context();
        if (ctx.isValid()) {
            QJniObject::callStaticMethod<void>(
                "com/nurislamaibekuly/yourlyrics/ImmersiveHelper",
                "hideStatusBar",
                "(Landroid/content/Context;)V",
                ctx.object());
        }
    };
    hideAndroidStatusBar();

    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0))) {
        window->setPersistentSceneGraph(false);
        window->setPersistentGraphics(false);
        AndroidMediaBackend *androidMediaPtr = androidMedia.get();
        LoudnessTap *loudnessPtr = &loudnessTap;
        QObject::connect(&app, &QGuiApplication::applicationStateChanged, window,
            [window, androidMediaPtr, loudnessPtr, hideAndroidStatusBar](Qt::ApplicationState state) {
                if (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden) {
                    // Android tears down the SurfaceView when backgrounded but
                    // keeps the QWindow alive, so Qt Quick never drops its
                    // VkSwapchainKHR. On resume QRhi then "recycles" the stale
                    // swapchain onto the new ANativeWindow and fails with
                    // VK_ERROR_NATIVE_WINDOW_IN_USE_KHR (-1000000001) -> black
                    // screen. Tell Qt Quick the surface is going away so it
                    // releases the swapchain; it builds a fresh one on resume.
                    QPlatformSurfaceEvent ev(QPlatformSurfaceEvent::SurfaceAboutToBeDestroyed);
                    QCoreApplication::sendEvent(window, &ev);
                    qInfo() << "[app] released swapchain for background";
                }
                if (state == Qt::ApplicationActive) {
                    hideAndroidStatusBar();
                    if (androidMediaPtr)
                        androidMediaPtr->refresh();
                    if (loudnessPtr)
                        loudnessPtr->start();
                    window->requestUpdate();
                }
            });
    }
#endif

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
