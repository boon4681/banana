#+build js
package platform

import "src:core/render"
import "src:polyfill"

update_video_image :: proc(w: ^Window, image: ^^render.Image, surface: rawptr, width, height: int) -> bool {
    if w == nil || surface == nil || width <= 0 || height <= 0 do return false
    if image^ != nil && (int(image^.w) != width || int(image^.h) != height) {
        free_image(w, image^)
        image^ = nil
    }
    prev := scoped_current(w)
    defer restore_current(prev)
    if image^ == nil {
        created := new(render.Image, w.allocator)
        created^ = render.Image {
            w      = u32(width),
            h      = u32(height),
            format = .RGBA8,
        }
        created.texture = render.RENDERER.create_texture(nil, width, height, .RGBA8)
        append(&w.images, created)
        image^ = created
    }
    when render.RENDERER_NAME == "webgl" {
        if !render.webgl_bind_texture(image^.texture) do return false
        return polyfill.web_video_upload(u32(uintptr(surface)), canvas_id(w))
    }
    return false
}
