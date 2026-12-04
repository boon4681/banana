#+build js
package platform

import "src:core/events"
import "src:core/platform/file"
import "src:polyfill"

@(private = "file")
_drop_window: ^Window

@(private = "file")
_enable :: proc(w: ^Window) -> bool {
    _drop_window = w
    polyfill.watch_file_drops(_web_canvas(w), {over = _on_over, leave = _on_leave, drop = _on_drop, user = w})
    return true
}

@(private = "file")
_disable :: proc(w: ^Window) {
    if _drop_window != w do return
    polyfill.unwatch_file_drops(_web_canvas(w))
    _drop_window = nil
}

@(private = "file")
_items :: proc(types: []string) -> []events.Drag_Item {
    items := make([]events.Drag_Item, len(types), context.temp_allocator)
    for type, i in types do items[i] = {kind = .File, type = type}
    return items
}

@(private = "file")
_allowed :: proc(allowed: polyfill.Web_Effects) -> events.Effect_Allowed {
    return _effect_allowed(.Copy in allowed, .Move in allowed, .Link in allowed)
}

@(private = "file")
_on_over :: proc(x, y: f32, types: []string, allowed: polyfill.Web_Effects, user: rawptr) -> Maybe(polyfill.Web_Effect) {
    switch _file_drag_over((^Window)(user), x, y, _items(types), _allowed(allowed)) {
    case .None:
        return nil
    case .Copy:
        return .Copy
    case .Move:
        return .Move
    case .Link:
        return .Link
    }
    return nil
}

@(private = "file")
_on_leave :: proc(user: rawptr) {
    _file_drag_leave((^Window)(user))
}

@(private = "file")
_on_drop :: proc(x, y: f32, types: []string, dropped: []polyfill.Web_File, allowed: polyfill.Web_Effects, user: rawptr) {
    files := make([]file.File, len(dropped), context.temp_allocator)
    for web, i in dropped do files[i] = file.register(web.name, "", web.type, web.size, web.id)
    _file_drop((^Window)(user), x, y, _items(types), files, _allowed(allowed))
}

DROP :: Drop_Interface {
    enable  = _enable,
    disable = _disable,
}
