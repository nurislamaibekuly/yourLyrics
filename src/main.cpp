#include "app/appinstaller.h"
#include "app/appsettings.h"
#include "app/updatechecker.h"
#ifndef YOURLYRICS_BINARY_SHARED_ASSETS
#include "app/sharedassets.h"
#endif
#include "devices/devicesync.h"
#include "devices/lightshow.h"
#include "lyrics/lyriclineitem.h"
#include "lyrics/lyricsspringengine.h"
#include "lyrics/sharelyricsexporter.h"
#include "media/animatedartprovider.h"
#include "media/catalogsearch.h"
#include "media/wideartprovider.h"
#include "media/artworkprovider.h"
#include "media/loudnesstap.h"
#include "media/singmode.h"
#include "media/singmodel.h"
#include "media/favorites.h"
#include "media/playhistory.h"
#include "media/songfiles.h"
#ifdef Q_OS_ANDROID
#include "app/androidgraphics.h"
#include "media/androidmediabackend.h"
#include <QJniObject>
#else
#include "media/mediaremotebackend.h"
#endif
#include "ui/appiconprovider.h"
#ifdef YOURLYRICS_HAVE_CONTROLLERS
#include "ui/controllerinput.h"
#endif
#include "ui/ashcode.h"
#include "ui/helloimageprovider.h"
#include "ui/motioncurves.h"
#include "ui/numerictextitem.h"
#include "ui/wallpaperhost.h"
#include "ui/windowcontroller.h"

#include <QColorSpace>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QEventLoop>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QIcon>
#include <QImage>
#include <QMutex>
#include <QMutexLocker>
#include <QPlatformSurfaceEvent>
#ifdef Q_OS_MACOS
#include <QProcess>
#endif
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
#ifndef Q_OS_LINUX
    // On X11 this asks for an sRGB OpenGL window, which can stay black.
    surfaceFormat.setColorSpace(QColorSpace::SRgb);
#endif
    surfaceFormat.setAlphaBufferSize(8);
    QSurfaceFormat::setDefaultFormat(surfaceFormat);

#ifdef Q_OS_WIN
    g_logFile.setFileName(QDir::temp().filePath(QStringLiteral("yourlyrics.log")));
#else
    g_logFile.setFileName(QStringLiteral("/tmp/yourlyrics.log"));
#endif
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
    qInfo() << "[app] Starting yourLyrics" << "Qt" << qVersion();

    // Opened from a download instead of its install location: show the
    // installer first. It either relaunches the installed copy and quits, or
    // (when skipped) falls through to the player.
    {
        const QStringList args = QCoreApplication::arguments();
        const bool uninstall = AppInstaller::wantsUninstall(args);
        if (uninstall || AppInstaller::shouldOfferInstall(args)) {
            AppInstaller installer(uninstall);
            QEventLoop loop;
            QObject::connect(&installer, &AppInstaller::finished, &loop, &QEventLoop::quit);
            QQmlApplicationEngine installerEngine;
            installerEngine.rootContext()->setContextProperty(QStringLiteral("installer"), &installer);
            installerEngine.load(QUrl(QStringLiteral("qrc:/qml/installer/InstallerWindow.qml")));
            if (installerEngine.rootObjects().isEmpty())
                return -1;
            const bool quitOnClose = QGuiApplication::quitOnLastWindowClosed();
            QGuiApplication::setQuitOnLastWindowClosed(false);
            loop.exec();
            QGuiApplication::setQuitOnLastWindowClosed(quitOnClose);
            if (installer.outcome() == AppInstaller::Outcome::Quit)
                return 0;
        }
    }
    QGuiApplication::setApplicationName(QStringLiteral("yourLyrics"));
    QGuiApplication::setApplicationDisplayName(QStringLiteral("yourLyrics"));
#ifdef YOURLYRICS_INSIDER_VERSION
    QGuiApplication::setApplicationVersion(QStringLiteral(YOURLYRICS_INSIDER_VERSION));
#else
    QGuiApplication::setApplicationVersion(QStringLiteral("27.3"));
