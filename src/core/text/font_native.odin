#+build !js
package text;

import "src:core/asset"

@(private)
_native_load_font :: proc(set: ^Font_Set, path: string) {
    if data, ok := asset.read(path, context.allocator); ok {
        _set_register_owned(set, data)
    }
}
