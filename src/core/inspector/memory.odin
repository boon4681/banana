package inspector

import "core:fmt"
import "core:hash"
import "core:math"
import "core:slice"
import "core:strings"
import "core:time"
import "src:core/common"
import "src:core/events"
import "src:core/input"
import "src:core/node"
import "src:core/painter"
import "src:core/scroll"
import "src:core/telemetry"
import "src:core/text"
import "src:ui/box"
import ui_input "src:ui/input"
import "src:ui/scroll_area"

MEM_STRIP_H    :: f32(26)
MEM_HEAD_H     :: f32(28)
MEM_GRAPH_H    :: f32(170)
MEM_SCOPE_H    :: f32(34)
MEM_TH_H       :: f32(26)
MEM_ROW_H      :: f32(26)
MEM_KID_H      :: f32(22)
MEM_PADL       :: f32(54)
MEM_PADR       :: f32(10)
MEM_LABEL_Y    :: f32(2)
MEM_BAND_Y     :: f32(22)
MEM_TOP_Y      :: f32(40)
MEM_BOT_PAD    :: f32(22)
MEM_MIN_SPAN   :: 20
MEM_LEAK_AGE   :: 600
MEM_NODE_ROWS  :: 300
MEM_KID_ROWS   :: 40
MEM_REFRESH    :: f32(0.5)
MEM_GREW       :: i64(256 << 10)
MEM_CHURN      :: f64(5)

C_WELL       :: SURFACE_WELL
C_GREEN      :: SUCCESS
C_RED        :: DANGER
C_MK         :: Color{43, 58, 82, 255}
C_MK_HOVER   :: Color{58, 77, 107, 255}
C_POP        :: SURFACE_POP
C_GRID       :: Color{52, 54, 58, 255}
C_GRID_ZERO  :: Color{95, 99, 104, 255}
C_GRID_V     :: Color{44, 46, 49, 255}
C_BAND       :: Color{138, 180, 248, 33}
C_MARK_FAINT :: Color{138, 180, 248, 102}
C_ANN_LINE   :: Color{242, 139, 130, 153}
C_ANN_BG     :: Color{51, 32, 31, 255}
C_ANN_TEXT   :: Color{246, 199, 194, 255}
C_INSPECTOR  :: Color{95, 99, 104, 255}
C_UNATTR     :: Color{60, 64, 67, 255}

SUBSYSTEM_NAME := [telemetry.Subsystem]string{
    .Nodes        = "Nodes",
    .Style        = "Style",
    .Text         = "Text",
    .Layout       = "Layout",
    .Image        = "Image",
    .SVG          = "SVG",
    .Render       = "Render",
    .Events       = "Events",
    .Components   = "Components",
    .User_Code    = "User code",
    .Odin_Library = "Odin library",
    .Inspector    = "Inspector",
}

SUBSYSTEM_COLOR := [telemetry.Subsystem]Color{
    .Nodes        = {138, 180, 248, 255},
    .Style        = {197, 138, 249, 255},
    .Text         = {129, 201, 149, 255},
    .Layout       = {253, 226, 147, 255},
    .Image        = {246, 178, 107, 255},
    .SVG          = {242, 151, 102, 255},
    .Render       = {102, 157, 246, 255},
    .Events       = {154, 160, 166, 255},
    .Components   = {174, 160, 230, 255},
    .User_Code    = {120, 217, 236, 255},
    .Odin_Library = {124, 129, 135, 255},
    .Inspector    = {95, 99, 104, 255},
}

ENGINE_SUBSYSTEMS :: bit_set[telemetry.Subsystem]{.Style, .Text, .Layout}

ENGINE_SHARED :: "(engine shared)"
OUTSIDE       :: "(outside components)"

Mem_Tag :: enum u8 {
    Freed_Held,
    Grew,
    Churn,
}

MEM_TAG_TEXT := [Mem_Tag]string{
    .Freed_Held = "freed, held",
    .Grew       = "grew",
    .Churn      = "churn",
}

MEM_TAG_INK := [Mem_Tag]Color{
    .Freed_Held = {246, 199, 194, 255},
    .Grew       = {246, 199, 194, 255},
    .Churn      = {215, 174, 251, 255},
}

MEM_TAG_EDGE := [Mem_Tag]Color{
    .Freed_Held = {140, 58, 54, 255},
    .Grew       = {140, 58, 54, 255},
    .Churn      = {91, 63, 134, 255},
}

Mem_Painted :: struct {
    using base: node.Node,
    view:  ^Memory_View,
    paint: proc(v: ^Memory_View, r: common.Rect),
}

Mem_Hit_Kind :: enum u8 {
    None,
    Record,
    Clear,
    Limit,
    Unlimit,
    Options,
    Keys,
    Follow,
    Leaks,
    Leaks_Off,
    Group,
    Sort,
    Option_Limit,
    Option_Inspector,
    Option_Engine,
    Menu_Item,
    Site,
    Subsystem,
    Component,
    Node,
    Mark,
    Mark_Delete,
    Show_Elements,
}

Mem_Hit :: struct {
    rect:  common.Rect,
    kind:  Mem_Hit_Kind,
    value: int,
    key:   u64,
    row:   bool,
}

Mark :: struct {
    letter: u8,
    frame:  int,
}

End_Kind :: enum u8 {
    None,
    Mark,
    Temp,
}

Endpoint :: struct {
    kind:   End_Kind,
    letter: u8,
    frame:  int,
}

Mem_Group :: enum u8 {
    Component,
    Node,
    Subsystem,
    Call_Site,
}

MEM_GROUP_NAME := [Mem_Group]string{
    .Component = "Component",
    .Node      = "Node",
    .Subsystem = "Subsystem",
    .Call_Site = "Call site",
}

Mem_Col :: enum u8 {
    Name,
    Count,
    Retained,
    Per,
    Held_As,
    Change,
    Alloc,
    Free,
    Tags,
}

Mem_Row_Kind :: enum u8 {
    Component,
    Node,
    Subsystem,
    Site,
}

Row_Id :: struct {
    kind: Mem_Row_Kind,
    id:   u64,
}

Mem_Row :: struct {
    id:        Row_Id,
    name:      string,
    src:       string,
    kid:       bool,
    jump:      Row_Id,
    y:         f32,
    h:         f32,
    count:     int,
    has_count: bool,
    retained:  i64,
    blocks:    i64,
    before:    i64,
    before_n:  int,
    has_delta: bool,
    alloc:     f64,
    free:      f64,
    has_rate:  bool,
    subs:      [telemetry.Subsystem]i64,
    tags:      bit_set[Mem_Tag],
    freed_at:  int,
    owner:     u32,
}

Bucket :: struct {
    retained: i64,
    blocks:   i64,
    before:   i64,
    subs:     [telemetry.Subsystem]i64,
    alloc:    u64,
    free:     u64,
}

Mem_Popup :: enum u8 {
    None,
    Menu,
    Options,
    Keys,
}

Menu_Action :: enum u8 {
    Separator,
    Add_Mark_At,
    Add_Mark_Now,
    Compare_Now,
    Compare,
    Delete_Mark,
    Delete_All,
}

Menu_Item :: struct {
    action: Menu_Action,
    letter: u8,
    other:  u8,
    frame:  int,
    off:    bool,
}

Mem_Mode :: enum u8 {
    Fit,
    Follow,
    Held,
}

Mem_Drag :: struct {
    button: int,
    active: bool,
    x0:     f32,
    f0:     int,
    moved:  bool,
}

Annotation :: struct {
    frame: int,
    owner: u32,
}

Kid :: struct {
    id:       Row_Id,
    name:     string,
    src:      string,
    retained: i64,
    blocks:   i64,
    sub:      telemetry.Subsystem,
    has_sub:  bool,
}

Mem_Totals :: struct {
    heap:      i64,
    inspector: i64,
    capture:   i64,
    private:   i64,
    other:     i64,
}

Mem_Column :: struct {
    col:   Mem_Col,
    label: string,
    w:     f32,
    left:  bool,
}

Mem_Builder :: struct {
    v:     ^Memory_View,
    y:     f32,
    left:  f32,
    right: f32,
}

Memory_View :: struct {
    root:       ^box.Box,
    bar:        ^Mem_Painted,
    strip:      ^Mem_Painted,
    graph:      ^Mem_Painted,
    scope_bar:  ^Mem_Painted,
    filter:     ^ui_input.Input,
    table_head: ^Mem_Painted,
    table:      ^scroll_area.Scroll_Area,
    table_body: ^Mem_Painted,
    side:       ^scroll_area.Scroll_Area,
    side_body:  ^Mem_Painted,
    popup:      ^Mem_Painted,
    tips:       ^Mem_Painted,

    info:       telemetry.Capture_Info,
    generation: u64,
    count:      int,
    tracking:   bool,

    mode:  Mem_Mode,
    va:    int,
    vb:    int,
    marks: [dynamic]Mark,
    a:     Endpoint,
    b:     Endpoint,
    saved: [2]Endpoint,
    picks: [2]u8,

    group:          Mem_Group,
    sort:           Mem_Col,
    sort_set:       bool,
    sort_dir:       int,
    open:           map[Row_Id]bool,
    sel:            Row_Id,
    has_sel:        bool,
    kid_sel:        Row_Id,
    has_kid_sel:    bool,
    leaks_only:     bool,
    filter_text:    [dynamic]u8,
    hide_inspector: bool,
    with_engine:    bool,

    sites:       [dynamic]telemetry.Site,
    owners:      [dynamic]telemetry.Owner,
    comp_of:     [dynamic]u32,
    site_now:    map[u32]telemetry.Held,
    site_before: map[u32]telemetry.Held,
    site_act:    map[u32]telemetry.Activity,
    own_now:     map[u32]telemetry.Held,
    own_before:  map[u32]telemetry.Held,
    own_act:     map[u32]telemetry.Activity,
    census:      map[telemetry.Census_Key]telemetry.Held,
    rows:        [dynamic]Mem_Row,
    leaks:       [dynamic]Annotation,
    leak_bytes:  i64,
    window:      [2]int,
    dirty:       bool,
    timer:       f32,

    popup_kind: Mem_Popup,
    popup_at:   [2]f32,
    menu:       [dynamic]Menu_Item,

    drag:        Mem_Drag,
    mouse:       [2]f32,
    graph_hover: int,
    chip_hover:  u8,
    side_hover:  Mem_Hit,

    bar_hits:   [dynamic]Mem_Hit,
    strip_hits: [dynamic]Mem_Hit,
    graph_hits: [dynamic]Mem_Hit,
    scope_hits: [dynamic]Mem_Hit,
    head_hits:  [dynamic]Mem_Hit,
    popup_hits: [dynamic]Mem_Hit,
    side_hits:  [dynamic]Mem_Hit,
    side_items: [dynamic]Side_Item,
    side_chars: [dynamic]u8,
    side_title: [2]int,
    side_w:     f32,
    ann_x:      [dynamic]f32,

    scale:      f32,
    small_text: Text_Batch,
    body_text:  Text_Batch,
    title_text: Text_Batch,
    tip_text:   Text_Batch,
    row_text:   Text_Arena,
}

memory_build :: proc(v: ^Memory_View, font: ^text.Font_Set) -> ^box.Box {
    v.root = box.New({}, "memory")
    v.root->style()->
        set_width(100, node.percent)->
        set_flex_grow(1)->
        set_flex_shrink(1)->
        set_flex_direction(.Row)->
        set_align_items(.Stretch)->
        set_display(.None)
    v.mode = .Fit
    v.graph_hover = -1
    v.hide_inspector = true
    v.with_engine = true
    v.sort_dir = -1
    v.dirty = true

    when !telemetry.ENABLED {
        note := label("Memory is recorded only in builds with -define:BANANA_TELEMETRY=true. See docs/profiling.md.", TEXT_DIM, FONT_SIZE)
        note.root->style()->set_padding(16)
        v.root->add(note.root)
        return v.root
    }

    text_batch_init(&v.small_text, font, FONT_SIZE_SM)
    text_batch_init(&v.body_text, font, FONT_SIZE)
    text_batch_init(&v.title_text, font, SIDE_TITLE_SIZE)
    text_batch_init(&v.tip_text, font, FONT_SIZE)

    main := box.New({}, "memory-main")
    main->style()->
        set_flex_grow(1)->
        set_flex_shrink(1)->
        set_flex_basis(0, node.percent)->
        set_flex_direction(.Column)->
        set_align_items(.Stretch)->
        set_overflow(.Hidden)

    v.bar = _mem_painted("memory-bar", v, _mem_bar_paint)
    v.bar->style()->set_height(BAR_H)->set_flex_shrink(0)
    v.bar->on(events.MOUSE_DOWN_EVENT, _mem_bar_down)

    v.strip = _mem_painted("memory-strip", v, _mem_strip_paint)
    v.strip->style()->set_height(MEM_STRIP_H)->set_flex_shrink(0)
    v.strip->on(events.MOUSE_DOWN_EVENT, _mem_strip_down)

    v.graph = _mem_painted("memory-graph", v, _mem_graph_paint)
    v.graph->style()->set_height(MEM_HEAD_H + MEM_GRAPH_H)->set_flex_shrink(0)
    v.graph->on(events.MOUSE_DOWN_EVENT, _mem_graph_down)
    v.graph->on(events.MOUSE_MOVE_EVENT, _mem_graph_move)
    v.graph->on(events.MOUSE_UP_EVENT, _mem_graph_up)
    v.graph->on(events.MOUSE_WHEEL_EVENT, _mem_graph_wheel)

    scope_row := row_box("memory-scope-row")
    scope_row->style()->
        set_width(100, node.percent)->
        set_height(MEM_SCOPE_H)->
        set_flex_shrink(0)->
        set_align_items(.Center)
    v.scope_bar = _mem_painted("memory-scope", v, _mem_scope_paint)
    v.scope_bar->style()->set_flex_grow(1)->set_flex_shrink(1)->set_height(100, node.percent)
    v.scope_bar->on(events.MOUSE_DOWN_EVENT, _mem_scope_down)
    v.filter = input_field("Filter", "memory-filter")
    v.filter->style()->set_width(140)->set_height(22)->set_flex_shrink(0)->set_margin_right(10)
    v.filter.oninput = _mem_filter_input
    scope_row->add(v.scope_bar, v.filter)

    v.table_head = _mem_painted("memory-table-head", v, _mem_head_paint)
    v.table_head->style()->set_height(MEM_TH_H)->set_flex_shrink(0)
    v.table_head->on(events.MOUSE_DOWN_EVENT, _mem_head_down)

    v.table = inspector_scroll(BG, "memory-table")
    v.table->style()->
        set_width(100, node.percent)->
        set_flex_grow(1)->
        set_flex_shrink(1)->
        set_flex_basis(0, node.percent)
    v.table_body = _mem_painted("memory-table-body", v, _mem_table_paint)
    v.table_body->style()->set_width(100, node.percent)->set_height(MEM_ROW_H)->set_flex_shrink(0)
    v.table_body->on(events.MOUSE_DOWN_EVENT, _mem_table_down)
    v.table->add(v.table_body)

    main->add(v.bar, v.strip, v.graph, divider(false), scope_row, divider(false), v.table_head, v.table)

    edge := box.New({background = LINE}, "memory-split")
    edge->style()->set_width(1)->set_flex_shrink(0)->set_height(100, node.percent)

    v.side = inspector_scroll(PANEL, "memory-side")
    v.side_w = SIDE_MIN_W
    v.side->style()->set_width(SIDE_MIN_W)->set_flex_shrink(0)->set_height(100, node.percent)
    side_back := box.New({background = PANEL}, "memory-side-back")
    side_back->style()->set_flex_shrink(0)->set_height(100, node.percent)->set_flex_direction(.Column)
    side_back->add(v.side)
    v.side_body = _mem_painted("memory-side-body", v, _mem_side_paint)
    v.side_body->style()->set_width(100, node.percent)->set_height(40)->set_flex_shrink(0)
    v.side_body->on(events.MOUSE_DOWN_EVENT, _mem_side_down)
    v.side->add(v.side_body)

    v.tips = _mem_painted("memory-tips", v, _mem_tips_paint)
    _mem_overlay(v.tips, OVERLAY_Z)
    v.tips->style()->set_pointer_events(.None)

    v.popup = _mem_painted("memory-popup", v, _mem_popup_paint)
    _mem_overlay(v.popup, OVERLAY_Z + 1)
    v.popup->style()->set_display(.None)
    v.popup->on(events.MOUSE_DOWN_EVENT, _mem_popup_down)

    v.root->add(main, edge, side_back, v.tips, v.popup)
    return v.root
}

memory_destroy :: proc(v: ^Memory_View) {
    text_batch_destroy(&v.small_text)
    text_batch_destroy(&v.body_text)
    text_batch_destroy(&v.title_text)
    text_batch_destroy(&v.tip_text)
    text_arena_destroy(&v.row_text)
    delete(v.marks)
    delete(v.open)
    delete(v.filter_text)
    delete(v.sites)
    delete(v.owners)
    delete(v.comp_of)
    delete(v.site_now)
    delete(v.site_before)
    delete(v.site_act)
    delete(v.own_now)
    delete(v.own_before)
    delete(v.own_act)
    delete(v.census)
    delete(v.rows)
    delete(v.leaks)
    delete(v.menu)
    delete(v.bar_hits)
    delete(v.strip_hits)
    delete(v.graph_hits)
    delete(v.scope_hits)
    delete(v.head_hits)
    delete(v.popup_hits)
    delete(v.side_hits)
    delete(v.side_items)
    delete(v.side_chars)
    delete(v.ann_x)
    v^ = {}
}

