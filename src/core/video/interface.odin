package core_video

Source :: union {
    string,
    []u8,
}

Error :: enum {
    None,
    Empty_Input,
    File_Read_Failed,
    Unsupported_Container,
    Unsupported_Codec,
    Decode_Failed,
    Audio_Device_Failed,
}

Color_Matrix :: enum u32 {
    BT601,
    BT709,
    BT601_Full,
    BT709_Full,
}

Info :: struct {
    width:        int,
    height:       int,
    duration:     f64,
    has_video:    bool,
    has_audio:    bool,
    sample_rate:  int,
    channels:     int,
    color_matrix: Color_Matrix,
}

State :: enum {
    Opening,
    Ready,
    Failed,
}

Frame :: struct {
    planes:  Planes,
    bgra:    []u8,
    surface: rawptr,
}

Output :: enum {
    BGRA,
    NV12,
    Texture,
}

Planes :: struct {
    y:  []u8,
    uv: []u8,
}

Packet_Kind :: enum {
    None,
    Video,
    Audio,
    End,
}

Packet :: struct {
    kind:        Packet_Kind,
    time:        f64,
    samples:     []f32,
    surface:     rawptr,
    subresource: u32,
}

Decoder_Interface :: struct {
    open:            proc(source: Source, device: rawptr) -> (decoder: rawptr, info: Info, err: Error),
    read:            proc(decoder: rawptr, frame: Planes, packet: ^Packet) -> Error,
    seek:            proc(decoder: rawptr, seconds: f64) -> Error,
    close:           proc(decoder: rawptr),
    copy_surface:    proc(decoder: rawptr, packet: ^Packet, target: ^rawptr) -> bool,
    release_surface: proc(surface: rawptr),
}

chroma_size :: proc(width, height: int) -> (w, h: int) {
    return (width + 1) / 2, (height + 1) / 2
}

planes_make :: proc(width, height: int) -> Planes {
    cw, ch := chroma_size(width, height)
    return Planes {
        y  = make([]u8, width * height),
        uv = make([]u8, cw * ch * 2),
    }
}

planes_delete :: proc(planes: Planes) {
    delete(planes.y)
    delete(planes.uv)
}
