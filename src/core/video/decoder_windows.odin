#+build windows
package core_video

import win32 "core:sys/windows"
import d3d11 "vendor:directx/d3d11"

MF_DECODER :: Decoder_Interface {
    open            = _mf_open,
    read            = _mf_read,
    seek            = _mf_seek,
    close           = _mf_close,
    copy_surface    = _mf_copy_surface,
    release_surface = com_release,
}

@(private="file")
_MF_Decoder :: struct {
    reader:       ^IMFSourceReader,
    manager:      ^IMFDXGIDeviceManager,
    device:       ^d3d11.IDevice,
    ctx:          ^d3d11.IDeviceContext,
    held:         ^IMFSample,
    held_surface: rawptr,
    video_stream: u32,
    audio_stream: u32,
    has_video:    bool,
    has_audio:    bool,
    video_ended:  bool,
    audio_ended:  bool,
    width:        int,
    height:       int,
    coded_width:  int,
    coded_height: int,
    stride:       int,
    color_matrix: Color_Matrix,
    samples:      [dynamic]f32,
}

@(private="file")
_mf_open :: proc(source: Source, device: rawptr) -> (decoder: rawptr, info: Info, err: Error) {
    win32.CoInitializeEx(nil, .MULTITHREADED)
    if MFStartup(MF_VERSION, MFSTARTUP_LITE) < 0 {
        win32.CoUninitialize()
        return nil, {}, .Unsupported_Codec
    }

    manager := _device_manager(device)
    reader, reader_err := _create_reader(source, manager)
    if reader == nil && manager != nil {
        com_release(manager)
        manager = nil
        reader, reader_err = _create_reader(source, nil)
    }
    if reader == nil {
        MFShutdown()
        win32.CoUninitialize()
        return nil, {}, reader_err
    }

    d := new(_MF_Decoder)
    d.reader = reader
    d.manager = manager
    if manager != nil {
        d.device = cast(^d3d11.IDevice)device
        d.device->GetImmediateContext(&d.ctx)
    }
    reader->SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS, false)
    d.has_video = _configure_video(d)
    d.has_audio = _configure_audio(d, &info)
    if !d.has_video && !d.has_audio {
        _mf_close(d)
        return nil, {}, .Unsupported_Codec
    }

    info.has_video = d.has_video
    info.has_audio = d.has_audio
    info.width = d.width
    info.height = d.height
    info.color_matrix = d.color_matrix
    duration: PROPVARIANT
    if reader->GetPresentationAttribute(MF_SOURCE_READER_MEDIASOURCE, &MF_PD_DURATION, &duration) >= 0 {
        info.duration = f64(duration.value) / 10_000_000
    }
    _find_streams(d)
    return d, info, .None
}

@(private="file")
_device_manager :: proc(device: rawptr) -> ^IMFDXGIDeviceManager {
    if device == nil do return nil
    token: u32
    manager: ^IMFDXGIDeviceManager
    if MFCreateDXGIDeviceManager(&token, &manager) < 0 do return nil
    if manager->ResetDevice(device, token) < 0 {
        com_release(manager)
        return nil
    }
    return manager
}

@(private="file")
_create_reader :: proc(source: Source, manager: ^IMFDXGIDeviceManager) -> (^IMFSourceReader, Error) {
    attributes: ^IMFAttributes
    MFCreateAttributes(&attributes, 3)
    defer com_release(attributes)
    if manager != nil {
        attributes->SetUnknown(&MF_SOURCE_READER_D3D_MANAGER, manager)
        attributes->SetUINT32(&MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS, 1)
        attributes->SetUINT32(&MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING, 1)
    } else {
        attributes->SetUINT32(&MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING, 1)
    }
    switch s in source {
    case string:
        if len(s) == 0 do return nil, .Empty_Input
        reader := _reader_from_path(s, attributes)
        if reader == nil do return nil, .File_Read_Failed
        return reader, .None
    case []u8:
        if len(s) == 0 do return nil, .Empty_Input
        reader := _reader_from_bytes(s, attributes)
        if reader == nil do return nil, .Unsupported_Container
        return reader, .None
    }
    return nil, .Empty_Input
}

@(private="file")
_reader_from_path :: proc(path: string, attributes: ^IMFAttributes) -> ^IMFSourceReader {
    wide := win32.utf8_to_wstring(path, context.temp_allocator)
    full: [win32.MAX_PATH_WIDE]u16
    length := win32.GetFullPathNameW(wide, u32(len(full)), cstring16(&full[0]), nil)
    if length == 0 || int(length) >= len(full) do return nil
    reader: ^IMFSourceReader
    if MFCreateSourceReaderFromURL(cstring16(&full[0]), attributes, &reader) < 0 do return nil
    return reader
}

