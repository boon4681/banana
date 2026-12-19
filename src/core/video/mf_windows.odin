#+build windows
package core_video

import win32 "core:sys/windows"

foreign import mfplat "system:mfplat.lib"
foreign import mfreadwrite "system:mfreadwrite.lib"
foreign import shlwapi "system:shlwapi.lib"

GUID :: win32.GUID
HRESULT :: win32.HRESULT

MF_VERSION :: 0x00020070
MFSTARTUP_LITE :: 1

MF_SOURCE_READER_FIRST_VIDEO_STREAM :: 0xFFFFFFFC
MF_SOURCE_READER_FIRST_AUDIO_STREAM :: 0xFFFFFFFD
MF_SOURCE_READER_ALL_STREAMS        :: 0xFFFFFFFE
MF_SOURCE_READER_ANY_STREAM         :: 0xFFFFFFFE
MF_SOURCE_READER_MEDIASOURCE        :: 0xFFFFFFFF

MF_SOURCE_READERF_ERROR                   :: 0x1
MF_SOURCE_READERF_ENDOFSTREAM             :: 0x2
MF_SOURCE_READERF_CURRENTMEDIATYPECHANGED :: 0x20

VT_I8 :: 20

MFVideoTransferMatrix_BT709 :: 1
MFVideoTransferMatrix_BT601 :: 2
MFNominalRange_0_255 :: 1

MF_E_NO_MORE_TYPES :: HRESULT(-1072875847)

IID_IMFAttributes                   := GUID{0x2cd2d921, 0xc447, 0x44a7, {0xa1, 0x3c, 0x4a, 0xda, 0xbf, 0xc2, 0x47, 0xe3}}
MFMediaType_Video                   := GUID{0x73646976, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}}
MFMediaType_Audio                   := GUID{0x73647561, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}}
MFVideoFormat_NV12                  := GUID{0x3231564e, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}}
IID_IMF2DBuffer                     := GUID{0x7dc9d5f9, 0x9ed9, 0x44ec, {0x9b, 0xbf, 0x06, 0x00, 0xbb, 0x58, 0x9f, 0xbb}}
MF_MT_YUV_MATRIX                    := GUID{0x3e23d450, 0x2c75, 0x4d25, {0xa0, 0x0e, 0xb9, 0x16, 0x70, 0xd1, 0x23, 0x27}}
MF_MT_VIDEO_NOMINAL_RANGE           := GUID{0xc21b8ee5, 0xb956, 0x4071, {0x8d, 0xaf, 0x32, 0x5e, 0xdf, 0x5c, 0xab, 0x11}}
MFAudioFormat_Float                 := GUID{0x00000003, 0x0000, 0x0010, {0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}}
MF_MT_MAJOR_TYPE                    := GUID{0x48eba18e, 0xf8c9, 0x4687, {0xbf, 0x11, 0x0a, 0x74, 0xc9, 0xf9, 0x6a, 0x8f}}
MF_MT_SUBTYPE                       := GUID{0xf7e34c9a, 0x42e8, 0x4714, {0xb7, 0x4b, 0xcb, 0x29, 0xd7, 0x2c, 0x35, 0xe5}}
MF_MT_FRAME_SIZE                    := GUID{0x1652c33d, 0xd6b2, 0x4012, {0xb8, 0x34, 0x72, 0x03, 0x08, 0x49, 0xa3, 0x7d}}
MF_MT_MINIMUM_DISPLAY_APERTURE      := GUID{0xd7388766, 0x18fe, 0x48c6, {0xa1, 0x77, 0xee, 0x89, 0x48, 0x67, 0xc8, 0xc4}}
MF_MT_GEOMETRIC_APERTURE            := GUID{0x66758743, 0x7e5f, 0x400d, {0x98, 0x0a, 0xaa, 0x85, 0x96, 0xc8, 0x56, 0x96}}
MF_MT_DEFAULT_STRIDE                := GUID{0x644b4e48, 0x1e02, 0x4516, {0xb0, 0xeb, 0xc0, 0x1c, 0xa9, 0xd4, 0x9a, 0xc6}}
MF_MT_AUDIO_NUM_CHANNELS            := GUID{0x37e48bf5, 0x645e, 0x4c5b, {0x89, 0xde, 0xad, 0xa9, 0xe2, 0x9b, 0x69, 0x6a}}
MF_MT_AUDIO_SAMPLES_PER_SECOND      := GUID{0x5faeeae7, 0x0290, 0x4c31, {0x9e, 0x8a, 0xc5, 0x34, 0xf6, 0x8d, 0x9d, 0xba}}
MF_PD_DURATION                      := GUID{0x6c990d33, 0xbb8e, 0x477a, {0x85, 0x98, 0x0d, 0x5d, 0x96, 0xfc, 0xd8, 0x8a}}
MF_BYTESTREAM_CONTENT_TYPE          := GUID{0xfc358289, 0x3cb6, 0x460c, {0xa4, 0x24, 0xb6, 0x68, 0x12, 0x60, 0x37, 0x5a}}
MF_SOURCE_READER_ENABLE_VIDEO_PROCESSING := GUID{0xfb394f3d, 0xccf1, 0x42ee, {0xbb, 0xb3, 0xf9, 0xb8, 0x45, 0xd5, 0x68, 0x1d}}
MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING := GUID{0x0f81da2c, 0xb537, 0x4672, {0xa8, 0xb2, 0xa6, 0x81, 0xb1, 0x73, 0x07, 0xa3}}
MF_SOURCE_READER_D3D_MANAGER        := GUID{0xec822da2, 0xe1e9, 0x4b29, {0xa0, 0xd8, 0x56, 0x3c, 0x71, 0x9f, 0x52, 0x69}}
MF_READWRITE_ENABLE_HARDWARE_TRANSFORMS := GUID{0xa634a91c, 0x822b, 0x41b9, {0xa4, 0x94, 0x4d, 0xe4, 0x64, 0x36, 0x12, 0xb0}}
IID_IMFDXGIBuffer                   := GUID{0xe7174cfa, 0x1c9e, 0x48b1, {0x88, 0x66, 0x62, 0x62, 0x26, 0xbf, 0xc2, 0x58}}
GUID_NULL                           := GUID{}

