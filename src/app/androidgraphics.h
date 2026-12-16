#pragma once

// Picks the Android graphics API. Vulkan is preferred, but plenty of TV boxes
// and projectors ship without it or with a broken driver, so those get OpenGL.

#define VK_NO_PROTOTYPES
#include <vulkan/vulkan.h>

#include <dlfcn.h>

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QStandardPaths>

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

} // namespace AndroidGraphics