@(private="file")
_reader_from_bytes :: proc(data: []u8, attributes: ^IMFAttributes) -> ^IMFSourceReader {
    memory := SHCreateMemStream(raw_data(data), u32(len(data)))
    if memory == nil do return nil
    defer com_release(memory)
    stream: ^IUnknown
    if MFCreateMFByteStreamOnStream(memory, &stream) < 0 do return nil
    defer com_release(stream)

    if content_type := _sniff_content_type(data); content_type != "" {
        stream_attributes: ^IMFAttributes
        if stream->QueryInterface(&IID_IMFAttributes, cast(^rawptr)&stream_attributes) >= 0 {
            stream_attributes->SetString(&MF_BYTESTREAM_CONTENT_TYPE, win32.utf8_to_wstring(content_type, context.temp_allocator))
            com_release(stream_attributes)
        }
    }

    reader: ^IMFSourceReader
    if MFCreateSourceReaderFromByteStream(stream, attributes, &reader) < 0 do return nil
    return reader
}

@(private="file")
_sniff_content_type :: proc(data: []u8) -> string {
    if len(data) >= 12 && string(data[4:8]) == "ftyp" {
        brand := string(data[8:12])
        if brand == "qt  " do return "video/quicktime"
        return "video/mp4"
    }
    if len(data) >= 4 && data[0] == 0x1A && data[1] == 0x45 && data[2] == 0xDF && data[3] == 0xA3 {
        return "video/webm"
    }
    return ""
}

@(private="file")
_configure_video :: proc(d: ^_MF_Decoder) -> bool {
    if d.reader->SetStreamSelection(MF_SOURCE_READER_FIRST_VIDEO_STREAM, true) < 0 do return false
    wanted: ^IMFMediaType
    if MFCreateMediaType(&wanted) < 0 do return false
    defer com_release(wanted)
    wanted->SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Video)
    wanted->SetGUID(&MF_MT_SUBTYPE, &MFVideoFormat_NV12)
    if d.reader->SetCurrentMediaType(MF_SOURCE_READER_FIRST_VIDEO_STREAM, nil, wanted) < 0 {
        d.reader->SetStreamSelection(MF_SOURCE_READER_FIRST_VIDEO_STREAM, false)
        return false
    }
    if !_read_video_format(d) do return false
    d.width, d.height = _display_size(d)
    return d.width > 0 && d.height > 0
}

@(private="file")
_display_size :: proc(d: ^_MF_Decoder) -> (width, height: int) {
    current: ^IMFMediaType
    if d.reader->GetCurrentMediaType(MF_SOURCE_READER_FIRST_VIDEO_STREAM, &current) < 0 do return d.coded_width, d.coded_height
    defer com_release(current)
    for key in ([]^GUID{&MF_MT_MINIMUM_DISPLAY_APERTURE, &MF_MT_GEOMETRIC_APERTURE}) {
        area: MFVideoArea
        if current->GetBlob(key, &area, size_of(area), nil) < 0 do continue
        if area.width <= 0 || area.height <= 0 do continue
        return min(int(area.width), d.coded_width), min(int(area.height), d.coded_height)
    }
    return d.coded_width, d.coded_height
}

@(private="file")
_read_video_format :: proc(d: ^_MF_Decoder) -> bool {
    current: ^IMFMediaType
    if d.reader->GetCurrentMediaType(MF_SOURCE_READER_FIRST_VIDEO_STREAM, &current) < 0 do return false
    defer com_release(current)
    size: u64
    if current->GetUINT64(&MF_MT_FRAME_SIZE, &size) < 0 do return false
    d.coded_width = int(size >> 32)
    d.coded_height = int(size & 0xFFFFFFFF)
    stride: u32
    if current->GetUINT32(&MF_MT_DEFAULT_STRIDE, &stride) >= 0 {
        d.stride = abs(int(i32(stride)))
    } else {
        d.stride = d.coded_width
    }
    matrix_code, range_code: u32
    current->GetUINT32(&MF_MT_YUV_MATRIX, &matrix_code)
    current->GetUINT32(&MF_MT_VIDEO_NOMINAL_RANGE, &range_code)
    bt709 := matrix_code == MFVideoTransferMatrix_BT709 || (matrix_code != MFVideoTransferMatrix_BT601 && d.coded_height >= 720)
    full := range_code == MFNominalRange_0_255
    switch {
    case bt709 && full: d.color_matrix = .BT709_Full
    case bt709:         d.color_matrix = .BT709
    case full:          d.color_matrix = .BT601_Full
    case:               d.color_matrix = .BT601
    }
    return d.coded_width >= d.width && d.coded_height >= d.height
}