memory_show :: proc(v: ^Memory_View, shown: bool) {
    v.root->style()->set_display(.Flex if shown else .None)
    if !shown {
        _mem_close_popup(v)
    }
}

memory_filter_field :: proc(v: ^Memory_View) -> ^node.BaseNode {
    return cast(^node.BaseNode)v.filter
}

memory_side_title :: proc(v: ^Memory_View) -> string {
    return string(v.side_chars[v.side_title[0]:v.side_title[1]])
}

@(private = "file")
_mem_painted :: proc(key: string, v: ^Memory_View, paint: proc(v: ^Memory_View, r: common.Rect)) -> ^Mem_Painted {
    n := new(Mem_Painted)
    node.Init(n, key)
    own_style(auto_cast(n))
    n.view = v
    n.paint = paint
    n.draw = transmute(proc(self: ^node.BaseNode))_mem_painted_draw
    n.on_free = transmute(proc(self: ^node.BaseNode))_mem_painted_free
    return n
}

@(private = "file")
_mem_painted_draw :: proc(self: ^Mem_Painted) {
    if self.rect.w > 0 && self.rect.h > 0 {
        self.paint(self.view, self.rect)
    }
}

@(private = "file")
_mem_painted_free :: proc(self: ^Mem_Painted) {
    free(self._internal_style)
}

@(private = "file")
_mem_overlay :: proc(n: ^Mem_Painted, z: i32) {
    n.z_index = z
    n.creates_stacking_context = true
    n->style()->
        set_position(.Absolute)->
        set_left(0)->
        set_top(0)->
        set_width(100, node.percent)->
        set_height(100, node.percent)
}

@(private = "file")
_fmt_b :: proc(n: f64) -> string {
    a := abs(n)
    switch {
    case a >= 1 << 30:
        return fmt.tprintf("%.2f GB", n / (1 << 30))
    case a >= 1 << 20:
        return fmt.tprintf("%.2f MB", n / (1 << 20))
    case a >= 100 << 10:
        return fmt.tprintf("%.0f KB", n / (1 << 10))
    case a >= 1 << 10:
        return fmt.tprintf("%.1f KB", n / (1 << 10))
    }
    return fmt.tprintf("%.0f B", n)
}

@(private = "file")
_fmt_d :: proc(n: f64) -> string {
    if abs(n) < 1 {
        return "0"
    }
    return fmt.tprintf("%s%s", "+" if n > 0 else "-", _fmt_b(abs(n)))
}

@(private = "file")
_fmt_n :: proc(n: int) -> string {
    digits := fmt.tprintf("%d", abs(n))
    b := strings.builder_make(context.temp_allocator)
    if n < 0 {
        strings.write_byte(&b, '-')
    }
    for i in 0 ..< len(digits) {
        if i > 0 && (len(digits) - i) % 3 == 0 {
            strings.write_byte(&b, ',')
        }
        strings.write_byte(&b, digits[i])
    }
    return strings.to_string(b)
}

@(private = "file")
_fmt_r :: proc(n: f64) -> string {
    return "0" if n < 0.05 else fmt.tprintf("%.1f", n)
}

@(private = "file")
_change_ink :: proc(d: f64) -> Color {
    if d > 0 {
        return C_RED
    }
    if d < 0 {
        return C_GREEN
    }
    return TEXT_DIM
}

@(private = "file")
_mem_reset :: proc(v: ^Memory_View) {
    v.count = 0
    v.mode = .Fit
    clear(&v.marks)
    v.a = {}
    v.b = {}
    v.saved = {}
    v.picks = {}
    v.has_sel = false
    v.leaks_only = false
    v.drag = {}
    v.graph_hover = -1
    _mem_close_popup(v)
    v.dirty = true
}

memory_collect :: proc(v: ^Memory_View) {
    when !telemetry.ENABLED {
        return
    }
    v.info = telemetry.capture_info()
    v.tracking = telemetry.memory_stats().tracking
    if v.info.generation != v.generation {
        v.generation = v.info.generation
        _mem_reset(v)
    }
    v.count = v.info.frames
}

@(private = "file")
_latest :: proc(v: ^Memory_View) -> int {
    return max(v.count - 1, 0)
}

@(private = "file")
_span :: proc(v: ^Memory_View) -> (a, b: int) {
    last := _latest(v)
    switch v.mode {
    case .Fit:
        return 0, last
    case .Follow:
        b = last
        a = last - (v.vb - v.va)
    case .Held:
        a, b = v.va, v.vb
    }
    a = max(0, a)
    b = min(last, b)
    if b <= a {
        b = min(last, a + 1)
    }
    return
}

@(private = "file")
_set_view :: proc(v: ^Memory_View, a, b: int) {
    last := _latest(v)
    w := max(MEM_MIN_SPAN, b - a)
    if w >= last {
        v.mode = .Fit
        return
    }
    start := max(0, a)
    if start + w >= last {
        v.mode = .Follow
        v.va = last - w
        v.vb = last
        return
    }
    v.mode = .Held
    v.va = start
    v.vb = start + w
}

@(private = "file")
_end_frame :: proc(v: ^Memory_View) -> int {
    return v.b.frame if v.b.kind != .None else _latest(v)
}

@(private = "file")
_is_range :: proc(v: ^Memory_View) -> bool {
    return v.a.kind == .Temp
}

@(private = "file")
_end_name :: proc(e: Endpoint) -> string {
    if e.kind == .Temp {
        return fmt.tprintf("frame %s", _fmt_n(e.frame))
    }
    return fmt.tprintf("%c", e.letter)
}

@(private = "file")
_pair_name :: proc(v: ^Memory_View) -> string {
    if v.a.kind == .None {
        return ""
    }
    return fmt.tprintf("%s to %s", _end_name(v.a), _end_name(v.b) if v.b.kind != .None else "now")
}

@(private = "file")
_mark_of :: proc(v: ^Memory_View, letter: u8) -> (Mark, bool) {
    for m in v.marks {
        if m.letter == letter {
            return m, true
        }
    }
    return {}, false
}

@(private = "file")
_end_of :: proc(m: Mark) -> Endpoint {
    return {kind = .Mark, letter = m.letter, frame = m.frame}
}

@(private = "file")
_next_letter :: proc(v: ^Memory_View) -> u8 {
    for c in u8('A') ..= u8('Z') {
        if _, used := _mark_of(v, c); !used {
            return c
        }
    }
    return 0
}

@(private = "file")
_set_compare :: proc(v: ^Memory_View, from, to: Endpoint) {
    f, t := from, to
    if f.kind == .None && t.kind != .None {
        f, t = t, {}
    }
    if f.kind != .None && t.kind != .None && t.frame < f.frame {
        f, t = t, f
    }
    if f.kind != .Temp {
        v.saved = {}
        v.picks = {f.letter if f.kind == .Mark else 0, t.letter if t.kind == .Mark else 0}
    }
    v.a = f
    v.b = t
    v.sort_set = false
    v.sort_dir = -1
    _mem_changed(v)
}

@(private = "file")
_select_range :: proc(v: ^Memory_View, f0, f1: int) {
    if !_is_range(v) {
        v.saved = {v.a, v.b}
    }
    saved := v.saved
    _set_compare(v, {kind = .Temp, frame = min(f0, f1)}, {kind = .Temp, frame = max(f0, f1)})
    v.saved = saved
}

@(private = "file")
_still_marked :: proc(v: ^Memory_View, e: Endpoint) -> Endpoint {
    if e.kind != .Mark {
        return {}
    }
    if m, ok := _mark_of(v, e.letter); ok {
        return _end_of(m)
    }
    return {}
}

@(private = "file")
_drop_range :: proc(v: ^Memory_View) -> bool {
    if !_is_range(v) {
        return false
    }
    s := v.saved
    v.a = {}
    v.b = {}
    _set_compare(v, _still_marked(v, s[0]), _still_marked(v, s[1]))
    return true
}

@(private = "file")
_add_mark :: proc(v: ^Memory_View, frame: int) -> (Mark, bool) {
    _drop_range(v)
    letter := _next_letter(v)
    if letter == 0 || v.count == 0 {
        return {}, false
    }
    m := Mark{letter = letter, frame = clamp(frame, 0, _latest(v))}
    append(&v.marks, m)
    if v.a.kind == .None {
        _set_compare(v, _end_of(m), {})
    }
    _mem_changed(v)
    return m, true
}

@(private = "file")
_delete_mark :: proc(v: ^Memory_View, letter: u8) {
    _drop_range(v)
    for m, i in v.marks {
        if m.letter == letter {
            ordered_remove(&v.marks, i)
            break
        }
    }
    if v.a.kind == .Mark && v.a.letter == letter {
        _set_compare(v, v.b, {})
    } else if v.b.kind == .Mark && v.b.letter == letter {
        _set_compare(v, v.a, {})
    }
    _mem_changed(v)
}

@(private = "file")
_in_pair :: proc(v: ^Memory_View, letter: u8) -> bool {
    return (v.a.kind == .Mark && v.a.letter == letter) || (v.b.kind == .Mark && v.b.letter == letter)
}

@(private = "file")
_pick :: proc(v: ^Memory_View, letter: u8) {
    _drop_range(v)
    p := make([dynamic]u8, 0, 3, context.temp_allocator)
    for x in v.picks {
        if x != 0 && _in_pair(v, x) {
            append(&p, x)
        }
    }
    found := -1
    for x, i in p {
        if x == letter {
            found = i
        }
    }
    if found >= 0 {
        ordered_remove(&p, found)
    } else {
        append(&p, letter)
        if len(p) > 2 {
            ordered_remove(&p, 0)
        }
    }
    from, to: Endpoint
    if len(p) > 0 {
        m, _ := _mark_of(v, p[0])
        from = _end_of(m)
    }
    if len(p) > 1 {
        m, _ := _mark_of(v, p[1])
        to = _end_of(m)
    }
    _set_compare(v, from, to)
}

memory_mark_now :: proc(v: ^Memory_View) {
    _drop_range(v)
    prev := v.b if v.b.kind != .None else v.a
    m, ok := _add_mark(v, _latest(v))
    if !ok {
        return
    }
    if v.a.kind != .None && !(v.a.kind == .Mark && v.a.letter == m.letter) {
        _set_compare(v, prev, _end_of(m))
    }
}

memory_escape :: proc(v: ^Memory_View) {
    switch {
    case v.popup_kind != .None:
        _mem_close_popup(v)
    case v.has_sel:
        v.has_sel = false
        v.has_kid_sel = false
    case v.leaks_only:
        v.leaks_only = false
    case:
        _drop_range(v)
    }
    _mem_changed(v)
}

memory_toggle_record :: proc(v: ^Memory_View) {
    if !v.info.capturing && v.info.limit_hit {
        return
    }
    telemetry.capture_set(!v.info.capturing)
    v.info = telemetry.capture_info()
}

memory_key :: proc(v: ^Memory_View, key: events.Key, mods: events.Mods) -> bool {
    #partial switch key {
    case .Space:
        memory_toggle_record(v)
    case .M:
        memory_mark_now(v)
    case .Home:
        v.mode = .Fit
        _mem_changed(v)
    case .End:
        if v.mode == .Held {
            a, b := _span(v)
            _set_view(v, _latest(v) - (b - a), _latest(v))
        }
        _mem_changed(v)
    case .Up:
        _mem_step(v, -1)
    case .Down:
        _mem_step(v, 1)
    case .Right:
        if v.has_sel {
            v.open[v.sel] = true
            _mem_changed(v)
        }
    case .Left:
        if v.has_sel {
            delete_key(&v.open, v.sel)
            _mem_changed(v)
        }
    case .Slash:
        if .Shift not_in mods {
            return false
        }
        _mem_toggle_keys(v)
    case .Escape:
        memory_escape(v)
    case:
        return false
    }
    return true
}

@(private = "file")
_mem_changed :: proc(v: ^Memory_View) {
    v.dirty = true
}

@(private = "file")
_mem_row_index :: proc(v: ^Memory_View) -> int {
    if !v.has_sel {
        return -1
    }
    for r, i in v.rows {
        if !r.kid && r.id == v.sel {
            return i
        }
    }
    return -1
}

@(private = "file")
_mem_step :: proc(v: ^Memory_View, step: int) {
    v.has_kid_sel = false
    tops := make([dynamic]int, 0, len(v.rows), context.temp_allocator)
    at := -1
    for r, i in v.rows {
        if r.kid {
            continue
        }
        if v.has_sel && r.id == v.sel {
            at = len(tops)
        }
        append(&tops, i)
    }
    if len(tops) == 0 {
        return
    }
    k := 0 if at < 0 else clamp(at + step, 0, len(tops) - 1)
    r := v.rows[tops[k]]
    v.sel = r.id
    v.has_sel = true
    _mem_reveal(v, r)
    _mem_changed(v)
}

@(private = "file")
_mem_reveal :: proc(v: ^Memory_View, r: Mem_Row) {
    view := v.table.rect
    top := v.table_body.rect.y + r.y
    if top < view.y || top + r.h > view.y + view.h {
        scroll.to(v.table, 0, max(r.y - view.h * 0.5, 0))
    }
}

@(private = "file")
_mem_jump :: proc(v: ^Memory_View, id: Row_Id) {
    group: Mem_Group
    switch id.kind {
    case .Component:
        group = .Component
    case .Node:
        group = .Node
    case .Subsystem:
        group = .Subsystem
    case .Site:
        group = .Call_Site
    }
    _mem_set_group(v, group)
    v.sel = id
    v.has_sel = true
    _mem_refresh(v)
    if at := _mem_row_index(v); at >= 0 {
        _mem_reveal(v, v.rows[at])
    }
}

@(private = "file")
_mem_set_group :: proc(v: ^Memory_View, g: Mem_Group) {
    v.leaks_only = false
    v.group = g
    v.has_sel = false
    v.has_kid_sel = false
    clear(&v.open)
    v.sort_set = false
    v.sort_dir = -1
    _mem_changed(v)
}

@(private = "file")
_mem_filter_input :: proc(self: ^ui_input.Input, value: string) {
    p := _panel
    if p == nil {
        return
    }
    v := &p.memory
    clear(&v.filter_text)
    append(&v.filter_text, strings.trim_space(value))
    _mem_changed(v)
}

@(private = "file")
_heap_at :: proc(v: ^Memory_View, i: int) -> i64 {
    if v.count == 0 {
        return 0
    }
    f := telemetry.frame_at(clamp(i, 0, v.count - 1))
    heap := f.memory.live_bytes
    if v.hide_inspector {
        heap -= f.memory.subsystems[.Inspector]
    }
    return heap
}

@(private = "file")
_totals_at :: proc(v: ^Memory_View, i: int) -> (t: Mem_Totals) {
    if v.count == 0 {
        return
    }
    f := telemetry.frame_at(clamp(i, 0, v.count - 1))
    t.heap = _heap_at(v, i)
    t.inspector = f.memory.subsystems[.Inspector] if v.hide_inspector else 0
    t.capture = f.memory.capture_bytes
    t.private = i64(f.memory.private_bytes)
    t.other = max(t.private - t.heap - t.inspector - t.capture, 0)
    return
}

@(private = "file")
_avg_range :: proc(v: ^Memory_View) -> (a, b: int) {
    if v.a.kind != .None {
        return max(0, v.a.frame), max(0, _end_frame(v))
    }
    return _span(v)
}

@(private = "file")
_avg_name :: proc(v: ^Memory_View) -> string {
    if v.a.kind != .None {
        return _pair_name(v)
    }
    return "whole recording" if v.mode == .Fit else "frames in view"
}

@(private = "file")
_alive_at :: proc(o: telemetry.Owner, f: int) -> bool {
    return o.born <= f && (o.died < 0 || o.died > f)
}

@(private = "file")
_resolve_components :: proc(v: ^Memory_View) {
    n := len(v.owners)
    resize(&v.comp_of, n)
    for i in 0 ..< n {
        v.comp_of[i] = max(u32)
    }
    if n > 0 {
        v.comp_of[0] = 0
    }
    chain := make([dynamic]u32, 0, 64, context.temp_allocator)
    for i in 1 ..< n {
        if v.comp_of[i] != max(u32) {
            continue
        }
        clear(&chain)
        at := u32(i)
        found := u32(0)
        for steps := 0; steps < 512; steps += 1 {
            if at == 0 || int(at) >= n {
                break
            }
            if v.comp_of[at] != max(u32) {
                found = v.comp_of[at]
                break
            }
            append(&chain, at)
            if v.owners[at].kind == .Component {
                found = at
                break
            }
            at = v.owners[at].parent
        }
        for c in chain {
            v.comp_of[c] = found
        }
    }
}

@(private = "file")
_name_key :: proc(s: string) -> u64 {
    return hash.fnv64a(transmute([]byte)s)
}

@(private = "file")
_comp_name :: proc(v: ^Memory_View, owner: u32, sub: telemetry.Subsystem) -> string {
    if owner == 0 || int(owner) >= len(v.owners) {
        return ENGINE_SHARED
    }
    if !v.with_engine && sub in ENGINE_SUBSYSTEMS && v.owners[owner].kind != .Component {
        return ENGINE_SHARED
    }
    c := v.comp_of[owner]
    if c == 0 {
        return OUTSIDE
    }
    return v.owners[c].name
}

@(private = "file")
_node_name :: proc(v: ^Memory_View, o: u32) -> string {
    if int(o) >= len(v.owners) {
        return "?"
    }
    w := v.owners[o]
    if w.key != "" {
        return fmt.tprintf("%s %s", w.name, w.key)
    }
    return fmt.tprintf("%s #%d", w.name, o)
}

