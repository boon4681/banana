package platform

import "base:runtime"
import "core:c"
import "src:core/common"
import "src:core/render"
import webp "src:webp"
import stbi "vendor:stb/image"

Image_Error :: enum {
    None,
    Empty_Input,
    Input_Too_Large,
    File_Read_Failed,
    Decode_Failed,
    Invalid_Dimensions,
    Allocation_Failed,
}

Image_Frame :: struct {
    image: ^render.Image,
    delay: f32, // seconds to hold this frame
}

// Decoder used by file loading, browser fetches, and embedded assets. The result is always RGBA8.
load_image_from_bytes :: proc(w: ^Window, encoded: []u8) -> (image: ^render.Image, err: Image_Error) {
    if w == nil do return nil, .Decode_Failed
    if len(encoded) == 0 do return nil, .Empty_Input
    if len(encoded) > int(max(c.int)) do return nil, .Input_Too_Large

    if _is_webp(encoded) do return _load_webp(w, encoded)

    x, y, source_channels: c.int
    decoded := stbi.load_from_memory(
        raw_data(encoded),
        c.int(len(encoded)),
        &x,
        &y,
        &source_channels,
        4,
    )
    if decoded == nil do return nil, .Decode_Failed
    defer stbi.image_free(decoded)

    width, height := int(x), int(y)
    if width <= 0 || height <= 0 do return nil, .Invalid_Dimensions
    if width > max(int) / height / 4 do return nil, .Invalid_Dimensions

    byte_count := width * height * 4
    image = new(render.Image, w.allocator)
    when render.RENDERER_NAME != "nil" {
        prev := scoped_current(w)
        tex := render.RENDERER.create_texture(decoded[:byte_count], width, height, .RGBA8)
        restore_current(prev)
        image^ = render.Image {
            texture = tex,
            w       = u32(width),
            h       = u32(height),
            format  = .RGBA8,
        }
    } else {
        pixels, alloc_err := make([]u8, byte_count, w.allocator)
        if alloc_err != nil {
            runtime.mem_free(image, w.allocator)
            return nil, .Allocation_Failed
        }
        copy(pixels, decoded[:byte_count])
        image^ = render.Image {
            data   = pixels,
            w      = u32(width),
            h      = u32(height),
            format = .RGBA8,
        }
    }
    append(&w.images, image)
    return image, .None
}

@(private="file")
_load_webp :: proc(w: ^Window, encoded: []u8) -> (image: ^render.Image, err: Image_Error) {
    x, y: c.int
    if webp.decode(raw_data(encoded), c.int(len(encoded)), nil, 0, &x, &y) != 1 do return nil, .Decode_Failed

    width, height := int(x), int(y)
    if width <= 0 || height <= 0 do return nil, .Invalid_Dimensions
    if width > max(int) / height / 4 do return nil, .Invalid_Dimensions

    byte_count := width * height * 4
    pixels, alloc_err := make([]u8, byte_count, w.allocator)
    if alloc_err != nil do return nil, .Allocation_Failed
    if webp.decode(raw_data(encoded), c.int(len(encoded)), raw_data(pixels), c.size_t(byte_count), &x, &y) != 1 {
        delete(pixels, w.allocator)
        return nil, .Decode_Failed
    }

    image = new(render.Image, w.allocator)
    when render.RENDERER_NAME != "nil" {
        prev := scoped_current(w)
        tex := render.RENDERER.create_texture(pixels, width, height, .RGBA8)
        restore_current(prev)
        delete(pixels, w.allocator)
        image^ = render.Image {
            texture = tex,
            w       = u32(width),
            h       = u32(height),
            format  = .RGBA8,
        }
    } else {
        image^ = render.Image {
            data   = pixels,
            w      = u32(width),
            h      = u32(height),
            format = .RGBA8,
        }
    }
    append(&w.images, image)
    return image, .None
}

create_image_from_pixels :: proc(w: ^Window, pixels: []u8, width, height: int, format: render.Pixel_Format) -> ^render.Image {
    if w == nil || width <= 0 || height <= 0 do return nil
    if len(pixels) < width * height * render.pixel_size(format) do return nil
    image := new(render.Image, w.allocator)
    image^ = render.Image {
        w      = u32(width),
        h      = u32(height),
        format = format,
    }
    when render.RENDERER_NAME != "nil" {
        prev := scoped_current(w)
        image.texture = render.RENDERER.create_texture(pixels, width, height, format)
        restore_current(prev)
    }
    append(&w.images, image)
    return image
}

update_image_pixels :: proc(w: ^Window, image: ^render.Image, pixels: []u8) {
    if w == nil || image == nil do return
    width, height := int(image.w), int(image.h)
    if len(pixels) < width * height * render.pixel_size(image.format) do return
    when render.RENDERER_NAME != "nil" {
        prev := scoped_current(w)
        defer restore_current(prev)
        rect := common.Rect{0, 0, f32(width), f32(height)}
        if !render.RENDERER.update_texture(image.texture, pixels, rect) {
            render.RENDERER.unload_image(image)
            image.texture = render.RENDERER.create_texture(pixels, width, height, image.format)
        }
    }
}

// Releases GPU texture, keeping its CPU pixels.
// Used when frame contents are overwritten in place and must be re-uploaded.
free_image_texture :: proc(w: ^Window, image: ^render.Image) {
    if w == nil || image == nil do return
    if image.texture == render.INVALID_TEXTURE do return
    prev := scoped_current(w)
    defer restore_current(prev)
    render.RENDERER.unload_image(image)
}

// Releases one image owned by this window.
// The window is made current before releasing a resident GPU texture.
free_image :: proc(w: ^Window, image: ^render.Image) -> bool {
    if w == nil || image == nil do return false
    for owned, i in w.images {
        if owned != image do continue
        prev := scoped_current(w)
        defer restore_current(prev)
        _free_image(image, w.allocator)
        unordered_remove(&w.images, i)
        return true
    }
    return false
}

@(private)
_free_image :: proc(image: ^render.Image, allocator: runtime.Allocator) {
    if image == nil do return
    if image.texture != render.INVALID_TEXTURE {
        render.RENDERER.unload_image(image)
    }
    delete(image.data, allocator)
    runtime.mem_free(image, allocator)
}
