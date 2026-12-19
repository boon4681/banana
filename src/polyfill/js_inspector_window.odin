#+build js
package polyfill

foreign import banana_env "banana_env"

Inspector_Window_Handlers :: struct {
    opened:  proc(handle: u32, user: rawptr),
    message: proc(handle: u32, bytes: []byte, user: rawptr),
    closed:  proc(handle: u32, user: rawptr),
    user:    rawptr,
}

@(private = "file")
_inspector_handlers: Inspector_Window_Handlers

@(private = "file")
_inspector_inbox: [dynamic]byte

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    inspector_window_open :: proc(handle: u32, canvas: string, url: string) ---

    @(private = "file")
    inspector_window_close :: proc(handle: u32) ---

    @(private = "file")
    inspector_window_post :: proc(handle: u32, bytes: []byte) ---
}

watch_inspector_windows :: proc(handlers: Inspector_Window_Handlers) {
    _inspector_handlers = handlers
}

open_inspector_window :: proc(handle: u32, canvas: string, url: string) {
    inspector_window_open(handle, canvas, url)
}

close_inspector_window :: proc(handle: u32) {
    inspector_window_close(handle)
}

post_inspector_window :: proc(handle: u32, bytes: []byte) {
    if len(bytes) == 0 do return
    inspector_window_post(handle, bytes)
}

@(export)
banana_inspector_opened :: proc(handle: u32) {
    if _inspector_handlers.opened != nil do _inspector_handlers.opened(handle, _inspector_handlers.user)
}

@(export)
banana_inspector_message :: proc(handle: u32, size: i32) -> rawptr {
    if size <= 0 do return nil
    resize(&_inspector_inbox, int(size))
    return raw_data(_inspector_inbox)
}

@(export)
banana_inspector_message_done :: proc(handle: u32) {
    if _inspector_handlers.message != nil do _inspector_handlers.message(handle, _inspector_inbox[:], _inspector_handlers.user)
    clear(&_inspector_inbox)
}

@(export)
banana_inspector_closed :: proc(handle: u32) {
    if _inspector_handlers.closed != nil do _inspector_handlers.closed(handle, _inspector_handlers.user)
}