@(private = "file")
_owner_held :: proc(v: ^Memory_View, owner: u32) -> i64 {
    held := i64(0)
    for key, h in v.own_now {
        o, s := telemetry.owner_of_key(key)
        if o == owner && !_hidden_sub(v, s) {
            held += h.bytes
        }
    }
    return held
}

@(private = "file")
_site_label :: proc(v: ^Memory_View, i: int) -> string {
    loc := v.sites[i].location
    path := loc.file_path
    cut := 0
    seen := 0
    for k := len(path) - 1; k >= 0; k -= 1 {
        if path[k] == '/' || path[k] == '\\' {
            seen += 1
            if seen == 2 {
                cut = k + 1
                break
            }
        }
    }
    return fmt.tprintf("%s:%d", path[cut:], loc.line)
}

@(private = "file")
_site_proc :: proc(v: ^Memory_View, i: int) -> string {
    name := v.sites[i].location.procedure
    return name if name != "" else _site_label(v, i)
}

@(private = "file")
_matches :: proc(v: ^Memory_View, name, src: string) -> bool {
    if len(v.filter_text) == 0 {
        return true
    }
    needle := strings.to_lower(string(v.filter_text[:]), context.temp_allocator)
    hay := strings.to_lower(fmt.tprintf("%s %s", name, src), context.temp_allocator)
    return strings.contains(hay, needle)
}

@(private = "file")
_hidden_sub :: proc(v: ^Memory_View, s: telemetry.Subsystem) -> bool {
    return v.hide_inspector && s == .Inspector
}

@(private = "file")
_mem_refresh :: proc(v: ^Memory_View) {
    free_all(text_arena_allocator(&v.row_text))
    context.temp_allocator = text_arena_allocator(&v.row_text)
    clear(&v.rows)
    clear(&v.leaks)
    v.leak_bytes = 0
    if v.count == 0 {
        return
    }
    end := _end_frame(v)
    telemetry.sites_read(&v.sites)
    telemetry.owners_read(&v.owners)
    _resolve_components(v)
    telemetry.held_at(.Sites, end, &v.site_now)
    telemetry.held_at(.Owners, end, &v.own_now)
    clear(&v.site_before)
    clear(&v.own_before)
    if v.a.kind != .None {
        telemetry.held_at(.Sites, v.a.frame, &v.site_before)
        telemetry.held_at(.Owners, v.a.frame, &v.own_before)
    }
    wa, wb := _avg_range(v)
    v.window = {wa, wb}
    telemetry.activity_in(.Sites, wa, wb, &v.site_act)
    telemetry.activity_in(.Owners, wa, wb, &v.own_act)
    telemetry.census(&v.census)
    frames := f64(max(wb - wa + 1, 1))

    owner_held := make(map[u32]i64, 64, context.temp_allocator)
    for key, held in v.own_now {
        o, s := telemetry.owner_of_key(key)
        if !_hidden_sub(v, s) {
            owner_held[o] += held.bytes
        }
    }
    for o, i in v.owners {
        if i == 0 || o.kind == .None || o.died < 0 || o.died > end {
            continue
        }
        if end - o.died > MEM_LEAK_AGE && owner_held[u32(i)] > 0 {
            append(&v.leaks, Annotation{frame = o.died, owner = u32(i)})
            v.leak_bytes += owner_held[u32(i)]
        }
    }

    switch v.group {
    case .Component:
        _rows_components(v, end, frames)
    case .Node:
        _rows_nodes(v, end, frames)
    case .Subsystem:
        _rows_subsystems(v, frames)
    case .Call_Site:
        _rows_sites(v, frames)
    }
    _mem_sort_rows(v)
    _mem_add_kids(v)
    y := f32(0)
    for &r in v.rows {
        r.y = y
        r.h = MEM_KID_H if r.kid else MEM_ROW_H
        y += r.h
    }
}

@(private = "file")
_bucket_add :: proc(b: ^Bucket, s: telemetry.Subsystem, held: telemetry.Held) {
    b.retained += held.bytes
    b.blocks += held.blocks
    b.subs[s] += held.bytes
}

@(private = "file")
_row_from :: proc(v: ^Memory_View, id: Row_Id, name, src: string, b: Bucket, frames: f64) -> Mem_Row {
    return {
        id        = id,
        name      = name,
        src       = src,
        retained  = b.retained,
        blocks    = b.blocks,
        before    = b.before,
        has_delta = v.a.kind != .None,
        alloc     = f64(b.alloc) / frames,
        free      = f64(b.free) / frames,
        subs      = b.subs,
        freed_at  = -1,
    }
}

@(private = "file")
_rows_components :: proc(v: ^Memory_View, end: int, frames: f64) {
    buckets := make(map[string]Bucket, 32, context.temp_allocator)
    for key, held in v.own_now {
        o, s := telemetry.owner_of_key(key)
        if _hidden_sub(v, s) {
            continue
        }
        name := _comp_name(v, o, s)
        b := buckets[name]
        _bucket_add(&b, s, held)
        buckets[name] = b
    }
    for key, held in v.own_before {
        o, s := telemetry.owner_of_key(key)
        if _hidden_sub(v, s) {
            continue
        }
        name := _comp_name(v, o, s)
        b := buckets[name]
        b.before += held.bytes
        buckets[name] = b
    }
    for key, act in v.own_act {
        o, s := telemetry.owner_of_key(key)
        if _hidden_sub(v, s) {
            continue
        }
        name := _comp_name(v, o, s)
        if name not_in buckets {
            continue
        }
        b := buckets[name]
        b.alloc += act.allocs
        b.free += act.frees
        buckets[name] = b
    }
    instances := make(map[string]int, 32, context.temp_allocator)
    before_n := make(map[string]int, 32, context.temp_allocator)
    sources := make(map[string]string, 32, context.temp_allocator)
    for o in v.owners {
        if o.kind != .Component {
            continue
        }
        if o.file != "" && o.name not_in sources {
            sources[o.name] = fmt.tprintf("%s:%d", o.file, o.line)
        }
        if _alive_at(o, end) {
            instances[o.name] += 1
        }
        if v.a.kind != .None && _alive_at(o, v.a.frame) {
            before_n[o.name] += 1
        }
    }
    for name, b in buckets {
        if b.retained == 0 && b.before == 0 {
            continue
        }
        src := sources[name]
        switch name {
        case ENGINE_SHARED:
            src = "fonts, glyph cache, stylesheets, unowned"
        case OUTSIDE:
            src = "nodes the host built"
        }
        if !_matches(v, name, src) {
            continue
        }
        r := _row_from(v, {.Component, _name_key(name)}, name, src, b, frames)
        r.has_rate = true
        if name != ENGINE_SHARED && name != OUTSIDE {
            r.count = instances[name]
            r.before_n = before_n[name]
            r.has_count = true
            if r.count == 0 && r.retained > 0 {
                r.tags += {.Freed_Held}
            }
        }
        if r.has_delta && r.retained - r.before > MEM_GREW && .Freed_Held not_in r.tags {
            r.tags += {.Grew}
        }
        if r.alloc >= MEM_CHURN {
            r.tags += {.Churn}
        }
        append(&v.rows, r)
    }
}

@(private = "file")
_rows_nodes :: proc(v: ^Memory_View, end: int, frames: f64) {
    buckets := make(map[u32]Bucket, 256, context.temp_allocator)
    for key, held in v.own_now {
        o, s := telemetry.owner_of_key(key)
        if o == 0 || _hidden_sub(v, s) {
            continue
        }
        b := buckets[o]
        _bucket_add(&b, s, held)
        buckets[o] = b
    }
    for key, held in v.own_before {
        o, s := telemetry.owner_of_key(key)
        if o == 0 || _hidden_sub(v, s) || o not_in buckets {
            continue
        }
        b := buckets[o]
        b.before += held.bytes
        buckets[o] = b
    }
    for o, b in buckets {
        if b.retained <= 0 || int(o) >= len(v.owners) {
            continue
        }
        w := v.owners[o]
        freed := w.died >= 0 && w.died <= end
        if v.leaks_only && !(freed && end - w.died > MEM_LEAK_AGE) {
            continue
        }
        name := _node_name(v, o)
        comp := _comp_name(v, o, .Nodes)
        src := fmt.tprintf("in %s", comp)
        if freed {
            src = fmt.tprintf("in %s, freed at frame %s", comp, _fmt_n(w.died))
        }
        if !_matches(v, name, src) {
            continue
        }
        r := _row_from(v, {.Node, u64(o)}, name, src, b, frames)
        r.owner = o
        if freed {
            r.freed_at = w.died
            r.tags += {.Freed_Held}
        }
        append(&v.rows, r)
    }
}

@(private = "file")
_rows_subsystems :: proc(v: ^Memory_View, frames: f64) {
    buckets: [telemetry.Subsystem]Bucket
    for i, held in v.site_now {
        if int(i) < len(v.sites) {
            s := v.sites[i].subsystem
            _bucket_add(&buckets[s], s, held)
        }
    }
    for i, held in v.site_before {
        if int(i) < len(v.sites) {
            buckets[v.sites[i].subsystem].before += held.bytes
        }
    }
    for i, act in v.site_act {
        if int(i) < len(v.sites) {
            buckets[v.sites[i].subsystem].alloc += act.allocs
            buckets[v.sites[i].subsystem].free += act.frees
        }
    }
    for b, s in buckets {
        if _hidden_sub(v, s) || (b.retained == 0 && b.before == 0) || !_matches(v, SUBSYSTEM_NAME[s], "") {
            continue
        }
        append(&v.rows, _row_from(v, {.Subsystem, u64(s)}, SUBSYSTEM_NAME[s], "", b, frames))
    }
}

@(private = "file")
_rows_sites :: proc(v: ^Memory_View, frames: f64) {
    seen := make(map[u32]bool, 256, context.temp_allocator)
    for i in v.site_now {
        seen[i] = true
    }
    for i in v.site_before {
        seen[i] = true
    }
    for i in seen {
        if int(i) >= len(v.sites) || _hidden_sub(v, v.sites[i].subsystem) {
            continue
        }
        name := _site_proc(v, int(i))
        src := _site_label(v, int(i))
        if !_matches(v, name, src) {
            continue
        }
        b: Bucket
        _bucket_add(&b, v.sites[i].subsystem, v.site_now[i])
        b.before = v.site_before[i].bytes
        act := v.site_act[i]
        b.alloc = act.allocs
        b.free = act.frees
        append(&v.rows, _row_from(v, {.Site, u64(i)}, name, src, b, frames))
    }
}

@(private = "file")
_sort_key_of :: proc(v: ^Memory_View) -> Mem_Col {
    if v.sort_set {
        return v.sort
    }
    return .Change if v.a.kind != .None else .Retained
}

@(private = "file")
_row_value :: proc(r: Mem_Row, col: Mem_Col) -> f64 {
    #partial switch col {
    case .Count:
        return f64(r.count) if r.has_count else f64(r.blocks)
    case .Per:
        return f64(r.retained) / f64(r.count) if r.count > 0 else -1e18
    case .Change:
        return f64(r.retained - r.before)
    case .Alloc:
        return r.alloc
    case .Free:
        return r.free
    }
    return f64(r.retained)
}

@(private = "file", thread_local)
_sort_col: Mem_Col

@(private = "file", thread_local)
_sort_dir: int

@(private = "file")
_mem_sort_rows :: proc(v: ^Memory_View) {
    _sort_col = _sort_key_of(v)
    _sort_dir = v.sort_dir
    slice.sort_by(v.rows[:], proc(x, y: Mem_Row) -> bool {
        if _sort_col == .Name {
            return x.name < y.name if _sort_dir > 0 else x.name > y.name
        }
        a, b := _row_value(x, _sort_col), _row_value(y, _sort_col)
        if a != b {
            return a < b if _sort_dir > 0 else a > b
        }
        return x.name < y.name
    })
    if v.group == .Node && len(v.rows) > MEM_NODE_ROWS {
        resize(&v.rows, MEM_NODE_ROWS)
    }
}

@(private = "file")
_kids_of :: proc(v: ^Memory_View, r: Mem_Row) -> [dynamic]Kid {
    out := make([dynamic]Kid, 0, 16, context.temp_allocator)
    switch r.id.kind {
    case .Site:
        by_comp := make(map[string]telemetry.Held, 16, context.temp_allocator)
        for key, held in v.census {
            if u64(key.site) != r.id.id || int(key.site) >= len(v.sites) {
                continue
            }
            name := _comp_name(v, key.owner, v.sites[key.site].subsystem)
            h := by_comp[name]
            h.bytes += held.bytes
            h.blocks += held.blocks
            by_comp[name] = h
        }
        for name, held in by_comp {
            append(&out, Kid{id = {.Component, _name_key(name)}, name = name, retained = held.bytes, blocks = held.blocks})
        }
    case .Subsystem:
        for i, held in v.site_now {
            if int(i) < len(v.sites) && u64(v.sites[i].subsystem) == r.id.id {
                append(&out, Kid{id = {.Site, u64(i)}, name = _site_proc(v, int(i)), src = _site_label(v, int(i)), retained = held.bytes, blocks = held.blocks, sub = v.sites[i].subsystem, has_sub = true})
            }
        }
    case .Component, .Node:
        by_site := make(map[u32]telemetry.Held, 16, context.temp_allocator)
        for key, held in v.census {
            if int(key.site) >= len(v.sites) || _hidden_sub(v, v.sites[key.site].subsystem) {
                continue
            }
            mine := false
            if r.id.kind == .Node {
                mine = u64(key.owner) == r.id.id
            } else {
                mine = _name_key(_comp_name(v, key.owner, v.sites[key.site].subsystem)) == r.id.id
            }
            if !mine {
                continue
            }
            h := by_site[key.site]
            h.bytes += held.bytes
            h.blocks += held.blocks
            by_site[key.site] = h
        }
        for i, held in by_site {
            append(&out, Kid{id = {.Site, u64(i)}, name = _site_proc(v, int(i)), src = _site_label(v, int(i)), retained = held.bytes, blocks = held.blocks, sub = v.sites[i].subsystem, has_sub = true})
        }
    }
    slice.sort_by(out[:], proc(a, b: Kid) -> bool {
        return a.retained > b.retained
    })
    if len(out) > MEM_KID_ROWS {
        resize(&out, MEM_KID_ROWS)
    }
    return out
}

@(private = "file")
_mem_add_kids :: proc(v: ^Memory_View) {
    if len(v.open) == 0 {
        return
    }
    tops := slice.clone(v.rows[:], context.temp_allocator)
    clear(&v.rows)
    for r in tops {
        append(&v.rows, r)
        if !v.open[r.id] {
            continue
        }
        for k in _kids_of(v, r) {
            row := Mem_Row{id = r.id, kid = true, jump = k.id, name = k.name, src = k.src, retained = k.retained, blocks = k.blocks, before = r.retained, freed_at = -1}
            if k.has_sub {
                row.subs[k.sub] = k.retained
            }
            append(&v.rows, row)
        }
    }
}

memory_sync :: proc(p: ^Panel, dt: f32) {
    when !telemetry.ENABLED {
        return
    }
    v := &p.memory
    v.scale = p.win.scale if p.win.scale > 0 else 1
    mx, my := p.win.input.mouse_x, p.win.input.mouse_y
    v.mouse = {mx, my}

    bar_h := BAR_H + (BANNER_H if v.info.limit_hit else 0)
    if v.bar.rect.h != bar_h {
        v.bar->style()->set_height(bar_h)
    }
    side_w := clamp(v.root.rect.w * 0.28, SIDE_MIN_W, SIDE_MAX_W)
    if abs(side_w - v.side_w) >= 1 {
        v.side_w = side_w
        v.side->style()->set_width(side_w)
    }

    v.graph_hover = -1
    v.chip_hover = 0
    v.side_hover = {}
    if !v.drag.active && v.popup_kind == .None {
        g := v.graph.rect
        if common.rect_intersect(g, mx, my) && my >= g.y + MEM_HEAD_H && v.count > 0 {
            v.chip_hover = _chip_at(v, mx, my)
            if v.chip_hover == 0 && mx >= _mem_plot(v).x {
                v.graph_hover = _frame_at_x(v, mx)
            }
        }
        if common.rect_intersect(v.side.rect, mx, my) {
            body := v.side_body.rect
            if h, ok := _hit_at(v.side_hits[:], mx, my, body.x, body.y); ok {
                v.side_hover = h
            }
        }
    }

    v.timer -= dt
    over_table := common.rect_intersect(v.table.rect, mx, my)
    if v.dirty || (v.timer <= 0 && !over_table) {
        _mem_refresh(v)
        h := f32(60)
        if len(v.rows) > 0 {
            last := v.rows[len(v.rows) - 1]
            h = max(last.y + last.h, h)
        }
        if abs(v.table_body.rect.h - h) >= 1 {
            v.table_body->style()->set_height(h)
        }
        _mem_side_build(v)
        v.dirty = false
        v.timer = MEM_REFRESH
    }
}

@(private = "file")
_hit_at :: proc(hits: []Mem_Hit, x, y: f32, dx: f32 = 0, dy: f32 = 0) -> (Mem_Hit, bool) {
    for h in hits {
        r := h.rect
        r.x += dx
        r.y += dy
        if common.rect_intersect(r, x, y) {
            return h, true
        }
    }
    return {}, false
}

@(private = "file")
_hot :: proc(v: ^Memory_View, r: common.Rect) -> bool {
    return !v.drag.active && v.popup_kind == .None && common.rect_intersect(r, v.mouse.x, v.mouse.y)
}

@(private = "file")
_ty :: proc(b: ^Text_Batch, cy: f32) -> f32 {
    return cy - b.size * 0.62
}

