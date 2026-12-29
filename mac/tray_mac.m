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
static NSMenuItem *g_status_line_item = nil;
static _Atomic uint32_t g_tray_cmd = 0;
static int g_wake_pipe[2] = {-1, -1};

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

@interface SyncerTrayTarget : NSObject
@end

@implementation SyncerTrayTarget

- (void)onShowWindow:(id)sender {
    (void)sender;
    if (NSApp == nil) return;
    [NSApp activateIgnoringOtherApps:YES];
    for (NSWindow *win in [NSApp windows]) {
        if ([win canBecomeKeyWindow]) {
            if ([win isMiniaturized]) {
                [win deminiaturize:nil];
            }
            [win makeKeyAndOrderFront:nil];
        }
    }
}

- (void)onPullAll:(id)sender {
    (void)sender;
    syncer_tray_signal(1u);
}

- (void)onPushAll:(id)sender {
    (void)sender;
    syncer_tray_signal(2u);
}

- (void)onRefreshAll:(id)sender {
    (void)sender;
    syncer_tray_signal(3u);
}

- (void)onQuit:(id)sender {
    (void)sender;
    syncer_tray_signal(4u);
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
            btn.toolTip = @"Syncer — SSH Git Sync";
        }

        NSMenu *menu = [[NSMenu alloc] initWithTitle:@"Syncer"];

        g_status_line_item = [[NSMenuItem alloc] initWithTitle:@"Syncer · Ready"
                                                        action:nil
                                                 keyEquivalent:@""];
        [g_status_line_item setEnabled:NO];
        [menu addItem:g_status_line_item];

        NSMenuItem *show_item = [[NSMenuItem alloc] initWithTitle:@"Open Syncer"
                                                           action:@selector(onShowWindow:)
                                                    keyEquivalent:@""];
        show_item.target = g_tray_target;
        [menu addItem:show_item];

        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *pull_item = [[NSMenuItem alloc] initWithTitle:@"Pull All (Linux → Mac)"
                                                           action:@selector(onPullAll:)
                                                    keyEquivalent:@""];
        pull_item.target = g_tray_target;
        [menu addItem:pull_item];

        NSMenuItem *push_item = [[NSMenuItem alloc] initWithTitle:@"Push All (Mac → Linux)"
                                                           action:@selector(onPushAll:)
                                                    keyEquivalent:@""];
        push_item.target = g_tray_target;
        [menu addItem:push_item];

        NSMenuItem *refresh_item = [[NSMenuItem alloc] initWithTitle:@"Refresh Status"
                                                              action:@selector(onRefreshAll:)
                                                       keyEquivalent:@""];
        refresh_item.target = g_tray_target;
        [menu addItem:refresh_item];

        [menu addItem:[NSMenuItem separatorItem]];

        NSMenuItem *quit_item = [[NSMenuItem alloc] initWithTitle:@"Quit Syncer"
                                                           action:@selector(onQuit:)
                                                    keyEquivalent:@"q"];
        quit_item.target = g_tray_target;
        [menu addItem:quit_item];

        g_status_item.menu = menu;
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
    return atomic_exchange_explicit(&g_tray_cmd, 0u, memory_order_acq_rel);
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
    void (^remove_block)(void) = ^{
        if (g_status_item != nil) {
            [[NSStatusBar systemStatusBar] removeStatusItem:g_status_item];
            g_status_item = nil;
        }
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
