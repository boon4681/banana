#+build js
package text

import "src:core/asset"
@(private)
_web_load_font :: proc(set: ^Font_Set, path: string, index := 0) -> ^Face {
    data, ok := asset.read(path, context.temp_allocator)
    if !ok do return nil
    return set_register(set, data, index) // it clones the bytes it keeps
}
