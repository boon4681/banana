#+build linux
package core_video

import "base:intrinsics"
import "core:dynlib"
import "core:fmt"
import "core:sync"

@(private)
AV_Read_Proc :: #type proc "c" (opaque: rawptr, buffer: [^]u8, size: i32) -> i32

@(private)
AV_Seek_Proc :: #type proc "c" (opaque: rawptr, offset: i64, whence: i32) -> i64

@(private)
Avutil :: struct {
    __handle:            dynlib.Library,
    avutil_version:      proc "c" () -> u32,
    av_frame_alloc:      proc "c" () -> rawptr,
    av_frame_free:       proc "c" (frame: ^rawptr),
    av_frame_unref:      proc "c" (frame: rawptr),
    av_malloc:           proc "c" (size: uint) -> rawptr,
    av_free:             proc "c" (pointer: rawptr),
    av_freep:            proc "c" (pointer: rawptr),
    av_opt_set:          proc "c" (object: rawptr, name: cstring, value: cstring, flags: i32) -> i32,
    av_pix_fmt_desc_get: proc "c" (format: i32) -> rawptr,
    av_log_set_level:    proc "c" (level: i32),
}

@(private)
Avcodec :: struct {
    __handle:                      dynlib.Library,
    avcodec_version:               proc "c" () -> u32,
    avcodec_find_decoder:          proc "c" (id: i32) -> rawptr,
    avcodec_find_decoder_by_name:  proc "c" (name: cstring) -> rawptr,
    avcodec_alloc_context3:        proc "c" (codec: rawptr) -> rawptr,
    avcodec_parameters_to_context: proc "c" (context_: rawptr, parameters: rawptr) -> i32,
    avcodec_open2:                 proc "c" (context_: rawptr, codec: rawptr, options: ^rawptr) -> i32,
    avcodec_send_packet:           proc "c" (context_: rawptr, packet: rawptr) -> i32,
    avcodec_receive_frame:         proc "c" (context_: rawptr, frame: rawptr) -> i32,
    avcodec_flush_buffers:         proc "c" (context_: rawptr),
    avcodec_free_context:          proc "c" (context_: ^rawptr),
    av_packet_alloc:               proc "c" () -> rawptr,
    av_packet_free:                proc "c" (packet: ^rawptr),
    av_packet_unref:               proc "c" (packet: rawptr),
}

@(private)
Avformat :: struct {
    __handle:                  dynlib.Library,
    avformat_version:          proc "c" () -> u32,
    avformat_alloc_context:    proc "c" () -> rawptr,
    avformat_open_input:       proc "c" (context_: ^rawptr, url: cstring, format: rawptr, options: ^rawptr) -> i32,
    avformat_find_stream_info: proc "c" (context_: rawptr, options: ^rawptr) -> i32,
    avformat_close_input:      proc "c" (context_: ^rawptr),
    av_find_best_stream:       proc "c" (context_: rawptr, type: i32, wanted: i32, related: i32, decoder: ^rawptr, flags: i32) -> i32,
    av_read_frame:             proc "c" (context_: rawptr, packet: rawptr) -> i32,
    av_seek_frame:             proc "c" (context_: rawptr, stream: i32, timestamp: i64, flags: i32) -> i32,
    avio_alloc_context:        proc "c" (buffer: rawptr, size: i32, write: i32, opaque: rawptr, read: AV_Read_Proc, write_packet: rawptr, seek: AV_Seek_Proc) -> rawptr,
    avio_context_free:         proc "c" (context_: ^rawptr),
}

@(private)
Ffmpeg :: struct {
    loaded:   bool,
    util:     Avutil,
    codec:    Avcodec,
    format:   Avformat,
    layout:   Ffmpeg_Layout,
}

@(private)
_ffmpeg: Ffmpeg

@(private="file")
_ffmpeg_once: sync.Once

@(private)
ffmpeg_load :: proc() -> ^Ffmpeg {
    sync.once_do(&_ffmpeg_once, _ffmpeg_try_all)
    return &_ffmpeg if _ffmpeg.loaded else nil
}

@(private="file")
_ffmpeg_try_all :: proc() {
    for layout in FFMPEG_LAYOUTS {
        if _ffmpeg_try(layout) {
            _ffmpeg.layout = layout
            _ffmpeg.loaded = true
            _ffmpeg.util.av_log_set_level(AV_LOG_ERROR)
            return
        }
        _ffmpeg_unload()
    }
}

@(private="file")
_ffmpeg_try :: proc(layout: Ffmpeg_Layout) -> bool {
    if !_load_symbols(&_ffmpeg.util, fmt.tprintf("libavutil.so.%d", layout.util_major)) do return false
    if !_load_symbols(&_ffmpeg.codec, fmt.tprintf("libavcodec.so.%d", layout.codec_major)) do return false
    if !_load_symbols(&_ffmpeg.format, fmt.tprintf("libavformat.so.%d", layout.format_major)) do return false
    if int(_ffmpeg.util.avutil_version() >> 16) != layout.util_major do return false
    if int(_ffmpeg.codec.avcodec_version() >> 16) != layout.codec_major do return false
    return int(_ffmpeg.format.avformat_version() >> 16) == layout.format_major
}

@(private="file")
_load_symbols :: proc(table: ^$T, path: string) -> bool {
    count, ok := dynlib.initialize_symbols(table, path)
    return ok && count == intrinsics.type_struct_field_count(T) - 1
}

@(private="file")
_ffmpeg_unload :: proc() {
    if _ffmpeg.format.__handle != nil do dynlib.unload_library(_ffmpeg.format.__handle)
    if _ffmpeg.codec.__handle != nil do dynlib.unload_library(_ffmpeg.codec.__handle)
    if _ffmpeg.util.__handle != nil do dynlib.unload_library(_ffmpeg.util.__handle)
    _ffmpeg = {}
}