#endif
    QGuiApplication::setOrganizationName(QStringLiteral("yourLyrics"));
    QGuiApplication::setOrganizationDomain(QStringLiteral("yourlyrics.necois.fun"));
    QGuiApplication::setWindowIcon(QIcon(QStringLiteral(":/shared/icon.png")));
    QGuiApplication::setQuitOnLastWindowClosed(true);
#if defined(Q_OS_LINUX) && !defined(Q_OS_ANDROID)
    // Wayland shows the icon of the .desktop entry whose name matches the
    // app id; the installer writes yourlyrics.desktop.
    QGuiApplication::setDesktopFileName(QStringLiteral("yourlyrics"));
#endif

#ifdef Q_OS_ANDROID
    // Decided before the first window exists.
    const bool useVulkan = !AndroidGraphics::vulkanCrashedLastTime()
        && !AndroidGraphics::vulkanBrokeLastTime()
        && AndroidGraphics::vulkanUsable(QNativeInterface::QAndroidApplication::sdkVersion());
    if (useVulkan) {
        AndroidGraphics::markVulkanStarting();
        AndroidGraphics::watchForVulkanFailure();
    } else {
        qInfo() << "[app] Vulkan unavailable or failed last time; using OpenGL";
        qputenv("QSG_RHI_BACKEND", "opengl");
        QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
    }
#endif

    qmlRegisterType<LyricLineItem>("YourLyrics", 1, 0, "LyricLineItem");
    qmlRegisterType<LyricsSpringEngine>("YourLyrics", 1, 0, "LyricsSpringEngine");
    qmlRegisterType<AshCode>("YourLyrics", 1, 0, "AshCode");
    qmlRegisterType<NumericTextItem>("YourLyrics", 1, 0, "NumericTextItem");

    auto *artworkProvider = new ArtworkImageProvider();

    LoudnessTap loudnessTap;
    SingModel singModel;
    SingMode singMode;
    singMode.setModelFolder(SingModel::folder());
#ifdef Q_OS_ANDROID
    auto androidMedia = std::make_unique<AndroidMediaBackend>(artworkProvider);
    androidMedia->start();
    auto *backend = androidMedia.get();
#else
    auto mediaRemote = std::make_unique<MediaRemoteBackend>(artworkProvider);
#ifdef Q_OS_MACOS
    QObject::connect(mediaRemote.get(), &MediaRemoteBackend::trackChanged, &loudnessTap, [&mediaRemote, &loudnessTap]() {
        loudnessTap.setTargetBundleId(mediaRemote->source());
    });
    QObject::connect(mediaRemote.get(), &MediaRemoteBackend::playingChanged, &loudnessTap, [&mediaRemote, &loudnessTap]() {
        loudnessTap.setTargetBundleId(mediaRemote->source());
    });
    QObject::connect(&singMode, &SingMode::boostChanged, &loudnessTap, [&singMode, &loudnessTap]() {
        loudnessTap.setInputBoost(singMode.boost());
    });
    // It measures the player itself, which Sing mode and AutoMix play a little later.
    QObject::connect(&singMode, &SingMode::delayChanged, &loudnessTap, [&singMode, &loudnessTap]() {
        loudnessTap.setDelay(singMode.delay());
    });
    QObject::connect(&singMode, &SingMode::soundPaused, &loudnessTap, &LoudnessTap::setPaused);
    QObject::connect(&singMode, &SingMode::soundJumped, &loudnessTap, &LoudnessTap::jumped);
#endif
    QObject::connect(mediaRemote.get(), &MediaRemoteBackend::trackChanged, &singMode, [&mediaRemote, &singMode]() {
        singMode.setTargetBundleId(mediaRemote->source());
    });
    // AutoMix needs to know when a song ends, is skipped, paused or wound on.
    // And what is shown keeps to what it plays.
    QObject::connect(mediaRemote.get(), &MediaRemoteBackend::playerChanged, &singMode, &SingMode::follow);
    QObject::connect(&singMode, &SingMode::heldChanged, mediaRemote.get(), &MediaRemoteBackend::setHeld);
    QObject::connect(&singMode, &SingMode::delayChanged, mediaRemote.get(), [&mediaRemote, &singMode]() {
        mediaRemote->setShownDelay(singMode.delay());
    });
    if (MediaRemoteBackend::isAdapterAvailable()) {
        mediaRemote->start();
#ifdef Q_OS_MACOS
        loudnessTap.start();
#endif
    }
    auto *backend = mediaRemote.get();
