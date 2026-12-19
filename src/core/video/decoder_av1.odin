#+build !js
package core_video

import "base:runtime"
import "core:c"
import "core:io"
import "core:os"
import "src:av1"

AV1_DECODER :: Decoder_Interface {
    open            = _av1_open,
    read            = _av1_read,
    seek            = _av1_seek,
    close           = _av1_close,
    copy_surface    = _av1_copy_surface,
    release_surface = _av1_release_surface,
}

@(private="file")
_AV1_Decoder :: struct {
    file:     ^os.File,
    bytes:    []u8,
    position: i64,
    io:       av1.IO,
    handle:   ^av1.Decoder,
    width:    int,
    height:   int,
    channels: int,
    samples:  [dynamic]f32,
}

@(private="file")
_av1_open :: proc(source: Source, device: rawptr) -> (decoder: rawptr, info: Info, err: Error) {
    d := new(_AV1_Decoder)
    switch s in source {
    case string:
        if len(s) == 0 {
            free(d)
            return nil, {}, .Empty_Input
        }
        file, open_err := os.open(s)
        if open_err != nil {
            free(d)
            return nil, {}, .File_Read_Failed
        }
        d.file = file
    case []u8:
        if len(s) == 0 {
            free(d)
            return nil, {}, .Empty_Input
        }
        d.bytes = s
    }
    d.io = av1.IO {
        read = _io_read,
        seek = _io_seek,
        tell = _io_tell,
        user = d,
    }
    raw: av1.Info
    open_err: av1.Open_Error
    d.handle = av1.open(&d.io, &raw, &open_err)
    if d.handle == nil {
        _av1_close(d)
        return nil, {}, .Unsupported_Container if open_err == .Not_Webm else .Unsupported_Codec
    }
    d.width = int(raw.width)
    d.height = int(raw.height)
    d.channels = int(raw.channels)
    info = Info {
        width        = d.width,
        height       = d.height,
        duration     = raw.duration,
        has_video    = raw.has_video != 0,
        has_audio    = raw.has_audio != 0,
        sample_rate  = int(raw.sample_rate),
        channels     = d.channels,
        color_matrix = Color_Matrix(raw.color_matrix),
    }
    return d, info, .None
}

@(private="file")
_io_read :: proc "c" (buffer: rawptr, length: c.size_t, user: rawptr) -> i64 {
    context = runtime.default_context()
    d := cast(^_AV1_Decoder)user
    out := ([^]u8)(buffer)[:length]
    if d.file != nil {
        n, err := os.read(d.file, out)
        if n > 0 do return i64(n)
        return 0 if err == .EOF || err == nil else -1
    }
    if d.position >= i64(len(d.bytes)) do return 0
    n := copy(out, d.bytes[d.position:])
    d.position += i64(n)
    return i64(n)
}

@(private="file")
_io_seek :: proc "c" (offset: i64, whence: c.int, user: rawptr) -> c.int {
    context = runtime.default_context()
    d := cast(^_AV1_Decoder)user
    from: io.Seek_From
    switch whence {
    case av1.SEEK_CUR: from = .Current
    case av1.SEEK_END: from = .End
    case:              from = .Start
    }
    if d.file != nil {
        _, err := os.seek(d.file, offset, from)
        return 0 if err == nil else -1
    }
    target := offset
    switch from {
    case .Current: target += d.position
    case .End:     target += i64(len(d.bytes))
    case .Start:
    }
    if target < 0 || target > i64(len(d.bytes)) do return -1
    d.position = target
    return 0
}

@(private="file")
_io_tell :: proc "c" (user: rawptr) -> i64 {
    context = runtime.default_context()
    d := cast(^_AV1_Decoder)user
    if d.file != nil {
        position, err := os.seek(d.file, 0, .Current)
        return position if err == nil else -1
    }
    return d.position
}

@(private="file")
_av1_read :: proc(decoder: rawptr, frame: Planes, packet: ^Packet) -> Error {
    d := cast(^_AV1_Decoder)decoder
    picture: av1.Frame
    if av1.read(d.handle, &picture) < 0 do return .Decode_Failed
    packet.time = picture.time
    switch picture.kind {
    case .None:
        packet.kind = .None
    case .End:
        packet.kind = .End
    case .Video:
        _picture_to_nv12(d, &picture, frame)
        packet.kind = .Video
    case .Audio:
        count := int(picture.sample_frames) * d.channels
        resize(&d.samples, count)
        copy(d.samples[:], picture.samples[:count])
        packet.samples = d.samples[:]
        packet.kind = .Audio
    }
    return .None
}

@(private="file")
_picture_to_nv12 :: proc(d: ^_AV1_Decoder, picture: ^av1.Frame, frame: Planes) #no_bounds_check {
    width := min(d.width, int(picture.width))
    height := min(d.height, int(picture.height))
    chroma_width, chroma_height := chroma_size(d.width, d.height)
    if len(frame.y) < d.width * d.height || len(frame.uv) < chroma_width * chroma_height * 2 do return
    wide := picture.bits > 8
    shift := uint(picture.bits - 8) if wide else 0
    luma_stride := int(picture.strides[0])
    chroma_stride := int(picture.strides[1])
    for y in 0 ..< height {
        row := frame.y[y * d.width:]
        source := picture.planes[0][y * luma_stride:]
        for x in 0 ..< width {
            row[x] = _sample(source, x, wide, shift)
        }
    }
    x_step := 2 if picture.layout == .I444 else 1
    y_step := 1 if picture.layout == .I420 else 2
    for y in 0 ..< min(chroma_height, (height + 1) / 2) {
        row := frame.uv[y * chroma_width * 2:]
        if picture.layout == .I400 {
            for x in 0 ..< chroma_width * 2 do row[x] = 128
            continue
        }
        u := picture.planes[1][y * y_step * chroma_stride:]
        v := picture.planes[2][y * y_step * chroma_stride:]
        for x in 0 ..< min(chroma_width, (width + 1) / 2) {
            row[x * 2] = _sample(u, x * x_step, wide, shift)
            row[x * 2 + 1] = _sample(v, x * x_step, wide, shift)
        }
    }
}

@(private="file")
_sample :: #force_inline proc(plane: [^]u8, x: int, wide: bool, shift: uint) -> u8 {
    if !wide do return plane[x]
    return u8((cast([^]u16)plane)[x] >> shift)
}

@(private="file")
_av1_seek :: proc(decoder: rawptr, seconds: f64) -> Error {
    d := cast(^_AV1_Decoder)decoder
    return .None if av1.seek(d.handle, seconds) == 0 else .Decode_Failed
}

@(private="file")
_av1_close :: proc(decoder: rawptr) {
    d := cast(^_AV1_Decoder)decoder
    if d == nil do return
    if d.handle != nil do av1.close(d.handle)
    if d.file != nil do os.close(d.file)
    delete(d.samples)
    free(d)
}

@(private="file")
_av1_copy_surface :: proc(decoder: rawptr, packet: ^Packet, target: ^rawptr) -> bool {
    return false
}

@(private="file")
_av1_release_surface :: proc(surface: rawptr) {
}
