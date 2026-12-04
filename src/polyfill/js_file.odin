#+build js
package polyfill

foreign import banana_env "banana_env"

Web_File :: struct {
    id:   u32,
    name: string,
    type: string,
    size: i64,
}

File_Read_Proc :: proc(data: []byte, ok: bool, user: rawptr)

@(private = "file")
Pending_Read :: struct {
    callback: File_Read_Proc,
    user:     rawptr,
    buf:      []byte,
}

@(private = "file")
_reads: map[u32]Pending_Read

@(private = "file")
_next_read: u32

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    file_read :: proc(read_id, file_id: u32, offset, length: f64) ---

    @(private = "file")
    file_release :: proc(file_id: u32) ---
}

read_file :: proc(file_id: u32, offset, length: i64, callback: File_Read_Proc, user: rawptr = nil) {
    _next_read += 1
    _reads[_next_read] = {callback = callback, user = user}
    file_read(_next_read, file_id, f64(offset), f64(length))
}

release_file :: proc(file_id: u32) {
    file_release(file_id)
}

@(export)
banana_file_read_buffer :: proc(read_id: u32, length: i32) -> rawptr {
    read, ok := &_reads[read_id]
    if !ok || length < 0 do return nil
    delete(read.buf)
    read.buf = make([]byte, length)
    return raw_data(read.buf)
}

@(export)
banana_file_read_done :: proc(read_id: u32, ok: bool) {
    read, found := _reads[read_id]
    if !found do return
    delete_key(&_reads, read_id)
    defer delete(read.buf)
    read.callback(read.buf if ok else nil, ok, read.user)
}

@(private = "package")
_web_file :: proc(id: u32, name_len, type_len: i32, size: f64) -> (file: Web_File, buf: rawptr, ok: bool) {
    if name_len < 0 || type_len < 0 do return {}, nil, false
    total := name_len + type_len
    if total == 0 {
        return Web_File{id = id, size = i64(size)}, nil, true
    }
    raw := make([]byte, total)
    file = Web_File {
        id   = id,
        name = string(raw[:name_len]),
        type = string(raw[name_len:]),
        size = i64(size),
    }
    return file, raw_data(raw), true
}

@(private = "package")
_free_web_files :: proc(files: ^[dynamic]Web_File) {
    for file in files {
        total := len(file.name) + len(file.type)
        if total > 0 do delete(raw_data(file.name)[:total])
    }
    delete(files^)
    files^ = nil
}
