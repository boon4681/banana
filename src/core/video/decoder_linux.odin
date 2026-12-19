#+build linux
package core_video

import "core:strings"

FFMPEG_DECODER :: Decoder_Interface {
    open            = _ff_open,
    read            = _ff_read,
    seek            = _ff_seek,
    close           = _ff_close,
    copy_surface    = _ff_copy_surface,
    release_surface = _ff_release_surface,
}

@(private="file")
IO_BUFFER_SIZE :: 32 * 1024

@(private="file")
MAX_CHANNELS :: 8

@(private="file")
_FF_Stream :: struct {
    index:     i32,
    codec:     rawptr,
    time_base: f64,
    done:      bool,
}

@(private="file")
_FF_Decoder :: struct {
    ff:        ^Ffmpeg,
    format:    rawptr,
    io:        rawptr,
    bytes:     []u8,
    position:  i64,
    packet:    rawptr,
    frame:     rawptr,
    video:     _FF_Stream,
    audio:     _FF_Stream,
    start:     f64,
    last_time: f64,
    flushed:   bool,
    width:     int,
    height:    int,
    channels:  int,
    samples:   [dynamic]f32,
}

@(private="file")
_get :: #force_inline proc(base: rawptr, offset: uintptr, $T: typeid) -> T {
    return (^T)(uintptr(base) + offset)^
}

@(private="file")
_ff_open :: proc(source: Source, device: rawptr) -> (decoder: rawptr, info: Info, err: Error) {
    ff := ffmpeg_load()
    if ff == nil do return nil, {}, .Unsupported_Codec
    layout := &ff.layout
    path: cstring
    switch s in source {
    case string:
        if len(s) == 0 do return nil, {}, .Empty_Input
        path = strings.clone_to_cstring(s, context.temp_allocator)
    case []u8:
        if len(s) == 0 do return nil, {}, .Empty_Input
    }

    d := new(_FF_Decoder)
    d.ff = ff
    d.video.index = -1
    d.audio.index = -1
    d.format = ff.format.avformat_alloc_context()
    if d.format == nil {
        free(d)
        return nil, {}, .Decode_Failed
    }
    if bytes, ok := source.([]u8); ok {
        d.bytes = bytes
        buffer := ff.util.av_malloc(IO_BUFFER_SIZE)
        d.io = ff.format.avio_alloc_context(buffer, IO_BUFFER_SIZE, 0, d, _io_read, nil, _io_seek)
        if d.io == nil {
            ff.util.av_free(buffer)
            _ff_close(d)
            return nil, {}, .Decode_Failed
        }
        (^rawptr)(uintptr(d.format) + layout.format_pb)^ = d.io
    }
    if ff.format.avformat_open_input(&d.format, path, nil, nil) < 0 {
        d.format = nil
        _ff_close(d)
        return nil, {}, .Unsupported_Container
    }
    if ff.format.avformat_find_stream_info(d.format, nil) < 0 {
        _ff_close(d)
        return nil, {}, .Unsupported_Container
    }

    if parameters := _open_stream(d, AVMEDIA_TYPE_VIDEO, &d.video); parameters != nil {
        d.width = int(_get(parameters, layout.parameters_width, i32))
        d.height = int(_get(parameters, layout.parameters_height, i32))
        if d.width <= 0 || d.height <= 0 {
            _close_stream(d, &d.video)
        } else {
            space := _get(parameters, layout.parameters_color_space, i32)
            range := _get(parameters, layout.parameters_color_range, i32)
            info.color_matrix = _color_matrix(space, range, d.height)
        }
    }
    if parameters := _open_stream(d, AVMEDIA_TYPE_AUDIO, &d.audio); parameters != nil {
        d.channels = int(_get(parameters, layout.parameters_channels, i32))
        info.sample_rate = int(_get(parameters, layout.parameters_sample_rate, i32))
        if d.channels <= 0 || d.channels > MAX_CHANNELS || info.sample_rate <= 0 {
            _close_stream(d, &d.audio)
            d.channels = 0
            info.sample_rate = 0
        }
        info.channels = d.channels
    }
    if d.video.codec == nil && d.audio.codec == nil {
        _ff_close(d)
        return nil, {}, .Unsupported_Codec
    }
    d.packet = ff.codec.av_packet_alloc()
    d.frame = ff.util.av_frame_alloc()
    if d.packet == nil || d.frame == nil {
        _ff_close(d)
        return nil, {}, .Decode_Failed
    }

    start := _get(d.format, layout.format_start_time, i64)
    if start != AV_NOPTS_VALUE do d.start = f64(start) / AV_TIME_BASE
    duration := _get(d.format, layout.format_duration, i64)
    if duration != AV_NOPTS_VALUE && duration > 0 do info.duration = f64(duration) / AV_TIME_BASE
    info.width = d.width if d.video.codec != nil else 0
    info.height = d.height if d.video.codec != nil else 0
    info.has_video = d.video.codec != nil
    info.has_audio = d.audio.codec != nil
    return d, info, .None
}

