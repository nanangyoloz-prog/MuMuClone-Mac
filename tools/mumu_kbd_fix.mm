// Ensures EmulatorQtWindow keeps forwardShortcutsToDevice=1 when QtRawKeyboardInput
// is active so macOS Cmd (Qt::Key_Control) is never swallowed by ToolWindow::handleQtKeyEvent.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

typedef void *(*GetWinFn)(void);
typedef void (*SetForwardFn)(void *win, int enabled);

static GetWinFn s_get_win = nullptr;
static SetForwardFn s_set_forward = nullptr;
static void (*s_orig_flags_changed)(id, SEL, NSEvent *) = nullptr;
static void (*s_orig_key_down)(id, SEL, NSEvent *) = nullptr;

static void enforce_forward_shortcuts(void) {
    if (!s_get_win || !s_set_forward) {
        return;
    }
    void *win = s_get_win();
    if (win) {
        s_set_forward(win, 1);
    }
}

static void swizzled_flags_changed(id self, SEL _cmd, NSEvent *event) {
    enforce_forward_shortcuts();
    if (s_orig_flags_changed) {
        s_orig_flags_changed(self, _cmd, event);
    }
}

static void swizzled_key_down(id self, SEL _cmd, NSEvent *event) {
    enforce_forward_shortcuts();
    if (s_orig_key_down) {
        s_orig_key_down(self, _cmd, event);
    }
}

static void install_qnsview_hooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Class cls = NSClassFromString(@"QNSView");
        if (!cls) {
            return;
        }
        Method mFlags = class_getInstanceMethod(cls, @selector(flagsChanged:));
        if (mFlags) {
            s_orig_flags_changed = (void (*)(id, SEL, NSEvent *))method_setImplementation(
                mFlags, (IMP)swizzled_flags_changed
            );
        }
        Method mKeyDown = class_getInstanceMethod(cls, @selector(keyDown:));
        if (mKeyDown) {
            s_orig_key_down = (void (*)(id, SEL, NSEvent *))method_setImplementation(
                mKeyDown, (IMP)swizzled_key_down
            );
        }
    });
}

__attribute__((constructor))
static void mumu_kbd_fix_init(void) {
    const char *prog = getprogname();
    if (!prog || strcmp(prog, "qemu-system-aarch64") != 0) {
        return;
    }

    s_get_win = (GetWinFn)dlsym(RTLD_MAIN_ONLY, "_ZN16EmulatorQtWindow11getInstanceEv");
    s_set_forward = (SetForwardFn)dlsym(RTLD_MAIN_ONLY, "_ZN16EmulatorQtWindow27setForwardShortcutsToDeviceEi");
    if (!s_get_win || !s_set_forward) {
        return;
    }

    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserverForName:NSApplicationDidFinishLaunchingNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
                    install_qnsview_hooks();
                    enforce_forward_shortcuts();
                }];
    [nc addObserverForName:NSWindowDidBecomeKeyNotification
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
                    install_qnsview_hooks();
                    enforce_forward_shortcuts();
                }];
}