@(private="file")
_configure_audio :: proc(d: ^_MF_Decoder, info: ^Info) -> bool {
    if d.reader->SetStreamSelection(MF_SOURCE_READER_FIRST_AUDIO_STREAM, true) < 0 do return false
    wanted: ^IMFMediaType
    if MFCreateMediaType(&wanted) < 0 do return false
    defer com_release(wanted)
    wanted->SetGUID(&MF_MT_MAJOR_TYPE, &MFMediaType_Audio)
    wanted->SetGUID(&MF_MT_SUBTYPE, &MFAudioFormat_Float)
    if d.reader->SetCurrentMediaType(MF_SOURCE_READER_FIRST_AUDIO_STREAM, nil, wanted) < 0 {
        d.reader->SetStreamSelection(MF_SOURCE_READER_FIRST_AUDIO_STREAM, false)
        return false
    }
    current: ^IMFMediaType
    if d.reader->GetCurrentMediaType(MF_SOURCE_READER_FIRST_AUDIO_STREAM, &current) < 0 do return false
    defer com_release(current)
    channels, rate: u32
    current->GetUINT32(&MF_MT_AUDIO_NUM_CHANNELS, &channels)
    current->GetUINT32(&MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate)
    if channels == 0 || rate == 0 do return false
    info.channels = int(channels)
    info.sample_rate = int(rate)
    return true
}

@(private="file")
_find_streams :: proc(d: ^_MF_Decoder) {
    for index in u32(0) ..< 64 {
        selected: win32.BOOL
        if d.reader->GetStreamSelection(index, &selected) < 0 do break
        if !selected do continue
        current: ^IMFMediaType
        if d.reader->GetCurrentMediaType(index, &current) < 0 do continue
        major: GUID
        current->GetMajorType(&major)
        com_release(current)
        if major == MFMediaType_Video do d.video_stream = index
        if major == MFMediaType_Audio do d.audio_stream = index
    }
}

@(private="file")
_mf_read :: proc(decoder: rawptr, frame: Planes, packet: ^Packet) -> Error {
    d := cast(^_MF_Decoder)decoder
    _release_held(d)
    packet.surface = nil
    for {
        if (!d.has_video || d.video_ended) && (!d.has_audio || d.audio_ended) {
            packet.kind = .End
            return .None
        }
        stream, flags: u32
        timestamp: i64
        sample: ^IMFSample
        if d.reader->ReadSample(MF_SOURCE_READER_ANY_STREAM, 0, &stream, &flags, &timestamp, &sample) < 0 {
            return .Decode_Failed
        }
        defer com_release(sample)
        if flags & MF_SOURCE_READERF_ERROR != 0 do return .Decode_Failed
        is_video := d.has_video && stream == d.video_stream
        if flags & MF_SOURCE_READERF_ENDOFSTREAM != 0 {
            if is_video {
                d.video_ended = true
            } else {
                d.audio_ended = true
            }
        }
        if is_video && flags & MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED != 0 {
            if !_read_video_format(d) do return .Decode_Failed
        }
        if sample == nil do continue

        if is_video && d.ctx != nil && _hold_surface(d, sample, packet) {
            packet.time = f64(timestamp) / 10_000_000
            packet.kind = .Video
            return .None
        }
        buffer: ^IMFMediaBuffer
        if sample->ConvertToContiguousBuffer(&buffer) < 0 do return .Decode_Failed
        defer com_release(buffer)
        packet.time = f64(timestamp) / 10_000_000
        if is_video {
            if !_copy_planes(d, buffer, frame) do return .Decode_Failed
            packet.kind = .Video
            return .None
        }

        data: [^]u8
        max_length, length: u32
        if buffer->Lock(&data, &max_length, &length) < 0 do return .Decode_Failed
        defer buffer->Unlock()
        count := int(length) / size_of(f32)
        resize(&d.samples, count)
        copy(d.samples[:], ([^]f32)(data)[:count])
        packet.samples = d.samples[:]
        packet.kind = .Audio
        return .None
    }
}

