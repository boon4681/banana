#+build darwin
package core_video

import "base:intrinsics"
import "core:os"
import "core:strings"
import NS "core:sys/darwin/Foundation"

AVF_DECODER :: Decoder_Interface {
    open            = _avf_open,
    read            = _avf_read,
    seek            = _avf_seek,
    close           = _avf_close,
    copy_surface    = _avf_copy_surface,
    release_surface = _avf_release_surface,
}

@(private="file")
CMTime :: struct {
    value:     i64,
    timescale: i32,
    flags:     u32,
    epoch:     i64,
}

@(private="file")
CMTimeRange :: struct {
    start:    CMTime,
    duration: CMTime,
}

@(private="file")
CGSize :: struct {
    width:  f64,
    height: f64,
}

@(private="file")
AudioStreamBasicDescription :: struct {
    sample_rate:       f64,
    format_id:         u32,
    format_flags:      u32,
    bytes_per_packet:  u32,
    frames_per_packet: u32,
    bytes_per_frame:   u32,
    channels:          u32,
    bits_per_channel:  u32,
    reserved:          u32,
}

@(private="file")
PIXEL_FORMAT_420V :: 0x34323076

@(private="file")
PIXEL_FORMAT_420F :: 0x34323066

@(private="file")
AUDIO_FORMAT_LINEAR_PCM :: 0x6c70636d

@(private="file")
READER_STATUS_FAILED :: 3

@(private="file")
LOCK_READ_ONLY :: 1

foreign import core_media "system:CoreMedia.framework"

foreign import core_video "system:CoreVideo.framework"

foreign import core_foundation "system:CoreFoundation.framework"

foreign import av_foundation "system:AVFoundation.framework"

@(private="file", default_calling_convention="c")
foreign core_media {
    kCMTimePositiveInfinity:                        CMTime
    kCMFormatDescriptionExtension_YCbCrMatrix:      rawptr
    kCMFormatDescriptionExtension_FullRangeVideo:   rawptr
    kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2:    rawptr

    CMTimeGetSeconds :: proc(time: CMTime) -> f64 ---
    CMTimeMakeWithSeconds :: proc(seconds: f64, timescale: i32) -> CMTime ---
    CMSampleBufferGetPresentationTimeStamp :: proc(buffer: rawptr) -> CMTime ---
    CMSampleBufferGetImageBuffer :: proc(buffer: rawptr) -> rawptr ---
    CMSampleBufferGetDataBuffer :: proc(buffer: rawptr) -> rawptr ---
    CMBlockBufferGetDataLength :: proc(buffer: rawptr) -> uint ---
    CMBlockBufferCopyDataBytes :: proc(buffer: rawptr, offset: uint, length: uint, destination: rawptr) -> i32 ---
    CMAudioFormatDescriptionGetStreamBasicDescription :: proc(description: rawptr) -> ^AudioStreamBasicDescription ---
    CMVideoFormatDescriptionGetPresentationDimensions :: proc(description: rawptr, use_pixel_aspect_ratio: b8, use_clean_aperture: b8) -> CGSize ---
    CMFormatDescriptionGetExtension :: proc(description: rawptr, key: rawptr) -> rawptr ---
}

@(private="file", default_calling_convention="c")
foreign core_video {
    kCVPixelBufferPixelFormatTypeKey: rawptr

    CVPixelBufferLockBaseAddress :: proc(buffer: rawptr, flags: u64) -> i32 ---
    CVPixelBufferUnlockBaseAddress :: proc(buffer: rawptr, flags: u64) -> i32 ---
    CVPixelBufferGetBaseAddressOfPlane :: proc(buffer: rawptr, plane: uint) -> [^]u8 ---
    CVPixelBufferGetBytesPerRowOfPlane :: proc(buffer: rawptr, plane: uint) -> uint ---
    CVPixelBufferGetWidth :: proc(buffer: rawptr) -> uint ---
    CVPixelBufferGetHeight :: proc(buffer: rawptr) -> uint ---
    CVPixelBufferGetPlaneCount :: proc(buffer: rawptr) -> uint ---
}

@(private="file", default_calling_convention="c")
foreign core_foundation {
    CFRelease :: proc(object: rawptr) ---
    CFEqual :: proc(a, b: rawptr) -> b8 ---
    CFBooleanGetValue :: proc(boolean: rawptr) -> b8 ---
}

@(private="file")
foreign av_foundation {
    AVMediaTypeVideo:            ^NS.String
    AVMediaTypeAudio:            ^NS.String
    AVFormatIDKey:               ^NS.String
    AVLinearPCMIsFloatKey:       ^NS.String
    AVLinearPCMBitDepthKey:      ^NS.String
    AVLinearPCMIsNonInterleaved: ^NS.String
    AVLinearPCMIsBigEndianKey:   ^NS.String
}

