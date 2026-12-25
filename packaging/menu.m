#import <AppKit/AppKit.h>
#import <ServiceManagement/ServiceManagement.h>
#include <sys/file.h>
#include <sys/mount.h>
#include <unistd.h>

// Keep the resident process independent of the window, scan tree and Metal host.
static NSString *const agent = @"com.github.cyriltovena.leech.menu.plist";
static NSString *home(void) {
    return NSProcessInfo.processInfo.environment[@"HOME"];
}

static NSString *cache(void) {
    return [home() stringByAppendingPathComponent:@"Library/Application Support/com.github.cyriltovena.leech"];
}

static NSString *summaryPath(void) {
    return [cache() stringByAppendingPathComponent:@"this-mac.plist"];
}

static NSNumber *capacity(uint64_t *total) {
    struct statfs fs;
    if (statfs("/", &fs) || !fs.f_blocks || !fs.f_bsize) return nil;
    *total = fs.f_blocks * fs.f_bsize;
    return @(fs.f_bavail * fs.f_bsize);
}

// Hold the last completed This Mac scan until the user opts in. No filenames on disk.
static NSDictionary *lastScan;

uint32_t leech_save_summary(uint64_t cleanup, uint64_t trash, uint32_t partial) {
    @autoreleasepool {
        uint64_t total;
        NSNumber *available = capacity(&total);
        if (!available) return 1;
        lastScan = @{@"date": NSDate.date, @"free": available, @"cleanup": @(cleanup),
                     @"trash": @(trash), @"partial": @(partial)};
        if (![NSFileManager.defaultManager fileExistsAtPath:cache()]) return 0;
        return [lastScan writeToFile:summaryPath() atomically:YES] ? 0 : 1;
    }
}

void leech_clear_summary(void) {
    @autoreleasepool {
        lastScan = nil;
        if (home().isAbsolutePath && ![home() isEqual:@"/"]) unlink(summaryPath().fileSystemRepresentation);
    }
}

static NSTask *task(NSString *argument) {
    NSTask *t = [NSTask new];
    t.executableURL = NSBundle.mainBundle.executableURL;
    t.arguments = @[argument];
    t.standardInput = NSFileHandle.fileHandleWithNullDevice;
    return t;
}

static BOOL prepareCache(void) {
    return home().isAbsolutePath && ![home() isEqual:@"/"] &&
        [NSFileManager.defaultManager createDirectoryAtPath:cache() withIntermediateDirectories:YES
                                                attributes:@{NSFilePosixPermissions:@0700} error:nil];
}

@interface LeechStart : NSObject
@end

@implementation LeechStart
+ (void)start:(id)sender {
    if (!prepareCache()) { NSBeep(); return; }
    NSDictionary *old = [NSDictionary dictionaryWithContentsOfFile:summaryPath()];
    if (lastScan && (![old[@"date"] isKindOfClass:NSDate.class] || [lastScan[@"date"] compare:old[@"date"]] == NSOrderedDescending))
        [lastScan writeToFile:summaryPath() atomically:YES];
    NSError *error = nil;
    if (![task(@"--menu-bar") launchAndReturnError:&error]) [NSApp presentError:error];
}
@end

void leech_install_updates(NSMenu *menu);

void leech_install_menu_command(void) {
    NSMenu *menu = NSApp.mainMenu.itemArray.firstObject.submenu;
    NSMenuItem *item = [menu insertItemWithTitle:@"Show Leech in Menu Bar" action:@selector(start:)
                                 keyEquivalent:@"" atIndex:0];
    item.target = LeechStart.class;
    [menu insertItem:NSMenuItem.separatorItem atIndex:1];
    leech_install_updates(menu);
}

