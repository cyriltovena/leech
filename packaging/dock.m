#import <AppKit/AppKit.h>

void leech_install_menu_command(void);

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