@(private="file")
_open_stream :: proc(d: ^_FF_Decoder, media_type: i32, stream: ^_FF_Stream) -> (parameters: rawptr) {
    ff := d.ff
    layout := &ff.layout
    index := ff.format.av_find_best_stream(d.format, media_type, -1, -1, nil, 0)
    if index < 0 do return nil
    streams := _get(d.format, layout.format_streams, [^]rawptr)
    av_stream := streams[index]
    parameters = _get(av_stream, layout.stream_codecpar, rawptr)
    codec := ff.codec.avcodec_find_decoder(_get(parameters, layout.parameters_codec_id, i32))
    if codec != nil && _get(codec, layout.codec_name, cstring) == "av1" {
        codec = ff.codec.avcodec_find_decoder_by_name("libdav1d")
    }
    if codec == nil do return nil
    context_ := ff.codec.avcodec_alloc_context3(codec)
    if context_ == nil do return nil
    if ff.codec.avcodec_parameters_to_context(context_, parameters) < 0 {
        ff.codec.avcodec_free_context(&context_)
        return nil
    }
    ff.util.av_opt_set(context_, "threads", "auto", 0)
    if ff.codec.avcodec_open2(context_, codec, nil) < 0 {
        ff.codec.avcodec_free_context(&context_)
        return nil
    }
    time_base := _get(av_stream, layout.stream_time_base, AVRational)
    stream.index = index
    stream.codec = context_
    stream.time_base = f64(time_base.num) / f64(time_base.den) if time_base.den != 0 else 0
    return parameters
}

@(private="file")
_close_stream :: proc(d: ^_FF_Decoder, stream: ^_FF_Stream) {
    if stream.codec != nil do d.ff.codec.avcodec_free_context(&stream.codec)
    stream^ = {index = -1}
}

@(private="file")
_color_matrix :: proc(space, range: i32, height: int) -> Color_Matrix {
    hd := height >= 720
    switch space {
    case AVCOL_SPC_BT709:
        hd = true
    case AVCOL_SPC_BT470BG, AVCOL_SPC_SMPTE170M:
        hd = false
    }
    full := range == AVCOL_RANGE_JPEG
    switch {
    case hd && full: return .BT709_Full
    case hd:         return .BT709
    case full:       return .BT601_Full
    }
    return .BT601
}

@(private="file")
_io_read :: proc "c" (opaque: rawptr, buffer: [^]u8, size: i32) -> i32 {
    d := cast(^_FF_Decoder)opaque
    if d.position >= i64(len(d.bytes)) do return AVERROR_EOF
    n := copy(buffer[:size], d.bytes[d.position:])
    d.position += i64(n)
    return i32(n)
}

@(private="file")
_io_seek :: proc "c" (opaque: rawptr, offset: i64, whence: i32) -> i64 {
    d := cast(^_FF_Decoder)opaque
    if whence & AVSEEK_SIZE != 0 do return i64(len(d.bytes))
    target := offset
    switch whence & ~i32(AVSEEK_FORCE) {
    case 1: target += d.position
    case 2: target += i64(len(d.bytes))
    case 0:
    case:   return -1
    }
    if target < 0 || target > i64(len(d.bytes)) do return -1
    d.position = target
    return target
}

@(private="file")
_ff_read :: proc(decoder: rawptr, frame: Planes, packet: ^Packet) -> Error {
    d := cast(^_FF_Decoder)decoder
    ff := d.ff
    packet.surface = nil
    for {
        if kind, err := _receive(d, &d.video, frame, packet); err != .None || kind != .None {
            packet.kind = kind
            return err
        }
        if kind, err := _receive(d, &d.audio, frame, packet); err != .None || kind != .None {
            packet.kind = kind
            return err
        }
        video_open := d.video.codec != nil && !d.video.done
        audio_open := d.audio.codec != nil && !d.audio.done
        if !video_open && !audio_open || d.flushed {
            packet.kind = .End
            return .None
        }
        if ff.format.av_read_frame(d.format, d.packet) < 0 {
            if d.video.codec != nil do ff.codec.avcodec_send_packet(d.video.codec, nil)
            if d.audio.codec != nil do ff.codec.avcodec_send_packet(d.audio.codec, nil)
            d.flushed = true
            continue
        }
        index := _get(d.packet, ff.layout.packet_stream_index, i32)
        switch {
        case d.video.codec != nil && index == d.video.index:
            ff.codec.avcodec_send_packet(d.video.codec, d.packet)
        case d.audio.codec != nil && index == d.audio.index:
            ff.codec.avcodec_send_packet(d.audio.codec, d.packet)
        }
        ff.codec.av_packet_unref(d.packet)
    }
}

