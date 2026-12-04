#+build linux, darwin, freebsd, openbsd, netbsd
package platform

import "base:runtime"
import "core:c"
import "core:path/filepath"
import glfw "vendor:glfw"
import "src:core/events"
import "src:core/platform/file"

@(private = "file", thread_local)
_drop_context: runtime.Context

@(private = "file")
_handle :: proc(w: ^Window) -> glfw.WindowHandle {
    state: ^GLFW_STATE = auto_cast(w.platform_state)
    return state.handle if state != nil else nil
}

@(private = "file")
_enable :: proc(w: ^Window) -> bool {
    handle := _handle(w)
    if handle == nil do return false
    _drop_context = context
    glfw.SetDropCallback(handle, _on_drop)
    return true
}

@(private = "file")
_disable :: proc(w: ^Window) {
    if handle := _handle(w); handle != nil do glfw.SetDropCallback(handle, nil)
}

@(private = "file")
_on_drop :: proc "c" (handle: glfw.WindowHandle, count: c.int, paths: [^]cstring) {
    context = _drop_context
    w := cast(^Window)glfw.GetWindowUserPointer(handle)
    if w == nil || count <= 0 do return

    files := make([]file.File, int(count), context.temp_allocator)
    names := make([]string, int(count), context.temp_allocator)
    for i in 0 ..< int(count) {
        path := string(paths[i])
        names[i] = filepath.base(path)
        files[i] = file.register_path(path, names[i])
    }

    // same conversion as the cursor callback, or the point miss the node rects
    xpos, ypos := glfw.GetCursorPos(handle)
    fb_w, fb_h := glfw.GetFramebufferSize(handle)
    win_w, win_h := glfw.GetWindowSize(handle)
    sx := win_w > 0 ? f32(fb_w) / f32(win_w) : 1.0
    sy := win_h > 0 ? f32(fb_h) / f32(win_h) : 1.0
    cs, _ := glfw.GetWindowContentScale(handle)
    if cs <= 0 do cs = 1
    _file_drop(w, f32(xpos) * sx / cs, f32(ypos) * sy / cs, _drag_items(names), files, .All)
}

DROP :: Drop_Interface {
    enable  = _enable,
    disable = _disable,
}
