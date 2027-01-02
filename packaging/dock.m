#import <AppKit/AppKit.h>

void leech_install_menu_command(void);
void *blood_mac_nswindow(uint64_t host);

void leech_set_dock_icon(void) {
    leech_install_menu_command();
    // The .app already has a multi-resolution icon. The standalone command has no resources.
    if ([NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleIconFile"]) return;

    static const unsigned char svg[] = {
        #embed "Leech.svg"
    };
    @autoreleasepool {
        NSData *data = [NSData dataWithBytes:svg length:sizeof(svg)];
        NSImage *icon = [[NSImage alloc] initWithData:data];
        if (icon) NSApp.applicationIconImage = icon;
    }
}

@interface LeechMenuTarget : NSObject
@property NSInteger choice;
@end

@implementation LeechMenuTarget
- (void)choose:(NSMenuItem *)item {
    self.choice = item.tag;
}
@end

// AppKit tracks the menu synchronously. Blood handles the result after dismissal.
uint32_t leech_context_menu(uint32_t kind, uint32_t canTrash) {
    @autoreleasepool {
        LeechMenuTarget *target = [LeechMenuTarget new];
        NSMenu *menu = [NSMenu new];
        menu.autoenablesItems = NO;
        NSArray *titles = @[@"Open", @"Reveal in Finder", @"Copy Path", @"Move to Trash…"];
        for (NSInteger tag = 1; tag <= 4; tag++) {
            if (tag == 1 && kind != 2) continue;
            if (tag < 4 && kind == 0) continue;
            if (tag == 4 && kind != 0) [menu addItem:NSMenuItem.separatorItem];
            NSMenuItem *item = [menu addItemWithTitle:titles[tag - 1] action:@selector(choose:) keyEquivalent:@""];
            item.target = target;
            item.tag = tag;
            item.enabled = tag != 4 || canTrash;
        }
        [menu popUpMenuPositioningItem:nil atLocation:NSEvent.mouseLocation inView:nil];
        return (uint32_t)target.choice;
    }
}

static NSInteger titleClicks;

// The view covers the title bar, so AppKit leaves its double-click to the app. Reports where each one starts and ends,
// in points from the top left. Only the scene knows whether a control is there, so leech_title_answer takes the reply.
bool leech_title_click(uint64_t host, float *at) {
    static id monitor;
    static NSPoint pressed, clicked;
    if (!monitor) monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp handler:^NSEvent *(NSEvent *event) {
        NSWindow *window = event.window;
        if (!window || window != (__bridge NSWindow *)blood_mac_nswindow(host)) return event;
        NSPoint place = [window convertPointToScreen:event.locationInWindow];
        bool down = event.type == NSEventTypeLeftMouseDown;
        // The first press and the second release decide. The count follows the user's own speed and drops a long
        // press. A pointer that moved on the screen was dragging the window. The window's own buttons lie above the view.
        if (event.clickCount == (down ? 1 : 2) && (down || hypot(place.x - pressed.x, place.y - pressed.y) < 4) &&
            [[window.contentView.superview hitTest:event.locationInWindow] isDescendantOf:window.contentView]) {
            clicked = NSMakePoint(event.locationInWindow.x, NSHeight(window.contentView.frame) - event.locationInWindow.y);
            titleClicks = event.clickCount;
        }
        if (down) pressed = place;
        return event;
    }];
    at[0] = clicked.x;
    at[1] = clicked.y;
    return titleClicks > 0;
}

// Both ends must be on the empty title bar. The first click may press a button that then goes away.
void leech_title_answer(uint64_t host, bool empty) {
    static bool first = true;
    bool both = titleClicks == 2 && first && empty;
    first = titleClicks == 2 || empty;
    titleClicks = 0;
    NSWindow *window = (__bridge NSWindow *)blood_mac_nswindow(host);
    if (!both || window.styleMask & NSWindowStyleMaskFullScreen) return;
    // Desktop & Dock settings hold the choice. AppKit has no public call for Fill, and zoom fills the screen too.
    NSString *action = [NSUserDefaults.standardUserDefaults stringForKey:@"AppleActionOnDoubleClick"];
    if ([action isEqual:@"Minimize"]) [window performMiniaturize:nil];
    // Blood draws the growing window only while it polls for events.
    else if (![action isEqual:@"None"]) [window performSelector:@selector(performZoom:) withObject:nil afterDelay:0];
}
