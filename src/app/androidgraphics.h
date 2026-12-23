#pragma once

// Picks the Android graphics API. Vulkan is preferred, but plenty of TV boxes
// and projectors ship without it or with a broken driver, so those get OpenGL.

#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>

#include <android/log.h>
#include <dlfcn.h>

#include <QCoreApplication>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QJniObject>
#include <QStandardPaths>
#include <QTimer>

#include <atomic>
#include <cstdlib>
#include <vector>

namespace AndroidGraphics {

// True when a device can be listed that is new enough to trust.
inline bool vulkanUsable(int sdkVersion)
{
    void *library = dlopen("libvulkan.so", RTLD_NOW | RTLD_LOCAL);
    if (!library)
        return false;
    const auto getProc = reinterpret_cast<PFN_vkGetInstanceProcAddr>(
        dlsym(library, "vkGetInstanceProcAddr"));
    if (!getProc)
        return false;
    const auto createInstance = reinterpret_cast<PFN_vkCreateInstance>(
        getProc(VK_NULL_HANDLE, "vkCreateInstance"));
    if (!createInstance)
        return false;

    VkApplicationInfo application{};
    application.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    application.apiVersion = VK_MAKE_VERSION(1, 0, 0);
    VkInstanceCreateInfo info{};
    info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    info.pApplicationInfo = &application;
    VkInstance instance = VK_NULL_HANDLE;
    if (createInstance(&info, nullptr, &instance) != VK_SUCCESS)
        return false;

    const auto enumerate = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(
        getProc(instance, "vkEnumeratePhysicalDevices"));
    const auto properties = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(
        getProc(instance, "vkGetPhysicalDeviceProperties"));
    const auto destroy = reinterpret_cast<PFN_vkDestroyInstance>(
        getProc(instance, "vkDestroyInstance"));

    bool usable = false;
    uint32_t count = 0;
    if (enumerate && properties && enumerate(instance, &count, nullptr) == VK_SUCCESS && count > 0) {
        std::vector<VkPhysicalDevice> devices(count);
        enumerate(instance, &count, devices.data());
        VkPhysicalDeviceProperties found{};
        properties(devices.front(), &found);
        // Vulkan 1.0 drivers on Android 9 and older are the unreliable ones.
        usable = sdkVersion > 28 || found.apiVersion >= VK_MAKE_VERSION(1, 1, 0);
    }
    if (destroy)
        destroy(instance, nullptr);
    return usable;
}

// Left behind while Vulkan starts up. Still there on the next launch means the
// last one died first; it holds the app version so an update tries Vulkan again.
inline QString markerPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/vulkan-starting");
}

inline bool vulkanCrashedLastTime()
{
    QFile marker(markerPath());
    return marker.open(QIODevice::ReadOnly)
        && marker.readAll() == QCoreApplication::applicationVersion().toUtf8();
}

inline void markVulkanStarting()
{
    QDir().mkpath(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation));
    QFile marker(markerPath());
    if (marker.open(QIODevice::WriteOnly | QIODevice::Truncate))
        marker.write(QCoreApplication::applicationVersion().toUtf8());
}

inline void markVulkanStarted()
{
    QFile::remove(markerPath());
}

// Left behind when Vulkan accepted the device but could not build a shader
// pipeline (some Adreno drivers), so the screen stays blank. Like the marker
// above it holds the app version, so an update tries Vulkan again.
inline QString brokenPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
        + QStringLiteral("/vulkan-broken");
}

inline bool vulkanBrokeLastTime()
{
    QFile marker(brokenPath());
    return marker.open(QIODevice::ReadOnly)
        && marker.readAll() == QCoreApplication::applicationVersion().toUtf8();
}

inline bool looksLikeShaderFailure(const QString &message)
{
    const QString text = message.toLower();
    return text.contains(QLatin1String("failed to create graphics pipeline"))
        || text.contains(QLatin1String("failed to create shader module"))
        || text.contains(QLatin1String("shader preparation failed"))
        || text.contains(QLatin1String("vkcreategraphicspipelines"))
        || text.contains(QLatin1String("vkcreateshadermodule"));
}

// Starts the app again; the next start reads the marker and uses OpenGL.
inline void restartApp()
{
    QJniObject activity = QNativeInterface::QAndroidApplication::context();
    if (!activity.isValid())
        return;
    QJniObject packageManager = activity.callObjectMethod(
        "getPackageManager", "()Landroid/content/pm/PackageManager;");
    QJniObject packageName = activity.callObjectMethod("getPackageName", "()Ljava/lang/String;");
    if (!packageManager.isValid() || !packageName.isValid())
        return;
    QJniObject intent = packageManager.callObjectMethod(
        "getLaunchIntentForPackage", "(Ljava/lang/String;)Landroid/content/Intent;",
        packageName.object<jstring>());
    if (!intent.isValid())
        return;
    // FLAG_ACTIVITY_NEW_TASK | FLAG_ACTIVITY_CLEAR_TASK
    intent.callObjectMethod("addFlags", "(I)Landroid/content/Intent;", jint(0x10008000));
    activity.callMethod<void>("startActivity", "(Landroid/content/Intent;)V", intent.object());
    // Gone before this process can show the broken frame again.
    QTimer::singleShot(100, qApp, []() { std::_Exit(0); });
}

inline std::atomic<bool> g_watching{false};
inline std::atomic<bool> g_failureSeen{false};
inline QElapsedTimer g_sinceStart;
inline QString g_brokenFile;

inline void androidMessageHandler(QtMsgType type, const QMessageLogContext &, const QString &message)
{
    int priority = ANDROID_LOG_INFO;
    switch (type) {
    case QtDebugMsg: priority = ANDROID_LOG_DEBUG; break;
    case QtInfoMsg: priority = ANDROID_LOG_INFO; break;
    case QtWarningMsg: priority = ANDROID_LOG_WARN; break;
    case QtCriticalMsg: priority = ANDROID_LOG_ERROR; break;
    case QtFatalMsg: priority = ANDROID_LOG_FATAL; break;
    }
    __android_log_write(priority, "yourLyrics", message.toUtf8().constData());
    if (type == QtFatalMsg)
        std::abort();

    if (g_watching.load() && looksLikeShaderFailure(message) && !g_failureSeen.exchange(true)) {
        QFile marker(g_brokenFile);
        if (marker.open(QIODevice::WriteOnly | QIODevice::Truncate))
            marker.write(QCoreApplication::applicationVersion().toUtf8());
        __android_log_write(ANDROID_LOG_WARN, "yourLyrics",
                            "Vulkan could not build a shader; using OpenGL from now on");
        // Early on, restart so the person never sees a blank screen; later, only
        // remember it for the next launch rather than interrupting playback.
        if (g_sinceStart.elapsed() < 20000)
            QMetaObject::invokeMethod(QCoreApplication::instance(), []() { restartApp(); },
                                      Qt::QueuedConnection);
    }
}

// Watches the log for Vulkan shader failures during this run.
inline void watchForVulkanFailure()
{
    g_brokenFile = brokenPath();
    g_sinceStart.start();
    g_watching = true;
    qInstallMessageHandler(androidMessageHandler);
}

} // namespace AndroidGraphics
