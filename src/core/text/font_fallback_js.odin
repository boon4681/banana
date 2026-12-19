#+build js
package text

import "core:fmt"
import stbtt "vendor:stb/truetype"
import "src:polyfill"

@(private = "file")
WEB_FALLBACK_TRIES :: 8

@(private = "file")
_enabled: bool

js_font_fallback :: proc(enabled: bool) {
    if _enabled == enabled do return
    _enabled = enabled
    fallback_arrived()
}

@(private)
_platform_fallback :: proc(set: ^Font_Set, r: rune, script: u32) -> ^Face {
    if !_enabled do return nil
    polyfill.watch_fallback_fonts(_arrived)
    after := i32(-1)
    for _ in 0 ..< WEB_FALLBACK_TRIES {
        id, font, ok := polyfill.find_fallback_font(r, script, script_language(script), after)
        if !ok do return nil
        switch font.state {
        case .Pending:
            return nil
        case .Failed:
            after = id
        case .Ready:
            family := fmt.tprintf("banana-web-fallback-%d", id)
            face := _face_of_family(set, family)
            if face == nil do face = set_register(set, font.data, 0, family)
            if face != nil && stbtt.FindGlyphIndex(&face.info, r) != 0 do return face
            after = id
        }
    }
    return nil
}

@(private = "file")
_arrived :: proc() {
    fallback_arrived()
}

@(private = "file")
_face_of_family :: proc(set: ^Font_Set, family: string) -> ^Face {
    for f in set.faces {
        if f.family == family do return f
    }
    return nil
}