@(private="file", objc_class="AVURLAsset")
AVURLAsset :: struct {
    using _: NS.Object,
}

@(private="file", objc_class="AVAssetTrack")
AVAssetTrack :: struct {
    using _: NS.Object,
}

@(private="file", objc_class="AVAssetReader")
AVAssetReader :: struct {
    using _: NS.Object,
}

@(private="file", objc_class="AVAssetReaderTrackOutput")
AVAssetReaderTrackOutput :: struct {
    using _: NS.Object,
}

@(private="file", objc_class="NSValue")
NSValue :: struct {
    using _: NS.Object,
}

@(private="file")
_AVF_Decoder :: struct {
    temp_path:     string,
    asset:         ^AVURLAsset,
    video_track:   ^AVAssetTrack,
    audio_track:   ^AVAssetTrack,
    reader:        ^AVAssetReader,
    video_output:  ^AVAssetReaderTrackOutput,
    audio_output:  ^AVAssetReaderTrackOutput,
    pending_video: rawptr,
    pending_audio: rawptr,
    video_ended:   bool,
    audio_ended:   bool,
    full_range:    bool,
    width:         int,
    height:        int,
    samples:       [dynamic]f32,
}

@(private="file")
_avf_open :: proc(source: Source, device: rawptr) -> (decoder: rawptr, info: Info, err: Error) {
    NS.scoped_autoreleasepool()
    d := new(_AVF_Decoder)
    path: string
    switch s in source {
    case string:
        path = s
    case []u8:
        if len(s) == 0 {
            free(d)
            return nil, {}, .Empty_Input
        }
        d.temp_path = _write_temp(s)
        path = d.temp_path
    }
    if len(path) == 0 {
        _avf_close(d)
        return nil, {}, .Empty_Input if d.temp_path == "" else .File_Read_Failed
    }
    if !os.exists(path) {
        _avf_close(d)
        return nil, {}, .File_Read_Failed
    }

    ns_path := NS.String.alloc()->initWithOdinString(path)
    defer ns_path->release()
    url := NS.URL.alloc()->initFileURLWithPath(ns_path)
    defer url->release()
    d.asset = intrinsics.objc_send(^AVURLAsset, AVURLAsset, "URLAssetWithURL:options:", url, (^NS.Dictionary)(nil))
    if d.asset == nil {
        _avf_close(d)
        return nil, {}, .Unsupported_Container
    }
    d.asset->retain()

    d.video_track = _first_track(d.asset, AVMediaTypeVideo)
    d.audio_track = _first_track(d.asset, AVMediaTypeAudio)
    if d.video_track == nil && d.audio_track == nil {
        _avf_close(d)
        return nil, {}, .Unsupported_Container
    }

    info.color_matrix = .BT601
    if d.video_track != nil {
        description := _format_description(d.video_track)
        if description != nil {
            size := CMVideoFormatDescriptionGetPresentationDimensions(description, false, true)
            d.width = int(size.width)
            d.height = int(size.height)
            ycbcr := CMFormatDescriptionGetExtension(description, kCMFormatDescriptionExtension_YCbCrMatrix)
            full := CMFormatDescriptionGetExtension(description, kCMFormatDescriptionExtension_FullRangeVideo)
            d.full_range = full != nil && bool(CFBooleanGetValue(full))
            hd := d.height >= 720
            if ycbcr != nil do hd = bool(CFEqual(ycbcr, kCMFormatDescriptionYCbCrMatrix_ITU_R_709_2))
            switch {
            case hd && d.full_range: info.color_matrix = .BT709_Full
            case hd:                 info.color_matrix = .BT709
            case d.full_range:       info.color_matrix = .BT601_Full
            }
        }
        if d.width <= 0 || d.height <= 0 do d.video_track = nil
    }
    if d.audio_track != nil {
        description := _format_description(d.audio_track)
        format := CMAudioFormatDescriptionGetStreamBasicDescription(description) if description != nil else nil
        if format == nil || format.channels == 0 || format.sample_rate <= 0 {
            d.audio_track = nil
        } else {
            info.channels = int(format.channels)
            info.sample_rate = int(format.sample_rate)
        }
    }
    if d.video_track == nil && d.audio_track == nil {
        _avf_close(d)
        return nil, {}, .Unsupported_Codec
    }
    if !_start_reader(d, 0) {
        _avf_close(d)
        return nil, {}, .Unsupported_Codec
    }

    info.width = d.width
    info.height = d.height
    info.duration = _asset_duration(d.asset)
    info.has_video = d.video_track != nil
    info.has_audio = d.audio_track != nil
    return d, info, .None
}

