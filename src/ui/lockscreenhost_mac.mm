#import <AppKit/AppKit.h>
#include <dlfcn.h>

#include <QHash>
#include <QPointer>

#include "ui/lockscreenhost.h"

// ---- SkyLight (private) ------------------------------------------------------
// A space with an absolute level of 400 is drawn above the loginwindow shield,
// so windows moved into it stay visible (and clickable) on the lock screen.
namespace {

using SLSConnectionID = int32_t;
using SLSSpaceID = uint64_t;

struct SkyLight {
    SLSConnectionID (*mainConnectionID)() = nullptr;
    SLSSpaceID (*spaceCreate)(SLSConnectionID, int32_t, int32_t) = nullptr;
    int32_t (*spaceSetAbsoluteLevel)(SLSConnectionID, SLSSpaceID, int32_t) = nullptr;
    int32_t (*showSpaces)(SLSConnectionID, CFArrayRef) = nullptr;
    int32_t (*addWindowsAndRemoveFromSpaces)(SLSConnectionID, SLSSpaceID, CFArrayRef, int32_t) = nullptr;
    SLSConnectionID connection = 0;
    SLSSpaceID space = 0;

    bool ok() const
    {
        return mainConnectionID && spaceCreate && spaceSetAbsoluteLevel && showSpaces
            && addWindowsAndRemoveFromSpaces;
    }

    static SkyLight &get()
    {
        static SkyLight sl = [] {
            SkyLight s;
            void *h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY);
            if (!h)
                return s;
            s.mainConnectionID = reinterpret_cast<decltype(s.mainConnectionID)>(dlsym(h, "SLSMainConnectionID"));
            s.spaceCreate = reinterpret_cast<decltype(s.spaceCreate)>(dlsym(h, "SLSSpaceCreate"));
            s.spaceSetAbsoluteLevel = reinterpret_cast<decltype(s.spaceSetAbsoluteLevel)>(dlsym(h, "SLSSpaceSetAbsoluteLevel"));
            s.showSpaces = reinterpret_cast<decltype(s.showSpaces)>(dlsym(h, "SLSShowSpaces"));
            s.addWindowsAndRemoveFromSpaces = reinterpret_cast<decltype(s.addWindowsAndRemoveFromSpaces)>(
                dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces"));
            return s;
        }();
        return sl;
    }

    // Moves the window into the lock screen space, creating it on first use.
    void delegate(NSWindow *window)
    {
        if (!ok() || !window)
            return;
        if (!space) {
            connection = mainConnectionID();
            space = spaceCreate(connection, 1, 0);
            spaceSetAbsoluteLevel(connection, space, 400);
            NSArray *spaces = @[ @(space) ];
            showSpaces(connection, (__bridge CFArrayRef)spaces);
        }
        NSArray *windows = @[ @(window.windowNumber) ];
        addWindowsAndRemoveFromSpaces(connection, space, (__bridge CFArrayRef)windows, 7);
    }
};

bool screenIsLocked()
{
    bool locked = false;
    CFDictionaryRef session = CGSessionCopyCurrentDictionary();
    if (session) {
        CFBooleanRef value = static_cast<CFBooleanRef>(CFDictionaryGetValue(session, CFSTR("CGSSessionScreenIsLocked")));
        locked = value && CFBooleanGetValue(value);
        CFRelease(session);
    }
    return locked;
}

} // namespace

// ---- Host panel --------------------------------------------------------------

@interface YLLockScreenPanel : NSPanel
@property(nonatomic, retain) NSVisualEffectView *blurView;
@property(nonatomic, retain) NSView *qtView;
@property(nonatomic) BOOL fullscreen;
@end

@implementation YLLockScreenPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
// Over the lock screen AppKit can report these panels as occluded, and Qt
// stops rendering occluded windows. Always report visible so Qt keeps drawing.
- (NSWindowOcclusionState)occlusionState
{
    return [super occlusionState] | NSWindowOcclusionStateVisible;
}
- (void)dealloc
{
    [_blurView release];
    [_qtView release];
    [super dealloc];
}
@end

// The system blur with its own tint layers removed and slightly desaturated:
// a heavy, muted but still see-through blur like the iOS lock screen Now
// Playing card. The darkening is drawn in QML.
@interface YLGlassView : NSVisualEffectView
@end