@(private="file")
_receive :: proc(d: ^_FF_Decoder, stream: ^_FF_Stream, planes: Planes, packet: ^Packet) -> (Packet_Kind, Error) {
    if stream.codec == nil || stream.done do return .None, .None
    ff := d.ff
    layout := &ff.layout
    result := ff.codec.avcodec_receive_frame(stream.codec, d.frame)
    switch result {
    case 0:
    case AVERROR_EAGAIN:
        return .None, .None
    case AVERROR_EOF:
        stream.done = true
        return .None, .None
    case:
        return .None, .Decode_Failed
    }
    defer ff.util.av_frame_unref(d.frame)

    timestamp := _get(d.frame, layout.frame_best_effort_timestamp, i64)
    if timestamp != AV_NOPTS_VALUE do d.last_time = f64(timestamp) * stream.time_base - d.start
    packet.time = d.last_time

    if stream == &d.video {
        if !_frame_to_nv12(d, planes) do return .None, .Decode_Failed
        return .Video, .None
    }
    if !_frame_to_samples(d) do return .None, .Decode_Failed
    packet.samples = d.samples[:]
    return .Audio, .None
}

@(private="file")
_Component :: struct {
    plane: int,
    step:  int,
    offset: int,
    shift: uint,
    depth: int,
}

@(private="file")
_component :: proc(layout: ^Ffmpeg_Layout, descriptor: rawptr, index: int) -> _Component {
    base := rawptr(uintptr(descriptor) + layout.pixel_comp + uintptr(index) * layout.component_size)
    return _Component {
        plane  = int(_get(base, layout.component_plane, i32)),
        step   = int(_get(base, layout.component_step, i32)),
        offset = int(_get(base, layout.component_offset, i32)),
        shift  = uint(_get(base, layout.component_shift, i32)),
        depth  = int(_get(base, layout.component_depth, i32)),
    }
}

@(private="file")
_sample :: #force_inline proc(row: [^]u8, x: int, component: _Component) -> u8 {
    at := x * component.step + component.offset
    if component.depth <= 8 do return row[at] >> component.shift
    value := u16(row[at]) | u16(row[at + 1]) << 8
    return u8((value >> component.shift) >> uint(component.depth - 8))
}

@(private="file")
_frame_to_nv12 :: proc(d: ^_FF_Decoder, planes: Planes) -> bool #no_bounds_check {
    layout := &d.ff.layout
    chroma_width, chroma_height := chroma_size(d.width, d.height)
    if len(planes.y) < d.width * d.height || len(planes.uv) < chroma_width * chroma_height * 2 do return false
    descriptor := d.ff.util.av_pix_fmt_desc_get(_get(d.frame, layout.frame_format, i32))
    if descriptor == nil do return false
    flags := _get(descriptor, layout.pixel_flags, u64)
    if flags & (AV_PIX_FMT_FLAG_RGB | AV_PIX_FMT_FLAG_PAL | AV_PIX_FMT_FLAG_HWACCEL | AV_PIX_FMT_FLAG_BE | AV_PIX_FMT_FLAG_FLOAT) != 0 do return false
    components := int(_get(descriptor, layout.pixel_nb_components, u8))
    log2_w := uint(_get(descriptor, layout.pixel_log2_chroma_w, u8))
    log2_h := uint(_get(descriptor, layout.pixel_log2_chroma_h, u8))
    data := _get(d.frame, layout.frame_data, [8][^]u8)
    strides := _get(d.frame, layout.frame_linesize, [8]i32)
    width := min(d.width, int(_get(d.frame, layout.frame_width, i32)))
    height := min(d.height, int(_get(d.frame, layout.frame_height, i32)))

    luma := _component(layout, descriptor, 0)
    for y in 0 ..< height {
        source := data[luma.plane][y * int(strides[luma.plane]):]
        target := planes.y[y * d.width:]
        if luma.depth == 8 && luma.step == 1 && luma.shift == 0 {
            copy(target[:width], source[luma.offset:][:width])
            continue
        }
        for x in 0 ..< width do target[x] = _sample(source, x, luma)
    }

    rows := min(chroma_height, (height + 1) / 2)
    columns := min(chroma_width, (width + 1) / 2)
    if components < 3 {
        for y in 0 ..< rows {
            row := planes.uv[y * chroma_width * 2:]
            for x in 0 ..< columns * 2 do row[x] = 128
        }
        return true
    }
    u := _component(layout, descriptor, 1)
    v := _component(layout, descriptor, 2)
    for y in 0 ..< rows {
        source_y := (y * 2) >> log2_h
        u_row := data[u.plane][source_y * int(strides[u.plane]):]
        v_row := data[v.plane][source_y * int(strides[v.plane]):]
        target := planes.uv[y * chroma_width * 2:]
        for x in 0 ..< columns {
            source_x := (x * 2) >> log2_w
            target[x * 2] = _sample(u_row, source_x, u)
            target[x * 2 + 1] = _sample(v_row, source_x, v)
        }
    }
    return true
}

