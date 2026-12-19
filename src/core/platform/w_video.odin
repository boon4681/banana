package platform

import "src:core/render"

video_device :: proc(w: ^Window) -> rawptr {
    if w == nil do return nil
    when render.RENDERER_NAME == "d3d11" {
        prev := scoped_current(w)
        defer restore_current(prev)
        return render.d3d11_video_device()
    } else {
        return nil
    }
}

wrap_video_surface :: proc(w: ^Window, surface: rawptr, width, height: int) -> (luma, chroma: ^render.Image) {
    if w == nil || surface == nil do return nil, nil
    when render.RENDERER_NAME == "d3d11" {
        prev := scoped_current(w)
        luma_texture, chroma_texture := render.d3d11_wrap_nv12(surface, width, height)
        restore_current(prev)
        chroma_width, chroma_height := (width + 1) / 2, (height + 1) / 2
        luma = _wrapped_image(w, luma_texture, width, height, .R8)
        chroma = _wrapped_image(w, chroma_texture, chroma_width, chroma_height, .RG8)
        return
    } else {
        return nil, nil
    }
}

@(private="file")
_wrapped_image :: proc(w: ^Window, texture: render.Texture, width, height: int, format: render.Pixel_Format) -> ^render.Image {
    image := new(render.Image, w.allocator)
    image^ = render.Image {
        texture = texture,
        w       = u32(width),
        h       = u32(height),
        format  = format,
    }
    append(&w.images, image)
    return image
}