@implementation YLGlassView
- (void)stripTint
{
    for (CALayer *container in self.layer.sublayers) {
        for (CALayer *layer in container.sublayers) {
            if ([NSStringFromClass(layer.class) isEqualToString:@"CABackdropLayer"]) {
                [layer setValue:@(0.7) forKeyPath:@"filters.colorSaturate.inputAmount"];
                // Heavy, like the system lock screen widgets: shapes in the
                // wallpaper melt into soft colour fields.
                [layer setValue:@(80.0) forKeyPath:@"filters.gaussianBlur.inputRadius"];
                [layer setValue:@YES forKeyPath:@"filters.gaussianBlur.inputNormalizeEdges"];
            } else {
                layer.hidden = YES;
            }
        }
    }
}
- (void)updateLayer
{
    [super updateLayer];
    [self stripTint];
}
- (void)layout
{
    [super layout];
    [self stripTint];
}
- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [self stripTint];
}
@end

static NSImage *roundedMask(CGFloat radius)
{
    // Stretchable rounded rect: the cap insets keep the corners exact at any size.
    const CGFloat side = radius * 2 + 1;
    NSImage *mask = [NSImage imageWithSize:NSMakeSize(side, side) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        [[NSColor blackColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius] fill];
        return YES;
    }];
    mask.capInsets = NSEdgeInsetsMake(radius, radius, radius, radius);
    mask.resizingMode = NSImageResizingModeStretch;
    return mask;
}

static QHash<QWindow *, YLLockScreenPanel *> &panels()
{
    static QHash<QWindow *, YLLockScreenPanel *> map;
    return map;
}

static NSScreen *lockScreenDisplay()
{
    // The login UI is drawn on the primary display (the one with the menu bar).
    return NSScreen.screens.firstObject;
}

static NSRect panelFrame(QWindow *window, BOOL fullscreen)
{
    NSScreen *screen = lockScreenDisplay();
    const NSRect sf = screen ? screen.frame : NSMakeRect(0, 0, 1440, 900);
    if (fullscreen)
        return sf;
    const CGFloat w = window->width();
    const CGFloat h = window->height();
    // Centered, sitting just above the user picture / password prompt
    // (which starts at roughly 84% of the screen height).
    const CGFloat bottomFromTop = sf.size.height * 0.79;
    return NSMakeRect(std::round(NSMidX(sf) - w / 2),
                      std::round(NSMaxY(sf) - bottomFromTop), w, h);
}

// ---- LockScreenHost ----------------------------------------------------------

LockScreenHost::LockScreenHost(QObject *parent)
    : QObject(parent)
    , m_preview(qEnvironmentVariableIntValue("YOURLYRICS_LOCKSCREEN_PREVIEW") != 0)
{
    m_locked = screenIsLocked();

    NSDistributedNotificationCenter *center = [NSDistributedNotificationCenter defaultCenter];
    QPointer<LockScreenHost> self(this);
    id lockObs = [center addObserverForName:@"com.apple.screenIsLocked" object:nil
                                      queue:NSOperationQueue.mainQueue
                                 usingBlock:^(NSNotification *) { if (self) self->setLocked(true); }];
    id unlockObs = [center addObserverForName:@"com.apple.screenIsUnlocked" object:nil
                                        queue:NSOperationQueue.mainQueue
                                   usingBlock:^(NSNotification *) { if (self) self->setLocked(false); }];
    m_observers = [@[ lockObs, unlockObs ] retain];
}

LockScreenHost::~LockScreenHost()
{
    NSArray *observers = static_cast<NSArray *>(m_observers);
    for (id obs in observers)
        [[NSDistributedNotificationCenter defaultCenter] removeObserver:obs];
    [observers release];
}

QSizeF LockScreenHost::screenSize() const
{
    NSScreen *screen = lockScreenDisplay();
    const NSRect sf = screen ? screen.frame : NSMakeRect(0, 0, 1440, 900);
    return QSizeF(sf.size.width, sf.size.height);
}

bool LockScreenHost::supported() const
{
    return SkyLight::get().ok();
}

void LockScreenHost::setLocked(bool locked)
{
    if (m_locked == locked)
        return;
    m_locked = locked;
    emit lockedChanged();
}