#endif

    SongFiles songFiles;
    QObject::connect(&songFiles, &SongFiles::changed, backend, &std::remove_pointer_t<decltype(backend)>::songFilesChanged);

    PlayHistory playHistory;
    playHistory.follow([backend]() {
        return PlayHistory::Now{backend->title(), backend->artist(), backend->album(), backend->livePosition(),
                                backend->duration(), backend->playing(), !backend->artworkPending() && !backend->artwork().isEmpty()};
    }, [artworkProvider]() { return artworkProvider->currentImage(); });
    const auto followPlaying = [backend, &playHistory]() { playHistory.setPlaying(backend->playing()); };
    QObject::connect(backend, &std::remove_pointer_t<decltype(backend)>::playingChanged, &playHistory, followPlaying);
    followPlaying();
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &playHistory, &PlayHistory::finish);

    Favorites favorites;
    favorites.follow([backend]() {
        return Favorites::Now{backend->title(), backend->artist(), backend->album(), backend->duration(), backend->source(),
                              backend->songLink(), !backend->artworkPending() && !backend->artwork().isEmpty(),
                              backend->playing(), backend->livePosition()};
    }, [artworkProvider]() { return artworkProvider->currentImage(); });
    const auto stopLookups = std::make_shared<std::atomic<bool>>(false);
    favorites.setFetch([stopLookups](const QUrl &url) { return Catalog::download(url, 4 * 1024 * 1024, stopLookups); });
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &favorites, [stopLookups]() { stopLookups->store(true); });
    favorites.setOpen([](const QUrl &url) { return QDesktopServices::openUrl(url); });
#ifdef Q_OS_MACOS
    favorites.setScript([&favorites](const QString &source, const QStringList &arguments, const Favorites::Done &done) {
        auto *process = new QProcess(&favorites);
        QObject::connect(process, &QProcess::finished, &favorites, [process, done](int code, QProcess::ExitStatus status) {
            const bool ok = status == QProcess::NormalExit && code == 0;
            if (!ok)
                qWarning().noquote() << "[favorites]" << QString::fromUtf8(process->readAllStandardError()).trimmed();
            process->deleteLater();
            done(ok ? QString::fromUtf8(process->readAllStandardOutput()) : QString());
        });
        process->start(QStringLiteral("/usr/bin/osascript"), QStringList{QStringLiteral("-e"), source} + arguments);
    });
#endif
    playHistory.setFavorites([&favorites](const QString &title, const QString &artist) { return favorites.has(title, artist); });

    AppSettings appSettings;
    favorites.setControls([backend, &appSettings](double seconds) {
        backend->seek(std::max(0.0, seconds - appSettings.lyricsOffsetMs() / 1000.0));
    }, [backend]() { backend->play(); });
    QTimer providerReloadTimer;
    providerReloadTimer.setSingleShot(true);
    providerReloadTimer.setInterval(200);
    QObject::connect(&appSettings, &AppSettings::lyricsProvidersChanged,
                     &providerReloadTimer, QOverload<>::of(&QTimer::start));
    QObject::connect(&providerReloadTimer, &QTimer::timeout, backend, [backend]() {
        backend->reloadProviderLyrics();
    });
    MotionCurves motionCurves;
    WindowController windowController;
    WallpaperHost wallpaperHost;
    LyricsSpringEngine lyricsEngine;
    lyricsEngine.setLineBlur(appSettings.lineBlur());
    lyricsEngine.setIosMotion(appSettings.iosLyrics());
    lyricsEngine.setLineScale(appSettings.lineScale());
    lyricsEngine.setEnhancedLineContrast(appSettings.enhancedLineContrast());
    lyricsEngine.setLineFadeTransition(appSettings.lineFadeTransition());
    lyricsEngine.setFadeCompletedLines(appSettings.fadeCompletedLines());
    lyricsEngine.setAccelerateFill(appSettings.accelerateFill());

    loudnessTap.setEnabled(appSettings.backdropPulse());
    singMode.setAutoMix(appSettings.autoMix());
    QObject::connect(&appSettings, &AppSettings::autoMixChanged, &singMode, [&]() {
        singMode.setAutoMix(appSettings.autoMix());
    });
    singMode.setVocalsOnly(appSettings.singVocalsOnly());
    QObject::connect(&appSettings, &AppSettings::singVocalsOnlyChanged, &singMode, [&]() {
        singMode.setVocalsOnly(appSettings.singVocalsOnly());
    });
    loudnessTap.setGain(appSettings.loudnessGain());
