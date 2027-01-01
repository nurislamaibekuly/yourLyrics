#include "app/appsettings.h"
#include "ui/windowcontroller.h"
#include <QGuiApplication>
#include <QJsonObject>
#include <QQuickItem>
#include <QQuickWindow>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlComponent>
#include <QScreen>
#include <QSettings>
#include <QTemporaryDir>
#include <QTimer>
#include <QtTest>
#include <cmath>

namespace {
QStringList runtimeErrors;
QtMessageHandler priorHandler = nullptr;
void collectMessages(QtMsgType type, const QMessageLogContext &context, const QString &message) {
    if (message.contains(QStringLiteral("ReferenceError")) || message.contains(QStringLiteral("TypeError")) ||
        message.contains(QStringLiteral("Binding loop")) || message.contains(QStringLiteral("Unable to assign")) ||
        message.contains(QStringLiteral("Cannot assign"))) runtimeErrors.append(message);
    if (priorHandler) priorHandler(type, context, message);
}
}

class UiChecks final : public QObject {
    Q_OBJECT
    QQuickWindow *window = nullptr;
    QObject *backend = nullptr;
    AppSettings *settings = nullptr;
    QQmlEngine *engine = nullptr;
    QObject *find(const char *name) { return window->findChild<QObject *>(QString::fromLatin1(name)); }
    void choose(const QString &style) {
        window->setProperty("uiStyle", style);
        QTest::qWait(180);
        window->requestActivate();
        if (auto *keyboardRoot=qobject_cast<QQuickItem *>(find("windowKeyboardRoot")))
            keyboardRoot->forceActiveFocus();
    }
    bool inside(QQuickItem *item) {
        const auto rect = item->mapRectToScene(QRectF(0, 0, item->width(), item->height()));
        return rect.width() > 0 && rect.height() > 0 && rect.left() >= -1 && rect.top() >= -1 &&
            rect.right() <= window->width() + 1 && rect.bottom() <= window->height() + 1;
    }
private slots:
    void initTestCase() {
        for (QWindow *candidate : QGuiApplication::allWindows())
            if (candidate->title() == QStringLiteral("yourLyrics")) window = qobject_cast<QQuickWindow *>(candidate);
        QVERIFY(window);
        QVERIFY(QTest::qWaitForWindowExposed(window));
        engine = qmlEngine(window);
        QVERIFY(engine);
        backend = engine->rootContext()->contextProperty(QStringLiteral("playerBackend")).value<QObject *>();
        settings = qobject_cast<AppSettings *>(engine->rootContext()->contextProperty(QStringLiteral("appSettings")).value<QObject *>());
        QVERIFY(backend); QVERIFY(settings);
        settings->setAnimatedCovers(false);
        priorHandler = qInstallMessageHandler(collectMessages);
    }
    void tvRemoteNavigatesPlayerAndSettings() {
        choose(QStringLiteral("tvos"));
        window->resize(1280, 720);
        QObject *sheet = find("settingsSheet");
        QObject *menu = find("appMenuView");
        QObject *alert = find("appAlertView");
        QVERIFY(sheet);
        QVERIFY(menu);
        QVERIFY(alert);

        const bool lyricsVisible = window->property("lyricsVisible").toBool();
        QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Enter);
        QCOMPARE(window->property("lyricsVisible").toBool(), !lyricsVisible);
        QTest::keyClick(window, Qt::Key_Enter);
        QCOMPARE(window->property("lyricsVisible").toBool(), lyricsVisible);

