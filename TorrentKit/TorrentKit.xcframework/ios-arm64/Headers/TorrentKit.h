// Minimal Objective-C wrapper over libtorrent: only what in-app streaming needs.
// All methods are thread-safe (libtorrent marshals calls to its own network thread).
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

NS_SWIFT_SENDABLE
@interface LTFile : NSObject
@property (readonly) NSInteger index;
@property (readonly) NSString *path;      // relative to the save path
@property (readonly) int64_t size;
@property (readonly) int64_t offset;      // byte offset of the file inside the torrent
@end

NS_SWIFT_SENDABLE
@interface LTStatus : NSObject
@property (readonly) int peers;
@property (readonly) int downloadRate;    // bytes/s
@end

NS_SWIFT_SENDABLE
@interface LTTorrent : NSObject
@property (readonly) NSString *infoHash;              // v1, lowercase hex
@property (readonly) NSString *savePath;
@property (readonly) LTStatus *status;
/// nil until metadata has arrived.
@property (readonly, nullable) NSArray<LTFile *> *files;
@property (readonly) int pieceLength;                 // 0 until metadata
@property (readonly) int pieceCount;                  // 0 until metadata
/// Download only this file; every other file gets priority 0.
- (void)selectOnlyFile:(NSInteger)index;
- (BOOL)havePiece:(int)piece;
/// Ask for this piece within `ms` milliseconds (streaming priority).
- (void)setPieceDeadline:(int)piece milliseconds:(int)ms;
- (void)clearPieceDeadlines;
@end

NS_SWIFT_SENDABLE
@interface LTSession : NSObject
/// DHT on; LSD, UPnP and NAT-PMP off (no Local Network prompt, useless on mobile networks).
- (instancetype)initWithUploadLimit:(int)bytesPerSecond;
- (nullable LTTorrent *)addMagnet:(NSString *)magnet savePath:(NSString *)savePath error:(NSError **)error;
- (void)removeTorrent:(LTTorrent *)torrent deleteFiles:(BOOL)deleteFiles;
@end

NS_ASSUME_NONNULL_END
