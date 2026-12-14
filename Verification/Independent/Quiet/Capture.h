// SPDX-License-Identifier: MPL-2.0

#import "Study.h"

@interface Capture : NSWindow
@property(nonatomic) NSWindow *requestedSheet;
@property(nonatomic, copy) void (^retainedCompletion)(NSModalResponse);
@end