        QTest::keyClick(window, Qt::Key_Up);
        QVERIFY(QMetaObject::invokeMethod(backend, "seek", Q_ARG(double, 20.0)));
        QTest::keyClick(window, Qt::Key_Right);
        QVERIFY(std::abs(backend->property("position").toDouble() - 30.0) < 0.2);
        QTest::keyClick(window, Qt::Key_Left);
        QVERIFY(std::abs(backend->property("position").toDouble() - 20.0) < 0.2);
        QTest::keyClick(window, Qt::Key_Up);
        QTest::keyClick(window, Qt::Key_Enter);
        QTRY_VERIFY(menu->property("isOpen").toBool());
        QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Enter);
        QTRY_VERIFY(sheet->property("isOpen").toBool());
        QTRY_COMPARE(sheet->property("fullScreenOpacity").toDouble(), 1.0);

        QObject *view = find("tvSettingsView");
        QObject *categories = find("tvSettingsCategories");
        QObject *list = find("tvSettingsList");
        QObject *options = find("tvSettingsOptions");
        QVERIFY(view);
        QVERIFY(categories);
        QVERIFY(list);
        QVERIFY(options);
        const auto depth = [view] { return view->property("depth").toInt(); };
        const auto openCategory = [&](const QString &title) {
            for (int i = 0; i < 20 && view->property("focusedTitle").toString() != title; ++i)
                QTest::keyClick(window, Qt::Key_Down);
            QTest::keyClick(window, Qt::Key_Enter);
        };
        QCOMPARE(depth(), 0);
        QCOMPARE(categories->property("currentIndex").toInt(), 0);

        auto *focusedRow = categories->property("currentItem").value<QQuickItem *>();
        QVERIFY(focusedRow);
        QObject *surface = focusedRow->findChild<QObject *>(QStringLiteral("tvSettingsRowSurface"));
        QVERIFY(surface);
        QTRY_VERIFY(surface->property("scale").toDouble() > 1.03);
        QTest::keyPress(window, Qt::Key_Enter);
        QTRY_VERIFY(surface->property("scale").toDouble() < 1.01);
        QCOMPARE(depth(), 0);
        QTest::keyRelease(window, Qt::Key_Enter);
        QTRY_COMPARE(depth(), 1);
        QTRY_COMPARE(view->property("position").toDouble(), 1.0);
        QCOMPARE(list->property("currentIndex").toInt(), 0);

        QTest::keyClick(window, Qt::Key_Enter);
        QTRY_COMPARE(depth(), 2);
        QVERIFY(options->property("currentIndex").toInt() > 0);
        QTest::keyClick(window, Qt::Key_Back);
        QCOMPARE(depth(), 1);
        QCOMPARE(list->property("currentIndex").toInt(), 0);
        QVERIFY(sheet->property("isOpen").toBool());

        const QString theme = window->property("uiTheme").toString();
        const bool dark = theme == QStringLiteral("dark");
        QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Right);
        QTRY_COMPARE(depth(), 2);
        QTest::keyClick(window, dark ? Qt::Key_Down : Qt::Key_Up);
        QTest::keyClick(window, Qt::Key_Enter);
        QTRY_COMPARE(window->property("uiTheme").toString(), dark ? QStringLiteral("light") : QStringLiteral("dark"));
        QTRY_COMPARE(view->property("position").toDouble(), 1.0);
        auto *themeRow = list->property("currentItem").value<QQuickItem *>();
        QVERIFY(themeRow);
        const QPoint themeCenter = themeRow->mapToScene(QPointF(themeRow->width() / 2, themeRow->height() / 2)).toPoint();
        QTest::mouseClick(window, Qt::LeftButton, Qt::NoModifier, themeCenter);
        QTRY_COMPARE(depth(), 2);
        QTest::keyClick(window, dark ? Qt::Key_Up : Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Enter);
        QTRY_COMPARE(window->property("uiTheme").toString(), theme);
        QTest::keyClick(window, Qt::Key_Back);
        QTRY_COMPARE(depth(), 0);

        const double fontSize = settings->lyricsFontVh();
        openCategory(QStringLiteral("Text"));
        QTRY_COMPARE(depth(), 1);
        for (int i = 0; i < 3; ++i)
            QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Right);
        QVERIFY(std::abs(settings->lyricsFontVh() - fontSize - 0.05) < 0.001);
        QTest::keyClick(window, Qt::Key_Left);
        QVERIFY(std::abs(settings->lyricsFontVh() - fontSize) < 0.001);
        QTest::qWait(260);
        QVERIFY(window->grabWindow().save(QStringLiteral("/tmp/yourlyrics-qt-tv-settings-motion-check.png")));
        QTest::keyClick(window, Qt::Key_Back);
        QTRY_COMPARE(depth(), 0);

        openCategory(QStringLiteral("General"));
        QTRY_COMPARE(depth(), 1);
        for (int i = 0; i < list->property("count").toInt(); ++i)
            QTest::keyClick(window, Qt::Key_Down);
        QTest::keyClick(window, Qt::Key_Enter);
        QTRY_VERIFY(alert->property("isOpen").toBool());
        QCOMPARE(alert->property("selectedAction").toInt(), 0);
        QTest::keyClick(window, Qt::Key_Right);
        QCOMPARE(alert->property("selectedAction").toInt(), 1);
        QTest::keyClick(window, Qt::Key_Back);
        QTRY_VERIFY(!alert->property("visible").toBool());
        QVERIFY(sheet->property("isOpen").toBool());
        QTest::keyClick(window, Qt::Key_Back);
        QTRY_COMPARE(depth(), 0);
        QTest::keyClick(window, Qt::Key_Back);
        QTRY_VERIFY(!window->property("anySheetOpen").toBool());
    }

    void iosCanBecomePortraitAndRestoreDesktop() {
        choose(QStringLiteral("macos"));
        window->setGeometry(100, 100, 1010, 720);
        QTest::qWait(100);
        const QRect desktop = window->geometry();
        choose(QStringLiteral("ios"));
        QTRY_VERIFY(window->width() <= 402);
        QVERIFY(window->height() > window->width());
        QCOMPARE(window->minimumWidth(), 360);
        window->resize(360, 760);
        QTRY_COMPARE(window->width(), 360);
        window->resize(420, 880);
        QTRY_COMPARE(window->width(), 420);
        choose(QStringLiteral("macos"));
        QTRY_COMPARE(window->size(), desktop.size());
        QCOMPARE(window->minimumWidth(), 800);
        choose(QStringLiteral("ios"));
        QTRY_VERIFY(window->width() <= 402);
        choose(QStringLiteral("macos"));
        QTRY_COMPARE(window->size(), desktop.size());
    }
    void layouts_data() {
        QTest::addColumn<QString>("style"); QTest::addColumn<QSize>("size"); QTest::addColumn<QString>("layout");
        QTest::newRow("ios-minimum") << QStringLiteral("ios") << QSize(360,600) << QStringLiteral("ios");
        QTest::newRow("ios-tall") << QStringLiteral("ios") << QSize(390,844) << QStringLiteral("ios");
        QTest::newRow("ios-wide") << QStringLiteral("ios") << QSize(800,600) << QStringLiteral("ios");
        QTest::newRow("macos-minimum") << QStringLiteral("macos") << QSize(800,600) << QStringLiteral("macos");
        QTest::newRow("macos-wide") << QStringLiteral("macos") << QSize(1335,935) << QStringLiteral("macos");
        QTest::newRow("ipad-portrait") << QStringLiteral("ipados") << QSize(768,1024) << QStringLiteral("ios");
        QTest::newRow("ipad-landscape") << QStringLiteral("ipados") << QSize(1024,768) << QStringLiteral("ipados");
        QTest::newRow("tvos") << QStringLiteral("tvos") << QSize(1280,720) << QStringLiteral("tvos");
        QTest::newRow("auto-portrait") << QStringLiteral("auto") << QSize(390,844) << QStringLiteral("ios");
        QTest::newRow("auto-landscape") << QStringLiteral("auto") << QSize(1024,768) << QStringLiteral("macos");
    }
    void layouts() {
        QFETCH(QString, style); QFETCH(QSize, size); QFETCH(QString, layout);
        choose(style); window->resize(size); QTest::qWait(300);
        QCOMPARE(window->size(), size);
        QCOMPARE(window->property("effectiveUiStyle").toString(), layout);
        auto *player = qobject_cast<QQuickItem *>(find("playerColumn"));
        auto *lyrics = qobject_cast<QQuickItem *>(find("lyricsColumn"));
        QVERIFY(player); QVERIFY(lyrics);
        QVERIFY2(inside(lyrics), "Lyrics viewport must fit the resized window");
        QVERIFY(player->property("artworkSize").toDouble() > 0);
        QVERIFY(player->property("titleW").toDouble() > 0);
        const double artLeft = player->property("artworkLeft").toDouble();
        const double artTop = player->property("artworkTop").toDouble();
        const double artSize = player->property("artworkSize").toDouble();
        QVERIFY(artLeft >= 0); QVERIFY(artTop >= 0);
        QVERIFY(artLeft + artSize <= size.width()+1);
        QVERIFY(artTop + artSize <= size.height()+1);
        const double controls = player->property("progressTopY").toDouble();
        QVERIFY(controls >= 0 && controls < size.height());
        window->setProperty("lyricsVisible", false); QTest::qWait(550);
        QVERIFY(player->property("artworkSize").toDouble() > 0);
        window->setProperty("lyricsVisible", true); QTest::qWait(550);
        if (style == QStringLiteral("ios") && size == QSize(390,844))
            QVERIFY(window->grabWindow().save(QStringLiteral("/tmp/yourlyrics-qt-portrait-check.png")));
        if (style == QStringLiteral("macos") && size == QSize(800,600))
            QVERIFY(window->grabWindow().save(QStringLiteral("/tmp/yourlyrics-qt-desktop-check.png")));
    }
    void sheetsResizeAndDismiss_data() {
        QTest::addColumn<bool>("glass");
        QTest::newRow("standard") << false; QTest::newRow("liquid-glass") << true;
    }
    void sheetsResizeAndDismiss() {
        QFETCH(bool, glass); window->setProperty("liquidGlass", glass);
        choose(QStringLiteral("ios")); window->resize(390,844); QTest::qWait(100);
        for (const char *name : {"settingsSheet", "lyricsSheet"}) {
            QObject *sheet = find(name); QVERIFY(sheet);
            QVERIFY(QMetaObject::invokeMethod(sheet, "present"));
            QTRY_COMPARE(sheet->property("sheetY").toDouble(), 0.0);
            window->resize(360,600); QTest::qWait(100);
            QVERIFY(sheet->property("sheetWidth").toDouble() <= window->width());
            QTest::keyClick(window, Qt::Key_Escape);
            QVERIFY(window->property("anySheetOpen").toBool());
            const bool playing = backend->property("playing").toBool();
            QTest::keyClick(window, Qt::Key_Space);
            QCOMPARE(backend->property("playing").toBool(), playing);
            window->resize(390,844);
            QTRY_COMPARE_WITH_TIMEOUT(sheet->property("sheetState").toString(), QStringLiteral("closed"), 3000);
        }
    }
    void playbackSeekAndVolume() {
        choose(QStringLiteral("macos"));
        const bool playing = backend->property("playing").toBool();
        QTest::keyClick(window, Qt::Key_Space);
        QTRY_COMPARE(backend->property("playing").toBool(), !playing);
        QTest::keyClick(window, Qt::Key_Space);
        QTRY_COMPARE(backend->property("playing").toBool(), playing);
        QVERIFY(QMetaObject::invokeMethod(backend, "seek", Q_ARG(double, 24.0)));
        QVERIFY(std::abs(backend->property("position").toDouble()-24.0)<0.1);
        QVERIFY(QMetaObject::invokeMethod(backend, "setVolume", Q_ARG(double, 0.42)));
        QCOMPARE(backend->property("volume").toDouble(), 0.42);
        const QString firstTitle = backend->property("title").toString();
        QVERIFY(QMetaObject::invokeMethod(backend, "next"));
        QVERIFY(backend->property("title").toString() != firstTitle);
        QVERIFY(QMetaObject::invokeMethod(backend, "previous"));
        QCOMPARE(backend->property("title").toString(), firstTitle);
    }
    void preferencesPersist() {
        settings->setLineFadeTransition(false); settings->setEnhancedLineContrast(false);
        settings->setLyricsFontVh(6.0);
        QSettings().sync();
        AppSettings reloaded;
        QCOMPARE(reloaded.lineFadeTransition(), false);
        QCOMPARE(reloaded.enhancedLineContrast(), false);
        QCOMPARE(reloaded.lyricsFontVh(), 6.0);
        settings->setLineFadeTransition(true); settings->setEnhancedLineContrast(true);
        settings->setLyricsFontVh(5.0);
    }
    void marqueeResetsForNewTracksAndResizing() {
        QQmlComponent component(engine, QUrl(QStringLiteral("qrc:/qml/player/MarqueeLabel.qml")));
        QScopedPointer<QObject> object(component.create());
        QVERIFY2(object, qPrintable(component.errorString()));
        auto *item = qobject_cast<QQuickItem *>(object.data());
        QVERIFY(item);
        item->setParentItem(window->contentItem());
        item->setWidth(90); item->setHeight(30);
        item->setProperty("text", QString(40, QLatin1Char('M')));
        QTest::qWait(2300);
        QQuickItem *label = item->childItems().first();
        QVERIFY(label->x() < 0);
        item->setProperty("text", QString(50, QLatin1Char('W')));
        QTest::qWait(40);
        QCOMPARE(label->x(), 0.0);
        item->setWidth(2000); QTest::qWait(40);
        QCOMPARE(label->x(), 0.0);
        item->setWidth(90); QTest::qWait(2300);
        QVERIFY(label->x() < 0);
        item->setProperty("animate", false); QTest::qWait(40);
        QCOMPARE(label->x(), 0.0);
    }
    void artworkFollowsWindowVisibility() {
        QQmlComponent component(engine, QUrl(QStringLiteral("qrc:/qml/player/AnimatedArtworkLayer.qml")));
        QScopedPointer<QObject> object(component.create());
        QVERIFY2(object, qPrintable(component.errorString()));
        auto *item = qobject_cast<QQuickItem *>(object.data());
        QVERIFY(item);
        item->setParentItem(window->contentItem());
        QTRY_VERIFY(item->property("appForeground").toBool());
        window->hide();
        QTRY_VERIFY(!item->property("appForeground").toBool());
        window->show();
        QVERIFY(QTest::qWaitForWindowExposed(window));
        QTRY_VERIFY(item->property("appForeground").toBool());
    }
    void iosWindowStylingMatchesSpec() {
        choose(QStringLiteral("ios")); window->resize(390,844); QTest::qWait(100);
        QVERIFY(std::abs(window->property("windowCornerRadius").toDouble() - 54.6) < 0.01);
        QObject *traffic = find("trafficLightGroup"); QVERIFY(traffic);
        QCOMPARE(traffic->property("x").toDouble() + 12, 30.0);
        QCOMPARE(traffic->property("y").toDouble() + 12, 24.0);
        QObject *backdrop = find("backdrop"); QVERIFY(backdrop);
        QVERIFY(!backdrop->property("landscape").toBool());
        window->resize(900,600); QTest::qWait(100);
        QVERIFY(!backdrop->property("landscape").toBool());
        QTRY_COMPARE(backdrop->property("scrimSaturation").toDouble(), 1.28);
        choose(QStringLiteral("ipados")); window->resize(768,1024); QTest::qWait(100);
        QVERIFY(std::abs(window->property("windowCornerRadius").toDouble() - 36.8) < 0.01);
        QCOMPARE(traffic->property("x").toDouble() + 12, 19.0);
        choose(QStringLiteral("macos"));
        QCOMPARE(window->property("windowCornerRadius").toDouble(), 22.0);
        window->showMaximized();
        QTRY_COMPARE(window->property("windowCornerRadius").toDouble(), 0.0);
        window->showNormal();
    }
    void extendedArtworkPreservesFrameAndFillsBottom() {
        choose(QStringLiteral("ios")); window->resize(390,844); QTest::qWait(150);
        QImage frame(400,600,QImage::Format_RGB32);
        frame.fill(QColor(20,190,220));
        for (int y=300; y<600; ++y)
            for (int x=0; x<400; ++x) frame.setPixelColor(x,y,QColor(240,90,20));
        QVERIFY(frame.save(QStringLiteral("/tmp/yourlyrics-qt-extension-source.png")));
        QQmlComponent imageComponent(engine);
        imageComponent.setData("import QtQuick; Image { width: 390; height: 585; visible: false; source: 'file:///tmp/yourlyrics-qt-extension-source.png' }", QUrl());
        QScopedPointer<QObject> source(imageComponent.create());
        QVERIFY2(source,qPrintable(imageComponent.errorString()));
        qobject_cast<QQuickItem *>(source.data())->setParentItem(window->contentItem());
        QTRY_COMPARE(source->property("status").toInt(),1);
        QQmlComponent component(engine,QUrl(QStringLiteral("qrc:/qml/player/ExtendedArtwork.qml")));
        QScopedPointer<QObject> object(component.createWithInitialProperties({
            {QStringLiteral("sourceItem"),QVariant::fromValue(source.data())},
            {QStringLiteral("frameAspect"),2.0/3.0}}));
        QVERIFY2(object,qPrintable(component.errorString()));
        auto *item=qobject_cast<QQuickItem *>(object.data()); QVERIFY(item);
        item->setParentItem(window->contentItem()); item->setSize(QSizeF(390,844)); item->setZ(1000);
        QTest::qWait(400);
        QImage rendered=window->grabWindow();
        QVERIFY(!rendered.isNull());
        const double scale=double(rendered.width())/390.0;
        const QColor upper=rendered.pixelColor(qRound(195*scale),qRound(180*scale));
        const QColor lower=rendered.pixelColor(qRound(195*scale),qRound(350*scale));
        QVERIFY2(upper.blue()>upper.red()+100,"Upper frame must keep its original pixels");
        QVERIFY2(lower.red()>lower.blue()+100,"Artwork must preserve its natural height instead of filling/cropping to the window");
        QVERIFY(rendered.pixelColor(qRound(195*scale),qRound(820*scale)).red()>150);
        QVERIFY(rendered.save(QStringLiteral("/tmp/yourlyrics-qt-extended-artwork-check.png")));
        item->setProperty("wide",true); item->setSize(QSizeF(800,600));
        choose(QStringLiteral("macos")); window->resize(800,600); QTest::qWait(300);
        QVERIFY(window->grabWindow().save(QStringLiteral("/tmp/yourlyrics-qt-wide-artwork-check.png")));
    }
    void backdropColorGradingRenders() {
        choose(QStringLiteral("macos")); window->resize(800,600);
        QObject *backdrop=find("backdrop"); QVERIFY(backdrop);
        backdrop->setProperty("crossfadeProgress",0.0);
        QTRY_VERIFY_WITH_TIMEOUT(backdrop->property("crossfadeProgress").toDouble()>=0.999,3000);
        QImage sample(1,1,QImage::Format_RGB32); sample.fill(QColor(30,80,230));
        QVERIFY(sample.save(QStringLiteral("/tmp/yourlyrics-qt-grade-source.png")));
        QQmlComponent component(engine);
        component.setData(
            "import QtQuick\n"
            "ShaderEffect {\n"
            "width: 300; height: 300; x: 100; y: 100; z: 1000\n"
            "property var blurred: Image { source: \"file:///tmp/yourlyrics-qt-grade-source.png\" }\n"
            "property vector2d itemSize: Qt.vector2d(width,height)\n"
            "property real pinchMix: 0; property real warpMix: 0\n"
            "property real contrast: 1; property real saturation: 1\n"
            "property real scrimBrightness: 1; property real scrimSaturation: 1\n"
            "property real colorGrade: 1\n"
            "vertexShader: \"qrc:/shaders/default_300es.vert.qsb\"\n"
            "fragmentShader: \"qrc:/shaders/amlbg_pinch.frag.qsb\"\n"
            "}\n", QUrl());
        QScopedPointer<QObject> object(component.create());
        QVERIFY2(object,qPrintable(component.errorString()));
        auto *item=qobject_cast<QQuickItem *>(object.data()); QVERIFY(item);
        item->setParentItem(window->contentItem()); QTest::qWait(300);
        QImage graded=window->grabWindow();
        const double scale=double(graded.width())/800.0;
        const QColor before=graded.pixelColor(qRound(200*scale),qRound(200*scale));
        item->setProperty("colorGrade",0); QTest::qWait(100);
        const QColor after=window->grabWindow().pixelColor(qRound(200*scale),qRound(200*scale));
        QVERIFY2(before.blue()+10<after.blue(),"Automatic blue-hue grading must affect the rendered backdrop");
    }
    void decodedVideoUsesExtendedComposition() {
        const QString fixture=qEnvironmentVariable("YOURLYRICS_QT_TEST_VIDEO");
        if (fixture.isEmpty()) QSKIP("Set YOURLYRICS_QT_TEST_VIDEO to a portrait video for decoder checks");
        choose(QStringLiteral("ios")); window->resize(390,844); QTest::qWait(100);
        QQmlComponent component(engine,QUrl(QStringLiteral("qrc:/qml/player/AnimatedArtworkLayer.qml")));
        QScopedPointer<QObject> object(component.createWithInitialProperties({
            {QStringLiteral("videoUrl"),QUrl::fromLocalFile(fixture).toString()},
            {QStringLiteral("extendedArtwork"),true},{QStringLiteral("extendedMix"),1.0}}));
        QVERIFY2(object,qPrintable(component.errorString()));
        auto *item=qobject_cast<QQuickItem *>(object.data()); QVERIFY(item);
        item->setParentItem(window->contentItem()); item->setSize(QSizeF(390,844)); item->setZ(1000);
        QTRY_VERIFY_WITH_TIMEOUT(item->property("ready").toBool(),10000);
        QTRY_VERIFY(std::abs(item->property("frameAspect").toDouble()-2.0/3.0)<0.01);
        QTest::qWait(700);
        const QImage image=window->grabWindow(); const double scale=double(image.width())/390;
        const QColor lower=image.pixelColor(qRound(195*scale),qRound(350*scale));
        QVERIFY2(lower.red()>lower.blue()+100,"Decoded video must use the reflected composition, preserving its original aspect");
        QVERIFY(image.save(QStringLiteral("/tmp/yourlyrics-qt-video-extension-check.png")));
        window->hide(); QTest::qWait(100); window->show();
        QVERIFY(QTest::qWaitForWindowExposed(window));
        QTRY_VERIFY(item->property("ready").toBool());
        item->setProperty("extendedMix",0.0); QTest::qWait(100);
        item->setProperty("extendedArtwork",false); QTest::qWait(100);
        QVERIFY(item->property("ready").toBool());
    }
    void pinnedPreservesWindowState() {
        choose(QStringLiteral("macos"));
        window->showMaximized();
        QTRY_VERIFY(window->windowState() == Qt::WindowMaximized);
        QVERIFY(QMetaObject::invokeMethod(window, "setPinned", Q_ARG(QVariant, true)));
        QTRY_VERIFY(window->windowState() == Qt::WindowMaximized);
        QVERIFY(window->flags().testFlag(Qt::WindowStaysOnTopHint));
        QVERIFY(QMetaObject::invokeMethod(window, "setPinned", Q_ARG(QVariant, false)));
        QTRY_VERIFY(window->windowState() == Qt::WindowMaximized);
        choose(QStringLiteral("ios"));
        QTRY_VERIFY(window->windowState() == Qt::WindowNoState);
        QTRY_VERIFY(window->width() <= 402);
        choose(QStringLiteral("macos"));
        QTRY_VERIFY(window->windowState() == Qt::WindowMaximized);
        window->showNormal();
    }
    void resizeFallbackHonorsEdgesAndLimits() {
        const QRect start(100,100,390,844);
        const QSize minimum(360,600), maximum(2000,2000);
        for (Qt::Edges edges : {Qt::Edges(Qt::LeftEdge), Qt::Edges(Qt::RightEdge),
                Qt::Edges(Qt::TopEdge), Qt::Edges(Qt::BottomEdge),
                Qt::Edges(Qt::TopEdge|Qt::LeftEdge), Qt::Edges(Qt::TopEdge|Qt::RightEdge),
                Qt::Edges(Qt::BottomEdge|Qt::LeftEdge), Qt::Edges(Qt::BottomEdge|Qt::RightEdge)}) {
            const QRect result = WindowController::resizedGeometry(start, edges, QPoint(200,300), minimum, maximum);
            QVERIFY(result.width() >= 360 && result.height() >= 600);
            if (edges.testFlag(Qt::LeftEdge)) QCOMPARE(result.right(), start.right());
            if (edges.testFlag(Qt::TopEdge)) QCOMPARE(result.bottom(), start.bottom());
            if (!edges.testFlag(Qt::LeftEdge)) QCOMPARE(result.left(), start.left());
            if (!edges.testFlag(Qt::TopEdge)) QCOMPARE(result.top(), start.top());
        }
        const QRect result = WindowController::resizedGeometry(start, Qt::RightEdge|Qt::BottomEdge,
            QPoint(10000,10000), minimum, maximum);
        QCOMPARE(result.size(), maximum);
    }
    void cleanupTestCase() {
        qInstallMessageHandler(priorHandler);
        QVERIFY2(runtimeErrors.isEmpty(), qPrintable(runtimeErrors.join(QLatin1Char('\n'))));
    }
};

static void scheduleChecks() {
    QTimer::singleShot(0, [] {
        UiChecks checks;
        const int result = QTest::qExec(&checks, QStringList{QStringLiteral("yourLyricsQtUiChecks")});
        QCoreApplication::exit(result);
    });
}
Q_COREAPP_STARTUP_FUNCTION(scheduleChecks)

extern int yourLyricsApplicationMain(int argc, char **argv);
int main(int argc, char **argv) {
    QTemporaryDir configuration;
    if (!configuration.isValid()) return 2;
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, configuration.path());
    QSettings settings(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("yourlyrics.necois.fun"), QStringLiteral("yourLyrics"));
    settings.setValue(QStringLiteral("artwork/animatedCovers"), false);
    settings.setValue(QStringLiteral("appearance/uiStyle"), QStringLiteral("macos"));
    settings.sync();
    qputenv("YOURLYRICS_QT_MOCK", "1"); qputenv("YOURLYRICS_QT_PAUSED", "1");
    return yourLyricsApplicationMain(argc, argv);
}
#include "uichecks.moc"
