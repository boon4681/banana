package inspector

import "core:math"
import "src:core/painter"
import "src:core/text"

TEXT_SLOTS :: 16

Batch_Glyph :: struct {
    face:    ^text.Face,
    gid:     u32,
    advance: f32,
    drawn:   bool,
}

Text_Slot :: struct {
    color:       Color,
    used:        bool,
    robin:       [dynamic]painter.Glyph_Quad,
    msdf:        [dynamic]painter.MSDF_Quad,
    robin_cache: painter.Glyph_Cache,
    msdf_cache:  painter.Glyph_Cache,
    version:     u64,
}

Text_Batch :: struct {
    font:   ^text.Font_Set,
    size:   f32,
    ascent: f32,
    space:  f32,
    glyphs: [128]Batch_Glyph,
    ready:  bool,
    slots:  [TEXT_SLOTS]Text_Slot,
}

text_batch_init :: proc(b: ^Text_Batch, font: ^text.Font_Set, size: f32) {
    b.font = font
    b.size = size
    if font == nil {
        return
    }
    b.ascent = text.ascent(font)
    one: [1]u8
    for c in 33 ..< 127 {
        one[0] = u8(c)
        shaped := text.shape(font, string(one[:]), allocator = context.temp_allocator)
        if len(shaped.words) > 0 && len(shaped.words[0].glyphs) > 0 {
            g := shaped.words[0].glyphs[0]
            b.glyphs[c] = {face = g.face, gid = g.gid, advance = g.advance, drawn = true}
        }
        b.space = shaped.space_advance
    }
    b.glyphs[' '] = {advance = b.space}
    b.ready = true
}

text_batch_destroy :: proc(b: ^Text_Batch) {
    for &slot in b.slots {
        delete(slot.robin)
        delete(slot.msdf)
    }
}

text_width :: proc(b: ^Text_Batch, s: string) -> f32 {
    w := f32(0)
    for i in 0 ..< len(s) {
        c := s[i]
        if c < 128 {
            w += b.glyphs[c].advance
        }
    }
    return w * b.size
}

text_fit :: proc(b: ^Text_Batch, s: string, room: f32) -> string {
    w := f32(0)
    for i in 0 ..< len(s) {
        c := s[i]
        advance := b.glyphs[c].advance * b.size if c < 128 else 0
        if w + advance > room {
            return s[:i]
        }
        w += advance
    }
    return s
}

@(private = "file")
_slot :: proc(b: ^Text_Batch, color: Color) -> ^Text_Slot {
    for &slot in b.slots {
        if slot.used && slot.color == color {
            return &slot
        }
    }
    for &slot in b.slots {
        if !slot.used {
            slot.used = true
            slot.color = color
            return &slot
        }
    }
    return &b.slots[TEXT_SLOTS - 1]
}

text_draw :: proc(b: ^Text_Batch, x, y: f32, s: string, color: Color, scale: f32 = 1) {
    if !b.ready || len(s) == 0 {
        return
    }
    slot := _slot(b, color)
    size := b.size
    baseline := y + b.ascent * size
    if scale > 0 {
        baseline = math.round(baseline * scale) / scale
    }
    pen := x
    for i in 0 ..< len(s) {
        c := s[i]
        if c >= 128 {
            continue
        }
        g := b.glyphs[c]
        if g.drawn {
            _glyph(slot, g, pen, baseline, size)
        }
        pen += g.advance * size
    }
}

@(private = "file")
_glyph :: proc(slot: ^Text_Slot, g: Batch_Glyph, x, baseline, size: f32) {
    when text.ROBIN_TEXT_ACTIVE {
        if rg, ok := text.robin_glyph(g.face, g.gid); ok {
            append(&slot.robin, painter.Glyph_Quad{
                rect = {
                    x + rg.plane[0] * size,
                    baseline - rg.plane[3] * size,
                    (rg.plane[2] - rg.plane[0]) * size,
                    (rg.plane[3] - rg.plane[1]) * size,
                },
                uv0         = {0, text.ROBIN_GRID},
                uv1         = {text.ROBIN_GRID, 0},
                curve_base  = rg.cell_base,
                curve_count = 0,
            })
            return
        }
    }
    if mg, ok := text.msdf_glyph(g.face, g.gid); ok {
        append(&slot.msdf, painter.MSDF_Quad{
            rect = {
                x + mg.plane[0] * size,
                baseline - mg.plane[3] * size,
                (mg.plane[2] - mg.plane[0]) * size,
                (mg.plane[3] - mg.plane[1]) * size,
            },
            atlas = mg.atlas,
        })
    }
}

text_flush :: proc(b: ^Text_Batch, p: painter.Painter) {
    for &slot in b.slots {
        if !slot.used {
            continue
        }
        slot.version += 1
        when text.ROBIN_TEXT_ACTIVE {
            if len(slot.robin) > 0 {
                data, version := text.robin_render_data()
                painter.robin_cached(p, &slot.robin_cache, slot.version, data, version, slot.robin[:], slot.color)
            }
        }
        if len(slot.msdf) > 0 {
            pixels, aw, ah, atlas_version := text.msdf_atlas_data()
            lo, hi := text.msdf_atlas_dirty_rows()
            painter.msdf_cached(p, &slot.msdf_cache, slot.version, painter.MSDF_Atlas{
                pixels      = pixels,
                width       = aw,
                height      = ah,
                version     = atlas_version,
                dirty_lo    = lo,
                dirty_hi    = hi,
                pixel_range = f32(text.MSDF_RANGE_PX),
            }, slot.msdf[:], slot.color)
        }
        clear(&slot.robin)
        clear(&slot.msdf)
        slot.used = false
    }
}
