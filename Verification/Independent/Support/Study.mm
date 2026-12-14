// SPDX-License-Identifier: MPL-2.0

#import "Study.h"
#import "FileListNode.h"
#import "FileRenameSheetController.h"
#import "URLSheetWindowController.h"

@implementation FileListNode
@end

@implementation Torrent
- (void)renameTorrent:(NSString *)title completionHandler:(void (^)(BOOL))handler
{
    self.onRequest(@"torrent", title);
}
- (void)renameFileNode:(FileListNode *)node
              withName:(NSString *)title
     completionHandler:(void (^)(BOOL))handler
{
    self.onRequest(node.torrent == self ? @"file" : @"foreign", title);
}
@end

@implementation Study {
    NSString *_scenario;
    Torrent *_document;
    URLSheetWindowController *_address;
    NSUInteger _count;
}

- (instancetype)initWithScenario:(NSString *)scenario
{
    if ((self = [super init])) {
        _scenario = [scenario copy];
        _receipt = @"None";
    }
    return self;
}

- (void)record:(NSString *)kind value:(NSString *)name
{
    self.receipt = [NSString stringWithFormat:@"%lu %@ %@", (unsigned long)++_count, kind, name];
    if (self.onChange) self.onChange(self.receipt);
}

- (void)startInWindow:(NSWindow *)window
{
    __weak Study *observer = self;
    if ([_scenario isEqualToString:@"url"]) {
        _address = [[URLSheetWindowController alloc] init];
        [window beginSheet:_address.window completionHandler:^(NSModalResponse code) {
            Study *study = observer;
            if (study) [study record:(code == 1 ? @"accepted" : @"cancelled") value:study->_address.urlString];
        }];
        return;
    }
    _document = [[Torrent alloc] init];
    _document.name = @"draft";
    _document.onRequest = ^(NSString *kind, NSString *name) {
        [observer record:kind value:name];
    };
    void (^done)(BOOL) = ^(BOOL ok) { [observer record:@"sheet" value:(ok ? @"ok" : @"cancel")]; };
    if ([_scenario isEqualToString:@"file"]) {
        FileListNode *file = [[FileListNode alloc] init];
        file.torrent = _document;
        file.name = @"notes";
        [FileRenameSheetController presentSheetForFileListNode:file modalForWindow:window completionHandler:done];
    } else {
        NSParameterAssert([_scenario isEqualToString:@"torrent"]);
        [FileRenameSheetController presentSheetForTorrent:_document modalForWindow:window completionHandler:done];
    }
}
@end
