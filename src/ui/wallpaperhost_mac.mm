#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

#include <QGuiApplication>
#include <QRectF>
#include <QWindow>

#include <algorithm>
#include <cmath>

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

bool macMouseHeld()
{
    return NSEvent.pressedMouseButtons != 0;
}

void refreshMacWindowShadow(QWindow *window)
{
    if (window && window->handle())
        [wallpaperNSWindow(window) invalidateShadow];
}

void floatingMacAttach(QWindow *window)
{
    if (QGuiApplication::platformName() != QLatin1String("cocoa")) return;
    NSWindow *win = wallpaperNSWindow(window);
    if (!win)
        return;
    [win setLevel:NSStatusWindowLevel];
    // On every Space, and above apps that are full screen.
    [win setCollectionBehavior:NSWindowCollectionBehaviorCanJoinAllSpaces
        | NSWindowCollectionBehaviorStationary
        | NSWindowCollectionBehaviorIgnoresCycle
        | NSWindowCollectionBehaviorFullScreenAuxiliary];
    [win setHasShadow:NO];
    [win setExcludedFromWindowsMenu:YES];
    [win setCanHide:NO];
    // A tool window goes away with its app otherwise, and a press would bring the app forward.
    [win setHidesOnDeactivate:NO];
    if ([win isKindOfClass:NSPanel.class])
        win.styleMask |= NSWindowStyleMaskNonactivatingPanel;
}

void floatingMacClickThrough(QWindow *window, bool through)
{
    if (QGuiApplication::platformName() != QLatin1String("cocoa")) return;
    [wallpaperNSWindow(window) setIgnoresMouseEvents:through];
}

// The system's own blur of what is behind the window, in the shape of the capsule. Qt draws
// the words above it.
void floatingMacGlass(QWindow *window, const QRectF &box, double radius, double opacity, bool light)
{
    if (QGuiApplication::platformName() != QLatin1String("cocoa") || !window->handle()) return;
    NSWindow *win = wallpaperNSWindow(window);
    NSView *content = win.contentView;
    NSView *frame = content.superview;
    if (!frame)
        return;
    static char glassKey, radiusKey;
    NSVisualEffectView *glass = objc_getAssociatedObject(win, &glassKey);
    if (!glass) {
        glass = [[NSVisualEffectView alloc] initWithFrame:NSZeroRect];
        glass.blendingMode = NSVisualEffectBlendingModeBehindWindow;
        // It would turn grey whenever another app is in front, which is nearly always.
        glass.state = NSVisualEffectStateActive;
        [frame addSubview:glass positioned:NSWindowBelow relativeTo:content];
        objc_setAssociatedObject(win, &glassKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [glass release];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    glass.material = light ? NSVisualEffectMaterialPopover : NSVisualEffectMaterialHUDWindow;
    glass.appearance = [NSAppearance appearanceNamed:light ? NSAppearanceNameVibrantLight : NSAppearanceNameVibrantDark];
    const double half = std::floor(std::min(box.width(), box.height()) / 2);
    const double corner = std::max(1.0, std::min(radius, half));
    NSNumber *had = objc_getAssociatedObject(glass, &radiusKey);
    if (!had || std::abs(had.doubleValue - corner) > 0.2) {
        const double side = corner * 2 + 1;
        NSImage *mask = [NSImage imageWithSize:NSMakeSize(side, side) flipped:NO drawingHandler:^BOOL(NSRect rect) {
            [NSColor.blackColor set];
            [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:corner yRadius:corner] fill];
            return YES;
        }];
        mask.capInsets = NSEdgeInsetsMake(corner, corner, corner, corner);
        mask.resizingMode = NSImageResizingModeStretch;
        glass.maskImage = mask;
        objc_setAssociatedObject(glass, &radiusKey, @(corner), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    const double top = frame.isFlipped ? box.y() : frame.bounds.size.height - box.y() - box.height();
    glass.frame = NSMakeRect(box.x(), top, box.width(), box.height());
    glass.alphaValue = opacity;
    glass.hidden = opacity < 0.01;
    [CATransaction commit];
}
