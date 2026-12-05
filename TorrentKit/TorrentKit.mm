#import "TorrentKit.h"

#include <sstream>
#include <libtorrent/session.hpp>
#include <libtorrent/settings_pack.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/torrent_handle.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/torrent_status.hpp>

namespace lt = libtorrent;

@interface LTTorrent ()
- (instancetype)initWithHandle:(lt::torrent_handle)h savePath:(NSString *)savePath;
- (lt::torrent_handle)handle;
@end

static NSString *str(std::string const &s) { return [NSString stringWithUTF8String:s.c_str()] ?: @""; }

@implementation LTFile
- (instancetype)initWithIndex:(NSInteger)index path:(NSString *)path size:(int64_t)size offset:(int64_t)offset {
    if ((self = [super init])) { _index = index; _path = path; _size = size; _offset = offset; }
    return self;
}
@end

@implementation LTStatus
- (instancetype)initWith:(lt::torrent_status const &)s {
    if ((self = [super init])) {
        _peers = s.num_peers;
        _downloadRate = s.download_payload_rate;
    }
    return self;
}
@end

@implementation LTTorrent {
    lt::torrent_handle _h;
}
- (instancetype)initWithHandle:(lt::torrent_handle)h savePath:(NSString *)savePath {
    if ((self = [super init])) {
        _h = h; _savePath = savePath;
        std::ostringstream os; os << h.info_hashes().v1;
        _infoHash = str(os.str());
    }
    return self;
}
- (lt::torrent_handle)handle { return _h; }
- (LTStatus *)status { return [[LTStatus alloc] initWith:_h.status()]; }
- (NSArray<LTFile *> *)files {
    auto ti = _h.torrent_file();
    if (!ti) return nil;
    auto const &fs = ti->layout();
    NSMutableArray *out = [NSMutableArray arrayWithCapacity:fs.num_files()];
    for (auto i : fs.file_range())
        [out addObject:[[LTFile alloc] initWithIndex:static_cast<int>(i) path:str(fs.file_path(i))
                                                size:fs.file_size(i) offset:fs.file_offset(i)]];
    return out;
}
- (int)pieceLength { auto ti = _h.torrent_file(); return ti ? ti->piece_length() : 0; }
- (int)pieceCount { auto ti = _h.torrent_file(); return ti ? ti->num_pieces() : 0; }
- (void)selectOnlyFile:(NSInteger)index {
    auto ti = _h.torrent_file();
    if (!ti) return;
    std::vector<lt::download_priority_t> prio(static_cast<size_t>(ti->num_files()), lt::dont_download);
    if (index >= 0 && index < NSInteger(prio.size())) prio[size_t(index)] = lt::default_priority;
    _h.prioritize_files(prio);
}
- (BOOL)havePiece:(int)piece { return _h.have_piece(lt::piece_index_t(piece)); }
- (void)setPieceDeadline:(int)piece milliseconds:(int)ms { _h.set_piece_deadline(lt::piece_index_t(piece), ms); }
- (void)clearPieceDeadlines { _h.clear_piece_deadlines(); }
@end

@implementation LTSession {
    std::unique_ptr<lt::session> _s;
}
- (instancetype)initWithUploadLimit:(int)bytesPerSecond {
    if ((self = [super init])) {
        lt::settings_pack p;
        p.set_int(lt::settings_pack::alert_mask, 0);  // we poll; nothing reads alerts
        p.set_bool(lt::settings_pack::enable_dht, true);
        p.set_bool(lt::settings_pack::enable_lsd, false);
        p.set_bool(lt::settings_pack::enable_upnp, false);
        p.set_bool(lt::settings_pack::enable_natpmp, false);
        p.set_str(lt::settings_pack::listen_interfaces, "0.0.0.0:0,[::]:0");
        p.set_int(lt::settings_pack::upload_rate_limit, bytesPerSecond);
        // Streaming: re-request a stuck block from another peer after 5 s (defaults 60 s / 20 s).
        p.set_int(lt::settings_pack::request_timeout, 5);
        p.set_int(lt::settings_pack::piece_timeout, 5);
        // Short per-peer queues so an urgent block isn't stuck behind seconds of ordinary requests
        // at a slow peer (default 3 s); allow duplicate requests for the last blocks.
        p.set_int(lt::settings_pack::request_queue_time, 1);
        p.set_bool(lt::settings_pack::strict_end_game_mode, false);
        _s = std::make_unique<lt::session>(std::move(p));
    }
    return self;
}
- (LTTorrent *)addMagnet:(NSString *)magnet savePath:(NSString *)savePath error:(NSError **)error {
    lt::error_code ec;
    lt::add_torrent_params atp = lt::parse_magnet_uri(magnet.UTF8String, ec);
    if (!ec) {
        atp.save_path = savePath.UTF8String;
        lt::torrent_handle h = _s->add_torrent(std::move(atp), ec);
        if (!ec) return [[LTTorrent alloc] initWithHandle:h savePath:savePath];
    }
    if (error) *error = [NSError errorWithDomain:@"TorrentKit" code:ec.value()
                                        userInfo:@{NSLocalizedDescriptionKey: str(ec.message())}];
    return nil;
}
- (void)removeTorrent:(LTTorrent *)torrent deleteFiles:(BOOL)deleteFiles {
    _s->remove_torrent([torrent handle], deleteFiles ? lt::session::delete_files : lt::remove_flags_t{});
}
@end
