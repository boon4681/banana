package inspector

import "src:core/common"
import "src:core/node"
import "src:core/painter"
import "src:ui/box"
import "src:ui/scroll_area"
import "src:ui/text_node"

Label :: struct {
    root: ^node.Node,
    text: ^text_node.Text_Node,
}

label :: proc(value: string, color: Color, size: f32 = FONT_SIZE) -> Label {
    l: Label
    l.root = node.New()
    l.root->style()->
        set_flex_direction(.Row)->
        set_flex_shrink(0)->
        set_color(color)->
        set_font_size(size)
    l.text = text_node.New(value)
    l.root->add(l.text)
    return l
}

label_set :: proc(l: Label, value: string) {
    if l.text != nil do l.text->set_text(value)
}

label_color :: proc(l: Label, color: Color) {
    if l.root != nil do l.root->style()->set_color(color)
}

row_box :: proc(key: string = "") -> ^box.Box {
    b := box.New({}, key)
    b->style()->
        set_flex_direction(.Row)->
        set_flex_wrap(.NoWrap)->
        set_align_items(.Center)->
        set_flex_shrink(0)
    return b
}

spacer :: proc() -> ^node.Node {
    n := node.New()
    n->style()->set_flex_grow(1)->set_flex_shrink(1)
    return n
}

divider :: proc(vertical: bool) -> ^box.Box {
    d := box.New({background = LINE})
    if vertical {
        d->style()->set_width(1)->set_height(16)->set_flex_shrink(0)->set_margin_inline(4)
    } else {
        d->style()->set_height(1)->set_width(100, node.percent)->set_flex_shrink(0)
    }
    return d
}

inspector_scroll :: proc(bg: Color, key: string) -> ^scroll_area.Scroll_Area {
    return scroll_area.New({
        vertical     = .Auto,
        horizontal   = .Hidden,
        track_color  = bg,
        thumb_color  = SCROLL_THUMB,
        thumb_hover  = SCROLL_THUMB_HOT,
        button_color = bg,
        arrow_color  = TEXT_FAINT,
    }, key)
}

own_style :: proc(n: ^node.Node) {
    node.Set_Style(n, new(node.Style))
    node.Init_Style(n)
    n.style = _base_style
}

@(private = "file")
_base_style :: proc(self: ^node.Node) -> ^node.Style {
    return cast(^node.Style)self._internal_style
}

Frame_Box :: struct {
    using base: node.Node,
    fill:    Color,
    outline: Color,
    hole:    ^node.BaseNode,
}

frame_box :: proc(fill, outline: Color, key: string = "") -> ^Frame_Box {
    n := new(Frame_Box)
    node.Init(n, key)
    own_style(auto_cast(n))
    n.fill = fill
    n.outline = outline
    n.draw = transmute(proc(self: ^node.BaseNode))_frame_draw
    n.on_free = transmute(proc(self: ^node.BaseNode))_frame_free
    n->style()->set_flex_direction(.Column)->set_align_items(.Stretch)->set_flex_wrap(.NoWrap)
    return n
}

@(private = "file")
_frame_free :: proc(self: ^Frame_Box) {
    free(self._internal_style)
}

@(private = "file")
_frame_draw :: proc(self: ^Frame_Box) {
    p := painter.get()
    if self.fill.a > 0 {
        if self.hole != nil {
            _ring(p, self.rect, self.hole.rect, self.fill)
        } else {
            painter.rect(p, self.rect, self.fill)
        }
    }
    if self.outline.a > 0 do painter.border(p, self.rect, self.outline, 1)
}

@(private = "file")
_ring :: proc(p: painter.Painter, outer, inner: common.Rect, color: Color) {
    if outer.w <= 0 || outer.h <= 0 do return
    if inner.w <= 0 || inner.h <= 0 {
        painter.rect(p, outer, color)
        return
    }
    top := max(0, inner.y - outer.y)
    left := max(0, inner.x - outer.x)
    right := max(0, (outer.x + outer.w) - (inner.x + inner.w))
    bottom := max(0, (outer.y + outer.h) - (inner.y + inner.h))

    if top > 0 do painter.rect(p, {outer.x, outer.y, outer.w, top}, color)
    if bottom > 0 do painter.rect(p, {outer.x, outer.y + outer.h - bottom, outer.w, bottom}, color)
    mid := outer.h - top - bottom
    if mid > 0 {
        if left > 0 do painter.rect(p, {outer.x, outer.y + top, left, mid}, color)
        if right > 0 do painter.rect(p, {outer.x + outer.w - right, outer.y + top, right, mid}, color)
    }
}
