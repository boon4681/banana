#+build js
package polyfill

foreign import banana_env "banana_env"

// browser File kept by the page, wasm only see its id and description
Web_File :: struct {
    id:   u32,
    name: string,
    type: string,
    size: i64,
}

Files_Picked_Proc :: proc(files: []Web_File, user: rawptr)

@(private="file")
Pending_Pick :: struct {
    callback: Files_Picked_Proc,
    user:     rawptr,
    files:    [dynamic]Web_File,
}

@(private="file")
_picks: map[u32]Pending_Pick

@(private="file")
_next_pick: u32

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private="file")
    asset_size :: proc(path: string) -> i32 ---

    @(private="file")
    asset_read :: proc(path: string, dst: [^]byte) ---

    @(private="file")
    file_dialog_open :: proc(id: u32, folder: bool, multiple: bool, accept: string) ---

    @(private="file")
    color_scheme_dark :: proc() -> bool ---
}

prefers_dark :: proc() -> bool {
    return color_scheme_dark()
}

load_asset :: proc(path: string, allocator := context.allocator) -> []byte {
    size := asset_size(path)
    if size < 0 do return nil
    data := make([]byte, size, allocator)
    asset_read(path, raw_data(data))
    return data
}

pick_files :: proc(folder, multiple: bool, accept: string, callback: Files_Picked_Proc, user: rawptr = nil) {
    _next_pick += 1
    _picks[_next_pick] = {callback = callback, user = user}
    file_dialog_open(_next_pick, folder, multiple, accept)
}

@(export)
banana_file_dialog_file :: proc(pick_id, file_id: u32, name_len, type_len: i32, size: f64) -> rawptr {
    pick, ok := &_picks[pick_id]
    if !ok do return nil
    file, buf := _web_file(file_id, name_len, type_len, size)
    if buf == nil do return nil
    append(&pick.files, file)
    return buf
}