@(private = "file")
_button :: proc(v: ^Memory_View, p: painter.Painter, hits: ^[dynamic]Mem_Hit, x, cy: f32, caption: string, kind: Mem_Hit_Kind, open := false, fill := C_BTN, edge := LINE, lead: f32 = 0, enabled := true) -> f32 {
    b := &v.body_text
    w := text_width(b, caption) + 18 + lead
    rect := common.Rect{x, cy - 11, w, 22}
    color := fill
    border := edge
    if open {
        color = ROW_SELECT
        border = BTN_ON
    } else if enabled && fill == C_BTN && _hot(v, rect) {
        color = C_BTN_HOVER
    }
    painter.rect(p, rect, color, RADIUS_MD)
    painter.border(p, rect, border, 1, RADIUS_MD)
    text_draw(b, x + 9 + lead, _ty(b, cy), caption, TEXT if enabled else TEXT_FAINT, v.scale)
    if enabled {
        append(hits, Mem_Hit{rect = rect, kind = kind})
    }
    return w
}

@(private = "file")
_toggle :: proc(v: ^Memory_View, p: painter.Painter, b: ^Text_Batch, hits: ^[dynamic]Mem_Hit, x, cy: f32, caption: string, on: bool, kind: Mem_Hit_Kind) -> f32 {
    w := 5 + 12 + 6 + text_width(b, caption) + 7
    rect := common.Rect{x, cy - 10, w, 20}
    hot := _hot(v, rect)
    if hot {
        painter.rect(p, rect, ROW_HOVER, 4)
    }
    _check(p, x + 5, cy - 6, ACCENT if on else TEXT_FAINT, on)
    text_draw(b, x + 23, _ty(b, cy), caption, TEXT if hot else TEXT_DIM, v.scale)
    append(hits, Mem_Hit{rect = rect, kind = kind})
    return w
}

@(private = "file")
_mem_bar_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    b := &v.body_text
    clear(&v.bar_hits)
    painter.rect(p, {r.x, r.y, r.w, BAR_H}, PANEL)
    painter.rect(p, {r.x, r.y + BAR_H - 1, r.w, 1}, LINE)
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)
    cy := r.y + BAR_H * 0.5
    x := r.x + 10

    recording := v.info.capturing
    rec_x := x
    if recording {
        x += _button(v, p, &v.bar_hits, x, cy, "Stop", .Record, fill = C_REC, edge = C_REC_EDGE, lead = 14) + 8
    } else {
        x += _button(v, p, &v.bar_hits, x, cy, "Record", .Record, lead = 14) + 8
    }
    text_flush(b, p)
    if recording {
        painter.rect(p, {rec_x + 9, cy - 4, 8, 8}, TEXT, 1)
    } else {
        painter.rect(p, {rec_x + 9, cy - 4, 8, 8}, C_RED, 4)
    }
    x += _button(v, p, &v.bar_hits, x, cy, "Clear", .Clear, enabled = v.count > 0) + 14

    right := r.x + r.w - 10
    right -= text_width(b, "?") + 18
    _button(v, p, &v.bar_hits, right, cy, "?", .Keys, open = v.popup_kind == .Keys)
    right -= text_width(b, "Options") + 18 + 8
    _button(v, p, &v.bar_hits, right, cy, "Options", .Options, open = v.popup_kind == .Options)

    ty := _ty(b, cy)
    frames_num := _fmt_n(v.count)
    size_val := _fmt_b(f64(v.info.bytes))
    of := " of 2 GB" if v.info.limited else ""
    frames_w := text_width(b, frames_num) + text_width(b, " frames") + 14
    size_w := text_width(b, size_val) + text_width(b, of) + 14
    limit_w := 5 + 12 + 6 + text_width(b, "2 GB limit") + 7 + 8
    avail := right - 10 - x
    show_track := v.info.limited && avail >= frames_w + 88 + size_w + limit_w
    show_limit := avail >= frames_w + size_w + limit_w

    text_draw(b, x, ty, frames_num, TEXT, v.scale)
    x += text_width(b, frames_num)
    text_draw(b, x, ty, " frames", TEXT_DIM, v.scale)
    x += text_width(b, " frames") + 14

    if show_track {
        meter := common.Rect{x, cy - 2.5, 80, 5}
        painter.rect(p, meter, LINE, 2.5)
        share := min(f32(f64(v.info.bytes) / f64(telemetry.CAPTURE_LIMIT)), 1)
        if share > 0 {
            painter.rect(p, {meter.x, meter.y, max(meter.w * share, 2), meter.h}, C_RED if share > 0.9 else BTN_ON, 2.5)
        }
        x += 88
    }

    text_draw(b, x, ty, size_val, TEXT, v.scale)
    x += text_width(b, size_val)
    if of != "" {
        text_draw(b, x, ty, of, TEXT_DIM, v.scale)
        x += text_width(b, of)
    }
    x += 12

    if show_limit {
        x += _toggle(v, p, b, &v.bar_hits, x, cy, "2 GB limit", v.info.limited, .Limit) + 8
    }

    if !v.tracking {
        room := right - 10 - (x + 8)
        notes := [3]string{
            "Heap tracking is off: wrap context.allocator in telemetry.Tracker.",
            "Heap tracking is off (wrap context.allocator)",
            "Heap tracking off",
        }
        for note in notes {
            if text_width(b, note) <= room {
                text_draw(b, right - 10 - text_width(b, note), ty, note, C_RED, v.scale)
                break
            }
        }
    }
    text_flush(b, p)

    if v.info.limit_hit {
        band := common.Rect{r.x, r.y + BAR_H, r.w, BANNER_H}
        painter.rect(p, band, C_REC)
        painter.rect(p, {band.x, band.y + band.h - 1, band.w, 1}, C_REC_EDGE)
        bcy := band.y + BANNER_H * 0.5
        clear_w := text_width(b, "Clear") + 18
        unlim_w := text_width(b, "Remove limit") + 18
        rx := band.x + band.w - 10 - clear_w
        _button(v, p, &v.bar_hits, rx, bcy, "Clear", .Clear, fill = C_REC, edge = C_REC_EDGE)
        rx -= unlim_w + 8
        _button(v, p, &v.bar_hits, rx, bcy, "Remove limit", .Unlimit, fill = C_REC, edge = C_REC_EDGE)
        caption := "Recording stopped at the 2 GB limit."
        text_draw(b, band.x + 12, _ty(b, bcy), text_fit(b, caption, max(rx - band.x - 20, 0)), C_ANN_TEXT, v.scale)
        text_flush(b, p)
    }
}

@(private = "file")
_mem_bar_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil || e.button != 0 {
        return
    }
    v := &p.memory
    h, ok := _hit_at(v.bar_hits[:], e.x, e.y)
    if !ok {
        if v.popup_kind != .None {
            _mem_close_popup(v)
        }
        return
    }
    #partial switch h.kind {
    case .Record:
        memory_toggle_record(v)
    case .Clear:
        telemetry.capture_clear()
        v.info = telemetry.capture_info()
        v.generation = v.info.generation
        _mem_reset(v)
    case .Limit:
        telemetry.capture_limit_set(!v.info.limited)
        v.info = telemetry.capture_info()
    case .Unlimit:
        telemetry.capture_limit_set(false)
        telemetry.capture_set(true)
        v.info = telemetry.capture_info()
    case .Options:
        if v.popup_kind == .Options {
            _mem_close_popup(v)
        } else {
            _mem_open_popup(v, .Options, {h.rect.x + h.rect.w, h.rect.y + h.rect.h + 4})
        }
    case .Keys:
        _mem_toggle_keys(v)
    }
    events.stop_propagation(s)
    events.prevent_default(s)
}

@(private = "file")
_mem_toggle_keys :: proc(v: ^Memory_View) {
    if v.popup_kind == .Keys {
        _mem_close_popup(v)
        return
    }
    at := [2]f32{v.root.rect.x + v.root.rect.w - 10, v.root.rect.y + BAR_H}
    for h in v.bar_hits {
        if h.kind == .Keys {
            at = {h.rect.x + h.rect.w, h.rect.y + h.rect.h + 4}
        }
    }
    _mem_open_popup(v, .Keys, at)
}

@(private = "file")
_strip_item_w :: proc(b: ^Text_Batch, key, value: string) -> f32 {
    return 10 + text_width(b, key) + 6 + text_width(b, value) + 10
}

@(private = "file")
_strip_item :: proc(v: ^Memory_View, p: painter.Painter, x: ^f32, r: common.Rect, key, value: string, ink: Color, last := false) -> common.Rect {
    b := &v.body_text
    ty := _ty(b, r.y + r.h * 0.5)
    start := x^
    x^ += 10
    text_draw(b, x^, ty, key, TEXT_FAINT, v.scale)
    x^ += text_width(b, key) + 6
    text_draw(b, x^, ty, value, ink, v.scale)
    x^ += text_width(b, value) + 10
    if !last {
        painter.rect(p, {x^, r.y + 6, 1, r.h - 12}, LINE)
    }
    return {start, r.y, x^ - start, r.h}
}

@(private = "file")
_mem_strip_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    b := &v.body_text
    clear(&v.strip_hits)
    painter.rect(p, r, C_WELL)
    painter.rect(p, {r.x, r.y + r.h - 1, r.w, 1}, LINE)
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)
    cy := r.y + r.h * 0.5
    x := r.x + 2
    if v.count == 0 {
        msg := "Waiting for frames. Press Stop or Space to pause." if v.info.capturing else "No frames recorded yet. Press Record or Space."
        text_draw(b, x + 10, _ty(b, cy), msg, TEXT_FAINT, v.scale)
        text_flush(b, p)
        return
    }
    held := "none"
    if len(v.leaks) > 0 {
        held = fmt.tprintf("%d, %s", len(v.leaks), _fmt_b(f64(v.leak_bytes)))
    }
    lead := "Freed, still held"
    lx := r.x + r.w - _strip_item_w(b, lead, held)
    painter.rect(p, {lx, r.y + 6, 1, r.h - 12}, LINE)
    rect := _strip_item(v, p, &lx, r, lead, held, C_RED if len(v.leaks) > 0 else TEXT, true)
    if len(v.leaks) > 0 {
        if _hot(v, rect) {
            painter.rect(p, {rect.x + rect.w - 10 - text_width(b, held), cy + 7, text_width(b, held), 1}, C_RED)
        }
        append(&v.strip_hits, Mem_Hit{rect = rect, kind = .Leaks})
    }
    text_flush(b, p)
    max_x := rect.x - 2
    painter.push_clip(p, {r.x, r.y, max(max_x - r.x, 0), r.h}, .Scissor)
    defer painter.pop_clip(p)

    end := _end_frame(v)
    t := _totals_at(v, end)
    at := "Frame"
    if v.b.kind == .Mark {
        at = fmt.tprintf("%c, frame", v.b.letter)
    }

    Strip_Entry :: struct {
        key:   string,
        value: string,
        ink:   Color,
    }
    items := make([dynamic]Strip_Entry, 0, 6, context.temp_allocator)
    append(&items, Strip_Entry{at, _fmt_n(end), TEXT})
    append(&items, Strip_Entry{"Heap", _fmt_b(f64(t.heap)), TEXT})
    if v.a.kind != .None {
        d := f64(t.heap - _heap_at(v, v.a.frame))
        append(&items, Strip_Entry{_pair_name(v), _fmt_d(d), C_RED if d > 0 else TEXT})
    }
    append(&items, Strip_Entry{"Private", _fmt_b(f64(t.private)), TEXT})
    append(&items, Strip_Entry{"Unattributed", _fmt_b(f64(t.other)), TEXT})
    a, z := _avg_range(v)
    allocs, frees := 0.0, 0.0
    for i in a ..= min(z, v.count - 1) {
        m := telemetry.frame_at(i).memory
        allocs += f64(m.allocs)
        frees += f64(m.frees)
    }
    n := f64(max(z - a + 1, 1))
    append(&items, Strip_Entry{"Allocs/f", fmt.tprintf("%s / %s", _fmt_r(allocs / n), _fmt_r(frees / n)), TEXT})

    shown := 0
    for item in items {
        w := _strip_item_w(b, item.key, item.value)
        if shown > 0 && x + w > max_x {
            break
        }
        next_fits := shown + 1 < len(items) && x + w + _strip_item_w(b, items[shown + 1].key, items[shown + 1].value) <= max_x
        _strip_item(v, p, &x, r, item.key, item.value, item.ink, !next_fits)
        shown += 1
    }
    text_flush(b, p)
}

@(private = "file")
_mem_strip_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil || e.button != 0 {
        return
    }
    v := &p.memory
    if h, ok := _hit_at(v.strip_hits[:], e.x, e.y); ok && h.kind == .Leaks {
        _mem_set_group(v, .Node)
        v.leaks_only = true
        events.stop_propagation(s)
    }
}

@(private)
_mem_plot :: proc(v: ^Memory_View) -> common.Rect {
    g := v.graph.rect
    return {g.x + MEM_PADL, g.y + MEM_HEAD_H, max(g.w - MEM_PADL - MEM_PADR, 1), MEM_GRAPH_H}
}

@(private = "file")
_x_of :: proc(v: ^Memory_View, i: int) -> f32 {
    plot := _mem_plot(v)
    a, b := _span(v)
    return plot.x + f32(i - a) / f32(max(b - a, 1)) * plot.w
}

@(private = "file")
_frame_at_x :: proc(v: ^Memory_View, x: f32) -> int {
    plot := _mem_plot(v)
    a, b := _span(v)
    f := f32(a) + (x - plot.x) / plot.w * f32(b - a)
    return clamp(int(math.round(f)), a, b)
}

@(private = "file")
_chip_at :: proc(v: ^Memory_View, x, y: f32) -> u8 {
    for h in v.graph_hits {
        if h.kind == .Mark && common.rect_intersect(h.rect, x, y) {
            return u8(h.value)
        }
    }
    return 0
}

@(private = "file")
_mark_near :: proc(v: ^Memory_View, x: f32) -> u8 {
    a, b := _span(v)
    best := u8(0)
    gap := f32(6)
    for m in v.marks {
        if m.frame < a || m.frame > b {
            continue
        }
        d := abs(_x_of(v, m.frame) - x)
        if d < gap {
            gap = d
            best = m.letter
        }
    }
    return best
}

@(private = "file")
_nice :: proc(raw: f64) -> f64 {
    if raw <= 0 {
        return 1
    }
    pw := math.pow(10, math.floor(math.log10(raw)))
    m := raw / pw
    if m <= 1 {
        return pw
    }
    if m <= 2 {
        return 2 * pw
    }
    if m <= 5 {
        return 5 * pw
    }
    return 10 * pw
}

@(private = "file")
_nice_bytes :: proc(raw: f64) -> f64 {
    unit := f64(1)
    if raw >= 1 << 20 {
        unit = 1 << 20
    } else if raw >= 1 << 10 {
        unit = 1 << 10
    }
    return _nice(raw / unit) * unit
}

@(private = "file")
_ann_text :: proc(v: ^Memory_View, an: Annotation) -> string {
    return fmt.tprintf("%s freed, %s still held", _node_name(v, an.owner), _fmt_b(f64(_owner_held(v, an.owner))))
}

@(private = "file")
_y_of :: proc(value, ymax: f64, top, bot: f32) -> f32 {
    return bot - f32(value / ymax) * (bot - top)
}

