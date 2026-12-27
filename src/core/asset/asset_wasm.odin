#+build js
package asset

import "core:strings"
import "src:polyfill"

// Returns a newly allocated copy of `path`; the caller frees it.
resolve :: proc(path: string, allocator := context.allocator) -> string {
    return strings.clone(path, allocator)
}

// Reads the whole file. The caller frees `data` with `allocator`.
read :: proc(path: string, allocator := context.allocator) -> (data: []byte, ok: bool) {
    data = polyfill.load_asset(path, allocator)
    if data == nil do return nil, false
    return data, true
}
