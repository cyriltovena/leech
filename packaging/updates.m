#import <AppKit/AppKit.h>

@interface LeechUpdates : NSObject <NSWindowDelegate>
@property NSPanel *panel;
@property NSTextField *heading, *detail;
@property NSScrollView *notes;
@property NSButton *releaseButton;
@property NSURL *releaseURL;
@property uint32_t command;
@property BOOL checking;
@end

static LeechUpdates *updates;

@implementation LeechUpdates
- (void)openRelease:(id)sender {
    if (self.releaseURL) [NSWorkspace.sharedWorkspace openURL:self.releaseURL];
}

- (void)windowWillClose:(NSNotification *)notification {
    if (self.checking) self.command = 2;
    self.checking = NO;
}

- (void)buildPanel {
    self.panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 450, 352)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:NO];
    self.panel.title = @"Leech Updates";
    self.panel.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.panel.releasedWhenClosed = NO;
    self.panel.delegate = self;
    NSView *view = self.panel.contentView;
    view.wantsLayer = YES;
    view.layer.backgroundColor = [NSColor colorWithSRGBRed:0.125 green:0.102 blue:0.114 alpha:1].CGColor;
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(16, 280, 56, 56);
    icon.autoresizingMask = NSViewMinYMargin;
    [view addSubview:icon];
    self.heading = [NSTextField labelWithString:@""];
    self.heading.frame = NSMakeRect(82, 298, 348, 25);
    self.heading.lineBreakMode = NSLineBreakByTruncatingTail;
    self.heading.autoresizingMask = NSViewMinYMargin;
    self.heading.font = [NSFont systemFontOfSize:19 weight:NSFontWeightSemibold];
    [view addSubview:self.heading];
    self.detail = [NSTextField wrappingLabelWithString:@""];
    self.detail.frame = NSMakeRect(22, 225, 406, 50);
    self.detail.selectable = YES;
    self.detail.autoresizingMask = NSViewMinYMargin;
    [view addSubview:self.detail];
    self.notes = [NSTextView scrollableTextView];
    self.notes.frame = NSMakeRect(22, 66, 406, 155);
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
    self.releaseButton = [NSButton buttonWithTitle:@"View Release on GitHub ↗" target:self action:@selector(openRelease:)];
    self.releaseButton.frame = NSMakeRect(13, 15, 214, 34);
    self.releaseButton.bezelColor = [NSColor colorWithSRGBRed:0.74 green:0.09 blue:0.22 alpha:1];
    [view addSubview:self.releaseButton];
    [self.panel center];
}

- (void)show:(NSString *)heading detail:(NSString *)detail notes:(NSString *)notes link:(NSURL *)link {
    self.heading.stringValue = heading;
    self.detail.stringValue = detail;
    self.releaseURL = link;
    self.releaseButton.hidden = !link;
    NSTextView *text = self.notes.documentView;
    text.string = notes ?: @"";
    [text scrollRangeToVisible:NSMakeRange(0, 0)];
    self.notes.hidden = !notes;
    NSRect frame = self.panel.frame;
    CGFloat height = [self.panel frameRectForContentRect:NSMakeRect(0, 0, 450, notes ? 352 : 190)].size.height;
    frame.origin.y += frame.size.height - height;
    frame.size.height = height;
    [self.panel setFrame:frame display:YES];
}

- (void)check:(id)sender {
    if (!self.panel) [self buildPanel];
    [self.panel makeKeyAndOrderFront:nil];
    if (self.checking) return;
    self.command = 1;
    self.checking = YES;
    [self show:@"Checking for updates…" detail:@"Contacting GitHub for the latest Leech release." notes:nil link:nil];
}
@end

void leech_install_updates(NSMenu *menu) {
    updates = [LeechUpdates new];
    NSMenuItem *item = [menu insertItemWithTitle:@"Check for Updates…" action:@selector(check:) keyEquivalent:@"" atIndex:0];
    item.target = updates;
}

// Consumed by the map on the same main thread. 1 starts a check, 2 cancels it.
uint32_t leech_update_command(void) {
    uint32_t command = updates.command;
    if (command) updates.command = 0;
    return command;
}

static NSString *utf8(const uint8_t *bytes, size_t length) {
    return [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
}

void leech_show_update(const uint8_t *heading, size_t hlen, const uint8_t *detail, size_t dlen,
                       const uint8_t *notes, size_t nlen, const uint8_t *url, size_t ulen) {
    @autoreleasepool {
        updates.checking = NO;
        [updates show:utf8(heading, hlen) detail:utf8(detail, dlen)
                notes:nlen ? utf8(notes, nlen) : nil
                 link:ulen ? [NSURL URLWithString:utf8(url, ulen)] : nil];
    }
}
