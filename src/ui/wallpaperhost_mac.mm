#import <AppKit/AppKit.h>

#include <QWindow>

static NSWindow *wallpaperNSWindow(QWindow *window)
{
    NSView *view = reinterpret_cast<NSView *>(window->winId());
    return view ? view.window : nil;
}

void wallpaperMacAttach(QWindow *window)
{
    NSWindow *win = wallpaperNSWindow(window);
    if (!win)
        return;
    // Desktop icons live one level above, so they stay visible and clickable.
    [win setLevel:CGWindowLevelForKey(kCGDesktopWindowLevelKey)];
    [win setCollectionBehavior:NSWindowCollectionBehaviorCanJoinAllSpaces
        | NSWindowCollectionBehaviorStationary
        | NSWindowCollectionBehaviorIgnoresCycle
        | NSWindowCollectionBehaviorFullScreenNone];
    [win setIgnoresMouseEvents:YES];
    [win setHasShadow:NO];
    [win setExcludedFromWindowsMenu:YES];
    // Hiding the app (Cmd+H) should leave the wallpaper in place.
    [win setCanHide:NO];
}

bool wallpaperMacCovered(QWindow *window)
{
    NSWindow *win = wallpaperNSWindow(window);
    return win && !(win.occlusionState & NSWindowOcclusionStateVisible);
}

void keepMacWindowSquare(QWindow *window)
{
    // Other platform plugins don't hand out an NSView.
    if (QGuiApplication::platformName() != QLatin1String("cocoa")) return;
    NSView *view = reinterpret_cast<NSView *>(window->winId());
    view.window.contentAspectRatio = NSMakeSize(1, 1);
}

void refreshMacWindowShadow(QWindow *window)
{
    if (window && window->handle())
        [wallpaperNSWindow(window) invalidateShadow];
}
