#+build js
package polyfill

foreign import banana_env "banana_env"

Files_Picked_Proc :: proc(files: []Web_File, user: rawptr)

@(private = "file")
Pending_Pick :: struct {
    callback: Files_Picked_Proc,
    user:     rawptr,
    files:    [dynamic]Web_File,
}

@(private = "file")
_picks: map[u32]Pending_Pick

@(private = "file")
_next_pick: u32

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    file_dialog_open :: proc(id: u32, folder: bool, multiple: bool, accept: string) ---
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
    file, buf, valid := _web_file(file_id, name_len, type_len, size)
    if !valid do return nil
    append(&pick.files, file)
    return buf
}

@(export)
banana_file_dialog_done :: proc(pick_id: u32) {
    pick, ok := _picks[pick_id]
    if !ok do return
    delete_key(&_picks, pick_id)
    defer _free_web_files(&pick.files)
    pick.callback(pick.files[:], pick.user)
}

