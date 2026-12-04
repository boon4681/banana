package file

import "core:strings"

File_Handle :: distinct u32

File :: struct {
    name:   string,
    path:   string, // empty on web, the browser never tell where a file is
    type:   string, // mime type like "image/png", empty when unknown
    size:   i64,
    handle: File_Handle,
}

// one chunk read out of a file, data only live while the callback run
Read :: struct {
    file:   File,
    offset: i64,
    data:   []byte,
    ok:     bool,
}

Read_Callback :: proc(result: ^Read, user: rawptr)

// a kept file, source is the browser's id for it on web
@(private)
File_Entry :: struct {
    file:   File,
    source: u32,
}

@(private = "file")
_files: map[File_Handle]File_Entry

@(private = "file")
_next_handle: File_Handle

// read length bytes from offset, fewer at the end of the file
// native call back right away, web later
read :: proc(file: File, offset, length: i64, callback: Read_Callback, user: rawptr = nil) {
    if callback == nil do return
    entry, ok := _files[file.handle]
    if !ok || offset < 0 || length < 0 {
        result := Read{file = file, offset = offset}
        callback(&result, user)
        return
    }
    FILES.read(entry, offset, min(length, max(entry.file.size - offset, 0)), callback, user)
}

// whole file in one chunk
read_all :: proc(file: File, callback: Read_Callback, user: rawptr = nil) {
    read(file, 0, file.size, callback, user)
}

// forget a file, reading it after this fail
release :: proc(file: File) {
    entry, ok := _files[file.handle]
    if !ok do return
    delete_key(&_files, file.handle)
    FILES.release(entry)
    _free_file(entry.file)
    if len(_files) == 0 {
        delete(_files)
        _files = nil
    }
}

// keep a file a platform found, the strings are copied
register :: proc(name, path, type: string, size: i64, source: u32 = 0) -> File {
    _next_handle += 1
    if _next_handle == 0 do _next_handle = 1
    file := File {
        name   = strings.clone(name),
        path   = strings.clone(path),
        type   = strings.clone(type if type != "" else mime_type(name)),
        size   = size,
        handle = _next_handle,
    }
    _files[file.handle] = {file = file, source = source}
    return file
}

@(private = "file")
_free_file :: proc(file: File) {
    delete(file.name)
    delete(file.path)
    delete(file.type)
}