@(private="file")
_write_temp :: proc(bytes: []u8) -> string {
    file, err := os.create_temp_file("", "banana-video-*.mp4")
    if err != nil do return ""
    path := strings.clone(os.name(file))
    _, write_err := os.write(file, bytes)
    os.close(file)
    if write_err != nil {
        os.remove(path)
        delete(path)
        return ""
    }
    return path
}

@(private="file")
_first_track :: proc(asset: ^AVURLAsset, media_type: ^NS.String) -> ^AVAssetTrack {
    tracks := intrinsics.objc_send(^NS.Array, asset, "tracksWithMediaType:", media_type)
    if tracks == nil || tracks->count() == 0 do return nil
    track := tracks->objectAs(0, ^AVAssetTrack)
    track->retain()
    return track
}

@(private="file")
_format_description :: proc(track: ^AVAssetTrack) -> rawptr {
    descriptions := intrinsics.objc_send(^NS.Array, track, "formatDescriptions")
    if descriptions == nil || descriptions->count() == 0 do return nil
    return descriptions->object(0)
}

@(private="file")
_asset_duration :: proc(asset: ^AVURLAsset) -> f64 {
    value := intrinsics.objc_send(^NSValue, asset, "valueForKey:", NS.AT("duration"))
    if value == nil do return 0
    duration: CMTime
    intrinsics.objc_send(nil, value, "getValue:size:", &duration, NS.UInteger(size_of(CMTime)))
    seconds := CMTimeGetSeconds(duration)
    return seconds if seconds == seconds && seconds > 0 else 0
}

@(private="file")
_start_reader :: proc(d: ^_AVF_Decoder, start: f64) -> bool {
    _stop_reader(d)
    error: ^NS.Error
    d.reader = intrinsics.objc_send(^AVAssetReader, AVAssetReader, "assetReaderWithAsset:error:", d.asset, &error)
    if d.reader == nil do return false
    d.reader->retain()
    if start > 0 {
        range := CMTimeRange {
            start    = CMTimeMakeWithSeconds(start, 600),
            duration = kCMTimePositiveInfinity,
        }
        intrinsics.objc_send(nil, d.reader, "setTimeRange:", range)
    }
    if d.video_track != nil {
        format := PIXEL_FORMAT_420F if d.full_range else PIXEL_FORMAT_420V
        keys := [?]^NS.Object{cast(^NS.Object)kCVPixelBufferPixelFormatTypeKey}
        values := [?]^NS.Object{NS.Number.numberWithI32(i32(format))}
        settings := NS.Dictionary.dictionaryWithObjects(&values[0], &keys[0], len(keys))
        d.video_output = _add_output(d.reader, d.video_track, settings)
        if d.video_output == nil do return false
    }
    if d.audio_track != nil {
        keys := [?]^NS.Object{
            AVFormatIDKey,
            AVLinearPCMIsFloatKey,
            AVLinearPCMBitDepthKey,
            AVLinearPCMIsNonInterleaved,
            AVLinearPCMIsBigEndianKey,
        }
        values := [?]^NS.Object{
            NS.Number.numberWithI32(AUDIO_FORMAT_LINEAR_PCM),
            NS.Number.numberWithBool(true),
            NS.Number.numberWithI32(32),
            NS.Number.numberWithBool(false),
            NS.Number.numberWithBool(false),
        }
        settings := NS.Dictionary.dictionaryWithObjects(&values[0], &keys[0], len(keys))
        d.audio_output = _add_output(d.reader, d.audio_track, settings)
        if d.audio_output == nil do return false
    }
    d.video_ended = d.video_output == nil
    d.audio_ended = d.audio_output == nil
    return intrinsics.objc_send(NS.BOOL, d.reader, "startReading")
}

@(private="file")
_add_output :: proc(reader: ^AVAssetReader, track: ^AVAssetTrack, settings: ^NS.Dictionary) -> ^AVAssetReaderTrackOutput {
    output := intrinsics.objc_send(^AVAssetReaderTrackOutput, AVAssetReaderTrackOutput, "assetReaderTrackOutputWithTrack:outputSettings:", track, settings)
    if output == nil do return nil
    intrinsics.objc_send(nil, output, "setAlwaysCopiesSampleData:", NS.BOOL(false))
    if !intrinsics.objc_send(NS.BOOL, reader, "canAddOutput:", output) do return nil
    intrinsics.objc_send(nil, reader, "addOutput:", output)
    output->retain()
    return output
}

@(private="file")
_stop_reader :: proc(d: ^_AVF_Decoder) {
    if d.pending_video != nil do CFRelease(d.pending_video)
    if d.pending_audio != nil do CFRelease(d.pending_audio)
    d.pending_video = nil
    d.pending_audio = nil
    if d.reader != nil {
        intrinsics.objc_send(nil, d.reader, "cancelReading")
        d.reader->release()
    }
    if d.video_output != nil do d.video_output->release()
    if d.audio_output != nil do d.audio_output->release()
    d.reader = nil
    d.video_output = nil
    d.audio_output = nil
}