@(private = "file")
_mem_graph_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    b := &v.body_text
    sm := &v.small_text
    clear(&v.graph_hits)
    clear(&v.ann_x)
    painter.rect(p, r, BG)
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)

    hcy := r.y + MEM_HEAD_H * 0.5
    x := r.x + 10
    text_draw(b, x, _ty(b, hcy), "Live bytes", TEXT, v.scale)
    x += text_width(b, "Live bytes") + 14
    follow := "Whole recording" if v.mode == .Fit else "Follow live"
    right := r.x + r.w - 10 - (5 + 12 + 6 + text_width(b, follow) + 7)
    _toggle(v, p, b, &v.graph_hits, right, hcy, follow, v.mode != .Held, .Follow)
    for s in telemetry.Subsystem {
        if _hidden_sub(v, s) {
            continue
        }
        w := 13 + text_width(sm, SUBSYSTEM_NAME[s])
        if x + w > right - 12 {
            break
        }
        painter.rect(p, {x, hcy - 4, 8, 8}, SUBSYSTEM_COLOR[s], 2)
        text_draw(sm, x + 13, _ty(sm, hcy), SUBSYSTEM_NAME[s], TEXT_DIM, v.scale)
        x += w + 10
    }
    text_flush(b, p)
    text_flush(sm, p)

    g := common.Rect{r.x, r.y + MEM_HEAD_H, r.w, MEM_GRAPH_H}
    x0 := g.x + MEM_PADL
    x1 := g.x + g.w - MEM_PADR
    top := g.y + MEM_TOP_Y
    bot := g.y + g.h - MEM_BOT_PAD
    band := g.y + MEM_BAND_Y
    if v.count == 0 {
        msg := "Waiting for frames..." if v.info.capturing else "Press Record or Space to capture live bytes."
        text_draw(b, x0, top + 20, msg, TEXT_FAINT, v.scale)
        text_flush(b, p)
        return
    }
    a, z := _span(v)
    hi := f64(1)
    for i in a ..= z {
        hi = max(hi, f64(_heap_at(v, i)))
    }
    step := _nice_bytes(hi / 3)
    ymax := math.ceil(hi * 1.05 / step) * step
    for k := 0; f64(k) * step <= ymax + 1; k += 1 {
        yy := math.round(_y_of(f64(k) * step, ymax, top, bot))
        painter.rect(p, {x0, yy, x1 - x0, 1}, C_GRID_ZERO if k == 0 else C_GRID)
        caption := _fmt_b(f64(k) * step)
        text_draw(sm, x0 - 6 - text_width(sm, caption), yy - sm.size * 0.62, caption, TEXT_FAINT, v.scale)
    }
    fstep := max(1, int(_nice(f64(z - a) / f64(max(2, int((x1 - x0) / 110))))))
    for f := (a + fstep - 1) / fstep * fstep; f <= z; f += fstep {
        xx := math.round(_x_of(v, f))
        painter.rect(p, {xx, top, 1, bot - top}, C_GRID_V)
        painter.rect(p, {xx, bot, 1, 4}, C_GRID_ZERO)
        caption := _fmt_n(f)
        text_draw(sm, xx - text_width(sm, caption) * 0.5, bot + 6, caption, TEXT_FAINT, v.scale)
    }

    cols := max(int(x1 - x0), 1)
    acc := make([]f64, cols + 1, context.temp_allocator)
    frames := make([]^telemetry.Frame, cols + 1, context.temp_allocator)
    for c in 0 ..= cols {
        frames[c] = telemetry.frame_at(min(z, int(math.round(f64(a) + f64(c) / f64(cols) * f64(z - a)))))
    }
    points := make([][2]f32, (cols + 1) * 2, context.temp_allocator)
    indices := make([]u32, cols * 6, context.temp_allocator)
    for c in 0 ..< cols {
        i := u32(c * 2)
        copy(indices[c * 6:], []u32{i, i + 1, i + 2, i + 1, i + 3, i + 2})
    }
    for s in telemetry.Subsystem {
        if _hidden_sub(v, s) {
            continue
        }
        any := false
        for c in 0 ..= cols {
            value := f64(max(frames[c].memory.subsystems[s], 0))
            points[c * 2] = {x0 + f32(c), _y_of(acc[c] + value, ymax, top, bot)}
            points[c * 2 + 1] = {x0 + f32(c), _y_of(acc[c], ymax, top, bot)}
            acc[c] += value
            any = any || value > 0
        }
        if any {
            col := SUBSYSTEM_COLOR[s]
            painter.triangles(p, points, indices, {col.r, col.g, col.b, 191})
        }
    }

    free_x := x0
    for an in v.leaks {
        if an.frame < a || an.frame > z {
            continue
        }
        xx := math.round(_x_of(v, an.frame))
        append(&v.ann_x, xx)
        painter.rect(p, {xx, g.y + MEM_LABEL_Y + 14, 1, bot - (g.y + MEM_LABEL_Y + 14)}, C_ANN_LINE)
        caption := _ann_text(v, an)
        tw := text_width(sm, caption) + 10
        lx := min(xx, x1 - tw)
        if lx < free_x {
            painter.rect(p, {xx - 2.5, g.y + MEM_LABEL_Y + 16.5, 5, 5}, C_RED, 2.5)
            continue
        }
        painter.rect(p, {lx, g.y + MEM_LABEL_Y, tw, 14}, C_ANN_BG, 2)
        text_draw(sm, lx + 5, g.y + MEM_LABEL_Y + 7 - sm.size * 0.62, caption, C_ANN_TEXT, v.scale)
        free_x = lx + tw + 6
    }
    text_flush(sm, p)

    for m in v.marks {
        if _in_pair(v, m.letter) || m.frame < a || m.frame > z {
            continue
        }
        xx := math.round(_x_of(v, m.frame))
        painter.rect(p, {xx, band, 1, bot - band}, C_MARK_FAINT)
    }
    if v.a.kind != .None {
        ia := v.a.frame
        ib := v.b.frame if v.b.kind != .None else z
        lo := max(a, min(ia, ib))
        hi_i := min(z, max(ia, ib))
        if hi_i >= a && lo <= z {
            xa := math.round(_x_of(v, lo))
            xb := math.round(_x_of(v, hi_i))
            painter.rect(p, {xa, band, max(1, xb - xa), bot - band}, C_BAND)
            if ia >= a && ia <= z {
                painter.rect(p, {math.round(_x_of(v, ia)), band, 1, bot - band}, ACCENT)
            }
            if v.b.kind != .None && ib >= a && ib <= z {
                painter.rect(p, {math.round(_x_of(v, ib)), band, 1, bot - band}, ACCENT)
            }
            d := f64(_heap_at(v, ib) - _heap_at(v, ia))
            pill := fmt.tprintf("%s  %s", _fmt_d(d), _pair_name(v))
            lw := text_width(sm, pill) + 12
            cx := max(x0 + lw * 0.5, min(x1 - lw * 0.5, (xa + xb) * 0.5))
            painter.rect(p, {cx - lw * 0.5, band, lw, 16}, BTN_ON, 3)
            text_draw(sm, cx - lw * 0.5 + 6, band + 8 - sm.size * 0.62, pill, TEXT, v.scale)
        }
    }
    text_flush(sm, p)

    for m in v.marks {
        if m.frame < a || m.frame > z {
            continue
        }
        xx := math.round(_x_of(v, m.frame))
        on := _in_pair(v, m.letter)
        fill := BTN_ON if on else (C_MK_HOVER if m.letter == v.chip_hover else C_MK)
        painter.rect(p, {xx - 7, bot - 14, 14, 14}, fill, 3)
        caption := fmt.tprintf("%c", m.letter)
        text_draw(sm, xx - text_width(sm, caption) * 0.5, bot - 7 - sm.size * 0.62, caption, TEXT if on else ACCENT, v.scale)
        append(&v.graph_hits, Mem_Hit{rect = {xx - 9, bot - 16, 18, 18}, kind = .Mark, value = int(m.letter)})
    }
    text_flush(sm, p)
    if v.graph_hover >= 0 {
        xx := math.round(_x_of(v, v.graph_hover))
        painter.rect(p, {xx, band, 1, bot - band}, Color{255, 255, 255, 64})
    }
}

@(private = "file")
_mem_graph_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.memory
    events.stop_propagation(s)
    events.prevent_default(s)
    _mem_close_popup(v)
    if e.y < v.graph.rect.y + MEM_HEAD_H {
        if h, ok := _hit_at(v.graph_hits[:], e.x, e.y); ok && h.kind == .Follow && e.button == 0 {
            a, b := _span(v)
            switch v.mode {
            case .Held:
                _set_view(v, _latest(v) - (b - a), _latest(v))
            case .Follow:
                v.mode = .Held
                v.va = a
                v.vb = b
            case .Fit:
            }
            _mem_changed(v)
        }
        return
    }
    if v.count == 0 {
        return
    }
    input.set_capture(&p.win.input, cast(^node.BaseNode)v.graph)
    v.drag = {button = e.button, active = true, x0 = e.x, f0 = _frame_at_x(v, e.x)}
}

@(private = "file")
_mem_graph_move :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.memory
    d := &v.drag
    if !d.active {
        return
    }
    if !d.moved && abs(e.x - d.x0) < 4 {
        return
    }
    if d.button == 0 {
        d.moved = true
        _select_range(v, d.f0, _frame_at_x(v, e.x))
        return
    }
    if !d.moved && v.mode == .Fit {
        a, b := _span(v)
        v.mode = .Held
        v.va = a
        v.vb = b
    }
    d.moved = true
    dx := e.x - d.x0
    d.x0 = e.x
    _pan_by(v, -dx)
}

@(private = "file")
_pan_by :: proc(v: ^Memory_View, px: f32) {
    if v.mode == .Fit {
        return
    }
    a, b := _span(v)
    d := int(math.round(f64(px) * f64(b - a) / f64(_mem_plot(v).w)))
    _set_view(v, a + d, b + d)
    _mem_changed(v)
}

@(private = "file")
_mem_graph_up :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.memory
    d := v.drag
    v.drag = {}
    if !d.active {
        return
    }
    if d.button != 0 {
        if !d.moved {
            _mem_graph_menu(v, e.x, e.y)
        }
        return
    }
    if d.moved {
        return
    }
    if letter := _chip_at(v, e.x, e.y); letter != 0 {
        _pick(v, letter)
        return
    }
    _drop_range(v)
}

@(private = "file")
_mem_graph_wheel :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Wheel_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.memory
    events.stop_propagation(s)
    events.prevent_default(s)
    _mem_close_popup(v)
    if v.count == 0 {
        return
    }
    if .Shift in input.modifiers() || abs(e.delta_x) > abs(e.delta_y) {
        delta := e.delta_x if e.delta_x != 0 else e.delta_y
        if v.mode == .Fit {
            a, b := _span(v)
            v.mode = .Held
            v.va = a
            v.vb = b
        }
        _pan_by(v, -delta)
        return
    }
    plot := _mem_plot(v)
    a, b := _span(v)
    t := clamp(f64((e.x - plot.x) / plot.w), 0, 1)
    f0 := f64(a) + t * f64(b - a)
    factor := math.exp(-f64(e.delta_y) * WHEEL_ZOOM)
    _set_view(v, int(math.round(f0 - (f0 - f64(a)) * factor)), int(math.round(f0 + (f64(b) - f0) * factor)))
    _mem_changed(v)
}

@(private = "file")
_mem_graph_menu :: proc(v: ^Memory_View, x, y: f32) {
    letter := _chip_at(v, x, y)
    if letter == 0 {
        letter = _mark_near(v, x)
    }
    if letter != 0 {
        _mem_mark_menu(v, letter, {x, y})
        return
    }
    next := _next_letter(v)
    clear(&v.menu)
    append(&v.menu, Menu_Item{action = .Add_Mark_At, letter = next, frame = _frame_at_x(v, x), off = next == 0})
    append(&v.menu, Menu_Item{action = .Add_Mark_Now, letter = next, off = next == 0})
    _mem_open_popup(v, .Menu, {x, y})
}

@(private = "file")
_mem_mark_menu :: proc(v: ^Memory_View, letter: u8, at: [2]f32) {
    _drop_range(v)
    if _, ok := _mark_of(v, letter); !ok {
        return
    }
    clear(&v.menu)
    a_is := v.a.kind == .Mark && v.a.letter == letter
    append(&v.menu, Menu_Item{action = .Compare_Now, letter = letter, off = a_is && v.b.kind == .None})
    others := slice.clone(v.marks[:], context.temp_allocator)
    slice.sort_by(others, proc(p, q: Mark) -> bool {
        return p.frame < q.frame
    })
    for o in others {
        if o.letter == letter {
            continue
        }
        same := _in_pair(v, letter) && _in_pair(v, o.letter)
        append(&v.menu, Menu_Item{action = .Compare, letter = letter, other = o.letter, off = same})
    }
    append(&v.menu, Menu_Item{action = .Separator})
    append(&v.menu, Menu_Item{action = .Delete_Mark, letter = letter})
    append(&v.menu, Menu_Item{action = .Delete_All, off = len(v.marks) < 2})
    _mem_open_popup(v, .Menu, at)
}

@(private = "file")
_menu_caption :: proc(v: ^Memory_View, item: Menu_Item) -> (caption: string, key: string) {
    switch item.action {
    case .Separator:
        return "", ""
    case .Add_Mark_At:
        if item.letter == 0 {
            return "All 26 marks are used", ""
        }
        return fmt.tprintf("Add mark %c at frame %s", item.letter, _fmt_n(item.frame)), ""
    case .Add_Mark_Now:
        if item.letter == 0 {
            return "Add mark now", "M"
        }
        return fmt.tprintf("Add mark %c now", item.letter), "M"
    case .Compare_Now:
        return fmt.tprintf("Compare %c to now", item.letter), ""
    case .Compare:
        m, _ := _mark_of(v, item.letter)
        o, _ := _mark_of(v, item.other)
        if o.frame < m.frame {
            return fmt.tprintf("Compare %c to %c", item.other, item.letter), ""
        }
        return fmt.tprintf("Compare %c to %c", item.letter, item.other), ""
    case .Delete_Mark:
        return fmt.tprintf("Delete mark %c", item.letter), ""
    case .Delete_All:
        return "Delete all marks", ""
    }
    return "", ""
}

@(private = "file")
_mem_run_menu :: proc(v: ^Memory_View, item: Menu_Item) {
    #partial switch item.action {
    case .Add_Mark_At:
        _add_mark(v, item.frame)
    case .Add_Mark_Now:
        memory_mark_now(v)
    case .Compare_Now:
        if m, ok := _mark_of(v, item.letter); ok {
            _set_compare(v, _end_of(m), {})
        }
    case .Compare:
        m, ok1 := _mark_of(v, item.letter)
        o, ok2 := _mark_of(v, item.other)
        if ok1 && ok2 {
            _set_compare(v, _end_of(m), _end_of(o))
        }
    case .Delete_Mark:
        _delete_mark(v, item.letter)
    case .Delete_All:
        clear(&v.marks)
        _set_compare(v, {}, {})
    }
    _mem_changed(v)
}

@(private = "file")
_mem_open_popup :: proc(v: ^Memory_View, kind: Mem_Popup, at: [2]f32) {
    v.popup_kind = kind
    v.popup_at = at
    v.drag = {}
    if v.popup != nil {
        v.popup->style()->set_display(.Flex)
    }
}

@(private = "file")
_mem_close_popup :: proc(v: ^Memory_View) {
    v.popup_kind = .None
    if v.popup != nil {
        v.popup->style()->set_display(.None)
    }
}

@(private = "file")
_pop_box :: proc(p: painter.Painter, r: common.Rect) {
    painter.rect(p, {r.x - 2, r.y + 2, r.w + 4, r.h + 6}, Color{0, 0, 0, 60}, 8)
    painter.rect(p, r, C_POP, 6)
    painter.border(p, r, LINE, 1, 6)
}

@(private = "file")
_pop_place :: proc(at: [2]f32, w, h: f32, window: common.Rect) -> common.Rect {
    x := max(window.x + 6, min(at.x, window.x + window.w - w - 6))
    y := max(window.y + 6, min(at.y, window.y + window.h - h - 6))
    return {x, y, w, h}
}

@(private = "file")
_inspector_ms :: proc(v: ^Memory_View) -> f64 {
    if v.count == 0 {
        return 0
    }
    a := max(0, v.count - 600)
    sum := 0.0
    for i in a ..< v.count {
        sum += f64(telemetry.frame_at(i).zones[.Inspector].ns)
    }
    return sum / f64(v.count - a) / 1e6
}

Key_Line :: struct {
    key:  string,
    does: string,
}

MEM_KEYS_GRAPH := [?]Key_Line{
    {"Wheel", "Zoom"},
    {"Shift+wheel, right-drag", "Pan"},
    {"Drag", "Compare a range"},
    {"Click a mark", "Add it to the comparison, or take it out"},
    {"Right-click", "Add, compare or delete marks"},
    {"Home / End", "Whole recording / follow live"},
}

MEM_KEYS_EVERYWHERE := [?]Key_Line{
    {"M", "Mark now"},
    {"Space", "Record or stop"},
    {"Ctrl+F", "Filter"},
    {"Up / Down", "Move the selection"},
    {"Right / Left", "Expand / collapse the row"},
    {"Esc", "Back"},
}

