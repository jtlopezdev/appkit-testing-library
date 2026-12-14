// SPDX-License-Identifier: MPL-2.0

#import <AppKit/AppKit.h>
@class FileListNode;

@interface Torrent : NSObject

@property(nonatomic, copy) NSString *name;
@property(nonatomic, copy) void (^onRequest)(NSString *destination, NSString *name);

- (void)renameTorrent:(NSString *)title completionHandler:(void (^)(BOOL))handler;
- (void)renameFileNode:(FileListNode *)node
              withName:(NSString *)title
     completionHandler:(void (^)(BOOL))handler;
@end
