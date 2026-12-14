// SPDX-License-Identifier: MPL-2.0

#import <AppKit/AppKit.h>

// Keep both the controller and its in-memory data source alive until the
// sheet is released. No application preferences, disks or network transfers.
@interface Study : NSObject
@property(nonatomic, copy) NSString *receipt;
@property(nonatomic, copy) void (^onChange)(NSString *);
- (instancetype)initWithScenario:(NSString *)scenario;
- (void)startInWindow:(NSWindow *)window;
@end