@(private = "file")
_mem_popup_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    b := &v.body_text
    clear(&v.popup_hits)
    window := v.root.rect
    switch v.popup_kind {
    case .None:
        return
    case .Menu:
        w := f32(190)
        h := f32(8)
        for item in v.menu {
            if item.action == .Separator {
                h += 9
                continue
            }
            caption, key := _menu_caption(v, item)
            w = max(w, text_width(b, caption) + (text_width(b, key) + 24 if key != "" else 0) + 28)
            h += 24
        }
        box_r := _pop_place(v.popup_at, w, h, window)
        _pop_box(p, box_r)
        y := box_r.y + 4
        for item, i in v.menu {
            if item.action == .Separator {
                painter.rect(p, {box_r.x + 6, y + 4, box_r.w - 12, 1}, LINE)
                y += 9
                continue
            }
            row := common.Rect{box_r.x + 4, y, box_r.w - 8, 24}
            caption, key := _menu_caption(v, item)
            if !item.off && common.rect_intersect(row, v.mouse.x, v.mouse.y) {
                painter.rect(p, row, ROW_SELECT, 4)
            }
            danger := item.action == .Delete_Mark || item.action == .Delete_All
            ink := TEXT_FAINT if item.off else (C_RED if danger else TEXT)
            text_draw(b, row.x + 10, _ty(b, row.y + 12), caption, ink, v.scale)
            if key != "" {
                text_draw(b, row.x + row.w - 10 - text_width(b, key), _ty(b, row.y + 12), key, TEXT_FAINT, v.scale)
            }
            if !item.off {
                append(&v.popup_hits, Mem_Hit{rect = row, kind = .Menu_Item, value = i})
            }
            y += 24
        }
    case .Options:
        lines := [3]string{"Stop recording at 2 GB", "Leave out the inspector's own memory", "Count style, text and layout for the component that caused them"}
        on := [3]bool{v.info.limited, v.hide_inspector, v.with_engine}
        kinds := [3]Mem_Hit_Kind{.Option_Limit, .Option_Inspector, .Option_Engine}
        w := f32(300)
        rows_h := [3]f32{}
        for k in 0 ..< 3 {
            rows_h[k] = 26 if text_width(b, lines[k]) <= w - 46 else 42
        }
        h := 8 + rows_h[0] + rows_h[1] + rows_h[2] + 6 + 9 + 26 + 6
        box_r := _pop_place({v.popup_at.x - w, v.popup_at.y}, w, h, window)
        _pop_box(p, box_r)
        y := box_r.y + 8
        for k in 0 ..< 3 {
            row := common.Rect{box_r.x + 6, y, box_r.w - 12, rows_h[k]}
            hot := common.rect_intersect(row, v.mouse.x, v.mouse.y)
            if hot {
                painter.rect(p, row, ROW_HOVER, 4)
            }
            _check(p, row.x + 8, row.y + 7, ACCENT if on[k] else TEXT_FAINT, on[k])
            ink := TEXT if hot else TEXT_DIM
            if rows_h[k] > 26 {
                first, rest := _split_line(b, lines[k], row.w - 40)
                text_draw(b, row.x + 28, row.y + 5, first, ink, v.scale)
                text_draw(b, row.x + 28, row.y + 22, rest, ink, v.scale)
            } else {
                text_draw(b, row.x + 28, _ty(b, row.y + 13), lines[k], ink, v.scale)
            }
            append(&v.popup_hits, Mem_Hit{rect = row, kind = kinds[k]})
            y += rows_h[k]
        }
        y += 6
        painter.rect(p, {box_r.x + 10, y + 4, box_r.w - 20, 1}, LINE)
        y += 9
        info := fmt.tprintf("%.2f ms per frame", _inspector_ms(v))
        text_draw(b, box_r.x + 14, _ty(b, y + 13), "Inspector overhead", TEXT_FAINT, v.scale)
        text_draw(b, box_r.x + box_r.w - 14 - text_width(b, info), _ty(b, y + 13), info, TEXT_DIM, v.scale)
    case .Keys:
        kw := f32(0)
        for k in MEM_KEYS_GRAPH {
            kw = max(kw, text_width(b, k.key))
        }
        for k in MEM_KEYS_EVERYWHERE {
            kw = max(kw, text_width(b, k.key))
        }
        w := f32(360)
        h := f32(10 + 22 + len(MEM_KEYS_GRAPH) * 20 + 8 + 22 + len(MEM_KEYS_EVERYWHERE) * 20 + 10)
        box_r := _pop_place({v.popup_at.x - w, v.popup_at.y}, w, h, window)
        _pop_box(p, box_r)
        y := box_r.y + 10
        for title, k in ([2]string{"Graph", "Everywhere"}) {
            text_draw(b, box_r.x + 14, y, title, TEXT, v.scale)
            text_draw(b, box_r.x + 14.5, y, title, TEXT, v.scale)
            y += 22
            list := MEM_KEYS_GRAPH[:] if k == 0 else MEM_KEYS_EVERYWHERE[:]
            for line in list {
                text_draw(b, box_r.x + 14, y, line.key, TEXT, v.scale)
                text_draw(b, box_r.x + 28 + kw, y, text_fit(b, line.does, box_r.w - kw - 42), TEXT_DIM, v.scale)
                y += 20
            }
            y += 8
        }
    }
    text_flush(b, p)
}

@(private = "file")
_split_line :: proc(b: ^Text_Batch, s: string, w: f32) -> (first, rest: string) {
    cut := len(s)
    for cut > 0 && text_width(b, s[:cut]) > w {
        next := strings.last_index_byte(s[:cut], ' ')
        if next <= 0 {
            break
        }
        cut = next
    }
    return s[:cut], strings.trim_left_space(s[cut:])
}

@(private = "file")
_mem_popup_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.memory
    events.stop_propagation(s)
    events.prevent_default(s)
    h, ok := _hit_at(v.popup_hits[:], e.x, e.y)
    if !ok || e.button != 0 {
        _mem_close_popup(v)
        return
    }
    #partial switch h.kind {
    case .Menu_Item:
        item := v.menu[h.value]
        _mem_close_popup(v)
        _mem_run_menu(v, item)
    case .Option_Limit:
        telemetry.capture_limit_set(!v.info.limited)
        v.info = telemetry.capture_info()
    case .Option_Inspector:
        v.hide_inspector = !v.hide_inspector
        _mem_changed(v)
    case .Option_Engine:
        v.with_engine = !v.with_engine
        _mem_changed(v)
    }
}

@(private = "file")
_mk_chip :: proc(v: ^Memory_View, p: painter.Painter, x, cy: f32, letter: u8, on: bool) -> f32 {
    sm := &v.small_text
    caption := fmt.tprintf("%c", letter)
    w := max(16, text_width(sm, caption) + 6)
    painter.rect(p, {x, cy - 8, w, 16}, BTN_ON if on else C_MK, 3)
    text_draw(sm, x + (w - text_width(sm, caption)) * 0.5, _ty(sm, cy), caption, TEXT if on else ACCENT, v.scale)
    return w
}

@(private = "file")
_scope_end_w :: proc(v: ^Memory_View, e: Endpoint, compact: bool) -> f32 {
    b := &v.body_text
    sm := &v.small_text
    w := f32(0)
    if e.kind == .Mark {
        caption := fmt.tprintf("%c", e.letter)
        w += max(16, text_width(sm, caption) + 6)
        if !compact {
            w += 6 + text_width(b, fmt.tprintf("frame %s", _fmt_n(e.frame)))
        }
    } else {
        w += text_width(b, fmt.tprintf("%s" if compact else "frame %s", _fmt_n(e.frame)))
    }
    return w
}

@(private = "file")
_scope_end :: proc(v: ^Memory_View, p: painter.Painter, x: ^f32, cy: f32, e: Endpoint, compact := false) {
    b := &v.body_text
    if e.kind == .Mark {
        x^ += _mk_chip(v, p, x^, cy, e.letter, true)
        if compact {
            return
        }
        x^ += 6
    }
    caption := fmt.tprintf("%s" if compact else "frame %s", _fmt_n(e.frame))
    text_draw(b, x^, _ty(b, cy), caption, TEXT_FAINT if e.kind == .Mark else TEXT_DIM, v.scale)
    x^ += text_width(b, caption)
}

@(private = "file")
_mem_scope_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    b := &v.body_text
    sm := &v.small_text
    clear(&v.scope_hits)
    painter.rect(p, r, BG)
    cy := r.y + r.h * 0.5
    ty := _ty(b, cy)

    seg_pad := f32(8)
    total := f32(0)
    for g in Mem_Group {
        total += text_width(b, MEM_GROUP_NAME[g]) + seg_pad * 2
    }
    gx := max(r.x + 10, r.x + r.w - 8 - total)
    seg_x := gx
    painter.rect(p, {seg_x, cy - 11, total, 22}, C_BTN, RADIUS_MD)
    painter.border(p, {seg_x, cy - 11, total, 22}, LINE, 1, RADIUS_MD)
    for g in Mem_Group {
        w := text_width(b, MEM_GROUP_NAME[g]) + seg_pad * 2
        cell := common.Rect{seg_x, cy - 11, w, 22}
        on := g == v.group
        hot := _hot(v, cell)
        if on {
            painter.rect(p, {cell.x + 2, cell.y + 2, cell.w - 4, cell.h - 4}, BTN_ON, RADIUS_SM)
        } else if hot {
            painter.rect(p, {cell.x + 2, cell.y + 2, cell.w - 4, cell.h - 4}, C_BTN_HOVER, RADIUS_SM)
        }
        text_draw(b, seg_x + seg_pad, ty, MEM_GROUP_NAME[g], TEXT if on || hot else TEXT_DIM, v.scale)
        append(&v.scope_hits, Mem_Hit{rect = cell, kind = .Group, value = int(g)})
        seg_x += w
    }
    text_flush(b, p)

    avail := max(gx - 10 - (r.x + 10), 0)
    if avail > 0 {
        painter.push_clip(p, {r.x, r.y, max(gx - 8 - r.x, 0), r.h}, .Scissor)
        defer painter.pop_clip(p)

        full_w := f32(0)
        if v.a.kind == .None {
            full_w = text_width(b, "Live")
        } else {
            full_w = _scope_end_w(v, v.a, false) + text_width(b, "to") + 16
            full_w += _scope_end_w(v, v.b, false) if v.b.kind != .None else text_width(b, "now")
        }
        leaks_label := "Freed, still held"
        leaks_w := (8 + text_width(b, leaks_label) + 6 + 16 + 10) if v.leaks_only else f32(0)
        compact := v.a.kind != .None && (full_w + leaks_w > avail)
        if compact && v.leaks_only {
            compact_w := _scope_end_w(v, v.a, true) + text_width(b, "to") + 12 + (_scope_end_w(v, v.b, true) if v.b.kind != .None else text_width(b, "now"))
            if compact_w + leaks_w > avail {
                leaks_label = "Freed"
            }
        }

        x := r.x + 10
        if v.a.kind == .None {
            text_draw(b, x, ty, "Live", TEXT_DIM, v.scale)
            x += text_width(b, "Live")
        } else {
            _scope_end(v, p, &x, cy, v.a, compact)
            gap := f32(5) if compact else f32(8)
            text_draw(b, x + gap, ty, "to", TEXT_FAINT, v.scale)
            x += text_width(b, "to") + gap * 2
            if v.b.kind != .None {
                _scope_end(v, p, &x, cy, v.b, compact)
            } else {
                text_draw(b, x, ty, "now", TEXT_DIM, v.scale)
                x += text_width(b, "now")
            }
        }
        if v.leaks_only {
            x += 8
            w := 7 + text_width(b, leaks_label) + 5 + 14
            chip := common.Rect{x, cy - 10, w, 20}
            painter.rect(p, chip, ROW_SELECT, RADIUS_MD)
            painter.border(p, chip, BTN_ON, 1, RADIUS_MD)
            text_draw(b, x + 7, ty, leaks_label, TEXT, v.scale)
            off := common.Rect{x + w - 16, cy - 9, 14, 18}
            text_draw(b, off.x + 3, ty, "x", TEXT if _hot(v, off) else TEXT_DIM, v.scale)
            append(&v.scope_hits, Mem_Hit{rect = off, kind = .Leaks_Off})
        }
        text_flush(sm, p)
        text_flush(b, p)
    }
}

@(private = "file")
_mem_scope_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil || e.button != 0 {
        return
    }
    v := &p.memory
    h, ok := _hit_at(v.scope_hits[:], e.x, e.y)
    if !ok {
        return
    }
    events.stop_propagation(s)
    #partial switch h.kind {
    case .Leaks_Off:
        v.leaks_only = false
        _mem_changed(v)
    case .Group:
        _mem_set_group(v, Mem_Group(h.value))
    }
}

@(private = "file")
_mem_columns :: proc(v: ^Memory_View, avail_w: f32) -> [dynamic]Mem_Column {
    inst := v.group == .Component
    out := make([dynamic]Mem_Column, 0, 9, context.temp_allocator)
    append(&out, Mem_Column{.Name, MEM_GROUP_NAME[v.group], 0, true})
    append(&out, Mem_Column{.Count, "Instances" if inst else "Blocks", 64, false})
    append(&out, Mem_Column{.Retained, "Retained", 76, false})
    if inst {
        append(&out, Mem_Column{.Per, "Per inst", 72, false})
    }
    append(&out, Mem_Column{.Held_As, "Held as", 96, true})
    if v.a.kind != .None {
        append(&out, Mem_Column{.Change, "Change", 76, false})
    }
    if inst {
        append(&out, Mem_Column{.Alloc, "Allocs/f", 68, false})
        append(&out, Mem_Column{.Free, "Frees/f", 64, false})
    }
    if inst || v.group == .Node {
        append(&out, Mem_Column{.Tags, "", 92, true})
    }

    min_name := f32(140)
    drop_order := [?]Mem_Col{.Free, .Alloc, .Per, .Tags, .Held_As, .Count}
    for drop in drop_order {
        fixed := f32(0)
        for c in out {
            fixed += c.w
        }
        if avail_w <= 0 || min_name + fixed <= avail_w {
            break
        }
        for c, idx in out {
            if c.col == drop {
                ordered_remove(&out, idx)
                break
            }
        }
    }
    return out
}

@(private = "file")
_col_x :: proc(cols: []Mem_Column, r: common.Rect) -> []f32 {
    xs := make([]f32, len(cols) + 1, context.temp_allocator)
    fixed := f32(0)
    for c in cols {
        fixed += c.w
    }
    x := r.x
    for c, i in cols {
        xs[i] = x
        x += c.w if c.w > 0 else max(r.w - fixed, 120)
    }
    xs[len(cols)] = x
    return xs
}

@(private = "file")
_sort_arrow :: proc(p: painter.Painter, cx, cy: f32, color: Color, down: bool) {
    if down {
        pts := [3][2]f32{{cx - 3, cy - 1.5}, {cx + 3, cy - 1.5}, {cx, cy + 2.5}}
        painter.triangles(p, pts[:], []u32{0, 1, 2}, color)
    } else {
        pts := [3][2]f32{{cx - 3, cy + 2}, {cx + 3, cy + 2}, {cx, cy - 2}}
        painter.triangles(p, pts[:], []u32{0, 1, 2}, color)
    }
}

@(private = "file")
_mem_head_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    b := &v.body_text
    clear(&v.head_hits)
    painter.rect(p, r, PANEL)
    painter.rect(p, {r.x, r.y + r.h - 1, r.w, 1}, LINE)
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)
    cols := _mem_columns(v, r.w)
    xs := _col_x(cols[:], r)
    key := _sort_key_of(v)
    cy := r.y + r.h * 0.5
    ty := _ty(b, cy)
    for c, i in cols {
        cell := common.Rect{xs[i], r.y, xs[i + 1] - xs[i], r.h}
        sortable := c.col != .Held_As && c.col != .Tags
        on := c.col == key
        caption := c.label
        ink := TEXT if on || (sortable && _hot(v, cell)) else TEXT_FAINT
        arrow_w := f32(10) if on else f32(0)
        if c.left {
            tx := cell.x + 8
            text_draw(b, tx, ty, caption, ink, v.scale)
            if on {
                _sort_arrow(p, tx + text_width(b, caption) + 6, cy, ACCENT, v.sort_dir < 0)
            }
        } else {
            tx := cell.x + cell.w - 8 - arrow_w - text_width(b, caption)
            text_draw(b, tx, ty, caption, ink, v.scale)
            if on {
                _sort_arrow(p, cell.x + cell.w - 11, cy, ACCENT, v.sort_dir < 0)
            }
        }
        if sortable {
            append(&v.head_hits, Mem_Hit{rect = cell, kind = .Sort, value = int(c.col)})
        }
    }
    text_flush(b, p)
}

@(private = "file")
_mem_head_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil || e.button != 0 {
        return
    }
    v := &p.memory
    h, ok := _hit_at(v.head_hits[:], e.x, e.y)
    if !ok || h.kind != .Sort {
        return
    }
    col := Mem_Col(h.value)
    if _sort_key_of(v) == col {
        v.sort_dir = -v.sort_dir
    } else {
        v.sort = col
        v.sort_dir = 1 if col == .Name else -1
    }
    v.sort_set = true
    _mem_changed(v)
    events.stop_propagation(s)
}

@(private = "file")
_comp_bar :: proc(p: painter.Painter, r: common.Rect, subs: [telemetry.Subsystem]i64, total: i64) {
    painter.rect(p, r, LINE, 2)
    if total <= 0 {
        return
    }
    x := r.x
    for value, s in subs {
        if value <= 0 {
            continue
        }
        w := r.w * f32(f64(value) / f64(total))
        painter.rect(p, {x, r.y, w, r.h}, SUBSYSTEM_COLOR[s])
        x += w
    }
}

@(private = "file")
_tag_w :: proc(b: ^Text_Batch, t: Mem_Tag) -> f32 {
    return text_width(b, MEM_TAG_TEXT[t]) + 10
}

@(private = "file")
_draw_tag :: proc(v: ^Memory_View, p: painter.Painter, b: ^Text_Batch, x, cy: f32, t: Mem_Tag) -> f32 {
    w := _tag_w(b, t)
    painter.border(p, {x, cy - 8, w, 16}, MEM_TAG_EDGE[t], 1, 3)
    text_draw(b, x + 5, _ty(b, cy), MEM_TAG_TEXT[t], MEM_TAG_INK[t], v.scale)
    return w
}

@(private = "file")
_put_right :: proc(v: ^Memory_View, b: ^Text_Batch, right, ty: f32, s: string, ink: Color) {
    text_draw(b, right - text_width(b, s), ty, s, ink, v.scale)
}

