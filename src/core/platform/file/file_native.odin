#+build !js
package file

import "core:os"

@(private = "file")
_read :: proc(entry: File_Entry, offset, length: i64, callback: Read_Callback, user: rawptr) {
    result := Read{file = entry.file, offset = offset}
    buf := make([]byte, int(length))
    defer delete(buf)

    if f, err := os.open(entry.file.path); err == nil {
        n, read_err := os.read_at(f, buf, offset)
        os.close(f)
        if read_err == nil || read_err == .EOF {
            result.data = buf[:n]
            result.ok = true
        }
    }
    callback(&result, user)
}

@(private = "file")
_release :: proc(entry: File_Entry) {}

// keep a file found on disk, with its size read now
register_path :: proc(path, name: string) -> File {
    size: i64
    if info, err := os.stat(path, context.temp_allocator); err == nil do size = info.size
    return register(name, path, "", size)
}

@(private)
FILES :: File_Interface {
    read    = _read,
    release = _release,
}

