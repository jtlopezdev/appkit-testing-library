// SPDX-License-Identifier: MPL-2.0

#import "Study.h"

// The address sheet can start editing immediately. Check for additional
// windows before input without changing the upstream controller or nib.
@interface StudyWindow : NSWindow
@end

@implementation StudyWindow
- (NSString *)accessibilityIdentifier
{
    NSWindow *sheet = self.attachedSheet;
    if (!sheet.isVisible) return @"No study sheet";
    if (!sheet.isKeyWindow) return @"Inactive study sheet";
    for (NSWindow *candidate in NSApp.windows) {
        if (candidate != self && candidate != sheet && candidate.isVisible) {
            return @"Additional study window";
        }
    }
    return @"Study sheet ready";
}
@end

@interface StudyApp : NSObject <NSApplicationDelegate>
@property(nonatomic) NSWindow *window;
@property(nonatomic) Study *study;
@property(nonatomic) id observer;
@property(nonatomic) NSUInteger downs;
@property(nonatomic) NSUInteger returns;
@end

@implementation StudyApp
- (void)showReceipt
{
    self.window.title = [NSString stringWithFormat:@"Study|%lu|%lu|%@", (unsigned long)self.downs,
                         (unsigned long)self.returns, self.study.receipt];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note
{
    NSString *scenario = NSProcessInfo.processInfo.environment[@"STUDY_FORM"];
    if (![@[ @"file", @"torrent", @"url" ] containsObject:scenario]) {
        [NSApp terminate:nil];
        return;
    }
    self.window = [[StudyWindow alloc] initWithContentRect:NSMakeRect(0, 0, 660, 420)
                                            styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                              backing:NSBackingStoreBuffered defer:NO];
    self.window.releasedWhenClosed = NO;
    self.study = [[Study alloc] initWithScenario:scenario];
    __weak StudyApp *owner = self;
    self.study.onChange = ^(NSString *) { [owner showReceipt]; };
    self.observer = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskKeyDown
                                                         handler:^NSEvent *(NSEvent *event) {
        if (event.window.sheetParent == owner.window) {
            if (event.type == NSEventTypeLeftMouseDown) {
                owner.downs++;
                [owner showReceipt];
            } else if (event.keyCode == 36) {
                owner.returns++;
                [owner showReceipt];
            }
        }
        return event;
    }];
    [self showReceipt];
    [self.window center];
    [self.window makeKeyAndOrderFront:nil];
    [NSApp activate];
    [self.study startInWindow:self.window];
}
@end

int main()
{
    @autoreleasepool {
        NSApplication *app = NSApplication.sharedApplication;
        __attribute__((objc_precise_lifetime)) StudyApp *delegate = [[StudyApp alloc] init];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app run];
    }
    return 0;
}