static NSString *sizeText(uint64_t bytes) {
    if (bytes >= 1000000000000ULL) return [NSString stringWithFormat:@"%.2f TB", bytes / 1e12];
    if (bytes >= 10000000000ULL) return [NSString stringWithFormat:@"%.0f GB", bytes / 1e9];
    if (bytes >= 1000000000ULL) return [NSString stringWithFormat:@"%.1f GB", bytes / 1e9];
    if (!bytes) return @"0 B";
    if (bytes < 1000000) return @"<1 MB";
    return [NSString stringWithFormat:@"%.0f MB", bytes / 1e6];
}

static NSString *scanAge(NSDate *date) {
    NSInteger seconds = MAX(0, -date.timeIntervalSinceNow);
    if (seconds < 60) return @"just now";
    if (seconds < 3600) return [NSString stringWithFormat:@"%ld min ago", seconds / 60];
    if (seconds < 86400) return [NSString stringWithFormat:@"%ld h ago", seconds / 3600];
    return [NSString stringWithFormat:@"%ld d ago", seconds / 86400];
}

static NSColor *rgb(int c) {
    return [NSColor colorWithSRGBRed:(c >> 16) / 255.0 green:((c >> 8) & 255) / 255.0
                                blue:(c & 255) / 255.0 alpha:1];
}

static void fillLiquid(NSRect rect, NSColor *bottom, NSColor *top) {
    NSGradient *gradient = [[NSGradient alloc] initWithStartingColor:bottom endingColor:top];
    [gradient drawInRect:rect angle:90];
    CGFloat w = NSWidth(rect), h = NSHeight(rect);
    NSBezierPath *shine = [NSBezierPath bezierPath];
    [shine moveToPoint:NSMakePoint(0, 0.48 * h)];
    [shine curveToPoint:NSMakePoint(w, 0.56 * h)
          controlPoint1:NSMakePoint(0.35 * w, 0.9 * h) controlPoint2:NSMakePoint(0.65 * w, 0.26 * h)];
    [shine lineToPoint:NSMakePoint(w, h)];
    [shine lineToPoint:NSMakePoint(0, h)];
    [[NSColor.whiteColor colorWithAlphaComponent:0.16] setFill];
    [shine fill];
}

static NSImage *menuDrop(void) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(16, 18) flipped:NO drawingHandler:^BOOL(NSRect rect) {
        NSBezierPath *drop = [NSBezierPath bezierPath];
        [drop moveToPoint:NSMakePoint(8, 17.5)];
        [drop curveToPoint:NSMakePoint(14.5, 6.5) controlPoint1:NSMakePoint(9, 15.5) controlPoint2:NSMakePoint(14.5, 10)];
        [drop curveToPoint:NSMakePoint(8, 0.5) controlPoint1:NSMakePoint(14.5, 3) controlPoint2:NSMakePoint(11.5, 0.5)];
        [drop curveToPoint:NSMakePoint(1.5, 6.5) controlPoint1:NSMakePoint(4.5, 0.5) controlPoint2:NSMakePoint(1.5, 3)];
        [drop curveToPoint:NSMakePoint(8, 17.5) controlPoint1:NSMakePoint(1.5, 10) controlPoint2:NSMakePoint(7, 15.5)];
        [drop closePath];
        [drop addClip];
        fillLiquid(rect, rgb(0x940326), rgb(0xff263d));
        [[NSColor.whiteColor colorWithAlphaComponent:0.65] setStroke];
        NSBezierPath *glint = [NSBezierPath bezierPath];
        [glint moveToPoint:NSMakePoint(4, 8)];
        [glint curveToPoint:NSMakePoint(5.5, 3.5) controlPoint1:NSMakePoint(3.5, 6) controlPoint2:NSMakePoint(4, 4.5)];
        glint.lineCapStyle = NSLineCapStyleRound;
        [glint stroke];
        return YES;
    }];
    image.accessibilityDescription = @"Leech free space";
    return image;
}

@interface LeechMeter : NSView
@property double used, cleanup;
@end

