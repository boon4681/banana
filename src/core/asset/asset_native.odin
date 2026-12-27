#+build !js
package asset

import "core:os"
import "core:strings"

// Returns a newly allocated path; the caller frees it.
resolve :: proc(path: string, allocator := context.allocator) -> string {
    if path != "" && !os.is_absolute_path(path) {
        dir, dir_err := os.get_executable_directory(context.temp_allocator)
        if dir_err == nil {
            full, join_err := os.join_path({dir, path}, context.temp_allocator)
            if join_err == nil && os.exists(full) do return strings.clone(full, allocator)
        }
    }
    return strings.clone(path, allocator)
}

// Reads the whole file. The caller frees `data` with `allocator`.
read :: proc(path: string, allocator := context.allocator) -> (data: []byte, ok: bool) {
    if path == "" do return nil, false
    full := resolve(path, context.temp_allocator)
    if os.is_directory(full) do return nil, false
    err: os.Error
    data, err = os.read_entire_file_from_path(full, allocator)
    if err != nil do return nil, false
    return data, true
}
