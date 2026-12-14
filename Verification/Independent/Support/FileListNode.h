// SPDX-License-Identifier: MPL-2.0

#import "Torrent.h"

@interface FileListNode : NSObject

@property(nonatomic) Torrent *torrent;
@property(nonatomic, copy) NSString *name;
@end