@implementation LeechMeter
- (void)drawRect:(NSRect)dirty {
    CGFloat w = NSWidth(self.bounds), h = NSHeight(self.bounds);
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:h / 2 yRadius:h / 2] addClip];
    [rgb(0xfff7f2) setFill];
    NSRectFill(self.bounds);
    if (self.used <= 0) return;
    NSRect used = NSMakeRect(0, 0, w * self.used, h);
    [NSBezierPath clipRect:used];
    fillLiquid(used, rgb(0x571328), rgb(0x9c354b));
    if (self.cleanup > 0) {
        CGFloat width = w * MIN(self.used, self.cleanup);
        [NSBezierPath clipRect:NSMakeRect(NSMaxX(used) - width, 0, width, h)];
        fillLiquid(used, rgb(0xef0730), rgb(0xff6655));
    }
}
@end

@interface LeechPanel : NSViewController
@property NSStatusItem *item;
@property NSPopover *popover;
@property NSTextField *freeLabel, *totalLabel, *amount, *age, *trash, *note;
@property LeechMeter *meter;
@property NSButton *scan, *review, *login;
@property NSTask *scanner, *windowTask;
@property SMAppService *service;
@end

@implementation LeechPanel
- (NSTextField *)label:(NSString *)text frame:(NSRect)frame size:(CGFloat)pt bold:(BOOL)bold {
    NSTextField *label = [NSTextField labelWithString:text];
    label.frame = frame;
    label.font = [NSFont systemFontOfSize:pt weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
    label.textColor = rgb(bold ? 0xfffafa : 0xd4c9cc);
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [self.view addSubview:label];
    return label;
}

- (NSButton *)button:(NSString *)title action:(SEL)action frame:(NSRect)frame {
    NSButton *b = [NSButton buttonWithTitle:title target:self action:action];
    b.frame = frame;
    b.bezelStyle = NSBezelStyleFlexiblePush;
    b.bezelColor = rgb(0x44373c);
    b.font = [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold];
    [self.view addSubview:b];
    return b;
}

- (void)loadView {
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 346, 344)];
    self.view.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.view.wantsLayer = YES;
    self.view.layer.backgroundColor = rgb(0x201a1d).CGColor;
    NSImageView *icon = [NSImageView imageViewWithImage:NSApp.applicationIconImage];
    icon.frame = NSMakeRect(15, 299, 32, 32);
    [self.view addSubview:icon];
    NSTextField *name = [self label:@"Leech" frame:NSMakeRect(52, 301, 120, 27) size:22 bold:YES];
    name.font = [NSFont fontWithName:@"Georgia" size:22] ?: name.font;
    [self label:@"This Mac" frame:NSMakeRect(177, 305, 151, 18) size:12 bold:NO].alignment = NSTextAlignmentRight;
    self.freeLabel = [self label:@"" frame:NSMakeRect(18, 245, 310, 45) size:33 bold:YES];
    self.meter = [[LeechMeter alloc] initWithFrame:NSMakeRect(18, 228, 310, 12)];
    [self.view addSubview:self.meter];
    self.totalLabel = [self label:@"" frame:NSMakeRect(18, 203, 310, 19) size:13 bold:NO];
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(18, 192, 310, 1)];
    line.boxType = NSBoxSeparator;
    [self.view addSubview:line];
    [self label:@"●" frame:NSMakeRect(18, 162, 16, 20) size:13 bold:YES].textColor = rgb(0xff5366);
    [self label:@"Cleanup estimate" frame:NSMakeRect(36, 161, 170, 22) size:15 bold:YES];
    self.amount = [self label:@"" frame:NSMakeRect(205, 161, 123, 24) size:18 bold:YES];
    self.amount.alignment = NSTextAlignmentRight;
    self.age = [self label:@"" frame:NSMakeRect(18, 140, 310, 19) size:12 bold:NO];
    [self label:@"Already in Trash" frame:NSMakeRect(18, 114, 160, 19) size:13 bold:NO];
    self.trash = [self label:@"" frame:NSMakeRect(185, 114, 143, 19) size:13 bold:NO];
    self.trash.alignment = NSTextAlignmentRight;
    self.note = [self label:@"" frame:NSMakeRect(18, 90, 310, 18) size:12 bold:NO];
    self.note.textColor = rgb(0xffb39f);
    self.scan = [self button:@"Scan now" action:@selector(scanNow:) frame:NSMakeRect(16, 49, 130, 36)];
    self.review = [self button:@"Review in Leech ↗" action:@selector(openMap:) frame:NSMakeRect(151, 49, 179, 36)];
    self.review.bordered = NO;
    self.review.wantsLayer = YES;
    self.review.layer.cornerRadius = 8;
    self.review.layer.backgroundColor = rgb(0xbf193b).CGColor;
    self.review.contentTintColor = NSColor.whiteColor;
    self.review.toolTip = @"Review This Mac in Leech. No files move automatically.";
    if ([NSBundle.mainBundle.bundleURL.pathExtension isEqual:@"app"]) {
        self.service = [SMAppService agentServiceWithPlistName:agent];
        self.login = [NSButton checkboxWithTitle:@"Start at login" target:self action:@selector(toggleLogin:)];
        self.login.frame = NSMakeRect(17, 15, 157, 21);
        [self.view addSubview:self.login];
    }
    NSButton *quit = [self button:@"Quit menu bar" action:@selector(quit:) frame:NSMakeRect(188, 13, 144, 24)];
    quit.bordered = NO;
    quit.alignment = NSTextAlignmentRight;
    quit.font = [NSFont systemFontOfSize:12];
}

