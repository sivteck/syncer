#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <fcntl.h>
#include <stdatomic.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
#include <unistd.h>

#if !__has_feature(objc_arc)
#error "mac/tray_mac.m must be compiled with -fobjc-arc"
#endif

static NSStatusItem *g_status_item = nil;
static NSMenu *g_context_menu = nil;
static NSMenuItem *g_status_line_item = nil;
static id g_global_click_monitor = nil;
static id g_local_click_monitor = nil;
static _Atomic uint32_t g_tray_cmd = 0;
static _Atomic bool g_panel_open = false;
static float g_anchor_x = 0.0f;
static float g_anchor_y = 0.0f;
static int g_wake_pipe[2] = {-1, -1};

enum {
    TRAY_CMD_NONE = 0u,
    TRAY_CMD_TOGGLE_PANEL = 1u,
    TRAY_CMD_DISMISS_PANEL = 2u,
    TRAY_CMD_SHOW_MAIN = 3u,
    TRAY_CMD_QUIT = 4u,
};

static void syncer_tray_signal(uint32_t cmd) {
    atomic_store_explicit(&g_tray_cmd, cmd, memory_order_release);
    if (g_wake_pipe[1] >= 0) {
        uint8_t b = 1;
        ssize_t _ignored = write(g_wake_pipe[1], &b, 1);
        (void)_ignored;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (NSApp != nil) {
            NSEvent *ev = [NSEvent otherEventWithType:NSEventTypeApplicationDefined
                                             location:NSZeroPoint
                                        modifierFlags:0
                                            timestamp:0
                                         windowNumber:0
                                              context:nil
                                              subtype:0
                                                data1:0
                                                data2:0];
            [NSApp postEvent:ev atStart:NO];
        }
    });
}

static void syncer_remove_click_monitors_main(void) {
    if (g_global_click_monitor != nil) {
        [NSEvent removeMonitor:g_global_click_monitor];
        g_global_click_monitor = nil;
    }
    if (g_local_click_monitor != nil) {
        [NSEvent removeMonitor:g_local_click_monitor];
        g_local_click_monitor = nil;
    }
}

static BOOL syncer_point_inside_tray_or_panel(NSPoint screenPt) {
    if (g_status_item != nil && g_status_item.button != nil && g_status_item.button.window != nil) {
        NSRect btnFrame = g_status_item.button.window.frame;
        if (NSPointInRect(screenPt, btnFrame)) {
            return YES;
        }
    }
    if (NSApp != nil) {
        for (NSWindow *win in [NSApp windows]) {
            if (win.isVisible && win.level >= NSStatusWindowLevel && NSPointInRect(screenPt, win.frame)) {
                return YES;
            }
        }
    }
    return NO;
}

static void syncer_install_click_monitors_main(void) {
    syncer_remove_click_monitors_main();
    NSEventMask mask = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown;
    g_global_click_monitor = [NSEvent addGlobalMonitorForEventsMatchingMask:mask handler:^(NSEvent * _Nonnull ev) {
        (void)ev;
        if (atomic_load_explicit(&g_panel_open, memory_order_acquire)) {
            if (!syncer_point_inside_tray_or_panel([NSEvent mouseLocation])) {
                syncer_tray_signal(TRAY_CMD_DISMISS_PANEL);
            }
        }
    }];
    g_local_click_monitor = [NSEvent addLocalMonitorForEventsMatchingMask:mask handler:^NSEvent * _Nullable(NSEvent * _Nonnull ev) {
        if (atomic_load_explicit(&g_panel_open, memory_order_acquire)) {
            if (!syncer_point_inside_tray_or_panel([NSEvent mouseLocation])) {
                syncer_tray_signal(TRAY_CMD_DISMISS_PANEL);
            }
        }
        return ev;
    }];
}

@interface SyncerTrayTarget : NSObject
@end

@implementation SyncerTrayTarget

- (void)onStatusButtonClick:(id)sender {
    (void)sender;
    NSEvent *ev = NSApp != nil ? [NSApp currentEvent] : nil;
    BOOL is_right = (ev != nil && (ev.type == NSEventTypeRightMouseUp ||
                                   ev.type == NSEventTypeRightMouseDown ||
                                   (ev.modifierFlags & NSEventModifierFlagControl) != 0));
    if (is_right && g_context_menu != nil && g_status_item != nil && g_status_item.button != nil) {
        if (atomic_load_explicit(&g_panel_open, memory_order_acquire)) {
            syncer_tray_signal(TRAY_CMD_DISMISS_PANEL);
        }
        [NSMenu popUpContextMenu:g_context_menu withEvent:ev forView:g_status_item.button];
        return;
    }
    syncer_tray_signal(TRAY_CMD_TOGGLE_PANEL);
}

