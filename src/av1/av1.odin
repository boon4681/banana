#+build !js
package av1

import "core:c"

when ODIN_OS == .Windows {
    foreign import av1 {
        "./libc/windows/av1.lib",
        "./libc/windows/dav1d.lib",
    }
} else when ODIN_OS == .Darwin {
    foreign import av1 {
        "./libc/macos/libav1.a",
        "./libc/macos/libdav1d.a",
    }
} else {
    foreign import av1 {
        "./libc/linux/libav1.a",
        "./libc/linux/libdav1d.a",
        "system:pthread",
        "system:m",
    }
}

Decoder :: struct {}

Read_Proc :: #type proc "c" (buffer: rawptr, length: c.size_t, user: rawptr) -> i64
Seek_Proc :: #type proc "c" (offset: i64, whence: c.int, user: rawptr) -> c.int
Tell_Proc :: #type proc "c" (user: rawptr) -> i64

SEEK_SET :: 0
SEEK_CUR :: 1
SEEK_END :: 2

IO :: struct {
    read: Read_Proc,
    seek: Seek_Proc,
    tell: Tell_Proc,
    user: rawptr,
}

Info :: struct {
    width:        i32,
    height:       i32,
    duration:     f64,
    has_video:    i32,
    has_audio:    i32,
    channels:     i32,
    sample_rate:  i32,
    color_matrix: i32,
}

Open_Error :: enum i32 {
    None,
    Not_Webm,
    No_Streams,
    Failed,
}

Kind :: enum i32 {
    None,
    Video,
    Audio,
    End,
}

Layout :: enum i32 {
    I400,
    I420,
    I422,
    I444,
}

Frame :: struct {
    kind:          Kind,
    time:          f64,
    planes:        [3][^]u8,
    strides:       [2]i64,
    width:         i32,
    height:        i32,
    bits:          i32,
    layout:        Layout,
    samples:       [^]f32,
    sample_frames: i32,
}

@(default_calling_convention = "c", link_prefix = "banana_av1_")
foreign av1 {
    open :: proc(io: ^IO, info: ^Info, error: ^Open_Error) -> ^Decoder ---
    read :: proc(decoder: ^Decoder, frame: ^Frame) -> i32 ---
    seek :: proc(decoder: ^Decoder, seconds: f64) -> i32 ---
    close :: proc(decoder: ^Decoder) ---
}