MFVideoArea :: struct {
    offset_x: [2]i16,
    offset_y: [2]i16,
    width:    i32,
    height:   i32,
}

PROPVARIANT :: struct {
    vt:        u16,
    reserved1: u16,
    reserved2: u16,
    reserved3: u16,
    value:     u64,
    extra:     u64,
}

IUnknown_VTable :: struct {
    QueryInterface: proc "system" (self: rawptr, riid: ^GUID, out: ^rawptr) -> HRESULT,
    AddRef:         proc "system" (self: rawptr) -> u32,
    Release:        proc "system" (self: rawptr) -> u32,
}

IUnknown :: struct {
    using vtable: ^IUnknown_VTable,
}

IMFAttributes_VTable :: struct {
    using unknown:      IUnknown_VTable,
    GetItem:            rawptr,
    GetItemType:        rawptr,
    CompareItem:        rawptr,
    Compare:            rawptr,
    GetUINT32:          proc "system" (self: rawptr, key: ^GUID, value: ^u32) -> HRESULT,
    GetUINT64:          proc "system" (self: rawptr, key: ^GUID, value: ^u64) -> HRESULT,
    GetDouble:          rawptr,
    GetGUID:            proc "system" (self: rawptr, key: ^GUID, value: ^GUID) -> HRESULT,
    GetStringLength:    rawptr,
    GetString:          rawptr,
    GetAllocatedString: rawptr,
    GetBlobSize:        rawptr,
    GetBlob:            proc "system" (self: rawptr, key: ^GUID, buffer: rawptr, size: u32, written: ^u32) -> HRESULT,
    GetAllocatedBlob:   rawptr,
    GetUnknown:         rawptr,
    SetItem:            rawptr,
    DeleteItem:         rawptr,
    DeleteAllItems:     rawptr,
    SetUINT32:          proc "system" (self: rawptr, key: ^GUID, value: u32) -> HRESULT,
    SetUINT64:          rawptr,
    SetDouble:          rawptr,
    SetGUID:            proc "system" (self: rawptr, key: ^GUID, value: ^GUID) -> HRESULT,
    SetString:          proc "system" (self: rawptr, key: ^GUID, value: win32.wstring) -> HRESULT,
    SetBlob:            rawptr,
    SetUnknown:         proc "system" (self: rawptr, key: ^GUID, value: rawptr) -> HRESULT,
    LockStore:          rawptr,
    UnlockStore:        rawptr,
    GetCount:           rawptr,
    GetItemByIndex:     rawptr,
    CopyAllItems:       rawptr,
}

IMFAttributes :: struct {
    using vtable: ^IMFAttributes_VTable,
}

IMFMediaType_VTable :: struct {
    using attributes:   IMFAttributes_VTable,
    GetMajorType:       proc "system" (self: rawptr, major: ^GUID) -> HRESULT,
    IsCompressedFormat: rawptr,
    IsEqual:            rawptr,
    GetRepresentation:  rawptr,
    FreeRepresentation: rawptr,
}

IMFMediaType :: struct {
    using vtable: ^IMFMediaType_VTable,
}

IMFMediaBuffer_VTable :: struct {
    using unknown:    IUnknown_VTable,
    Lock:             proc "system" (self: rawptr, data: ^[^]u8, max_length: ^u32, current_length: ^u32) -> HRESULT,
    Unlock:           proc "system" (self: rawptr) -> HRESULT,
    GetCurrentLength: rawptr,
    SetCurrentLength: rawptr,
    GetMaxLength:     rawptr,
}

IMFMediaBuffer :: struct {
    using vtable: ^IMFMediaBuffer_VTable,
}

IMF2DBuffer_VTable :: struct {
    using unknown:        IUnknown_VTable,
    Lock2D:               proc "system" (self: rawptr, scanline0: ^[^]u8, pitch: ^i32) -> HRESULT,
    Unlock2D:             proc "system" (self: rawptr) -> HRESULT,
    GetScanline0AndPitch: rawptr,
    IsContiguousFormat:   rawptr,
    GetContiguousLength:  rawptr,
    ContiguousCopyTo:     rawptr,
    ContiguousCopyFrom:   rawptr,
}