#if defined(Q_OS_ANDROID) || defined(Q_OS_WIN)
    loudnessTap.start();
#endif

    QObject::connect(&appSettings, &AppSettings::lyricsStyleChanged, &lyricsEngine, [&appSettings, &lyricsEngine]() {
        lyricsEngine.setIosMotion(appSettings.iosLyrics());
    });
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

    LightShow lightShow;
    const auto lightsFollow = [&lightShow, artworkProvider, backend]() {
        lightShow.setCover(artworkProvider->currentImage());
        lightShow.setPlaying(backend->playing());
    };
    using Backend = std::remove_pointer_t<decltype(backend)>;
    QObject::connect(backend, &Backend::trackChanged, &lightShow, lightsFollow);
    QObject::connect(backend, &Backend::playingChanged, &lightShow, lightsFollow);
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &lightShow, &LightShow::shutdown);
    lightsFollow();
    DeviceSync deviceSync;
    deviceSync.attach(backend, [artworkProvider]() { return artworkProvider->currentImage(); });

    QObject::connect(&app, &QCoreApplication::aboutToQuit, &deviceSync, &DeviceSync::shutdown);

    AnimatedArtProvider animatedArtProvider;
    WideArtProvider wideArtProvider;
    UpdateChecker updateChecker;
    ShareLyricsExporter shareLyricsExporter(artworkProvider);

    // Declare engine AFTER context objects so QML tears down before they are destroyed.
    QQmlApplicationEngine engine;
    engine.addImageProvider(QStringLiteral("artwork"), artworkProvider);
    engine.addImageProvider(QStringLiteral("hello"), new HelloImageProvider());
    engine.addImageProvider(QStringLiteral("appicon"), new AppIconProvider());

    engine.rootContext()->setContextProperty(QStringLiteral("appSettings"), &appSettings);
    engine.rootContext()->setContextProperty(QStringLiteral("playerBackend"), backend);
    engine.rootContext()->setContextProperty(QStringLiteral("lightShow"), &lightShow);
    engine.rootContext()->setContextProperty(QStringLiteral("deviceSync"), &deviceSync);
    engine.rootContext()->setContextProperty(QStringLiteral("motionCurves"), &motionCurves);
    engine.rootContext()->setContextProperty(QStringLiteral("windowController"), &windowController);
    engine.rootContext()->setContextProperty(QStringLiteral("wallpaperHost"), &wallpaperHost);
    engine.rootContext()->setContextProperty(QStringLiteral("lyricsEngine"), &lyricsEngine);
    engine.rootContext()->setContextProperty(QStringLiteral("loudnessTap"), &loudnessTap);
    engine.rootContext()->setContextProperty(QStringLiteral("singMode"), &singMode);
    engine.rootContext()->setContextProperty(QStringLiteral("singModel"), &singModel);
    engine.rootContext()->setContextProperty(QStringLiteral("songFiles"), &songFiles);
    engine.rootContext()->setContextProperty(QStringLiteral("playHistory"), &playHistory);
    engine.rootContext()->setContextProperty(QStringLiteral("favorites"), &favorites);
    engine.rootContext()->setContextProperty(QStringLiteral("animatedArtProvider"), &animatedArtProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("wideArtProvider"), &wideArtProvider);
    engine.rootContext()->setContextProperty(QStringLiteral("updateChecker"), &updateChecker);
    engine.rootContext()->setContextProperty(QStringLiteral("shareLyricsExporter"), &shareLyricsExporter);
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
    QDesktopServices::setUrlHandler(QStringLiteral("yourlyrics"), &deviceSync, "openLink");
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &deviceSync, []() {
        QDesktopServices::unsetUrlHandler(QStringLiteral("yourlyrics"));
    });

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
    appSettings.refreshDisplayCornerRadius();

    if (auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().value(0))) {
        window->setPersistentSceneGraph(false);
        window->setPersistentGraphics(false);
        if (useVulkan) {
            // A few seconds of frames means the driver holds up.
            QObject::connect(window, &QQuickWindow::frameSwapped, window, [window]() {
                QTimer::singleShot(3000, window, []() { AndroidGraphics::markVulkanStarted(); });
            }, Qt::SingleShotConnection);
        }
        AndroidMediaBackend *androidMediaPtr = androidMedia.get();
        DeviceSync *deviceSyncPtr = &deviceSync;
        LoudnessTap *loudnessPtr = &loudnessTap;
        AppSettings *settingsPtr = &appSettings;
        auto backgrounded = std::make_shared<bool>(false);
        QTimer::singleShot(250, window, [settingsPtr]() {
            if (settingsPtr)
                settingsPtr->refreshDisplayCornerRadius();
        });
        QObject::connect(&app, &QGuiApplication::applicationStateChanged, window,
            [window, androidMediaPtr, deviceSyncPtr, loudnessPtr, settingsPtr, hideAndroidStatusBar, backgrounded, useVulkan](Qt::ApplicationState state) {
                if (state == Qt::ApplicationSuspended || state == Qt::ApplicationHidden) {
                    if (*backgrounded)
                        return;
                    *backgrounded = true;
                    // Stop Visualizer(0) and 100ms media polling immediately so Android's
                    // 15s background RECORD_AUDIO watchdog never revokes a live handle and
                    // no dirty SG updates queue against a destroyed Vulkan surface.
                    if (loudnessPtr)
                        loudnessPtr->stop();
                    if (androidMediaPtr)
                        deviceSyncPtr->setBackgrounded(true);
                        androidMediaPtr->setBackgrounded(true);
                    // Send SurfaceAboutToBeDestroyed at most ONCE per background transition
                    // so Qt drops VkSwapchainKHR cleanly without double-destroying on
                    // Hidden -> Suspended transitions.
                    if (useVulkan) {
                        QPlatformSurfaceEvent ev(QPlatformSurfaceEvent::SurfaceAboutToBeDestroyed);
                        QCoreApplication::sendEvent(window, &ev);
                    }
                    qInfo() << "[app] paused media/loudness and released swapchain for background";
                } else if (state == Qt::ApplicationActive) {
                    const bool wasBackgrounded = *backgrounded;
                    *backgrounded = false;
                    hideAndroidStatusBar();
                    if (settingsPtr)
                        settingsPtr->refreshDisplayCornerRadius();
                    if (androidMediaPtr)
                        androidMediaPtr->setBackgrounded(false);
                        deviceSyncPtr->setBackgrounded(false);
                    if (loudnessPtr) {
                        QTimer::singleShot(wasBackgrounded ? 300 : 0, loudnessPtr, [loudnessPtr]() {
                            if (QGuiApplication::applicationState() == Qt::ApplicationActive)
                                loudnessPtr->start();
                        });
                    }
                    QTimer::singleShot(0, window, [window]() {
                        if (window->isExposed())
                            window->requestUpdate();
                    });
                }
            });
    }
#endif

#ifdef YOURLYRICS_HAVE_CONTROLLERS
    ControllerInput controllerInput(qobject_cast<QWindow *>(engine.rootObjects().value(0)));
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
