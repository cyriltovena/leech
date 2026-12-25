#import <AppKit/AppKit.h>

static NSString *const endpoint = @"https://api.github.com/repos/cyriltovena/leech/releases/latest";
static NSString *const releases = @"https://github.com/cyriltovena/leech/releases/latest";

// A symlink in bin is normal. Require the resolved keg and our tap's receipt.
static BOOL homebrewInstall(NSURL *executable) {
    NSURL *binary = executable.URLByResolvingSymlinksInPath;
    NSURL *keg = binary.URLByDeletingLastPathComponent.URLByDeletingLastPathComponent;
    if (![binary.path hasSuffix:@"/bin/leech"] ||
        ![keg.URLByDeletingLastPathComponent.path hasSuffix:@"/Cellar/leech"]) return NO;
    NSData *data = [NSData dataWithContentsOfURL:[keg URLByAppendingPathComponent:@"INSTALL_RECEIPT.json"]];
    id receipt = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    id source = [receipt isKindOfClass:NSDictionary.class] ? receipt[@"source"] : nil;
    return [source isKindOfClass:NSDictionary.class] && [source[@"tap"] isEqual:@"cyriltovena/tap"];
}

@interface LeechUpdates : NSObject <NSURLSessionDataDelegate, NSWindowDelegate>
@property NSPanel *panel;
@property NSTextField *heading, *detail;
@property NSScrollView *notes;
@property NSButton *releaseButton;
@property NSURLSessionDataTask *request;
@property NSMutableData *response;
@property BOOL ready, brew;
@end

static LeechUpdates *updates;

@implementation LeechUpdates
- (void)openRelease:(id)sender {
    // The response and changelog never control navigation or launch commands.
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:releases]];
}

- (void)windowWillClose:(NSNotification *)notification {
    [self.request cancel];
    self.request = nil;
    self.response = nil;
    self.ready = NO;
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

- (void)show:(NSString *)heading detail:(NSString *)detail notes:(NSString *)notes link:(BOOL)link {
    self.heading.stringValue = heading;
    self.detail.stringValue = detail;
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
    if (self.request || self.ready) return;
    [self show:@"Checking for updates…" detail:@"Contacting GitHub for the latest Leech release." notes:nil link:NO];
    NSURLSessionConfiguration *config = NSURLSessionConfiguration.ephemeralSessionConfiguration;
    config.timeoutIntervalForResource = 20;
    config.HTTPShouldSetCookies = NO;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:config delegate:self delegateQueue:NSOperationQueue.mainQueue];
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:endpoint]];
    [request setValue:@"Leech" forHTTPHeaderField:@"User-Agent"];
    [request setValue:@"application/vnd.github+json" forHTTPHeaderField:@"Accept"];
    self.request = [session dataTaskWithRequest:request];
    self.response = [NSMutableData data];
    [self.request resume];
    [session finishTasksAndInvalidate];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    completion(nil);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (task != self.request) return;
    if (self.response.length + data.length > 1024 * 1024) { [task cancel]; return; }
    [self.response appendData:data];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (task != self.request) return;
    self.request = nil;
    NSHTTPURLResponse *http = (NSHTTPURLResponse *)task.response;
    if (error || http.statusCode != 200 || !self.response.length) {
        self.response = nil;
        [self show:@"Couldn’t check for updates" detail:@"Try again later or check the release on GitHub." notes:nil link:YES];
        return;
    }
    self.brew = homebrewInstall(NSBundle.mainBundle.executableURL);
    self.ready = YES;
}
@end

void leech_install_updates(NSMenu *menu) {
    updates = [LeechUpdates new];
    NSMenuItem *item = [menu insertItemWithTitle:@"Check for Updates…" action:@selector(check:) keyEquivalent:@"" atIndex:0];
    item.target = updates;
}

// URLSession delivers results on the main queue. Consume once in the map loop,
// where the current scan and cleanup state is available without a second copy.
uint64_t leech_update_size(void) {
    return updates.ready ? updates.response.length : 0;
}

uint32_t leech_read_update(uint8_t *bytes, size_t count) {
    [updates.response getBytes:bytes length:count];
    updates.response = nil;
    updates.ready = NO;
    return updates.brew;
}

static NSString *utf8(const uint8_t *bytes, size_t length) {
    return [[NSString alloc] initWithBytes:bytes length:length encoding:NSUTF8StringEncoding];
}

void leech_show_update(const uint8_t *installed, size_t ilen, const uint8_t *version, size_t vlen,
                       const uint8_t *notes, size_t nlen, uint32_t wait) {
    @autoreleasepool {
        NSString *current = utf8(installed, ilen);
        NSString *next = utf8(version, vlen);
        if (!next.length) {
            [updates show:@"Couldn’t read this release" detail:@"The release data is invalid. Check GitHub for details." notes:nil link:YES];
        } else if ([current isEqual:next]) {
            [updates show:@"Leech is up to date" detail:[NSString stringWithFormat:@"You have Leech %@.", current] notes:nil link:NO];
        } else {
            NSString *hint = wait ? @"Wait for the scan or cleanup to finish before you update." :
                updates.brew ? @"For Homebrew, check the formula first.\nbrew upgrade cyriltovena/tap/leech" :
                @"Review the release on GitHub to update manually.";
            [updates show:[NSString stringWithFormat:@"Leech %@ is available", next]
                detail:[NSString stringWithFormat:@"You have Leech %@. %@", current, hint]
                notes:nlen ? utf8(notes, nlen) : @"No release notes." link:YES];
        }
    }
}