@(private = "file")
_mem_table_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    b := &v.body_text
    sm := &v.small_text
    view := v.table.rect
    painter.rect(p, {r.x, max(r.y, view.y), r.w, view.h}, BG)
    if len(v.rows) == 0 {
        caption := "No live allocations."
        switch {
        case v.count == 0:
            caption = "Nothing recorded yet."
        case v.leaks_only:
            caption = "Nothing freed is still held."
        case len(v.filter_text) > 0:
            caption = fmt.tprintf("Nothing matches \"%s\".", string(v.filter_text[:]))
        }
        text_draw(b, r.x + (r.w - text_width(b, caption)) * 0.5, r.y + 24, caption, TEXT_FAINT, v.scale)
        text_flush(b, p)
        return
    }
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)
    cols := _mem_columns(v, r.w)
    xs := _col_x(cols[:], r)
    sel := _mem_row_index(v)
    over := common.rect_intersect(view, v.mouse.x, v.mouse.y)
    for row, i in v.rows {
        y := r.y + row.y
        if y + row.h < view.y || y > view.y + view.h {
            continue
        }
        rect := common.Rect{r.x, y, r.w, row.h}
        kid_on := row.kid && v.has_kid_sel && v.has_sel && row.id == v.sel && row.jump == v.kid_sel
        if (i == sel && !v.has_kid_sel) || kid_on {
            painter.rect(p, rect, ROW_SELECT)
        } else if over && _hot(v, rect) {
            painter.rect(p, rect, ROW_HOVER)
        }
        cy := y + row.h * 0.5
        ty := _ty(b, cy)
        for c, k in cols {
            cell := common.Rect{xs[k], y, xs[k + 1] - xs[k], row.h}
            right := cell.x + cell.w - 8
            switch c.col {
            case .Name:
                x := cell.x + 8
                if row.kid {
                    x += 22
                    name := text_fit(b, row.name, cell.w - 40)
                    text_draw(b, x, ty, name, ACCENT, v.scale)
                    x += text_width(b, name) + 8
                } else {
                    caret := common.Rect{x, cy - 7, 14, 14}
                    _caret(p, {x + 2, cy - 5, 10, 10}, TEXT if _hot(v, caret) else TEXT_FAINT, v.open[row.id])
                    x += 16
                    name := text_fit(b, row.name, cell.w - 30)
                    text_draw(b, x, ty, name, TEXT, v.scale)
                    x += text_width(b, name) + 8
                }
                if row.src != "" && x < cell.x + cell.w - 30 {
                    text_draw(sm, x, _ty(sm, cy), text_fit(sm, row.src, cell.x + cell.w - 8 - x), TEXT_FAINT, v.scale)
                }
            case .Count:
                switch {
                case row.kid:
                    if v.group != .Component {
                        _put_right(v, b, right, ty, _fmt_n(int(row.blocks)), TEXT_FAINT)
                    }
                case v.group != .Component:
                    _put_right(v, b, right, ty, _fmt_n(int(row.blocks)), TEXT_DIM)
                case row.has_count:
                    _put_right(v, b, right, ty, _fmt_n(row.count), C_RED if row.count == 0 else TEXT_DIM)
                case:
                    _put_right(v, b, right, ty, "-", TEXT_FAINT)
                }
            case .Retained:
                _put_right(v, b, right, ty, _fmt_b(f64(row.retained)), TEXT_DIM if row.kid else TEXT)
            case .Per:
                if !row.kid {
                    _put_right(v, b, right, ty, _fmt_b(f64(row.retained) / f64(row.count)) if row.count > 0 else "-", TEXT_DIM)
                }
            case .Held_As:
                bar := common.Rect{cell.x + 8, cy - 4, cell.w - 16, 8}
                if row.kid {
                    if row.before > 0 {
                        painter.rect(p, bar, LINE, 2)
                        share := f32(f64(row.retained) / f64(row.before))
                        tint := ACCENT
                        for value, s in row.subs {
                            if value > 0 {
                                tint = SUBSYSTEM_COLOR[s]
                            }
                        }
                        painter.rect(p, {bar.x, bar.y, max(bar.w * share, 1), bar.h}, tint, 2)
                    }
                } else {
                    _comp_bar(p, bar, row.subs, row.retained)
                }
            case .Change:
                if !row.kid {
                    d := f64(row.retained - row.before)
                    _put_right(v, b, right, ty, _fmt_d(d), _change_ink(d))
                }
            case .Alloc:
                if !row.kid {
                    _put_right(v, b, right, ty, _fmt_r(row.alloc), TEXT if row.alloc >= MEM_CHURN else TEXT_DIM)
                }
            case .Free:
                if !row.kid {
                    _put_right(v, b, right, ty, _fmt_r(row.free), TEXT_DIM)
                }
            case .Tags:
                tx := cell.x + 8
                for t in Mem_Tag {
                    if t in row.tags {
                        tx += _draw_tag(v, p, sm, tx, cy, t) + 4
                    }
                }
            }
        }
    }
    text_flush(b, p)
    text_flush(sm, p)
}

@(private = "file")
_mem_table_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil || e.button != 0 {
        return
    }
    v := &p.memory
    body := v.table_body.rect
    y := e.y - body.y
    at := -1
    for r, i in v.rows {
        if y >= r.y && y < r.y + r.h {
            at = i
            break
        }
    }
    if at < 0 {
        return
    }
    events.stop_propagation(s)
    row := v.rows[at]
    double := _mem_double(row)
    if row.kid {
        if double && v.has_kid_sel && v.has_sel && v.sel == row.id && v.kid_sel == row.jump {
            _mem_jump(v, row.jump)
            return
        }
        v.sel = row.id
        v.has_sel = true
        v.kid_sel = row.jump
        v.has_kid_sel = true
        _mem_changed(v)
        return
    }
    v.has_kid_sel = false
    caret_x := body.x + 8
    if (e.x >= caret_x - 2 && e.x <= caret_x + 16) || (double && v.has_sel && v.sel == row.id) {
        if v.open[row.id] {
            delete_key(&v.open, row.id)
        } else {
            v.open[row.id] = true
        }
        v.sel = row.id
        v.has_sel = true
        _mem_changed(v)
        return
    }
    v.sel = row.id
    v.has_sel = true
    _mem_changed(v)
}

@(private = "file", thread_local)
_mem_last_click: time.Tick

@(private = "file", thread_local)
_mem_last_row: [2]Row_Id

@(private = "file")
_mem_double :: proc(row: Mem_Row) -> bool {
    now := time.tick_now()
    target := [2]Row_Id{row.id, row.jump if row.kid else {}}
    double := _mem_last_click != {} && _mem_last_row == target && time.tick_diff(_mem_last_click, now) < time.Duration(DOUBLE_CLICK_NS)
    _mem_last_click = {} if double else now
    _mem_last_row = target
    return double
}

Tip_Line :: struct {
    text:  string,
    color: Color,
    lead:  bool,
    title: bool,
}

@(private = "file")
_mem_tips_paint :: proc(v: ^Memory_View, r: common.Rect) {
    if v.drag.active || v.popup_kind != .None {
        return
    }
    lines := make([dynamic]Tip_Line, 0, 16, context.temp_allocator)
    switch {
    case v.chip_hover != 0:
        if m, ok := _mark_of(v, v.chip_hover); ok {
            append(&lines, Tip_Line{text = fmt.tprintf("Mark %c", m.letter), title = true})
            append(&lines, Tip_Line{text = fmt.tprintf("frame %s", _fmt_n(m.frame))})
            append(&lines, Tip_Line{text = fmt.tprintf("heap %s", _fmt_b(f64(_heap_at(v, m.frame))))})
        }
    case v.graph_hover >= 0 && v.graph_hover < v.count:
        i := v.graph_hover
        f := telemetry.frame_at(i)
        for an, k in v.leaks {
            if k < len(v.ann_x) && abs(v.ann_x[k] - v.mouse.x) < 5 {
                append(&lines, Tip_Line{text = _ann_text(v, an), color = C_ANN_TEXT, title = true})
            }
        }
        append(&lines, Tip_Line{text = fmt.tprintf("Frame %s", _fmt_n(i)), title = true})
        order := make([dynamic]telemetry.Subsystem, 0, len(telemetry.Subsystem), context.temp_allocator)
        for s in telemetry.Subsystem {
            if f.memory.subsystems[s] > 0 && !_hidden_sub(v, s) {
                append(&order, s)
            }
        }
        for k in 1 ..< len(order) {
            for j := k; j > 0 && f.memory.subsystems[order[j]] > f.memory.subsystems[order[j - 1]]; j -= 1 {
                order[j], order[j - 1] = order[j - 1], order[j]
            }
        }
        for s in order {
            append(&lines, Tip_Line{text = fmt.tprintf("%s  %s", SUBSYSTEM_NAME[s], _fmt_b(f64(f.memory.subsystems[s]))), color = SUBSYSTEM_COLOR[s], lead = true})
        }
        append(&lines, Tip_Line{text = fmt.tprintf("heap %s, %s allocations", _fmt_b(f64(_heap_at(v, i))), _fmt_n(int(f.memory.allocs)))})
    case v.side_hover.kind == .Mark:
        append(&lines, Tip_Line{text = "Click to compare. Right-click for more."})
    }
    if len(lines) == 0 {
        return
    }
    p := painter.get()
    tb := &v.tip_text
    w := f32(0)
    for line in lines {
        w = max(w, text_width(tb, line.text) + (14 if line.lead else 0))
    }
    line_h := f32(19)
    h := f32(len(lines)) * line_h + 12
    bounds := v.root.rect
    if v.mouse.x < v.side.rect.x && w + 28 < v.side.rect.x - bounds.x {
        bounds.w = v.side.rect.x - bounds.x - 4
    }
    x := v.mouse.x + 14
    if x + w + 20 > bounds.x + bounds.w {
        x = v.mouse.x - w - 30
        if x < bounds.x + 4 {
            x = bounds.x + bounds.w - w - 24
        }
    }
    x = max(x, bounds.x + 4)
    y := v.mouse.y + 18
    if y + h > bounds.y + bounds.h {
        y = v.mouse.y - h - 10
    }
    y = max(y, bounds.y + 4)
    painter.rect(p, {x, y, w + 20, h}, C_TIP, RADIUS_LG)
    painter.border(p, {x, y, w + 20, h}, LINE, 1, RADIUS_LG)
    for line, i in lines {
        ly := y + 6 + f32(i) * line_h
        tx := x + 10
        if line.lead {
            painter.rect(p, {tx, ly + 5, 8, 8}, line.color, 2)
            tx += 14
        }
        ink := TEXT if line.title else TEXT_DIM
        if !line.lead && line.color.a != 0 {
            ink = line.color
        }
        text_draw(tb, tx, ly + 2, line.text, ink, v.scale)
    }
    text_flush(tb, p)
}

@(private = "file")
_mb_batch :: proc(v: ^Memory_View, font: Side_Font) -> ^Text_Batch {
    #partial switch font {
    case .Title:
        return &v.title_text
    case .Small:
        return &v.small_text
    }
    return &v.body_text
}

@(private = "file")
_mb_text :: proc(mb: ^Mem_Builder, x, y: f32, s: string, color: Color, font := Side_Font.Body) -> f32 {
    v := mb.v
    at := len(v.side_chars)
    append(&v.side_chars, s)
    w := text_width(_mb_batch(v, font), s)
    append(&v.side_items, Side_Item{kind = .Text, font = font, rect = {x, y, w, 15}, color = color, text = {at, len(v.side_chars)}})
    return w
}

@(private = "file")
_mb_right :: proc(mb: ^Mem_Builder, right, y: f32, s: string, color: Color, font := Side_Font.Body) -> f32 {
    w := text_width(_mb_batch(mb.v, font), s)
    _mb_text(mb, right - w, y, s, color, font)
    return w
}

@(private = "file")
_mb_rect :: proc(mb: ^Mem_Builder, r: common.Rect, color: Color, radius := 0) {
    append(&mb.v.side_items, Side_Item{kind = .Rect, rect = r, color = color, a = radius})
}

@(private = "file")
_mb_hit :: proc(mb: ^Mem_Builder, r: common.Rect, kind: Mem_Hit_Kind, value := 0, key: u64 = 0, row := true) {
    append(&mb.v.side_hits, Mem_Hit{rect = r, kind = kind, value = value, key = key, row = row})
}

@(private = "file")
_mb_header :: proc(mb: ^Mem_Builder, title, meta: string, tags: bit_set[Mem_Tag] = {}) {
    v := mb.v
    shown := text_fit(&v.title_text, title, mb.right - mb.left)
    start := len(v.side_chars)
    x := mb.left + _mb_text(mb, mb.left, mb.y, shown, TEXT, .Title) + 8
    v.side_title = {start, len(v.side_chars)}
    for t in Mem_Tag {
        if t in tags {
            w := _tag_w(&v.small_text, t)
            _mb_rect(mb, {x, mb.y + 1, w, 16}, MEM_TAG_EDGE[t], -3)
            _mb_text(mb, x + 5, mb.y + 3, MEM_TAG_TEXT[t], MEM_TAG_INK[t], .Small)
            x += w + 4
        }
    }
    mb.y += 24
    if meta != "" {
        _mb_text(mb, mb.left, mb.y, text_fit(&v.body_text, meta, mb.right - mb.left), TEXT_DIM)
        mb.y += 18
    }
    mb.y += 10
}

@(private = "file")
_mb_section :: proc(mb: ^Mem_Builder, title, note: string) {
    v := mb.v
    mb.y += 16
    _mb_text(mb, mb.left, mb.y, title, TEXT)
    _mb_text(mb, mb.left + 0.5, mb.y, title, TEXT)
    if note != "" {
        room := mb.right - mb.left - text_width(&v.body_text, title) - 16
        _mb_right(mb, mb.right, mb.y + 1, text_fit(&v.small_text, note, room), TEXT_FAINT, .Small)
    }
    mb.y += 22
}

@(private = "file")
_mb_fact :: proc(mb: ^Mem_Builder, key, value: string, ink := TEXT) {
    _mb_text(mb, mb.left, mb.y, key, TEXT_DIM)
    _mb_right(mb, mb.right, mb.y, value, ink)
    mb.y += 20
}

@(private = "file")
_mb_bar :: proc(mb: ^Mem_Builder, parts: []i64, colors: []Color, total: i64) {
    r := common.Rect{mb.left, mb.y + 2, mb.right - mb.left, 8}
    _mb_rect(mb, r, LINE, 3)
    x := r.x
    for value, i in parts {
        if value <= 0 || total <= 0 {
            continue
        }
        w := r.w * f32(f64(value) / f64(total))
        _mb_rect(mb, {x, r.y, w, r.h}, colors[i])
        x += w
    }
    mb.y += 18
}

@(private = "file")
_mb_mrow :: proc(mb: ^Mem_Builder, color: Color, key: string, value: i64, pct := -1) {
    _mb_rect(mb, {mb.left, mb.y + 5, 3, 12}, color, 1)
    _mb_text(mb, mb.left + 10, mb.y + 4, key, TEXT_DIM)
    right := mb.right
    if pct >= 0 {
        _mb_right(mb, right, mb.y + 4, fmt.tprintf("%d%%", pct), TEXT_FAINT)
        right -= 40
    }
    _mb_right(mb, right, mb.y + 4, _fmt_b(f64(value)), TEXT)
    mb.y += 22
}

@(private = "file")
_mb_held_as :: proc(mb: ^Mem_Builder, subs: [telemetry.Subsystem]i64, total: i64) {
    _mb_section(mb, "Held as", _fmt_b(f64(total)))
    parts := make([dynamic]i64, 0, len(subs), context.temp_allocator)
    colors := make([dynamic]Color, 0, len(subs), context.temp_allocator)
    order := make([dynamic]telemetry.Subsystem, 0, len(subs), context.temp_allocator)
    for value, s in subs {
        append(&parts, value)
        append(&colors, SUBSYSTEM_COLOR[s])
        if value > 0 {
            append(&order, s)
        }
    }
    _mb_bar(mb, parts[:], colors[:], total)
    for k in 1 ..< len(order) {
        for j := k; j > 0 && subs[order[j]] > subs[order[j - 1]]; j -= 1 {
            order[j], order[j - 1] = order[j - 1], order[j]
        }
    }
    for s in order {
        _mb_mrow(mb, SUBSYSTEM_COLOR[s], SUBSYSTEM_NAME[s], subs[s], int(math.round(f64(subs[s]) / f64(max(total, 1)) * 100)))
    }
}

@(private = "file")
_mb_li :: proc(mb: ^Mem_Builder, name, q, b: string, name_ink: Color, kind: Mem_Hit_Kind, value := 0, key: u64 = 0, q_ink := TEXT) {
    v := mb.v
    y := mb.y
    row := common.Rect{mb.left - 6, y, mb.right - mb.left + 12, 22}
    right := mb.right
    if b != "" {
        _mb_right(mb, right, y + 4, b, TEXT_FAINT)
        right -= 60
    }
    if q != "" {
        _mb_right(mb, right, y + 4, q, q_ink)
        right -= 74
    }
    _mb_text(mb, mb.left, y + 4, text_fit(&v.body_text, name, right - mb.left), name_ink)
    if kind != .None {
        _mb_hit(mb, row, kind, value, key)
    }
    mb.y += 22
}

@(private = "file")
_mb_compare_line :: proc(mb: ^Mem_Builder, c1, c2: f32, key, a, b, d: string, ink: Color) {
    _mb_text(mb, mb.left, mb.y, key, TEXT_DIM)
    _mb_right(mb, c1, mb.y, a, TEXT)
    _mb_right(mb, c2, mb.y, b, TEXT)
    _mb_right(mb, mb.right, mb.y, d, ink)
    mb.y += 20
}

@(private = "file")
_mb_compare :: proc(mb: ^Mem_Builder, r: Mem_Row) {
    v := mb.v
    if v.a.kind == .None || r.freed_at >= 0 {
        return
    }
    if r.retained == r.before && (!r.has_count || r.count == r.before_n) {
        return
    }
    _mb_section(mb, _pair_name(v), "")
    c1 := mb.right - 160
    c2 := mb.right - 80
    _mb_right(mb, c1, mb.y, _end_name(v.a), TEXT_FAINT, .Small)
    _mb_right(mb, c2, mb.y, _end_name(v.b) if v.b.kind != .None else "now", TEXT_FAINT, .Small)
    _mb_right(mb, mb.right, mb.y, "Change", TEXT_FAINT, .Small)
    mb.y += 18
    if r.has_count {
        d := r.count - r.before_n
        _mb_compare_line(mb, c1, c2, "Instances", _fmt_n(r.before_n), _fmt_n(r.count), fmt.tprintf("%s%s", "+" if d > 0 else "", _fmt_n(d)), _change_ink(f64(d)))
        pa := f64(r.before) / f64(r.before_n) if r.before_n > 0 else 0
        pb := f64(r.retained) / f64(r.count) if r.count > 0 else 0
        both := r.before_n > 0 && r.count > 0
        _mb_compare_line(mb, c1, c2, "Per instance", _fmt_b(pa) if r.before_n > 0 else "-", _fmt_b(pb) if r.count > 0 else "-", _fmt_d(pb - pa) if both else "-", _change_ink(pb - pa) if both else TEXT_DIM)
    }
    d := f64(r.retained - r.before)
    _mb_compare_line(mb, c1, c2, "Retained", _fmt_b(f64(r.before)), _fmt_b(f64(r.retained)), _fmt_d(d), _change_ink(d))
}