@(private="file")
_frame_to_samples :: proc(d: ^_FF_Decoder) -> bool #no_bounds_check {
    layout := &d.ff.layout
    count := int(_get(d.frame, layout.frame_nb_samples, i32))
    format := _get(d.frame, layout.frame_format, i32)
    data := _get(d.frame, layout.frame_data, [8][^]u8)
    channels := d.channels
    resize(&d.samples, count * channels)
    planar := format >= AV_SAMPLE_FMT_U8P && format <= AV_SAMPLE_FMT_DBLP || format == AV_SAMPLE_FMT_S64P
    for c in 0 ..< channels {
        source := data[c] if planar else data[0]
        if source == nil do return false
        for i in 0 ..< count {
            at := i if planar else i * channels + c
            value: f32
            switch format {
            case AV_SAMPLE_FMT_U8, AV_SAMPLE_FMT_U8P:
                value = (f32(source[at]) - 128) / 128
            case AV_SAMPLE_FMT_S16, AV_SAMPLE_FMT_S16P:
                value = f32((cast([^]i16)source)[at]) / 32768
            case AV_SAMPLE_FMT_S32, AV_SAMPLE_FMT_S32P:
                value = f32(f64((cast([^]i32)source)[at]) / 2147483648)
            case AV_SAMPLE_FMT_FLT, AV_SAMPLE_FMT_FLTP:
                value = (cast([^]f32)source)[at]
            case AV_SAMPLE_FMT_DBL, AV_SAMPLE_FMT_DBLP:
                value = f32((cast([^]f64)source)[at])
            case AV_SAMPLE_FMT_S64, AV_SAMPLE_FMT_S64P:
                value = f32(f64((cast([^]i64)source)[at]) / 9223372036854775808)
            case:
                return false
            }
            d.samples[i * channels + c] = value
        }
    }
    return true
}

@(private="file")
_ff_seek :: proc(decoder: rawptr, seconds: f64) -> Error {
    d := cast(^_FF_Decoder)decoder
    ff := d.ff
    target := i64((max(seconds, 0) + d.start) * AV_TIME_BASE)
    if ff.format.av_seek_frame(d.format, -1, target, AVSEEK_FLAG_BACKWARD) < 0 do return .Decode_Failed
    for stream in ([]^_FF_Stream{&d.video, &d.audio}) {
        if stream.codec == nil do continue
        ff.codec.avcodec_flush_buffers(stream.codec)
        stream.done = false
    }
    d.flushed = false
    d.last_time = max(seconds, 0)
    return .None
}

@(private="file")
_ff_close :: proc(decoder: rawptr) {
    d := cast(^_FF_Decoder)decoder
    if d == nil do return
    ff := d.ff
    _close_stream(d, &d.video)
    _close_stream(d, &d.audio)
    if d.packet != nil do ff.codec.av_packet_free(&d.packet)
    if d.frame != nil do ff.util.av_frame_free(&d.frame)
    if d.format != nil do ff.format.avformat_close_input(&d.format)
    if d.io != nil {
        ff.util.av_freep(rawptr(uintptr(d.io) + ff.layout.io_buffer))
        ff.format.avio_context_free(&d.io)
    }
    delete(d.samples)
    free(d)
}

@(private="file")
_ff_copy_surface :: proc(decoder: rawptr, packet: ^Packet, target: ^rawptr) -> bool {
    return false
}

@(private="file")
_ff_release_surface :: proc(surface: rawptr) {
}