- (void)refresh:(BOOL)showDetails {
    uint64_t total = 0;
    NSNumber *available = capacity(&total);
    uint64_t free = available.unsignedLongLongValue;
    NSString *value = available ? sizeText(free) : @"—";
    NSString *title = [@" " stringByAppendingString:value];
    if (![self.item.button.title isEqual:title]) {
        self.item.button.title = title;
        self.item.button.toolTip = [NSString stringWithFormat:@"Leech · %@ free", value];
    }
    if (!showDetails) return;
    self.freeLabel.stringValue = available ? [value stringByAppendingString:@" free"] : @"Space unavailable";
    self.freeLabel.textColor = rgb(available && free < 10000000000ULL ? 0xff929b : 0xfffafa);
    self.totalLabel.stringValue = available ? [NSString stringWithFormat:@"%@ used of %@", sizeText(total - MIN(free, total)), sizeText(total)] : @"Try again later";
    self.meter.hidden = !available;
    self.meter.used = total ? 1 - MIN(free, total) / (double)total : 0;
    NSDictionary *data = [NSDictionary dictionaryWithContentsOfFile:summaryPath()];
    NSDate *date = data[@"date"];
    if (![date isKindOfClass:NSDate.class] || ![data[@"cleanup"] isKindOfClass:NSNumber.class] ||
        ![data[@"trash"] isKindOfClass:NSNumber.class] || ![data[@"free"] isKindOfClass:NSNumber.class] ||
        ![data[@"partial"] isKindOfClass:NSNumber.class]) data = nil;
    uint64_t bytes = [data[@"cleanup"] unsignedLongLongValue];
    self.amount.stringValue = data ? sizeText(bytes) : @"—";
    uint64_t trash = [data[@"trash"] unsignedLongLongValue];
    self.trash.stringValue = data && (trash || ![data[@"partial"] boolValue]) ? sizeText(trash) : @"—";
    self.age.stringValue = data ? [NSString stringWithFormat:@"Scanned %@%@", scanAge(date),
        [data[@"partial"] boolValue] ? @" · Partial" : @""] : @"Scan This Mac for an estimate";
    self.meter.cleanup = total ? bytes / (double)total : 0;
    self.meter.needsDisplay = YES;
    self.note.stringValue = self.scanner ? @"Scanning This Mac…" :
        available && [data[@"free"] unsignedLongLongValue] >= free + 10000000000ULL ? @"Free space dropped by 10 GB or more. Rescan?" : @"";
    self.scan.title = self.scanner ? @"Cancel scan" : @"Scan now";
    self.review.enabled = !self.scanner;
    SMAppServiceStatus status = self.service.status;
    self.login.state = status == SMAppServiceStatusEnabled ? NSControlStateValueOn : NSControlStateValueOff;
    if (status == SMAppServiceStatusRequiresApproval)
        self.note.stringValue = @"Allow Leech in System Settings → Login Items.";
}