@(private = "file")
_mb_path :: proc(mb: ^Mem_Builder, owner: u32, title: string) {
    v := mb.v
    names := make([dynamic]string, 0, 8, context.temp_allocator)
    at := owner
    if v.owners[owner].kind == .Component {
        at = v.owners[owner].parent
    }
    for steps := 0; steps < 64 && at != 0 && int(at) < len(v.owners); steps += 1 {
        c := v.comp_of[at]
        if c == 0 {
            break
        }
        append(&names, v.owners[c].name)
        at = v.owners[c].parent
    }
    if len(names) == 0 {
        return
    }
    _mb_section(mb, title, "")
    x := mb.left
    self := v.owners[owner].name if v.owners[owner].kind == .Component else _node_name(v, owner)
    for k := len(names) - 1; k >= -1; k -= 1 {
        name := names[k] if k >= 0 else self
        w := text_width(&v.body_text, name)
        if x + w > mb.right && x > mb.left {
            x = mb.left
            mb.y += 18
        }
        _mb_text(mb, x, mb.y, name, TEXT if k < 0 else TEXT_DIM)
        x += w
        if k >= 0 {
            _mb_text(mb, x + 5, mb.y, ">", TEXT_FAINT)
            x += 18
        }
    }
    mb.y += 20
}

@(private = "file")
_mb_kids :: proc(mb: ^Mem_Builder, kids: []Kid) {
    if len(kids) == 0 {
        _mb_text(mb, mb.left, mb.y + 4, "None", TEXT_FAINT)
        mb.y += 22
    }
    for k in kids {
        if k.id.kind == .Site {
            _mb_li(mb, k.src, _fmt_b(f64(k.retained)), _fmt_n(int(k.blocks)), ACCENT, .Site, int(k.id.id))
        } else {
            _mb_li(mb, k.name, _fmt_b(f64(k.retained)), _fmt_n(int(k.blocks)), TEXT, .Component, 0, k.id.id)
        }
    }
}

@(private = "file")
_mem_side_build :: proc(v: ^Memory_View) {
    clear(&v.side_items)
    clear(&v.side_chars)
    clear(&v.side_hits)
    mb := Mem_Builder{v = v, y = 14, left = SIDE_PAD, right = max(v.side_w - SIDE_PAD - 14, SIDE_PAD + 100)}
    if v.count == 0 {
        _mb_header(&mb, "No recording", "Waiting for frames. Press Stop or Space to pause." if v.info.capturing else "Press Record or Space to start.")
    } else {
        _mem_side_fill(v, &mb)
    }
    mb.y += 30
    if abs(v.side_body.rect.h - mb.y) >= 1 {
        v.side_body->style()->set_height(mb.y)
    }
}

@(private = "file")
_selected_row :: proc(v: ^Memory_View) -> (Mem_Row, bool) {
    if at := _mem_row_index(v); at >= 0 {
        return v.rows[at], true
    }
    return {}, false
}

@(private = "file")
_mem_side_fill :: proc(v: ^Memory_View, mb: ^Mem_Builder) {
    end := _end_frame(v)
    r, found := _selected_row(v)
    if !found {
        _side_summary(v, mb, end)
        return
    }
    switch r.id.kind {
    case .Component:
        _side_component(v, mb, r, end)
    case .Node:
        _side_node(v, mb, r, end)
    case .Subsystem, .Site:
        _side_place(v, mb, r)
    }
}

@(private = "file")
_side_component :: proc(v: ^Memory_View, mb: ^Mem_Builder, r: Mem_Row, end: int) {
    meta := r.src
    if r.has_count {
        meta = fmt.tprintf("%s live, %s", _fmt_n(r.count), _avg_name(v))
        if r.src != "" {
            meta = fmt.tprintf("%s, %s", r.src, meta)
        }
    }
    _mb_header(mb, r.name, meta, r.tags)
    _mb_fact(mb, "Retained", _fmt_b(f64(r.retained)))
    if r.has_count {
        _mb_fact(mb, "Instances", _fmt_n(r.count))
    }
    _mb_fact(mb, "Blocks", _fmt_n(int(r.blocks)))
    per := make([dynamic][2]i64, 0, 16, context.temp_allocator)
    if r.has_count {
        held := make(map[u32]i64, 16, context.temp_allocator)
        for key, h in v.own_now {
            o, s := telemetry.owner_of_key(key)
            if o == 0 || _hidden_sub(v, s) || _comp_name(v, o, s) != r.name {
                continue
            }
            c := v.comp_of[o]
            if c != 0 && _alive_at(v.owners[c], end) {
                held[c] += h.bytes
            }
        }
        for c, bytes in held {
            append(&per, [2]i64{i64(c), bytes})
        }
        slice.sort_by(per[:], proc(a, b: [2]i64) -> bool {
            return a[1] > b[1]
        })
        if len(per) > 1 {
            _mb_fact(mb, "Per instance", fmt.tprintf("%s to %s", _fmt_b(f64(per[len(per) - 1][1])), _fmt_b(f64(per[0][1]))))
        } else if len(per) == 1 {
            _mb_fact(mb, "Per instance", _fmt_b(f64(per[0][1])))
        }
        if len(per) > 0 {
            _mb_path(mb, u32(per[0][0]), "Mounted under")
        }
    }
    _mb_compare(mb, r)
    if .Churn in r.tags {
        _mb_section(mb, "Churn", _avg_name(v))
        _mb_fact(mb, "Allocations per frame", _fmt_r(r.alloc))
        _mb_fact(mb, "Frees per frame", _fmt_r(r.free))
    }
    if .Freed_Held in r.tags {
        _side_freed(v, mb, r.name)
    }
    _mb_held_as(mb, r.subs, r.retained)
    _mb_section(mb, "Allocated at", "live, blocks")
    _mb_kids(mb, _kids_of(v, r)[:])
    if len(per) > 1 {
        _mb_section(mb, "Largest instances", "")
        for item in per[:min(len(per), 3)] {
            _mb_li(mb, _node_name(v, u32(item[0])), _fmt_b(f64(item[1])), "", ACCENT, .Node, int(item[0]))
        }
    }
    if len(per) > 0 {
        _side_button(mb, "Show in Elements", int(per[0][0]))
    }
}

@(private = "file")
_side_node :: proc(v: ^Memory_View, mb: ^Mem_Builder, r: Mem_Row, end: int) {
    o := u32(r.id.id)
    _mb_header(mb, r.name, r.src, r.tags)
    if r.freed_at >= 0 {
        _mb_fact(mb, "Freed at", fmt.tprintf("frame %s", _fmt_n(r.freed_at)))
        _mb_fact(mb, "Frames since", _fmt_n(end - r.freed_at))
        _mb_fact(mb, "Still held", _fmt_b(f64(r.retained)), C_RED)
        _mb_fact(mb, "Blocks", _fmt_n(int(r.blocks)))
        _mb_path(mb, o, "Was mounted under")
    } else {
        _mb_fact(mb, "Retained", _fmt_b(f64(r.retained)))
        _mb_fact(mb, "Blocks", _fmt_n(int(r.blocks)))
        _mb_path(mb, o, "Mounted under")
    }
    _mb_compare(mb, r)
    _mb_held_as(mb, r.subs, r.retained)
    _mb_section(mb, "Allocated at", "live, blocks")
    _mb_kids(mb, _kids_of(v, r)[:])
    if r.freed_at < 0 {
        _side_button(mb, "Show in Elements", int(o))
    }
}

@(private = "file")
_side_place :: proc(v: ^Memory_View, mb: ^Mem_Builder, r: Mem_Row) {
    meta := "Subsystem"
    if r.id.kind == .Site {
        loc := v.sites[r.id.id].location
        meta = fmt.tprintf("%s:%d", loc.file_path, loc.line)
    }
    _mb_header(mb, r.name, meta)
    _mb_fact(mb, "Retained", _fmt_b(f64(r.retained)))
    _mb_fact(mb, "Blocks", _fmt_n(int(r.blocks)))
    _mb_fact(mb, "Average block", _fmt_b(f64(r.retained) / f64(r.blocks)) if r.blocks > 0 else "-")
    if r.id.kind == .Site {
        _mb_fact(mb, "Subsystem", SUBSYSTEM_NAME[v.sites[r.id.id].subsystem])
    }
    _mb_compare(mb, r)
    if r.id.kind == .Subsystem {
        _mb_section(mb, "Call sites", "live, blocks")
        _mb_kids(mb, _kids_of(v, r)[:])
    }
    _mb_section(mb, "Held for", "live, blocks")
    by_comp := make(map[string]telemetry.Held, 16, context.temp_allocator)
    for key, held in v.census {
        if int(key.site) >= len(v.sites) {
            continue
        }
        s := v.sites[key.site].subsystem
        mine := u64(key.site) == r.id.id if r.id.kind == .Site else u64(s) == r.id.id
        if !mine {
            continue
        }
        name := _comp_name(v, key.owner, s)
        h := by_comp[name]
        h.bytes += held.bytes
        h.blocks += held.blocks
        by_comp[name] = h
    }
    owners := make([dynamic]Kid, 0, len(by_comp), context.temp_allocator)
    for name, held in by_comp {
        append(&owners, Kid{id = {.Component, _name_key(name)}, name = name, retained = held.bytes, blocks = held.blocks})
    }
    slice.sort_by(owners[:], proc(a, b: Kid) -> bool {
        return a.retained > b.retained
    })
    _mb_kids(mb, owners[:min(len(owners), 12)])
}

@(private = "file")
_side_freed :: proc(v: ^Memory_View, mb: ^Mem_Builder, comp: string) {
    _mb_section(mb, "Freed, still holding memory", "")
    for an in v.leaks {
        if _comp_name(v, an.owner, .Nodes) != comp && v.owners[an.owner].name != comp {
            continue
        }
        _mb_li(mb, _node_name(v, an.owner), _fmt_b(f64(_owner_held(v, an.owner))), fmt.tprintf("frame %s", _fmt_n(an.frame)), ACCENT, .Node, int(an.owner))
    }
}

@(private = "file")
_side_button :: proc(mb: ^Mem_Builder, caption: string, owner: int) {
    v := mb.v
    mb.y += 18
    w := text_width(&v.body_text, caption) + 20
    r := common.Rect{mb.left, mb.y, w, 24}
    _mb_rect(mb, r, C_BTN, -5)
    _mb_text(mb, r.x + 10, r.y + 5, caption, TEXT)
    _mb_hit(mb, r, .Show_Elements, owner, 0, false)
    mb.y += 24
}

@(private = "file")
_side_summary :: proc(v: ^Memory_View, mb: ^Mem_Builder, end: int) {
    meta := fmt.tprintf("at frame %s", _fmt_n(end))
    if v.b.kind == .Mark {
        meta = fmt.tprintf("at %c, frame %s", v.b.letter, _fmt_n(end))
    }
    _mb_header(mb, "Memory", meta)
    t := _totals_at(v, end)
    parts := make([dynamic]i64, 0, 4, context.temp_allocator)
    colors := make([dynamic]Color, 0, 4, context.temp_allocator)
    append(&parts, t.heap)
    append(&colors, C_HEAP)
    if v.hide_inspector {
        append(&parts, t.inspector)
        append(&colors, C_INSPECTOR)
    }
    append(&parts, t.capture, t.other)
    append(&colors, C_CAPTURE, C_UNATTR)
    _mb_bar(mb, parts[:], colors[:], t.private)
    _mb_mrow(mb, C_HEAP, "Banana heap", t.heap)
    if v.hide_inspector {
        _mb_mrow(mb, C_INSPECTOR, "Inspector", t.inspector)
    }
    _mb_mrow(mb, C_CAPTURE, "Capture", t.capture)
    _mb_mrow(mb, C_UNATTR, "Unattributed", t.other)
    mb.y += 4
    _mb_rect(mb, {mb.left, mb.y, mb.right - mb.left, 1}, LINE)
    mb.y += 5
    _mb_text(mb, mb.left + 10, mb.y + 4, "Process private", TEXT)
    _mb_right(mb, mb.right, mb.y + 4, _fmt_b(f64(t.private)), TEXT)
    mb.y += 26

    _mb_section(mb, "Marks", "heap")
    if len(v.marks) == 0 {
        _mb_text(mb, mb.left, mb.y + 4, "None. Press M to mark now.", TEXT_FAINT)
        mb.y += 22
    }
    sorted := slice.clone(v.marks[:], context.temp_allocator)
    slice.sort_by(sorted, proc(p, q: Mark) -> bool {
        return p.frame < q.frame
    })
    for m in sorted {
        y := mb.y
        row := common.Rect{mb.left - 6, y, mb.right - mb.left + 12, 22}
        on := _in_pair(v, m.letter)
        caption := fmt.tprintf("%c", m.letter)
        cw := max(16, text_width(&v.small_text, caption) + 6)
        _mb_rect(mb, {mb.left, y + 3, cw, 16}, BTN_ON if on else C_MK, 3)
        _mb_text(mb, mb.left + (cw - text_width(&v.small_text, caption)) * 0.5, y + 5, caption, TEXT if on else ACCENT, .Small)
        _mb_text(mb, mb.left + cw + 8, y + 4, fmt.tprintf("frame %s", _fmt_n(m.frame)), TEXT_DIM)
        _mb_right(mb, mb.right - 22, y + 4, _fmt_b(f64(_heap_at(v, m.frame))), TEXT)
        _mb_text(mb, mb.right - 10, y + 4, "x", TEXT_FAINT)
        _mb_hit(mb, {mb.right - 14, y + 2, 18, 18}, .Mark_Delete, int(m.letter), 0, false)
        _mb_hit(mb, row, .Mark, int(m.letter))
        mb.y += 22
    }

    if v.a.kind == .None {
        return
    }
    _mb_section(mb, "Grew most", _pair_name(v))
    group := v.group
    kept := slice.clone(v.rows[:], context.temp_allocator)
    v.group = .Component
    clear(&v.rows)
    _rows_components(v, end, f64(max(v.window[1] - v.window[0] + 1, 1)))
    grew := make([dynamic]Mem_Row, 0, len(v.rows), context.temp_allocator)
    for r in v.rows {
        if r.retained - r.before > 0 {
            append(&grew, r)
        }
    }
    v.group = group
    clear(&v.rows)
    append(&v.rows, ..kept)
    slice.sort_by(grew[:], proc(a, b: Mem_Row) -> bool {
        return a.retained - a.before > b.retained - b.before
    })
    if len(grew) == 0 {
        _mb_text(mb, mb.left, mb.y + 4, "Nothing grew", TEXT_FAINT)
        mb.y += 22
    }
    for r in grew[:min(len(grew), 5)] {
        _mb_li(mb, r.name, _fmt_d(f64(r.retained - r.before)), "", TEXT, .Component, 0, r.id.id, C_RED)
    }
}

@(private = "file")
_mem_side_paint :: proc(v: ^Memory_View, r: common.Rect) {
    p := painter.get()
    ox, oy := r.x, r.y
    for h in v.side_hits {
        rect := common.Rect{h.rect.x + ox, h.rect.y + oy, h.rect.w, h.rect.h}
        if h.row && _hot(v, rect) {
            painter.rect(p, rect, ROW_HOVER, 3)
        }
    }
    for item in v.side_items {
        rect := common.Rect{item.rect.x + ox, item.rect.y + oy, item.rect.w, item.rect.h}
        #partial switch item.kind {
        case .Rect:
            switch {
            case item.a == -5:
                painter.rect(p, rect, C_BTN_HOVER if _hot(v, rect) else C_BTN, 5)
                painter.border(p, rect, LINE, 1, 5)
            case item.a < 0:
                painter.border(p, rect, item.color, 1, f32(-item.a))
            case item.a > 0:
                painter.rect(p, rect, item.color, f32(item.a))
            case:
                painter.rect(p, rect, item.color)
            }
        case .Text:
            text_draw(_mb_batch(v, item.font), rect.x, rect.y, string(v.side_chars[item.text[0]:item.text[1]]), item.color, v.scale)
        }
    }
    text_flush(&v.title_text, p)
    text_flush(&v.body_text, p)
    text_flush(&v.small_text, p)
}

@(private = "file")
_mem_side_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.memory
    body := v.side_body.rect
    h, ok := _hit_at(v.side_hits[:], e.x, e.y, body.x, body.y)
    if !ok {
        return
    }
    events.stop_propagation(s)
    if e.button == 1 {
        if h.kind == .Mark || h.kind == .Mark_Delete {
            _mem_mark_menu(v, u8(h.value), {e.x, e.y})
        }
        return
    }
    if e.button != 0 {
        return
    }
    #partial switch h.kind {
    case .Site:
        _mem_jump(v, {.Site, u64(h.value)})
    case .Component:
        _mem_jump(v, {.Component, h.key})
    case .Node:
        _mem_jump(v, {.Node, u64(h.value)})
    case .Mark:
        _pick(v, u8(h.value))
    case .Mark_Delete:
        _delete_mark(v, u8(h.value))
    case .Show_Elements:
        if h.value > 0 && h.value < len(v.owners) && v.owners[h.value].alive {
            show_view(p, .Elements)
            select_node(p, Node_Id(v.owners[h.value].address))
        }
    }
}