- (void)onShowWindow:(id)sender {
    (void)sender;
    syncer_tray_signal(TRAY_CMD_SHOW_MAIN);
}

- (void)onQuit:(id)sender {
    (void)sender;
    syncer_tray_signal(TRAY_CMD_QUIT);
}

@end

static SyncerTrayTarget *g_tray_target = nil;

int32_t syncer_tray_install(void) {
    if (g_wake_pipe[0] < 0) {
        if (pipe(g_wake_pipe) != 0) {
            g_wake_pipe[0] = -1;
            g_wake_pipe[1] = -1;
            return -1;
        }
        int f0 = fcntl(g_wake_pipe[0], F_GETFL, 0);
        if (f0 >= 0) fcntl(g_wake_pipe[0], F_SETFL, f0 | O_NONBLOCK);
        int f1 = fcntl(g_wake_pipe[1], F_GETFL, 0);
        if (f1 >= 0) fcntl(g_wake_pipe[1], F_SETFL, f1 | O_NONBLOCK);
        fcntl(g_wake_pipe[0], F_SETFD, FD_CLOEXEC);
        fcntl(g_wake_pipe[1], F_SETFD, FD_CLOEXEC);
    }

    void (^install_block)(void) = ^{
        if (g_status_item != nil || NSApp == nil) return;
        g_tray_target = [[SyncerTrayTarget alloc] init];
        g_status_item = [[NSStatusBar systemStatusBar] statusItemWithLength:NSSquareStatusItemLength];

        NSStatusBarButton *btn = g_status_item.button;
        if (btn != nil) {
            NSImage *img = [NSImage imageWithSystemSymbolName:@"arrow.triangle.2.circlepath"
                                     accessibilityDescription:@"Syncer"];
            if (img != nil) {
                NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:14.0
                                                                                                  weight:NSFontWeightMedium];
                NSImage *styled = [img imageWithSymbolConfiguration:cfg];
                if (styled != nil) img = styled;
                [img setTemplate:YES];
                btn.image = img;
            } else {
                btn.title = @"⇄";
            }
            btn.toolTip = @"Syncer — SSH Git & Folder Sync";
            btn.target = g_tray_target;
            btn.action = @selector(onStatusButtonClick:);
            [btn sendActionOn:(NSEventMaskLeftMouseDown | NSEventMaskRightMouseUp)];
        }

        // Right-click fallback menu (left-click toggles the interactive Syncer popover).
        g_context_menu = [[NSMenu alloc] initWithTitle:@"Syncer"];
        g_status_line_item = [[NSMenuItem alloc] initWithTitle:@"Syncer · Ready"
                                                        action:nil
                                                 keyEquivalent:@""];
        [g_status_line_item setEnabled:NO];
        [g_context_menu addItem:g_status_line_item];

        NSMenuItem *show_item = [[NSMenuItem alloc] initWithTitle:@"Open Syncer"
                                                           action:@selector(onShowWindow:)
                                                    keyEquivalent:@""];
        show_item.target = g_tray_target;
        [g_context_menu addItem:show_item];

        [g_context_menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *quit_item = [[NSMenuItem alloc] initWithTitle:@"Quit Syncer"
                                                           action:@selector(onQuit:)
                                                    keyEquivalent:@"q"];
        quit_item.target = g_tray_target;
        [g_context_menu addItem:quit_item];
    };

    if ([NSThread isMainThread]) {
        install_block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), install_block);
    }

    return (int32_t)g_wake_pipe[0];
}

uint32_t syncer_tray_poll_cmd(void) {
    if (g_wake_pipe[0] >= 0) {
        uint8_t buf[32];
        while (read(g_wake_pipe[0], buf, sizeof(buf)) > 0) {}
    }
    return atomic_exchange_explicit(&g_tray_cmd, TRAY_CMD_NONE, memory_order_acq_rel);
}

