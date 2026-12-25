#import <AppKit/AppKit.h>

// Commands are consumed by the map loop after it processes pending work.
enum { Check = 1, Cancel, Install, Restart, PreferenceChanged };

@interface LeechUpdates : NSObject <NSWindowDelegate>
@property uint32_t command;
@property NSMenuItem *menuItem;
@property NSUserDefaults *preferences;
@property NSString *preferenceKey;
@property BOOL optedIn;
@property NSButton *primary, *automatic;
@property NSPanel *panel;
@property NSTextField *heading, *detail;
@property NSScrollView *notes;
@property NSButton *releaseButton;
@property NSURL *releaseURL;
@end

static LeechUpdates *updates;

@implementation LeechUpdates
- (void)openRelease:(id)sender {
    if (self.releaseURL) [NSWorkspace.sharedWorkspace openURL:self.releaseURL];
}

- (void)windowWillClose:(NSNotification *)notification {
    self.command = Cancel;
}

- (void)performUpdate:(NSButton *)button {
    self.command = (uint32_t)button.tag;
    button.enabled = NO;
}

- (void)toggleAutomatic:(NSButton *)button {
    self.optedIn = button.state == NSControlStateValueOn;
    [self.preferences setBool:self.optedIn forKey:self.preferenceKey];
    self.command = PreferenceChanged;
}

- (void)buildPanel {
    self.panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 450, 392)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    self.panel.title = @"Leech Updates";
    self.panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.panel.releasedWhenClosed = NO;
    self.panel.delegate = self;
    NSView *view = self.panel.contentView;
    view.wantsLayer = YES;
    view.layer.backgroundColor = [NSColor colorWithSRGBRed:0.125 green:0.102 blue:0.114 alpha:1].CGColor;
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(16, 320, 56, 56);
    icon.autoresizingMask = NSViewMinYMargin;
    [view addSubview:icon];
    self.heading = [NSTextField labelWithString:@""];
    self.heading.frame = NSMakeRect(82, 338, 348, 25);
    self.heading.lineBreakMode = NSLineBreakByTruncatingTail;
    self.heading.autoresizingMask = NSViewMinYMargin;
    self.heading.font = [NSFont systemFontOfSize:19 weight:NSFontWeightSemibold];
    [view addSubview:self.heading];
    self.detail = [NSTextField wrappingLabelWithString:@""];
    self.detail.frame = NSMakeRect(22, 265, 406, 50);
    self.detail.selectable = YES;
    self.detail.autoresizingMask = NSViewMinYMargin;
    [view addSubview:self.detail];
    self.notes = [NSTextView scrollableTextView];
    self.notes.frame = NSMakeRect(22, 106, 406, 155);
    self.notes.borderType = NSBezelBorder;
    NSTextView *text = self.notes.documentView;
    text.editable = NO;
    text.backgroundColor = [NSColor colorWithSRGBRed:0.085 green:0.065 blue:0.075 alpha:1];
    text.textColor = NSColor.labelColor;
    [text setAccessibilityLabel:@"Release notes"];
    text.richText = NO;
    text.font = [NSFont systemFontOfSize:13];
    text.textContainerInset = NSMakeSize(8, 8);
    [view addSubview:self.notes];
    NSButton *done = [NSButton buttonWithTitle:@"Close" target:self.panel action:@selector(performClose:)];
    done.frame = NSMakeRect(343, 15, 92, 34);
    done.keyEquivalent = @"\e";
    [view addSubview:done];
    self.releaseButton = [NSButton buttonWithTitle:@"View on GitHub ↗" target:self action:@selector(openRelease:)];
    self.releaseButton.frame = NSMakeRect(13, 15, 165, 34);
    [view addSubview:self.releaseButton];
    self.primary = [NSButton buttonWithTitle:@"" target:self action:@selector(performUpdate:)];
    self.primary.frame = NSMakeRect(188, 15, 148, 34);
    self.primary.bezelColor = [NSColor colorWithSRGBRed:0.74 green:0.09 blue:0.22 alpha:1];
    [view addSubview:self.primary];
    self.automatic = [NSButton checkboxWithTitle:@"Automatically install updates when Leech is idle"
        target:self action:@selector(toggleAutomatic:)];
    self.automatic.frame = NSMakeRect(20, 61, 410, 28);
    self.automatic.toolTip = @"Check at launch and daily while the map is open. You choose when to restart.";
    self.automatic.state = self.optedIn ? NSControlStateValueOn : NSControlStateValueOff;
    [view addSubview:self.automatic];
    [self.panel center];
}

- (void)show:(NSString *)heading detail:(NSString *)detail notes:(NSString *)notes link:(NSURL *)link
      action:(uint32_t)command canOptIn:(BOOL)canOptIn {
    self.menuItem.title = command == Restart ? @"Update Ready…" : @"Check for Updates…";
    if (!self.panel) return;
    self.automatic.hidden = !canOptIn && !self.optedIn;
    self.primary.tag = command;
    self.primary.hidden = command != Install && command != Restart;
    self.primary.enabled = !self.primary.hidden;
    self.primary.title = command == Restart ? @"Restart Leech" : @"Install Update";
    self.heading.stringValue = heading;
    self.detail.stringValue = detail;
    self.releaseURL = link;
    self.releaseButton.hidden = !link;
    NSTextView *text = self.notes.documentView;
    if (![text.string isEqualToString:notes ?: @""]) {
        text.string = notes ?: @"";
        [text scrollRangeToVisible:NSMakeRange(0, 0)];
    }
    self.notes.hidden = !notes;
    NSRect frame = self.panel.frame;
    CGFloat height = [self.panel frameRectForContentRect:NSMakeRect(0, 0, 450, notes ? 392 : 230)].size.height;
    frame.origin.y += frame.size.height - height;
    frame.size.height = height;
    [self.panel setFrame:frame display:YES];
}

- (void)check:(id)sender {
    if (!self.panel) [self buildPanel];
    self.command = Check;
    self.primary.enabled = NO;
    [self.panel makeKeyAndOrderFront:nil];
}
@end

void leech_install_updates(NSMenu *menu) {
    updates = [LeechUpdates new];
    updates.preferences = [[NSUserDefaults alloc] initWithSuiteName:@"com.github.cyriltovena.leech.updates"];
    updates.preferenceKey = [NSBundle.mainBundle.bundlePath.pathExtension isEqual:@"app"] ? @"AutomaticApp" : @"AutomaticBinary";
    updates.optedIn = [updates.preferences boolForKey:updates.preferenceKey];
    updates.menuItem = [menu insertItemWithTitle:@"Check for Updates…" action:@selector(check:) keyEquivalent:@"" atIndex:0];
    updates.menuItem.target = updates;
}

uint32_t leech_update_command(void) {
    uint32_t command = updates.command;
    updates.command = 0;
    return command;
}

bool leech_auto_updates(void) {
    return updates.optedIn;
}

static NSString *utf8(const uint8_t *bytes, size_t length) {
    return [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
}

void leech_show_update(const uint8_t *heading, size_t hlen, const uint8_t *detail, size_t dlen,
                       const uint8_t *notes, size_t nlen, const uint8_t *url, size_t ulen,
                       uint32_t command, bool canOptIn) {
    @autoreleasepool {
        [updates show:utf8(heading, hlen) detail:utf8(detail, dlen)
                notes:nlen ? utf8(notes, nlen) : nil
                 link:ulen ? [NSURL URLWithString:utf8(url, ulen)] : nil action:command canOptIn:canOptIn];
    }
}
