package box

import "src:core/node"
import "src:core/painter"

BANANA_COMPONENT      :: true
BANANA_COMPONENT_TYPE :: ^Box

Box_Style :: struct {
    using base: node.Style,
}

Box :: struct {
    using node: Node,
    style: proc(self: ^Box) -> ^Box_Style
}

New :: proc(style: Box_Style = {}, key: Maybe(string) = nil) -> ^Box {
    n := new(Box)
    node.Init(n, key)
    n.style = _get_style
    node.Set_Style(auto_cast(n), new_clone(style))
    node.Init_Style(auto_cast(n))
    _apply_div_defaults(n)
    n.draw = transmute(proc(self: ^Node))_box_draw
    n.on_free = transmute(proc(self: ^Node))_box_free
    return n
}

// Approximate CSS block and inline flow with Yoga.
@(private="file")
_apply_div_defaults :: proc(n: ^Box) {
    s := n->style()
    s->set_flex_direction(.Row)
    s->set_flex_wrap(.Wrap)
    s->set_align_items(.FlexStart)
    s->set_align_content(.FlexStart)
    s->set_flex_shrink(1)
    s->set_height(0, node.auto)
}

@(private="file")
_get_style :: proc(self: ^Box) -> ^Box_Style {
    self->damage()
    return auto_cast(self._internal_style)
}

@(private="file")
_box_draw :: proc(self: ^Box) {
    style := cast(^Box_Style)self._internal_style
    radius := node.Resolve_Corner_Radius(self)
    p := painter.get()
    painter.decoration_under(p, self.rect, radius, style.decoration)
    if style.background.a > 0 {
        painter.rect(p, self.rect, style.background, radius)
    }
    painter.decoration_fill(p, self.rect, node.padding_box(self), radius, style.decoration)
    if style.border_width != 0 {
        painter.border_sides(p, self.rect, style.border_color, style.border_width, radius)
    }
    painter.decoration_over(p, self.rect, radius, style.decoration)
}

@(private="file")
_box_free :: proc(self: ^Box) {
    free(self._internal_style)
    free(self.data)
}