int32_t syncer_tray_compute_anchor(float panel_w, float panel_h) {
    __block int32_t ok = 0;
    void (^calc_block)(void) = ^{
        if (g_status_item == nil || g_status_item.button == nil || g_status_item.button.window == nil) {
            return;
        }
        NSWindow *btnWin = g_status_item.button.window;
        NSRect btnFrame = btnWin.frame;
        NSScreen *scr = btnWin.screen != nil ? btnWin.screen : [NSScreen mainScreen];
        if (scr == nil) return;

        NSRect vis = scr.visibleFrame;
        NSRect full = scr.frame;

        // Center panel horizontally under the menu bar icon, clamped to screen visible bounds.
        CGFloat x = NSMidX(btnFrame) - (CGFloat)panel_w * 0.5;
        CGFloat min_x = vis.origin.x + 2.0;
        CGFloat max_x = NSMaxX(vis) - (CGFloat)panel_w - 2.0;
        if (max_x < min_x) max_x = min_x;
        if (x < min_x) x = min_x;
        if (x > max_x) x = max_x;

        // Place directly beneath the menu bar (accounting for 12pt transparent shadow margin).
        CGFloat top_edge = NSMinY(btnFrame);
        if (top_edge <= vis.origin.y || top_edge > NSMaxY(full)) {
            top_edge = NSMaxY(vis);
        }
        CGFloat y = top_edge - (CGFloat)panel_h + 6.0;
        CGFloat min_y = vis.origin.y + 4.0;
        CGFloat max_y = NSMaxY(full) - (CGFloat)panel_h - 4.0;
        if (max_y < min_y) max_y = min_y;
        if (y < min_y) y = min_y;
        if (y > max_y) y = max_y;

        g_anchor_x = (float)x;
        g_anchor_y = (float)y;
        ok = 1;
    };

    if ([NSThread isMainThread]) {
        calc_block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), calc_block);
    }
    return ok;
}

float syncer_tray_anchor_x(void) {
    return g_anchor_x;
}

float syncer_tray_anchor_y(void) {
    return g_anchor_y;
}

void syncer_tray_set_panel_open(int32_t open) {
    bool is_open = (open != 0);
    atomic_store_explicit(&g_panel_open, is_open, memory_order_release);
    void (^update_block)(void) = ^{
        if (is_open) {
            syncer_install_click_monitors_main();
        } else {
            syncer_remove_click_monitors_main();
        }
        if (g_status_item != nil && g_status_item.button != nil) {
            [g_status_item.button highlight:is_open ? YES : NO];
        }
    };
    if ([NSThread isMainThread]) {
        update_block();
    } else {
        dispatch_async(dispatch_get_main_queue(), update_block);
    }
}

void syncer_tray_set_background_mode(int32_t bg) {
    bool hide_dock = (bg != 0);
    void (^policy_block)(void) = ^{
        if (NSApp == nil) return;
        NSApplicationActivationPolicy want = hide_dock
            ? NSApplicationActivationPolicyAccessory
            : NSApplicationActivationPolicyRegular;
        if ([NSApp activationPolicy] != want) {
            [NSApp setActivationPolicy:want];
        }
    };
    if ([NSThread isMainThread]) {
        policy_block();
    } else {
        dispatch_async(dispatch_get_main_queue(), policy_block);
    }
}

void syncer_tray_activate_app(void) {
    void (^act_block)(void) = ^{
        if (NSApp == nil) return;
        if ([NSApp activationPolicy] != NSApplicationActivationPolicyRegular) {
            [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
        }
        [NSApp activateIgnoringOtherApps:YES];
        for (NSWindow *win in [NSApp windows]) {
            if (win.level == NSNormalWindowLevel && [win canBecomeKeyWindow]) {
                if ([win isMiniaturized]) {
                    [win deminiaturize:nil];
                }
                [win makeKeyAndOrderFront:nil];
            }
        }
    };
    if ([NSThread isMainThread]) {
        act_block();
    } else {
        dispatch_async(dispatch_get_main_queue(), act_block);
    }
}

void syncer_tray_set_status(const uint8_t *ptr, uint64_t len) {
    if (ptr == NULL || len == 0) return;
    NSString *text = [[NSString alloc] initWithBytes:ptr
                                              length:(NSUInteger)(len > 256 ? 256 : len)
                                            encoding:NSUTF8StringEncoding];
    if (text == nil) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (g_status_line_item != nil) {
            g_status_line_item.title = text;
        }
        if (g_status_item != nil && g_status_item.button != nil) {
            g_status_item.button.toolTip = [NSString stringWithFormat:@"Syncer — %@", text];
        }
    });
}

void syncer_tray_remove(void) {
    atomic_store_explicit(&g_panel_open, false, memory_order_release);
    void (^remove_block)(void) = ^{
        syncer_remove_click_monitors_main();
        if (g_status_item != nil) {
            [[NSStatusBar systemStatusBar] removeStatusItem:g_status_item];
            g_status_item = nil;
        }
        g_context_menu = nil;
        g_status_line_item = nil;
        g_tray_target = nil;
    };
    if ([NSThread isMainThread]) {
        remove_block();
    } else {
        dispatch_sync(dispatch_get_main_queue(), remove_block);
    }
    if (g_wake_pipe[0] >= 0) {
        close(g_wake_pipe[0]);
        g_wake_pipe[0] = -1;
    }
    if (g_wake_pipe[1] >= 0) {
        close(g_wake_pipe[1]);
        g_wake_pipe[1] = -1;
    }
}