- (void)toggle:(id)sender {
    if (self.popover.shown) { [self.popover performClose:nil]; return; }
    [self loadViewIfNeeded];
    [self refresh:YES];
    [self.popover showRelativeToRect:self.item.button.bounds ofView:self.item.button preferredEdge:NSRectEdgeMinY];
}

- (void)scanNow:(id)sender {
    if (self.scanner) {
        if (self.scanner.running) [self.scanner terminate];
        return;
    }
    NSTask *job = task(@"--menu-scan");
    job.qualityOfService = NSQualityOfServiceUtility;
    job.terminationHandler = ^(NSTask *finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.scanner = nil;
            [self refresh:YES];
            if (finished.terminationStatus && finished.terminationReason == NSTaskTerminationReasonExit)
                self.note.stringValue = @"Scan failed. Check folder access and try again.";
        });
    };
    NSError *error = nil;
    if (![job launchAndReturnError:&error]) { [NSApp presentError:error]; return; }
    self.scanner = job;
    [self refresh:YES];
}

- (void)openMap:(id)sender {
    [self.popover performClose:nil];
    if (self.windowTask.running) {
        NSRunningApplication *app = [NSRunningApplication runningApplicationWithProcessIdentifier:self.windowTask.processIdentifier];
        [app activateWithOptions:NSApplicationActivateAllWindows];
        return;
    }
    self.windowTask = task(@"/");
    NSError *error = nil;
    if (![self.windowTask launchAndReturnError:&error]) [NSApp presentError:error];
}

- (void)toggleLogin:(id)sender {
    NSError *error = nil;
    if (self.login.state == NSControlStateValueOff) [self.service unregisterAndReturnError:&error];
    else if (self.service.status == SMAppServiceStatusRequiresApproval) [SMAppService openSystemSettingsLoginItems];
    else [self.service registerAndReturnError:&error];
    [self refresh:YES];
    if (error) [NSApp presentError:error];
}

- (void)quit:(id)sender {
    if (self.scanner.running) [self.scanner terminate];
    [NSApp terminate:nil];
}

- (void)start {
    self.item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    self.item.button.image = menuDrop();
    self.item.button.imagePosition = NSImageLeft;
    self.item.button.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
    self.item.button.target = self;
    self.item.button.action = @selector(toggle:);
    self.popover = [NSPopover new];
    self.popover.behavior = NSPopoverBehaviorTransient;
    self.popover.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    self.popover.contentViewController = self;
    [self refresh:NO];
    NSTimer *timer = [NSTimer scheduledTimerWithTimeInterval:60 repeats:YES block:^(NSTimer *t) {
        [self refresh:self.popover.shown];
    }];
    timer.tolerance = 10;
    [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidWakeNotification
        object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) { [self refresh:self.popover.shown]; }];
}
@end

void leech_set_dock_icon(void);

uint32_t leech_menu_bar(void) {
    @autoreleasepool {
        if (!prepareCache()) return 1;
        // A login launch and a click in the app can coincide.
        int lock = open([cache() stringByAppendingPathComponent:@"menu.lock"].fileSystemRepresentation,
                        O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0600);
        if (lock < 0) return 1;
        if (flock(lock, LOCK_EX | LOCK_NB) != 0) {
            BOOL duplicate = errno == EWOULDBLOCK;
            close(lock);
            return duplicate ? 0 : 1;
        }
        [NSApplication sharedApplication];
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        leech_set_dock_icon();
        LeechPanel *controller = [LeechPanel new];
        [controller start];
        [NSApp run];
        close(lock);
        return 0;
    }
}