@(private="file")
_copy_planes :: proc(d: ^_MF_Decoder, buffer: ^IMFMediaBuffer, frame: Planes) -> bool {
    data: [^]u8
    pitch := d.stride
    surface: ^IMF2DBuffer
    if buffer->QueryInterface(&IID_IMF2DBuffer, cast(^rawptr)&surface) >= 0 {
        defer com_release(surface)
        signed_pitch: i32
        if surface->Lock2D(&data, &signed_pitch) < 0 do return false
        defer surface->Unlock2D()
        if signed_pitch <= 0 do return false
        return _copy_nv12(d, data, int(signed_pitch), frame)
    }
    max_length, length: u32
    if buffer->Lock(&data, &max_length, &length) < 0 do return false
    defer buffer->Unlock()
    if pitch * d.coded_height * 3 / 2 > int(length) do return false
    return _copy_nv12(d, data, pitch, frame)
}

@(private="file")
_copy_nv12 :: proc(d: ^_MF_Decoder, data: [^]u8, pitch: int, frame: Planes) -> bool {
    chroma_width, chroma_height := chroma_size(d.width, d.height)
    if len(frame.y) < d.width * d.height || len(frame.uv) < chroma_width * chroma_height * 2 do return false
    for y in 0 ..< d.height {
        copy(frame.y[y * d.width:][:d.width], data[y * pitch:][:d.width])
    }
    chroma := data[pitch * d.coded_height:]
    row := chroma_width * 2
    for y in 0 ..< chroma_height {
        copy(frame.uv[y * row:][:row], chroma[y * pitch:][:row])
    }
    return true
}

@(private="file")
_release_held :: proc(d: ^_MF_Decoder) {
    com_release(d.held_surface)
    com_release(d.held)
    d.held_surface = nil
    d.held = nil
}

@(private="file")
_hold_surface :: proc(d: ^_MF_Decoder, sample: ^IMFSample, packet: ^Packet) -> bool {
    buffer: ^IMFMediaBuffer
    if sample->GetBufferByIndex(0, &buffer) < 0 do return false
    defer com_release(buffer)
    dxgi_buffer: ^IMFDXGIBuffer
    if buffer->QueryInterface(&IID_IMFDXGIBuffer, cast(^rawptr)&dxgi_buffer) < 0 do return false
    defer com_release(dxgi_buffer)
    texture: ^d3d11.ITexture2D
    if dxgi_buffer->GetResource(d3d11.ITexture2D_UUID, cast(^rawptr)&texture) < 0 do return false
    desc: d3d11.TEXTURE2D_DESC
    texture->GetDesc(&desc)
    index: u32
    if desc.Format != .NV12 || dxgi_buffer->GetSubresourceIndex(&index) < 0 {
        com_release(texture)
        return false
    }
    sample->AddRef()
    d.held = sample
    d.held_surface = texture
    packet.surface = texture
    packet.subresource = index
    return true
}

@(private="file")
_mf_copy_surface :: proc(decoder: rawptr, packet: ^Packet, target: ^rawptr) -> bool {
    d := cast(^_MF_Decoder)decoder
    if d.ctx == nil || packet.surface == nil do return false
    width := u32(d.width + 1) &~ 1
    height := u32(d.height + 1) &~ 1
    if target^ == nil {
        desc := d3d11.TEXTURE2D_DESC {
            Width      = width,
            Height     = height,
            MipLevels  = 1,
            ArraySize  = 1,
            Format     = .NV12,
            SampleDesc = {Count = 1},
            Usage      = .DEFAULT,
            BindFlags  = {.SHADER_RESOURCE},
        }
        texture: ^d3d11.ITexture2D
        if d.device->CreateTexture2D(&desc, nil, &texture) < 0 do return false
        target^ = texture
    }
    box := d3d11.BOX {
        right  = width,
        bottom = height,
        back   = 1,
    }
    d.ctx->CopySubresourceRegion(cast(^d3d11.IResource)target^, 0, 0, 0, 0, cast(^d3d11.IResource)packet.surface, packet.subresource, &box)
    return true
}

@(private="file")
_mf_seek :: proc(decoder: rawptr, seconds: f64) -> Error {
    d := cast(^_MF_Decoder)decoder
    position := PROPVARIANT {
        vt    = VT_I8,
        value = u64(i64(seconds * 10_000_000)),
    }
    if d.reader->SetCurrentPosition(&GUID_NULL, &position) < 0 do return .Decode_Failed
    d.video_ended = false
    d.audio_ended = false
    return .None
}

@(private="file")
_mf_close :: proc(decoder: rawptr) {
    d := cast(^_MF_Decoder)decoder
    if d == nil do return
    _release_held(d)
    com_release(d.reader)
    com_release(d.ctx)
    com_release(d.manager)
    delete(d.samples)
    free(d)
    MFShutdown()
    win32.CoUninitialize()
}
