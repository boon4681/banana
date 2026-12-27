#+build js
package polyfill

foreign import banana_env "banana_env"

Web_Asset_State :: enum i32 {
    Loading,
    Ready,
    Failed,
}

Web_Asset_Wake :: proc(user: rawptr)

@(private = "file")
Asset_Waker :: struct {
    wake: Web_Asset_Wake,
    user: rawptr,
}

@(private = "file")
_asset_wakers: map[u32]Asset_Waker

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    asset_size :: proc(path: string) -> i32 ---

    @(private = "file")
    asset_read :: proc(path: string, dst: [^]byte) ---

    @(private = "file")
    asset_open :: proc(path: string) -> u32 ---

    @(private = "file")
    asset_state :: proc(id: u32) -> Web_Asset_State ---

    @(private = "file")
    asset_length :: proc(id: u32) -> i32 ---

    @(private = "file")
    asset_copy :: proc(id: u32, dst: [^]byte) ---

    @(private = "file")
    asset_close :: proc(id: u32) ---
}

load_asset :: proc(path: string, allocator := context.allocator) -> []byte {
    size := asset_size(path)
    if size < 0 do return nil
    data := make([]byte, size, allocator)
    asset_read(path, raw_data(data))
    return data
}

web_asset_open :: proc(path: string, wake: Web_Asset_Wake = nil, user: rawptr = nil) -> u32 {
    id := asset_open(path)
    if id != 0 && wake != nil do _asset_wakers[id] = {wake, user}
    return id
}

web_asset_state :: proc(id: u32) -> Web_Asset_State {
    return asset_state(id)
}

web_asset_read :: proc(id: u32, allocator := context.allocator) -> (data: []byte, ok: bool) {
    size := asset_length(id)
    if size < 0 do return nil, false
    buffer, err := make([]byte, size, allocator)
    if err != nil do return nil, false
    asset_copy(id, raw_data(buffer))
    return buffer, true
}

web_asset_close :: proc(id: u32) {
    delete_key(&_asset_wakers, id)
    asset_close(id)
}

@(export)
banana_asset_wake :: proc(id: u32) {
    waker, ok := _asset_wakers[id]
    if !ok do return
    delete_key(&_asset_wakers, id)
    waker.wake(waker.user)
}
