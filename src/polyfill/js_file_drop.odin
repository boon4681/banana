#+build js
package polyfill

foreign import banana_env "banana_env"

Web_Effect :: enum i32 {
    Copy,
    Move,
    Link,
}

Web_Effects :: bit_set[Web_Effect; i32]

File_Drop_Handlers :: struct {
    over:  proc(x, y: f32, types: []string, allowed: Web_Effects, user: rawptr) -> Maybe(Web_Effect),
    leave: proc(user: rawptr),
    drop:  proc(x, y: f32, types: []string, files: []Web_File, allowed: Web_Effects, user: rawptr),
    user:  rawptr,
}

@(private = "file")
_drop_handlers: File_Drop_Handlers

@(private = "file")
_dropped: [dynamic]Web_File

@(private = "file")
_item_types: [dynamic]string

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    file_drop_watch :: proc(canvas: string) ---

    @(private = "file")
    file_drop_unwatch :: proc(canvas: string) ---
}

watch_file_drops :: proc(canvas: string, handlers: File_Drop_Handlers) {
    _drop_handlers = handlers
    file_drop_watch(canvas)
}

unwatch_file_drops :: proc(canvas: string) {
    file_drop_unwatch(canvas)
    _drop_handlers = {}
    _free_web_files(&_dropped)
    _clear_item_types()
}

@(export)
banana_file_drag_enter :: proc() {
    _clear_item_types()
}

@(export)
banana_file_drag_item :: proc(type_len: i32) -> rawptr {
    if type_len <= 0 {
        append(&_item_types, "")
        return nil
    }
    buf := make([]byte, type_len)
    append(&_item_types, string(buf))
    return raw_data(buf)
}

@(export)
banana_file_drag_over :: proc(x, y: f32, allowed: Web_Effects) -> i32 {
    if _drop_handlers.over == nil do return 0
    effect, ok := _drop_handlers.over(x, y, _item_types[:], allowed, _drop_handlers.user).?
    return i32(effect) + 1 if ok else 0
}

@(export)
banana_file_drag_leave :: proc() {
    _clear_item_types()
    if _drop_handlers.leave != nil do _drop_handlers.leave(_drop_handlers.user)
}

@(export)
banana_file_drop_file :: proc(file_id: u32, name_len, type_len: i32, size: f64) -> rawptr {
    file, buf, valid := _web_file(file_id, name_len, type_len, size)
    if !valid do return nil
    append(&_dropped, file)
    return buf
}

@(export)
banana_file_drop_done :: proc(x, y: f32, allowed: Web_Effects) {
    defer {
        _free_web_files(&_dropped)
        _clear_item_types()
    }
    if _drop_handlers.drop != nil do _drop_handlers.drop(x, y, _item_types[:], _dropped[:], allowed, _drop_handlers.user)
}

@(private = "file")
_clear_item_types :: proc() {
    for type in _item_types {
        if len(type) > 0 do delete(type)
    }
    clear(&_item_types)
}

