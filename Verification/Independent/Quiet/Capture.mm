// SPDX-License-Identifier: MPL-2.0

#import "Capture.h"

@implementation Capture
// The controller creates its own window from the upstream nib. Borrow it
// before presentation. Keep the completion alive just as a real parent does.
- (void)beginSheet:(NSWindow *)sheet completionHandler:(void (^)(NSModalResponse))handler
{
    NSParameterAssert(!self.requestedSheet);
    self.requestedSheet = sheet;
    self.retainedCompletion = handler;
}
@end
