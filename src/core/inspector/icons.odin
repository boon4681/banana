package inspector

import "src:core/common"
import "src:core/node"
import "src:core/painter"
import "src:core/svg"

Icon_Kind :: enum {
    Picker,
    Pin,
    Chevron,
    Swatch,
    Clear,
    Fit,
    Sliders,
    Keyboard,
    Search,
    Warning,
    Flag,
    Close,
}

@(private = "file")
ICON_HEAD :: `<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="white" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">`

@(private = "file")
ICON_TAIL :: `</svg>`

ICON_SVG := [Icon_Kind]string{
    .Chevron = "",
    .Swatch = "",
    .Picker = ICON_HEAD +
        `<path d="M12.034 12.681a.498.498 0 0 1 .647-.647l9 3.5a.5.5 0 0 1-.033.943l-3.444 1.068a1 1 0 0 0-.66.66l-1.067 3.443a.5.5 0 0 1-.943.033z"/>` +
        `<path d="M5 3a2 2 0 0 0-2 2"/>` +
        `<path d="M19 3a2 2 0 0 1 2 2"/>` +
        `<path d="M5 21a2 2 0 0 1-2-2"/>` +
        `<path d="M9 3h1"/>` +
        `<path d="M9 21h2"/>` +
        `<path d="M14 3h1"/>` +
        `<path d="M3 9v1"/>` +
        `<path d="M21 9v2"/>` +
        `<path d="M3 14v1"/>` +
        ICON_TAIL,
    .Pin = ICON_HEAD +
        `<path d="M12 17v5"/>` +
        `<path d="M9 10.76a2 2 0 0 1-1.11 1.79l-1.78.9A2 2 0 0 0 5 15.24V16a1 1 0 0 0 1 1h12a1 1 0 0 0 1-1v-.76a2 2 0 0 0-1.11-1.79l-1.78-.9A2 2 0 0 1 15 10.76V7a1 1 0 0 1 1-1 2 2 0 0 0 0-4H8a2 2 0 0 0 0 4 1 1 0 0 1 1 1z"/>` +
        ICON_TAIL,
    .Clear = ICON_HEAD +
        `<circle cx="12" cy="12" r="10"/>` +
        `<path d="m4.9 4.9 14.2 14.2"/>` +
        ICON_TAIL,
    .Fit = ICON_HEAD +
        `<path d="M3 5v14"/>` +
        `<path d="M21 5v14"/>` +
        `<path d="M7 12h10"/>` +
        `<path d="m10 9-3 3 3 3"/>` +
        `<path d="m14 9 3 3-3 3"/>` +
        ICON_TAIL,
    .Sliders = ICON_HEAD +
        `<path d="M20 7h-9"/>` +
        `<path d="M14 17H5"/>` +
        `<circle cx="17" cy="17" r="3"/>` +
        `<circle cx="7" cy="7" r="3"/>` +
        ICON_TAIL,
    .Keyboard = ICON_HEAD +
        `<rect x="2" y="4" width="20" height="16" rx="2"/>` +
        `<path d="M6 8h.01"/>` +
        `<path d="M10 8h.01"/>` +
        `<path d="M14 8h.01"/>` +
        `<path d="M18 8h.01"/>` +
        `<path d="M8 12h.01"/>` +
        `<path d="M12 12h.01"/>` +
        `<path d="M16 12h.01"/>` +
        `<path d="M7 16h10"/>` +
        ICON_TAIL,
    .Search = ICON_HEAD +
        `<circle cx="11" cy="11" r="8"/>` +
        `<path d="m21 21-4.3-4.3"/>` +
        ICON_TAIL,
    .Warning = ICON_HEAD +
        `<path d="m21.73 18-8-14a2 2 0 0 0-3.48 0l-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.73-3"/>` +
        `<path d="M12 9v4"/>` +
        `<path d="M12 17h.01"/>` +
        ICON_TAIL,
    .Flag = ICON_HEAD +
        `<path d="M4 22V4a1 1 0 0 1 .4-.8A6 6 0 0 1 8 2c3 0 5 2 7.333 2q2 0 3.067-.8A1 1 0 0 1 20 4v10a1 1 0 0 1-.4.8A6 6 0 0 1 16 16c-3 0-5-2-8-2a6 6 0 0 0-4 1.528"/>` +
        ICON_TAIL,
    .Close = ICON_HEAD +
        `<path d="M18 6 6 18"/>` +
        `<path d="m6 6 12 12"/>` +
        ICON_TAIL,
}

Icon :: struct {
    using base: node.Node,
    kind:      Icon_Kind,
    color:     Color,
    open:      bool,
    svg_doc:   svg.Document,
    svg_cache: svg.Cache,
}

icon :: proc(kind: Icon_Kind, size: f32, color: Color) -> ^Icon {
    n := new(Icon)
    node.Init(n, "icon")
    own_style(auto_cast(n))
    n.kind = kind
    n.color = color
    if ICON_SVG[kind] != "" {
        n.svg_doc, _ = svg.parse(ICON_SVG[kind])
    }
    n.draw = transmute(proc(self: ^node.BaseNode))_icon_draw
    n.on_free = transmute(proc(self: ^node.BaseNode))_icon_free
    n->style()->set_width(size)->set_height(size)->set_flex_shrink(0)
    return n
}

@(private = "file")
_icon_free :: proc(self: ^Icon) {
    svg.cache_destroy(&self.svg_cache)
    svg.destroy(&self.svg_doc)
    free(self._internal_style)
}

@(private = "file")
_icon_draw :: proc(self: ^Icon) {
    p := painter.get()
    r := self.rect
    #partial switch self.kind {
    case .Chevron:
        _draw_chevron(p, r, self.color, self.open)
    case .Swatch:
        painter.rect(p, r, self.color, 2)
        painter.border(p, r, Color{0, 0, 0, 120}, 1, 2)
    case:
        svg.draw_cached(&self.svg_doc, p, &self.svg_cache, r, true, self.color)
    }
}

@(private = "file")
_draw_chevron :: proc(p: painter.Painter, r: common.Rect, color: Color, open: bool) {
    s := min(r.w, r.h) * 0.56
    cx := r.x + r.w * 0.5
    cy := r.y + r.h * 0.5
    points: [][2]f32
    if open {
        points = {{cx - s * 0.62, cy - s * 0.34}, {cx + s * 0.62, cy - s * 0.34}, {cx, cy + s * 0.46}}
    } else {
        points = {{cx - s * 0.34, cy - s * 0.62}, {cx + s * 0.46, cy}, {cx - s * 0.34, cy + s * 0.62}}
    }
    painter.triangles(p, points, []u32{0, 1, 2}, color)
}