IMF2DBuffer :: struct {
    using vtable: ^IMF2DBuffer_VTable,
}

IMFSample_VTable :: struct {
    using attributes:          IMFAttributes_VTable,
    GetSampleFlags:            rawptr,
    SetSampleFlags:            rawptr,
    GetSampleTime:             rawptr,
    SetSampleTime:             rawptr,
    GetSampleDuration:         rawptr,
    SetSampleDuration:         rawptr,
    GetBufferCount:            rawptr,
    GetBufferByIndex:          proc "system" (self: rawptr, index: u32, buffer: ^^IMFMediaBuffer) -> HRESULT,
    ConvertToContiguousBuffer: proc "system" (self: rawptr, buffer: ^^IMFMediaBuffer) -> HRESULT,
    AddBuffer:                 rawptr,
    RemoveBufferByIndex:       rawptr,
    RemoveAllBuffers:          rawptr,
    GetTotalLength:            rawptr,
    CopyToBuffer:              rawptr,
}

IMFSample :: struct {
    using vtable: ^IMFSample_VTable,
}

IMFDXGIBuffer_VTable :: struct {
    using unknown:       IUnknown_VTable,
    GetResource:         proc "system" (self: rawptr, riid: ^GUID, out: ^rawptr) -> HRESULT,
    GetSubresourceIndex: proc "system" (self: rawptr, index: ^u32) -> HRESULT,
    GetUnknown:          rawptr,
    SetUnknown:          rawptr,
}

IMFDXGIBuffer :: struct {
    using vtable: ^IMFDXGIBuffer_VTable,
}

IMFDXGIDeviceManager_VTable :: struct {
    using unknown:     IUnknown_VTable,
    CloseDeviceHandle: rawptr,
    GetVideoService:   rawptr,
    LockDevice:        rawptr,
    OpenDeviceHandle:  rawptr,
    ResetDevice:       proc "system" (self: rawptr, device: rawptr, reset_token: u32) -> HRESULT,
    TestDevice:        rawptr,
    UnlockDevice:      rawptr,
}

IMFDXGIDeviceManager :: struct {
    using vtable: ^IMFDXGIDeviceManager_VTable,
}

IMFSourceReader_VTable :: struct {
    using unknown:            IUnknown_VTable,
    GetStreamSelection:       proc "system" (self: rawptr, stream: u32, selected: ^win32.BOOL) -> HRESULT,
    SetStreamSelection:       proc "system" (self: rawptr, stream: u32, selected: win32.BOOL) -> HRESULT,
    GetNativeMediaType:       rawptr,
    GetCurrentMediaType:      proc "system" (self: rawptr, stream: u32, media_type: ^^IMFMediaType) -> HRESULT,
    SetCurrentMediaType:      proc "system" (self: rawptr, stream: u32, reserved: ^u32, media_type: ^IMFMediaType) -> HRESULT,
    SetCurrentPosition:       proc "system" (self: rawptr, time_format: ^GUID, position: ^PROPVARIANT) -> HRESULT,
    ReadSample:               proc "system" (self: rawptr, stream: u32, control: u32, actual: ^u32, flags: ^u32, timestamp: ^i64, sample: ^^IMFSample) -> HRESULT,
    Flush:                    rawptr,
    GetServiceForStream:      rawptr,
    GetPresentationAttribute: proc "system" (self: rawptr, stream: u32, key: ^GUID, value: ^PROPVARIANT) -> HRESULT,
}

IMFSourceReader :: struct {
    using vtable: ^IMFSourceReader_VTable,
}

@(default_calling_convention = "system")
foreign mfplat {
    MFStartup :: proc(version: u32, flags: u32) -> HRESULT ---
    MFShutdown :: proc() -> HRESULT ---
    MFCreateAttributes :: proc(attributes: ^^IMFAttributes, initial_size: u32) -> HRESULT ---
    MFCreateMediaType :: proc(media_type: ^^IMFMediaType) -> HRESULT ---
    MFCreateMFByteStreamOnStream :: proc(stream: ^IUnknown, byte_stream: ^^IUnknown) -> HRESULT ---
    MFCreateDXGIDeviceManager :: proc(reset_token: ^u32, manager: ^^IMFDXGIDeviceManager) -> HRESULT ---
}

@(default_calling_convention = "system")
foreign mfreadwrite {
    MFCreateSourceReaderFromURL :: proc(url: win32.wstring, attributes: ^IMFAttributes, reader: ^^IMFSourceReader) -> HRESULT ---
    MFCreateSourceReaderFromByteStream :: proc(byte_stream: ^IUnknown, attributes: ^IMFAttributes, reader: ^^IMFSourceReader) -> HRESULT ---
}

@(default_calling_convention = "system")
foreign shlwapi {
    SHCreateMemStream :: proc(data: [^]u8, size: u32) -> ^IUnknown ---
}

com_release :: proc(object: rawptr) {
    if object == nil do return
    unknown := cast(^IUnknown)object
    unknown->Release()
}
