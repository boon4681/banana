#+build js
package polyfill

foreign import banana_env "banana_env"

Fallback_Font_State :: enum u8 {
    Pending,
    Ready,
    Failed,
}

Fallback_Font :: struct {
    state: Fallback_Font_State,
    data:  []byte,
}

@(private = "file")
_fallback_fonts: map[i32]Fallback_Font

@(private = "file")
_fallback_arrived: proc()

@(default_calling_convention = "contextless")
foreign banana_env {
    @(private = "file")
    font_fallback_find :: proc(r: i32, script: u32, lang: string, after: i32) -> i32 ---
}

watch_fallback_fonts :: proc(arrived: proc()) {
    _fallback_arrived = arrived
}

find_fallback_font :: proc(r: rune, script: u32, lang: string, after: i32 = -1) -> (id: i32, font: Fallback_Font, ok: bool) {
    id = font_fallback_find(i32(r), script, lang, after)
    if id < 0 do return
    if id not_in _fallback_fonts do _fallback_fonts[id] = {}
    return id, _fallback_fonts[id], true
}

@(export)
banana_font_fallback_buffer :: proc(id: i32, size: i32) -> rawptr {
    if size <= 0 do return nil
    font := _fallback_fonts[id]
    delete(font.data)
    font.data = make([]byte, size)
    _fallback_fonts[id] = font
    return raw_data(font.data)
}

@(export)
banana_font_fallback_done :: proc(id: i32, ok: bool) {
    font := _fallback_fonts[id]
    font.state = .Ready if ok && len(font.data) > 0 else .Failed
    if font.state == .Failed {
        delete(font.data)
        font.data = nil
    }
    _fallback_fonts[id] = font
    if _fallback_arrived != nil do _fallback_arrived()
}