void LockScreenHost::attach(QWindow *window, qreal cornerRadius)
{
    if (!window || panels().contains(window))
        return;

    // Creating the platform window gives us its NSView; moving that view into a
    // window that is not Qt's own makes Qt treat it as an embedded view.
    NSView *qtView = reinterpret_cast<NSView *>(window->winId());
    if (!qtView)
        return;

    YLLockScreenPanel *panel = [[YLLockScreenPanel alloc]
        initWithContentRect:panelFrame(window, NO)
                  styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                    backing:NSBackingStoreBuffered
                      defer:NO];
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.releasedWhenClosed = NO;
    panel.hidesOnDeactivate = NO;
    panel.becomesKeyOnlyIfNeeded = YES;
    panel.floatingPanel = YES;
    panel.level = NSScreenSaverWindowLevel;
    panel.canHide = NO;
    panel.excludedFromWindowsMenu = YES;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces
        | NSWindowCollectionBehaviorStationary
        | NSWindowCollectionBehaviorIgnoresCycle
        | NSWindowCollectionBehaviorFullScreenAuxiliary;
    if ([panel respondsToSelector:@selector(setCanBecomeVisibleWithoutLogin:)])
        panel.canBecomeVisibleWithoutLogin = YES;
    panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];

    NSView *content = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, window->width(), window->height())];
    content.wantsLayer = YES;
    content.autoresizesSubviews = YES;
    panel.contentView = content;

    // Real backdrop blur of whatever sits behind the panel (the lock screen wallpaper).
    NSVisualEffectView *blur = [[YLGlassView alloc] initWithFrame:content.bounds];
    blur.material = NSVisualEffectMaterialHUDWindow;
    blur.blendingMode = NSVisualEffectBlendingModeBehindWindow;
    blur.state = NSVisualEffectStateActive;
    blur.maskImage = roundedMask(cornerRadius);
    blur.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:blur];

    [qtView removeFromSuperview];
    qtView.frame = content.bounds;
    qtView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [content addSubview:qtView positioned:NSWindowAbove relativeTo:blur];

    panel.blurView = blur;
    [blur release];
    [content release];

    panels().insert(window, panel);
    SkyLight::get().delegate(panel);
}

void LockScreenHost::attachStage(QWindow *window)
{
    if (!window || panels().contains(window))
        return;
    NSView *qtView = reinterpret_cast<NSView *>(window->winId());
    if (!qtView)
        return;

    YLLockScreenPanel *panel = [[YLLockScreenPanel alloc]
        initWithContentRect:panelFrame(window, YES)
                  styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                    backing:NSBackingStoreBuffered
                      defer:NO];
    panel.fullscreen = YES;
    panel.opaque = NO;
    panel.backgroundColor = NSColor.clearColor;
    panel.hasShadow = NO;
    panel.releasedWhenClosed = NO;
    panel.hidesOnDeactivate = NO;
    panel.becomesKeyOnlyIfNeeded = YES;
    // The lock screen draws its wallpaper, clock and login UI in one opaque
    // window, so nothing can go between them: the stage shares the card's
    // space above the lock screen, one level under the card.
    panel.level = NSScreenSaverWindowLevel - 1;
    panel.canHide = NO;
    panel.excludedFromWindowsMenu = YES;
    panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces
        | NSWindowCollectionBehaviorStationary
        | NSWindowCollectionBehaviorIgnoresCycle
        | NSWindowCollectionBehaviorFullScreenAuxiliary;
    if ([panel respondsToSelector:@selector(setCanBecomeVisibleWithoutLogin:)])
        panel.canBecomeVisibleWithoutLogin = YES;

    [qtView removeFromSuperview];
    qtView.frame = panel.contentView.bounds;
    qtView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [panel.contentView addSubview:qtView];
    panel.qtView = qtView;

    panels().insert(window, panel);
    SkyLight::get().delegate(panel);
}

void LockScreenHost::setShown(QWindow *window, bool shown)
{
    YLLockScreenPanel *panel = panels().value(window);
    if (!panel)
        return;
    if (shown) {
        [panel setFrame:panelFrame(window, panel.fullscreen) display:NO];
        [panel orderFrontRegardless];
        // Ordering out drops the window from its space, so place it again.
        SkyLight::get().delegate(panel);
    } else {
        [panel orderOut:nil];
    }
}

void LockScreenHost::reposition(QWindow *window)
{
    YLLockScreenPanel *panel = panels().value(window);
    if (panel)
        [panel setFrame:panelFrame(window, panel.fullscreen) display:YES];
}

void LockScreenHost::detach(QWindow *window)
{
    YLLockScreenPanel *panel = panels().take(window);
    if (!panel)
        return;
    [panel orderOut:nil];
    [panel.qtView removeFromSuperview];
    [panel close];
    [panel release];
}
