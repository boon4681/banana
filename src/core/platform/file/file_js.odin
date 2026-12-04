#+build js
package file

import "base:runtime"
import "src:polyfill"

@(private = "file")
Pending_Read :: struct {
    entry:    File_Entry,
    offset:   i64,
    callback: Read_Callback,
    user:     rawptr,
}

@(private = "file")
_read :: proc(entry: File_Entry, offset, length: i64, callback: Read_Callback, user: rawptr) {
    pending := new(Pending_Read)
    pending^ = {entry = entry, offset = offset, callback = callback, user = user}
    polyfill.read_file(entry.source, offset, length, _on_read, pending)
}

@(private = "file")
_on_read :: proc(data: []byte, ok: bool, user: rawptr) {
    pending := cast(^Pending_Read)user
    defer runtime.mem_free(pending)
    result := Read{file = pending.entry.file, offset = pending.offset, data = data, ok = ok}
    pending.callback(&result, pending.user)
}

@(private = "file")
_release :: proc(entry: File_Entry) {
    polyfill.release_file(entry.source)
}

@(private)
FILES :: File_Interface {
    read    = _read,
    release = _release,
}