@(private="file")
_avf_read :: proc(decoder: rawptr, frame: Planes, packet: ^Packet) -> Error {
    NS.scoped_autoreleasepool()
    d := cast(^_AVF_Decoder)decoder
    packet.surface = nil
    for {
        if d.pending_video == nil && !d.video_ended {
            d.pending_video = intrinsics.objc_send(rawptr, d.video_output, "copyNextSampleBuffer")
            d.video_ended = d.pending_video == nil
        }
        if d.pending_audio == nil && !d.audio_ended {
            d.pending_audio = intrinsics.objc_send(rawptr, d.audio_output, "copyNextSampleBuffer")
            d.audio_ended = d.pending_audio == nil
        }
        if d.pending_video == nil && d.pending_audio == nil {
            if intrinsics.objc_send(int, d.reader, "status") == READER_STATUS_FAILED do return .Decode_Failed
            packet.kind = .End
            return .None
        }

        take_video := d.pending_video != nil
        if take_video && d.pending_audio != nil {
            video_time := CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(d.pending_video))
            audio_time := CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(d.pending_audio))
            take_video = video_time <= audio_time
        }
        sample := d.pending_video if take_video else d.pending_audio
        if take_video {
            d.pending_video = nil
        } else {
            d.pending_audio = nil
        }
        defer CFRelease(sample)
        packet.time = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sample))

        if take_video {
            image := CMSampleBufferGetImageBuffer(sample)
            if image == nil do continue
            if !_copy_pixel_buffer(d, image, frame) do return .Decode_Failed
            packet.kind = .Video
            return .None
        }

        block := CMSampleBufferGetDataBuffer(sample)
        if block == nil do continue
        length := CMBlockBufferGetDataLength(block)
        count := int(length) / size_of(f32)
        if count == 0 do continue
        resize(&d.samples, count)
        if CMBlockBufferCopyDataBytes(block, 0, uint(count * size_of(f32)), raw_data(d.samples)) != 0 do return .Decode_Failed
        packet.samples = d.samples[:]
        packet.kind = .Audio
        return .None
    }
}

@(private="file")
_copy_pixel_buffer :: proc(d: ^_AVF_Decoder, image: rawptr, frame: Planes) -> bool #no_bounds_check {
    chroma_width, chroma_height := chroma_size(d.width, d.height)
    if len(frame.y) < d.width * d.height || len(frame.uv) < chroma_width * chroma_height * 2 do return false
    if CVPixelBufferGetPlaneCount(image) < 2 do return false
    if CVPixelBufferLockBaseAddress(image, LOCK_READ_ONLY) != 0 do return false
    defer CVPixelBufferUnlockBaseAddress(image, LOCK_READ_ONLY)
    width := min(d.width, int(CVPixelBufferGetWidth(image)))
    height := min(d.height, int(CVPixelBufferGetHeight(image)))
    luma := CVPixelBufferGetBaseAddressOfPlane(image, 0)
    chroma := CVPixelBufferGetBaseAddressOfPlane(image, 1)
    if luma == nil || chroma == nil do return false
    luma_stride := int(CVPixelBufferGetBytesPerRowOfPlane(image, 0))
    chroma_stride := int(CVPixelBufferGetBytesPerRowOfPlane(image, 1))
    for y in 0 ..< height {
        copy(frame.y[y * d.width:][:width], luma[y * luma_stride:][:width])
    }
    row_bytes := min(chroma_width, (width + 1) / 2) * 2
    for y in 0 ..< min(chroma_height, (height + 1) / 2) {
        copy(frame.uv[y * chroma_width * 2:][:row_bytes], chroma[y * chroma_stride:][:row_bytes])
    }
    return true
}

@(private="file")
_avf_seek :: proc(decoder: rawptr, seconds: f64) -> Error {
    NS.scoped_autoreleasepool()
    d := cast(^_AVF_Decoder)decoder
    return .None if _start_reader(d, max(seconds, 0)) else .Decode_Failed
}

@(private="file")
_avf_close :: proc(decoder: rawptr) {
    d := cast(^_AVF_Decoder)decoder
    if d == nil do return
    _stop_reader(d)
    if d.video_track != nil do d.video_track->release()
    if d.audio_track != nil do d.audio_track->release()
    if d.asset != nil do d.asset->release()
    if d.temp_path != "" {
        os.remove(d.temp_path)
        delete(d.temp_path)
    }
    delete(d.samples)
    free(d)
}

@(private="file")
_avf_copy_surface :: proc(decoder: rawptr, packet: ^Packet, target: ^rawptr) -> bool {
    return false
}

@(private="file")
_avf_release_surface :: proc(surface: rawptr) {
}
