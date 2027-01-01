package inspector

import "core:fmt"
import "core:math"
import "core:slice"
import "core:strings"
import "core:time"
import "src:core/common"
import "src:core/events"
import "src:core/input"
import "src:core/node"
import "src:core/painter"
import "src:core/telemetry"
import "src:core/text"
import "src:ui/box"
import "src:ui/scroll_area"

STRIP_HEAD_H    :: f32(32)
STRIP_BODY_H    :: f32(124)
STRIP_AX        :: f32(52)
STRIP_AXR       :: f32(12)
STRIP_TOP       :: f32(10)
STRIP_BOT       :: f32(24)
BAR_W_DEFAULT   :: f32(6)
BAR_W_MAX       :: f32(48)
CRUMB_H         :: f32(30)
RULER_H         :: f32(22)
FRAME_LANE_H    :: f32(18)
MEM_LANE_H      :: f32(28)
LANE_H          :: f32(18)
SIDE_ROW_H      :: f32(22)
SIDE_REFRESH    :: f32(0.5)
SUMMARY_FRAMES  :: 600
LIVE_SPAN       :: f64(70_000_000)
FOLLOW_FRAC     :: f64(0.97)
MIN_SPAN_NS     :: f64(1_000)
TICK_SPACING    :: f32(90)
MINOR_TICKS     :: 5
DRAG_SLOP       :: f32(3)
DOUBLE_CLICK_NS :: i64(400_000_000)
WHEEL_ZOOM      :: f64(0.0035)
BUDGET_NS       :: f64(16_666_667)
HOT_FLOOR_NS    :: f64(300_000)
HOT_FACTOR      :: f64(1.8)
ZOOM_STACK      :: 32
SPARK_W         :: f32(64)
SPARK_H         :: f32(16)
STRIP_CEILINGS  :: [?]f64{16_666_667, 33_333_333, 50_000_000, 100_000_000, 200_000_000, 500_000_000, 1e9, 2e9, 5e9}

C_OVER      :: DANGER
C_TIP       :: SURFACE_TIP
C_RANGE     :: Color{138, 180, 248, 18}
C_REC       :: REC_BG
C_BTN_HOVER :: BTN_HOVER
C_HEAP      :: SUCCESS
C_PRIVATE   :: Color{246, 178, 107, 255}
C_OTHER     :: Color{95, 99, 104, 255}
C_CAPTURE   :: Color{174, 160, 230, 255}
C_AXIS      :: Color{48, 50, 54, 255}
C_TAG_BG    :: Color{27, 28, 31, 204}

Part :: enum {
    Dispatch,
    Layout,
    Paint,
    GPU_Wait,
}

PART_ZONE := [Part]telemetry.Zone {
    .Dispatch = .Dispatch,
    .Layout   = .Layout,
    .Paint    = .Paint,
    .GPU_Wait = .GPU_Wait,
}

PART_NAME := [Part]string {
    .Dispatch = "Dispatch",
    .Layout   = "Layout",
    .Paint    = "Paint",
    .GPU_Wait = "GPU wait",
}

ZONE_COLOR := [telemetry.Zone]Color {
    .Poll           = {124, 129, 135, 255},
    .Dispatch       = {197, 138, 249, 255},
    .Hit_Test       = {215, 174, 251, 255},
    .Layout         = {129, 201, 149, 255},
    .Yoga_Calculate = {91, 185, 116, 255},
    .Auto_Min_Size  = {206, 234, 214, 255},
    .Ensure_Lines   = {93, 176, 215, 255},
    .Cache_Rects    = {168, 218, 181, 255},
    .Notify_Layout  = {111, 197, 155, 255},
    .Node_Process   = {120, 190, 120, 255},
    .Paint          = {138, 180, 248, 255},
    .Build_Ctx      = {174, 203, 250, 255},
    .Node_Draw      = {102, 157, 246, 255},
    .Text_Draw      = {120, 217, 236, 255},
    .Ensure_Shaped  = {161, 228, 242, 255},
    .Color_Bitmap   = {240, 170, 200, 255},
    .MSDF_Glyph     = {253, 226, 147, 255},
    .MSDF_Generate  = {252, 201, 52, 255},
    .Glyph_Outline  = {230, 200, 120, 255},
    .Submit         = {198, 218, 252, 255},
    .GPU_Wait       = {242, 151, 102, 255},
    .Swap           = {246, 178, 107, 255},
    .Inspector      = {253, 214, 99, 255},
    .Event_Loop     = {180, 180, 190, 255},
    .Signal_Flush   = {150, 214, 170, 255},
    .Deferred       = {140, 160, 150, 255},
    .Style_Flush    = {76, 166, 102, 255},
    .Style_Settle   = {190, 226, 160, 255},
    .Scroll_Update  = {100, 200, 190, 255},
    .Paint_Clear    = {160, 170, 200, 255},
    .Paint_Walk     = {80, 130, 220, 255},
    .Clip           = {196, 160, 240, 255},
    .Layer_Push     = {230, 140, 180, 255},
    .Layer_Pop      = {214, 110, 160, 255},
    .Scroll_Draw    = {120, 200, 210, 255},
    .Texture_Upload = {240, 120, 100, 255},
    .Mesh_Upload    = {250, 160, 120, 255},
    .Present        = {246, 200, 140, 255},
    .Sticky         = {120, 180, 150, 255},
    .Settle_Damage  = {170, 200, 230, 255},
    .Release_Pins   = {200, 170, 120, 255},
    .Layer_Alloc    = {250, 90, 90, 255},
    .Style_Sync     = {100, 180, 120, 255},
    .Style_Cascade  = {60, 150, 90, 255},
    .Style_Apply    = {130, 210, 150, 255},
    .Style_Events   = {200, 230, 180, 255},
    .Font_Faces     = {230, 200, 150, 255},
    .Glyph_Build    = {200, 170, 230, 255},
    .Component      = {174, 160, 230, 255},
}

Painted :: struct {
    using base: node.Node,
    view:  ^Perf_View,
    paint: proc(v: ^Perf_View, r: common.Rect),
}

View_Range :: struct {
    start: f64,
    span:  f64,
}

Fit :: enum {
    None,
    Set,
    Push,
}

Drag_Kind :: enum {
    None,
    Strip_Select,
    Strip_Pan,
    Range,
    Pan,
}

Drag :: struct {
    kind:    Drag_Kind,
    x0:      f32,
    y0:      f32,
    t0:      f64,
    f0:      int,
    f1:      int,
    view0:   View_Range,
    strip0:  f64,
    scroll0: f32,
    moved:   bool,
}

Call :: struct {
    frame: int,
    event: int,
}

Hit_Kind :: enum u8 {
    None,
    Part,
    Unzone,
    Crumb_Frame,
    Crumb_Call,
    Frame,
    Zone,
    Fold,
    Call,
    Memory_Row,
}

Hit :: struct {
    rect:  common.Rect,
    kind:  Hit_Kind,
    value: int,
    peak:  int,
    key:   u64,
    row:   bool,
}

Timeline_Hit_Kind :: enum {
    None,
    Ruler,
    Frame,
    Memory,
    Call,
    Empty,
}

Timeline_Hit :: struct {
    kind:  Timeline_Hit_Kind,
    frame: int,
    event: int,
    t:     f64,
}

Side_Font :: enum u8 {
    Title,
    Body,
    Small,
}

Side_Item_Kind :: enum u8 {
    Text,
    Rect,
    Dots,
    Caret,
    Spark,
    Icon,
    Cap,
}

Memory_Series :: enum u8 {
    Heap,
    Private,
}

Side_Item :: struct {
    kind:   Side_Item_Kind,
    font:   Side_Font,
    series: Memory_Series,
    open:   bool,
    rect:   common.Rect,
    color:  Color,
    text:   [2]int,
    a:      int,
    b:      int,
    mark:   int,
}

Zone_Stats :: struct {
    sum:     [telemetry.Zone]f64,
    peak:    [telemetry.Zone]f64,
    peak_at: [telemetry.Zone]int,
}

Tree_Node :: struct {
    zone:   telemetry.Zone,
    owner:  u32,
    ns:     f64,
    calls:  int,
    parent: i32,
    child:  i32,
    last:   i32,
    next:   i32,
    any:    bool,
    key:    u64,
}

Tree_Mode :: enum {
    Frame,
    Range,
    Window,
}

Side_Mode :: enum {
    Empty,
    Summary,
    Frame,
    Call,
    Range,
}

Perf_View :: struct {
    root:      ^box.Box,
    bar:       ^Painted,
    strip:     ^Painted,
    timeline:  ^Painted,
    side:      ^scroll_area.Scroll_Area,
    side_back: ^box.Box,
    side_body: ^Painted,

    info:       telemetry.Capture_Info,
    generation: u64,
    count:      int,
    origin:     time.Tick,
    stats:      Zone_Stats,
    max_depth:  int,

    follow:      bool,
    follow_frac: f64,
    strip_start: f64,
    bar_w:       f32,
    part_on:     [Part]bool,
    memory_on:   bool,

    view:      View_Range,
    scroll_y:  f32,
    stack:     [ZOOM_STACK]View_Range,
    stack_len: int,

    sel_frame: int,
    call:      Call,
    has_call:  bool,
    zone_only: telemetry.Zone,
    has_zone:  bool,
    range_a:   f64,
    range_b:   f64,
    has_range: bool,

    drag:        Drag,
    last_click:  time.Tick,
    last_x:      f32,
    mouse:       [2]f32,
    strip_hover: int,
    tl_hover:    Timeline_Hit,
    side_hover:  Hit,

    tools:      Tools,
    popup:      ^Painted,
    strip_hits: [dynamic]Hit,
    crumb_hits: [dynamic]Hit,
    side_hits:  [dynamic]Hit,
    side_items: [dynamic]Side_Item,
    side_chars: [dynamic]u8,
    side_title: [2]int,
    side_frame: int,
    side_mode:  Side_Mode,
    side_dirty: bool,
    side_timer: f32,
    side_w:     f32,
    collapsed:  map[u64]bool,
    owners:     [dynamic]telemetry.Owner,

    scale:       f32,
    small_text:  Text_Batch,
    body_text:   Text_Batch,
    title_text:  Text_Batch,
    flame_text:  Text_Batch,
    tip_text:    Text_Batch,
}

perf_build :: proc(v: ^Perf_View, font: ^text.Font_Set) -> ^box.Box {
    v.root = box.New({}, "performance")
    v.root->style()->
        set_width(100, node.percent)->
        set_flex_grow(1)->
        set_flex_shrink(1)->
        set_flex_direction(.Row)->
        set_align_items(.Stretch)->
        set_display(.None)
    _reset_view(v)
    v.bar_w = BAR_W_DEFAULT
    v.part_on = {.Dispatch = true, .Layout = true, .Paint = true, .GPU_Wait = true}
    v.memory_on = true

    when !telemetry.ENABLED {
        note := label("Frame timing and memory are recorded only in builds with -define:BANANA_TELEMETRY=true.", TEXT_DIM, FONT_SIZE)
        note.root->style()->set_padding(16)
        v.root->add(note.root)
        return v.root
    }

    text_batch_init(&v.small_text, font, FONT_SIZE_SM)
    text_batch_init(&v.body_text, font, FONT_SIZE)
    text_batch_init(&v.title_text, font, SIDE_TITLE_SIZE)
    text_batch_init(&v.flame_text, font, FONT_SIZE_SM)
    text_batch_init(&v.tip_text, font, FONT_SIZE)
    tools_init(&v.tools, &v.small_text, &v.body_text, &v.title_text)

    main := box.New({}, "perf-main")
    main->style()->
        set_flex_grow(1)->
        set_flex_shrink(1)->
        set_flex_basis(0, node.percent)->
        set_flex_direction(.Column)->
        set_align_items(.Stretch)->
        set_overflow(.Hidden)

    v.bar = _painted("perf-bar", v, _bar_paint)
    v.bar->style()->set_height(BAR_H)->set_flex_shrink(0)
    v.bar->on(events.MOUSE_DOWN_EVENT, _bar_down)

    v.strip = _painted("frame-strip", v, _strip_paint)
    v.strip->style()->set_height(STRIP_HEAD_H + STRIP_BODY_H)->set_flex_shrink(0)
    v.strip->on(events.MOUSE_DOWN_EVENT, _strip_down)
    v.strip->on(events.MOUSE_MOVE_EVENT, _strip_move)
    v.strip->on(events.MOUSE_UP_EVENT, _strip_up)
    v.strip->on(events.MOUSE_WHEEL_EVENT, _strip_wheel)

    v.timeline = _painted("timeline", v, _timeline_paint)
    v.timeline->style()->
        set_width(100, node.percent)->
        set_flex_grow(1)->
        set_flex_shrink(1)->
        set_flex_basis(0, node.percent)
    v.timeline->on(events.MOUSE_DOWN_EVENT, _timeline_down)
    v.timeline->on(events.MOUSE_MOVE_EVENT, _timeline_move)
    v.timeline->on(events.MOUSE_UP_EVENT, _timeline_up)
    v.timeline->on(events.MOUSE_WHEEL_EVENT, _timeline_wheel)

    main->add(v.bar, v.strip, v.timeline)

    edge := box.New({background = LINE}, "perf-split")
    edge->style()->set_width(1)->set_flex_shrink(0)->set_height(100, node.percent)

    v.side = inspector_scroll(PANEL, "perf-side")
    v.side_w = SIDE_MIN_W
    v.side->style()->
        set_width(SIDE_MIN_W)->
        set_flex_shrink(0)->
        set_height(100, node.percent)
    v.side_back = box.New({background = PANEL}, "perf-side-back")
    v.side_back->style()->set_flex_shrink(0)->set_height(100, node.percent)->set_flex_direction(.Column)
    v.side_back->add(v.side)
    v.side_body = _painted("perf-side-body", v, _side_paint)
    v.side_body->style()->set_width(100, node.percent)->set_height(40)->set_flex_shrink(0)
    v.side_body->on(events.MOUSE_DOWN_EVENT, _side_down)
    v.side->add(v.side_body)

    tips := _painted("perf-tips", v, _tips_paint)
    tips.z_index = OVERLAY_Z
    tips.creates_stacking_context = true
    tips->style()->
        set_position(.Absolute)->
        set_left(0)->
        set_top(0)->
        set_width(100, node.percent)->
        set_height(100, node.percent)->
        set_pointer_events(.None)

    v.popup = _painted("perf-popup", v, _popup_paint)
    v.popup.z_index = OVERLAY_Z + 1
    v.popup.creates_stacking_context = true
    v.popup->style()->
        set_position(.Absolute)->
        set_left(0)->
        set_top(0)->
        set_width(100, node.percent)->
        set_height(100, node.percent)->
        set_display(.None)
    v.popup->on(events.MOUSE_DOWN_EVENT, _popup_down)

    v.root->add(main, edge, v.side_back, tips, v.popup)
    return v.root
}

perf_destroy :: proc(v: ^Perf_View) {
    text_batch_destroy(&v.small_text)
    text_batch_destroy(&v.body_text)
    text_batch_destroy(&v.title_text)
    text_batch_destroy(&v.flame_text)
    text_batch_destroy(&v.tip_text)
    tools_destroy(&v.tools)
    delete(v.strip_hits)
    delete(v.crumb_hits)
    delete(v.side_hits)
    delete(v.side_items)
    delete(v.side_chars)
    delete(v.collapsed)
    delete(v.owners)
    v.strip_hits = nil
    v.crumb_hits = nil
    v.side_hits = nil
    v.side_items = nil
    v.side_chars = nil
    v.collapsed = nil
    v.owners = nil
}

@(private = "file")
_owner_component :: proc(v: ^Perf_View, owner: u32) -> (comp_id: u32, name: string) {
    at := owner
    for _ in 0 ..< 64 {
        if at == 0 || int(at) >= len(v.owners) {
            return 0, ""
        }
        o := v.owners[at]
        if o.kind == .Component {
            return at, o.name
        }
        if o.parent == at {
            return 0, ""
        }
        at = o.parent
    }
    return 0, ""
}

@(private)
_zone_name :: proc(zone: telemetry.Zone) -> string {
    words := strings.split(fmt.tprint(zone), "_", context.temp_allocator)
    for &word in words[1:] {
        if strings.to_upper(word, context.temp_allocator) != word {
            word = strings.to_lower(word, context.temp_allocator)
        }
    }
    return strings.join(words, " ", context.temp_allocator)
}

@(private = "file")
_zone_label :: proc(v: ^Perf_View, zone: telemetry.Zone, owner: u32) -> string {
    if zone == .Component {
        if _, cname := _owner_component(v, owner); cname != "" {
            return cname
        }
    }
    return _zone_name(zone)
}

@(private = "file")
_event_bar_label :: proc(v: ^Perf_View, e: telemetry.Event) -> string {
    if e.zone == .Component {
        return _zone_label(v, e.zone, e.owner)
    }
    if _, cname := _owner_component(v, e.owner); cname != "" {
        return fmt.tprintf("%s (%s)", _zone_name(e.zone), cname)
    }
    return _zone_name(e.zone)
}

@(private = "file")
_owner_source :: proc(v: ^Perf_View, owner: u32) -> string {
    comp_id, _ := _owner_component(v, owner)
    id := comp_id if comp_id != 0 else owner
    if id == 0 || int(id) >= len(v.owners) {
        return ""
    }
    o := v.owners[id]
    if o.file == "" {
        return ""
    }
    if o.line > 0 {
        return fmt.tprintf("%s:%d", o.file, o.line)
    }
    return o.file
}

perf_show :: proc(v: ^Perf_View, shown: bool) {
    v.root->style()->set_display(.Flex if shown else .None)
    if !shown {
        _popup(v, .None)
    }
}

@(private = "file")
_painted :: proc(key: string, v: ^Perf_View, paint: proc(v: ^Perf_View, r: common.Rect)) -> ^Painted {
    n := new(Painted)
    node.Init(n, key)
    own_style(auto_cast(n))
    n.view = v
    n.paint = paint
    n.draw = transmute(proc(self: ^node.BaseNode))_painted_draw
    n.on_free = transmute(proc(self: ^node.BaseNode))_painted_free
    return n
}

@(private = "file")
_painted_draw :: proc(self: ^Painted) {
    if self.rect.w > 0 && self.rect.h > 0 {
        self.paint(self.view, self.rect)
    }
}

@(private = "file")
_painted_free :: proc(self: ^Painted) {
    free(self._internal_style)
}

@(private)
_reset_view :: proc(v: ^Perf_View) {
    v.count = 0
    v.origin = {}
    v.stats = {}
    v.max_depth = 0
    v.follow = true
    v.follow_frac = FOLLOW_FRAC
    v.strip_start = 0
    v.view = {0, LIVE_SPAN}
    v.scroll_y = 0
    v.stack_len = 0
    v.sel_frame = -1
    v.has_call = false
    v.has_zone = false
    v.has_range = false
    v.drag = {}
    v.strip_hover = -1
    v.tl_hover = {}
    v.side_hover = {}
    v.side_dirty = true
}

part_ns :: proc(f: ^telemetry.Frame, part: Part) -> f64 {
    ns :: proc(f: ^telemetry.Frame, zone: telemetry.Zone) -> f64 {
        return f64(f.zones[zone].ns)
    }
    switch part {
    case .Dispatch:
        return ns(f, .Dispatch)
    case .Layout:
        return ns(f, .Layout)
    case .GPU_Wait:
        return ns(f, .GPU_Wait)
    case .Paint:
        paint := ns(f, .Paint)
        if f.zones[.Paint].ns >= f.zones[.Swap].ns + f.zones[.GPU_Wait].ns {
            paint -= ns(f, .Swap) + ns(f, .GPU_Wait)
        }
        return max(paint, 0)
    }
    return 0
}

work_ns :: proc(f: ^telemetry.Frame) -> f64 {
    return part_ns(f, .Dispatch) + part_ns(f, .Layout) + part_ns(f, .Paint) + part_ns(f, .GPU_Wait)
}

@(private)
_visible_work :: proc(v: ^Perf_View, f: ^telemetry.Frame) -> f64 {
    w := 0.0
    for part in Part {
        if v.part_on[part] {
            w += part_ns(f, part)
        }
    }
    return w
}

@(private)
_frame_of :: proc(i: int) -> ^telemetry.Frame {
    return telemetry.frame_at(i)
}

@(private)
_events :: proc(i: int) -> []telemetry.Event {
    return telemetry.frame_events(telemetry.frame_at(i))
}

@(private)
_pos :: proc(v: ^Perf_View, i: int) -> f64 {
    return f64(time.tick_diff(v.origin, telemetry.frame_at(i).start))
}

@(private)
_frame_end :: proc(v: ^Perf_View, i: int) -> f64 {
    return _pos(v, i) + f64(telemetry.frame_at(i).total)
}

@(private)
_work_start :: proc(v: ^Perf_View, i: int) -> f64 {
    for e in _events(i) {
        if e.zone != .Poll {
            return _pos(v, i) + f64(e.start)
        }
    }
    return _pos(v, i)
}

@(private)
_inside_poll :: proc(i: int) -> bool {
    evs := _events(i)
    for e, k in evs {
        if e.zone == .Poll && e.depth == 0 && k + 1 < len(evs) && evs[k + 1].depth == 1 {
            return true
        }
    }
    return false
}

@(private)
_lower_start :: proc(v: ^Perf_View, t: f64) -> int {
    lo, hi := 0, v.count
    for lo < hi {
        m := (lo + hi) / 2
        if _pos(v, m) < t {
            lo = m + 1
        } else {
            hi = m
        }
    }
    return lo
}

@(private)
_frame_at_time :: proc(v: ^Perf_View, t, tol: f64) -> int {
    i := _lower_start(v, t + tol) - 1
    if i >= 0 && t - tol <= _frame_end(v, i) {
        return i
    }
    return -1
}

@(private)
_data_bounds :: proc(v: ^Perf_View) -> (from, to: f64) {
    if v.count == 0 {
        return 0, 1
    }
    return _pos(v, 0), _frame_end(v, v.count - 1)
}

@(private)
_max_span :: proc(v: ^Perf_View) -> f64 {
    from, to := _data_bounds(v)
    return max((to - from) * 1.05, 50_000_000)
}

@(private)
_set_view :: proc(v: ^Perf_View, start, span: f64) {
    from, to := _data_bounds(v)
    span := clamp(span, MIN_SPAN_NS, _max_span(v))
    v.view = {clamp(start, from - span * 0.5, to - span * 0.5), span}
}

@(private)
_push_view :: proc(v: ^Perf_View, start, span: f64) {
    if v.stack_len == ZOOM_STACK {
        copy(v.stack[:], v.stack[1:])
        v.stack_len -= 1
    }
    v.stack[v.stack_len] = v.view
    v.stack_len += 1
    _set_view(v, start, span)
}

@(private)
_fit_range :: proc(from, to: f64) -> View_Range {
    span := max(to - from, MIN_SPAN_NS)
    return {from - span * 0.03, span * 1.06}
}

@(private)
_frame_fit :: proc(v: ^Perf_View, i: int) -> View_Range {
    return _fit_range(_work_start(v, i), _frame_end(v, i))
}

@(private)
_detach :: proc(v: ^Perf_View) {
    v.follow = false
}

@(private)
_changed :: proc(v: ^Perf_View) {
    v.side_dirty = true
    v.side_timer = 0
}

@(private)
_strip_plot :: proc(v: ^Perf_View) -> common.Rect {
    r := v.strip.rect
    top := r.y + STRIP_HEAD_H + STRIP_TOP
    return {r.x + STRIP_AX, top, max(r.w - STRIP_AX - STRIP_AXR, 1), max(r.y + r.h - STRIP_BOT - top, 1)}
}

@(private)
_strip_visible :: proc(v: ^Perf_View) -> f64 {
    return f64(_strip_plot(v).w / v.bar_w)
}

@(private)
_strip_min_w :: proc(v: ^Perf_View) -> f32 {
    return min(2, _strip_plot(v).w / f32(max(v.count, 1)))
}

@(private)
_clamp_strip :: proc(v: ^Perf_View) {
    v.bar_w = clamp(v.bar_w, _strip_min_w(v), BAR_W_MAX)
    v.strip_start = clamp(v.strip_start, 0, max(0, f64(v.count) - _strip_visible(v)))
}

@(private)
_strip_x :: proc(v: ^Perf_View, i: int) -> f32 {
    return _strip_plot(v).x + f32(f64(i) - v.strip_start) * v.bar_w
}

@(private)
_strip_index :: proc(v: ^Perf_View, x: f32) -> int {
    return int(math.floor(v.strip_start + f64((x - _strip_plot(v).x) / v.bar_w)))
}

@(private)
_strip_window :: proc(v: ^Perf_View) -> (a, b: int) {
    a = max(0, int(math.floor(v.strip_start)))
    b = max(a, min(v.count - 1, int(math.ceil(v.strip_start + _strip_visible(v)))))
    return
}

@(private)
_reveal_in_strip :: proc(v: ^Perf_View, i: int) {
    visible := _strip_visible(v)
    if f64(i) < v.strip_start || f64(i) >= v.strip_start + visible - 1 {
        v.strip_start = f64(i) - visible * 0.5
    }
    _clamp_strip(v)
}

@(private)
_apply_follow :: proc(v: ^Perf_View) {
    if v.count == 0 {
        return
    }
    _clamp_strip(v)
    v.strip_start = max(0, f64(v.count) - _strip_visible(v))
    v.view.span = min(v.view.span, _max_span(v))
    v.view.start = _frame_end(v, v.count - 1) - v.view.span * v.follow_frac
}

@(private)
_canvas :: proc(v: ^Perf_View) -> common.Rect {
    r := v.timeline.rect
    return {r.x, r.y + CRUMB_H, r.w, max(r.h - CRUMB_H, 1)}
}

@(private)
_memory_top :: proc(v: ^Perf_View) -> f32 {
    return _canvas(v).y + RULER_H + FRAME_LANE_H + 2
}

@(private)
_lanes_top :: proc(v: ^Perf_View) -> f32 {
    c := _canvas(v)
    if v.memory_on {
        return c.y + RULER_H + FRAME_LANE_H + 2 + MEM_LANE_H + 6
    }
    return c.y + RULER_H + FRAME_LANE_H + 6
}

@(private)
_lane_y :: proc(v: ^Perf_View, depth: int) -> f32 {
    return _lanes_top(v) + f32(depth) * LANE_H - v.scroll_y
}

@(private)
_x_of :: proc(v: ^Perf_View, r: common.Rect, t: f64) -> f32 {
    return r.x + f32((t - v.view.start) / v.view.span * f64(r.w))
}

@(private)
_t_of :: proc(v: ^Perf_View, r: common.Rect, x: f32) -> f64 {
    if r.w <= 0 {
        return v.view.start
    }
    return v.view.start + f64((x - r.x) / r.w) * v.view.span
}

@(private)
_clamp_scroll :: proc(v: ^Perf_View) {
    c := _canvas(v)
    content := _lanes_top(v) - c.y + f32(v.max_depth + 1) * LANE_H + 20
    v.scroll_y = clamp(v.scroll_y, 0, max(0, content - c.h))
}

@(private)
_hi_zone :: proc(v: ^Perf_View) -> (telemetry.Zone, bool) {
    if v.has_zone {
        return v.zone_only, true
    }
    if v.has_call {
        if e, ok := _call_event(v, v.call); ok {
            return e.zone, true
        }
    }
    return {}, false
}

@(private)
_call_event :: proc(v: ^Perf_View, c: Call) -> (telemetry.Event, bool) {
    if c.frame < 0 || c.frame >= v.count {
        return {}, false
    }
    evs := _events(c.frame)
    if c.event < 0 || c.event >= len(evs) {
        return {}, false
    }
    return evs[c.event], true
}

@(private)
_ancestors :: proc(evs: []telemetry.Event, at: int, out: []int) -> int {
    depth := int(evs[at].depth)
    if depth >= len(out) {
        return 0
    }
    out[depth] = at
    want := depth - 1
    for k := at - 1; k >= 0 && want >= 0; k -= 1 {
        if int(evs[k].depth) == want {
            out[want] = k
            want -= 1
        }
    }
    return depth + 1
}

@(private)
_self_time :: proc(evs: []telemetry.Event, at: int) -> u32 {
    e := evs[at]
    children := u32(0)
    for i := at + 1; i < len(evs); i += 1 {
        c := evs[i]
        if c.depth <= e.depth {
            break
        }
        if c.depth == e.depth + 1 {
            children += c.dur
        }
    }
    return e.dur - min(children, e.dur)
}

@(private)
_select_frame :: proc(v: ^Perf_View, i: int, fit: Fit) {
    if i < 0 || i >= v.count {
        return
    }
    _detach(v)
    v.sel_frame = i
    v.has_call = false
    to := _frame_fit(v, i)
    switch fit {
    case .None:
    case .Set:
        _set_view(v, to.start, to.span)
    case .Push:
        _push_view(v, to.start, to.span)
    }
    _reveal_in_strip(v, i)
    _changed(v)
}

@(private)
_select_call :: proc(v: ^Perf_View, c: Call) {
    if _, ok := _call_event(v, c); !ok {
        return
    }
    _detach(v)
    v.call = c
    v.has_call = true
    v.sel_frame = c.frame
    _reveal_in_strip(v, c.frame)
    _changed(v)
}

@(private)
_zoom_to_call :: proc(v: ^Perf_View, c: Call) {
    e, ok := _call_event(v, c)
    if !ok {
        return
    }
    a := _pos(v, c.frame) + f64(e.start)
    _push_view(v, a - f64(e.dur) * 0.03, max(f64(e.dur) * 1.06, MIN_SPAN_NS))
    lane := _lane_y(v, int(e.depth))
    c := _canvas(v)
    if lane < _lanes_top(v) || lane + LANE_H > c.y + c.h {
        v.scroll_y = max(f32(e.depth) * LANE_H - LANE_H * 2, 0)
        _clamp_scroll(v)
    }
}

perf_escape :: proc(v: ^Perf_View) {
    switch {
    case v.tools.popup != .None:
        _popup(v, .None)
    case v.stack_len > 0:
        v.stack_len -= 1
        top := v.stack[v.stack_len]
        _set_view(v, top.start, top.span)
    case v.has_range:
        v.has_range = false
    case v.has_call:
        v.has_call = false
    case v.has_zone:
        v.has_zone = false
    case v.sel_frame >= 0:
        v.sel_frame = -1
    }
    _changed(v)
}

perf_go_live :: proc(v: ^Perf_View) {
    v.follow = true
    v.follow_frac = FOLLOW_FRAC
    v.stack_len = 0
    v.sel_frame = -1
    v.has_call = false
    v.has_range = false
    v.view.span = LIVE_SPAN
    _apply_follow(v)
    _changed(v)
}

perf_whole_recording :: proc(v: ^Perf_View) {
    if v.count == 0 {
        return
    }
    _detach(v)
    v.bar_w = _strip_min_w(v)
    v.strip_start = 0
    _clamp_strip(v)
    a, b := _data_bounds(v)
    _push_view(v, a - (b - a) * 0.02, (b - a) * 1.04)
    _changed(v)
}

perf_toggle_record :: proc(v: ^Perf_View) {
    if v.info.capturing {
        telemetry.capture_set(false)
    } else if telemetry.capture_set(true) && v.count == 0 {
        v.follow = true
    }
    v.info = telemetry.capture_info()
    _changed(v)
}

perf_clear :: proc(v: ^Perf_View) {
    telemetry.capture_clear()
    v.info = telemetry.capture_info()
    v.generation = v.info.generation
    _reset_view(v)
    v.bar_w = BAR_W_DEFAULT
}

perf_step_frame :: proc(v: ^Perf_View, step: int) {
    if v.count == 0 {
        return
    }
    at := v.count - 1 if v.sel_frame < 0 else clamp(v.sel_frame + step, 0, v.count - 1)
    _select_frame(v, at, .Set)
}

perf_key :: proc(v: ^Perf_View, key: events.Key, mods: events.Mods = {}) -> bool {
    #partial switch key {
    case .Slash:
        if .Shift not_in mods {
            return false
        }
        _popup(v, .Keys)
    case .F:
        if v.has_call {
            _zoom_to_call(v, v.call)
        } else if v.sel_frame >= 0 {
            to := _frame_fit(v, v.sel_frame)
            _push_view(v, to.start, to.span)
        }
    case .Home:
        perf_whole_recording(v)
    case .End:
        perf_go_live(v)
    case .Left:
        perf_step_frame(v, -1)
    case .Right:
        perf_step_frame(v, 1)
    case .Space:
        perf_toggle_record(v)
    case .Escape:
        perf_escape(v)
    case:
        return false
    }
    return true
}

perf_collect :: proc(v: ^Perf_View) {
    when !telemetry.ENABLED {
        return
    }
    v.info = telemetry.capture_info()
    if v.info.generation != v.generation {
        v.generation = v.info.generation
        _reset_view(v)
    }
    n := v.info.frames
    if n <= v.count {
        return
    }
    if v.count == 0 {
        v.origin = _frame_of(0).start
    }
    for i in v.count ..< n {
        f := _frame_of(i)
        for zone in telemetry.Zone {
            ns := f64(f.zones[zone].ns)
            v.stats.sum[zone] += ns
            if ns > v.stats.peak[zone] {
                v.stats.peak[zone] = ns
                v.stats.peak_at[zone] = i
            }
        }
        for e in telemetry.frame_events(f) {
            v.max_depth = max(v.max_depth, int(e.depth))
        }
    }
    v.count = n
    telemetry.owners_read(&v.owners)
    if v.follow {
        _apply_follow(v)
    }
    if v.side_mode == .Summary || v.side_mode == .Empty {
        v.side_dirty = true
    }
}

@(private)
_hit_add :: proc(hits: ^[dynamic]Hit, rect: common.Rect, kind: Hit_Kind, value := 0, row := false) {
    append(hits, Hit{rect = rect, kind = kind, value = value, row = row})
}

@(private)
_hit_find :: proc(hits: []Hit, x, y: f32, dx: f32 = 0, dy: f32 = 0) -> (Hit, bool) {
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

@(private)
_double :: proc(v: ^Perf_View, x: f32) -> bool {
    now := time.tick_now()
    double := v.last_click != {} && time.tick_diff(v.last_click, now) < time.Duration(DOUBLE_CLICK_NS) && abs(x - v.last_x) < 4
    v.last_click = {} if double else now
    v.last_x = x
    return double
}

@(private)
_hover :: proc(v: ^Perf_View, r: common.Rect) -> bool {
    return v.drag.kind == .None && v.tools.popup == .None && common.rect_intersect(r, v.mouse.x, v.mouse.y)
}

@(private)
_check :: proc(p: painter.Painter, x, y: f32, color: Color, on: bool) {
    if on {
        painter.rect(p, {x + 0.5, y + 0.5, 11, 11}, color, 2.5)
        painter.line(p, {x + 3, y + 6.2}, {x + 5, y + 8.2}, BG, 1.7)
        painter.line(p, {x + 5, y + 8.2}, {x + 9, y + 3.8}, BG, 1.7)
    } else {
        painter.border(p, {x + 1, y + 1, 10, 10}, color, 1.3, 2.5)
    }
}

@(private = "file")
_legend_part :: proc(v: ^Perf_View, p: painter.Painter, b: ^Text_Batch, x, cy: f32, part: Part) -> f32 {
    caption := PART_NAME[part]
    color := ZONE_COLOR[PART_ZONE[part]]
    on := v.part_on[part]
    w := text_width(b, caption) + 24
    rect := common.Rect{x, cy - 10, w, 20}
    hot := _hover(v, rect)
    if hot {
        painter.rect(p, rect, ROW_HOVER, RADIUS_MD)
    }
    if on {
        painter.rect(p, {x + 5, cy - 4, 8, 8}, color, 2)
    } else {
        painter.border(p, {x + 5, cy - 4, 8, 8}, C_OTHER, 1, 2)
    }
    ink := TEXT if hot else (TEXT_DIM if on else TEXT_FAINT)
    text_draw(b, x + 18, _text_y(b, cy), caption, ink, v.scale)
    if !on {
        painter.rect(p, {x + 18, math.round(cy), text_width(b, caption), 1}, ink)
    }
    _hit_add(&v.strip_hits, rect, .Part, int(part))
    return w
}

@(private = "file")
_bar_paint :: proc(v: ^Perf_View, r: common.Rect) {
    tools_bar_paint(&v.tools, r, {info = v.info, count = v.count, follow = v.follow})
}

@(private = "file")
_bar_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil || e.button != 0 {
        return
    }
    h, ok := tool_at(p.perf.tools.hits[:], e.x, e.y)
    if !ok {
        return
    }
    _run_tool(&p.perf, h.tool)
    events.stop_propagation(s)
    events.prevent_default(s)
}

@(private = "file")
_run_tool :: proc(v: ^Perf_View, tool: Tool) {
    #partial switch tool {
    case .Record:
        perf_toggle_record(v)
    case .Clear:
        perf_clear(v)
    case .Limit:
        telemetry.capture_limit_set(!v.info.limited)
        v.info = telemetry.capture_info()
    case .Unlimit:
        telemetry.capture_limit_set(false)
        telemetry.capture_set(true)
        v.info = telemetry.capture_info()
    case .Follow:
        if v.follow {
            v.follow = false
            _changed(v)
        } else {
            perf_go_live(v)
        }
    case .Whole:
        perf_whole_recording(v)
    case .Settings:
        _popup(v, .Settings)
    case .Keys:
        _popup(v, .Keys)
    case .Close:
        _popup(v, .None)
    case .Memory_Lane:
        v.memory_on = !v.memory_on
        _clamp_scroll(v)
    }
}

@(private = "file")
_popup :: proc(v: ^Perf_View, popup: Tool_Popup) {
    tools_toggle(&v.tools, popup)
    v.drag = {}
    if v.popup != nil {
        v.popup->style()->set_display(.None if v.tools.popup == .None else .Flex)
    }
}

PERF_KEYS_RECORDING := [?]Key_Row{
    {"Record or stop", {"Space", ""}},
    {"Show whole recording", {"Home", ""}},
    {"Follow live", {"End", ""}},
}

PERF_KEYS_VIEW := [?]Key_Row{
    {"Zoom", {"Wheel", ""}},
    {"Pan", {"Shift", "Wheel"}},
    {"Select a range", {"Drag", ""}},
}

PERF_KEYS_SELECTION := [?]Key_Row{
    {"Previous or next frame", {"left", "right"}},
    {"Fit the selection", {"F", ""}},
    {"Zoom to a call", {"Double-click", ""}},
}

PERF_KEYS_GENERAL := [?]Key_Row{
    {"Step back, then clear selection", {"Esc", ""}},
    {"Show this sheet", {"?", ""}},
}

@(private = "file")
_popup_paint :: proc(v: ^Perf_View, r: common.Rect) {
    switch v.tools.popup {
    case .None:
    case .Settings:
        settings := [?]Setting{
            {"Recording", "Stop at 2 GB", "Recording stops when the capture is full.", .Limit, v.info.limited},
            {"Timeline", "Show the memory lane", "Draws heap and process private above the calls.", .Memory_Lane, v.memory_on},
        }
        settings_paint(&v.tools, r, settings[:], inspector_cost_ms(v.count))
    case .Keys:
        left := [?]Key_Group{{"Recording", PERF_KEYS_RECORDING[:]}, {"Frames and timeline", PERF_KEYS_VIEW[:]}}
        right := [?]Key_Group{{"Selection", PERF_KEYS_SELECTION[:]}, {"General", PERF_KEYS_GENERAL[:]}}
        keys_paint(&v.tools, r, {left[:], right[:]})
    }
}

@(private = "file")
_popup_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    events.stop_propagation(s)
    events.prevent_default(s)
    h, ok := tool_at(p.perf.tools.popup_hits[:], e.x, e.y)
    if !ok || e.button != 0 {
        _popup(&p.perf, .None)
        return
    }
    _run_tool(&p.perf, h.tool)
}

@(private = "file")
_strip_head :: proc(v: ^Perf_View, p: painter.Painter, r: common.Rect) {
    b := &v.body_text
    clear(&v.strip_hits)
    cy := r.y + STRIP_HEAD_H * 0.5
    ty := _text_y(b, cy)
    text_strong(b, r.x + 12, ty, "Frames", TEXT, v.scale)
    left := r.x + 12 + text_width(b, "Frames") + 10
    for part in Part {
        left += _legend_part(v, p, b, left, cy, part)
    }
    left += 10

    right := r.x + r.w - 12
    if zone, ok := _hi_zone(v); ok {
        caption := fmt.tprintf("%s per frame", _zone_name(zone))
        x := right - text_width(b, caption) - 13 - (16 if v.has_zone else 0)
        if x < left {
            text_flush(b, p)
            return
        }
        painter.rect(p, {x, cy - 4, 8, 8}, ZONE_COLOR[zone], 2)
        text_draw(b, x + 13, ty, caption, TEXT, v.scale)
        if v.has_zone {
            rect := common.Rect{right - 13, cy - 9, 16, 18}
            text_draw(b, right - 10, ty, "x", TEXT if _hover(v, rect) else TEXT_DIM, v.scale)
            _hit_add(&v.strip_hits, rect, .Unzone)
        }
    } else {
        hint := "Drag to select frames"
        if left + text_width(b, hint) <= right {
            text_draw(b, right - text_width(b, hint), ty, hint, TEXT_FAINT, v.scale)
        }
    }
    text_flush(b, p)
}

@(private = "file")
_strip_paint :: proc(v: ^Perf_View, r: common.Rect) {
    p := painter.get()
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)
    _strip_head(v, p, r)
    painter.rect(p, {r.x, r.y + r.h - 1, r.w, 1}, LINE)
    b := &v.small_text
    plot := _strip_plot(v)
    base := plot.y + plot.h
    if v.count == 0 {
        painter.rect(p, {plot.x, base, plot.w, 1}, LINE)
        caption := "Waiting for frames" if v.info.capturing else "Press Record (Space) to capture frames"
        text_draw(&v.body_text, r.x + (r.w - text_width(&v.body_text, caption)) * 0.5, plot.y + plot.h * 0.5 - 6, caption, TEXT_FAINT, v.scale)
        text_flush(&v.body_text, p)
        return
    }

    visible := _strip_visible(v)
    i0 := max(0, int(math.floor(v.strip_start)))
    i1 := min(v.count, int(math.ceil(v.strip_start + visible)))
    columns := make([dynamic]int, 0, max(i1 - i0, 0), context.temp_allocator)
    most := 0.0
    wide := v.bar_w >= 1.5
    if wide {
        for i in i0 ..< i1 {
            append(&columns, i)
            most = max(most, _visible_work(v, _frame_of(i)))
        }
    } else {
        column, best, best_w := -1, -1, -1.0
        for i in i0 ..< i1 {
            w := _visible_work(v, _frame_of(i))
            cx := int(math.floor(f64(i) - v.strip_start) * f64(v.bar_w))
            if cx != column {
                if best >= 0 {
                    append(&columns, best)
                }
                column, best, best_w = cx, i, w
            } else if w > best_w {
                best, best_w = i, w
            }
            most = max(most, w)
        }
        if best >= 0 {
            append(&columns, best)
        }
    }
    ceiling := BUDGET_NS
    for step in STRIP_CEILINGS {
        ceiling = step
        if most <= step {
            break
        }
    }
    y_of :: proc(base, h: f32, ns, ceiling: f64) -> f32 {
        return base - f32(min(ns, ceiling) / ceiling) * h
    }
    painter.rect(p, plot, SURFACE_WELL)
    for share in ([3]f64{0, 0.5, 1}) {
        y := math.round(y_of(base, plot.h, ceiling * share, ceiling))
        painter.rect(p, {plot.x, y, plot.w, 1}, C_AXIS)
        caption := "0" if share == 0 else _ceiling_text(ceiling * share)
        text_draw(b, plot.x - 8 - text_width(b, caption), _text_y(b, y), caption, TEXT_FAINT, v.scale)
    }

    va, vb := v.view.start, v.view.start + v.view.span
    j0 := max(0, _lower_start(v, va) - 1)
    if j0 < v.count && _frame_end(v, j0) < va {
        j0 += 1
    }
    j1 := _lower_start(v, vb) - 1
    bx0, bx1: f32
    if j0 <= j1 {
        bx0, bx1 = _strip_x(v, j0), _strip_x(v, j1 + 1)
    } else {
        bx0, bx1 = _strip_x(v, j0) - 1, _strip_x(v, j0) + 1
    }
    if bx1 - bx0 < 2 {
        m := (bx0 + bx1) * 0.5
        bx0, bx1 = m - 1, m + 1
    }
    cx0, cx1 := max(plot.x, bx0), min(plot.x + plot.w, bx1)
    if cx1 > cx0 {
        painter.rect(p, {cx0, plot.y - 4, cx1 - cx0, plot.h + 4}, Color{255, 255, 255, 5})
    }

    hz, has_hz := _hi_zone(v)
    bw := v.bar_w if wide else 1
    gap := f32(1) if v.bar_w >= 4 else 0
    painter.push_clip(p, {plot.x, plot.y - 4, plot.w, plot.h + 4}, .Scissor)
    for i in columns {
        x := _strip_x(v, i) if wide else plot.x + math.floor(f32(f64(i) - v.strip_start) * v.bar_w)
        f := _frame_of(i)
        y := base
        for part in Part {
            if !v.part_on[part] {
                continue
            }
            h := f32(part_ns(f, part) / ceiling) * plot.h
            if h <= 0 {
                continue
            }
            color := ZONE_COLOR[PART_ZONE[part]]
            if has_hz {
                color = _mix(color, SURFACE_WELL, 0.72)
            }
            painter.rect(p, {x, y - h, bw - gap, h}, color)
            y -= h
        }
        if has_hz {
            h := f32(min(f64(f.zones[hz].ns), ceiling) / ceiling) * plot.h
            if h > 0 {
                painter.rect(p, {x, base - h, bw - gap, h}, ZONE_COLOR[hz])
            }
        } else if work_ns(f) > BUDGET_NS {
            painter.rect(p, {x, y_of(base, plot.h, _visible_work(v, f), ceiling) - 2, bw - gap, 2}, C_OVER)
        }
    }

    budget_y := math.round(y_of(base, plot.h, BUDGET_NS, ceiling))
    for x := plot.x; x < plot.x + plot.w; x += 7 {
        painter.rect(p, {x, budget_y, 4, 1}, Color{242, 139, 130, 140})
    }
    if v.drag.kind == .Strip_Select && v.drag.moved {
        a, z := min(v.drag.f0, v.drag.f1), max(v.drag.f0, v.drag.f1)
        painter.rect(p, {_strip_x(v, a), plot.y, f32(z - a + 1) * v.bar_w, plot.h}, Color{138, 180, 248, 24})
    }
    if v.sel_frame >= 0 {
        x := math.round(_strip_x(v, v.sel_frame))
        painter.border(p, {x - 1, plot.y, max(v.bar_w, 2) + 2, plot.h}, TEXT, 1.5)
    }
    if v.strip_hover >= 0 {
        painter.rect(p, {_strip_x(v, v.strip_hover), plot.y, max(v.bar_w, 1), plot.h}, Color{255, 255, 255, 8})
    }
    budget := "16.6 ms budget"
    budget_w := text_width(b, budget)
    budget_cy := budget_y - 8 if budget_y - plot.y > 12 else budget_y + 9
    painter.rect(p, {plot.x + plot.w - budget_w - 6, budget_cy - 7, budget_w + 6, 14}, C_TAG_BG, RADIUS_SM)
    text_draw(b, plot.x + plot.w - budget_w - 2, _text_y(b, budget_cy), budget, C_OVER, v.scale)
    text_flush(b, p)
    painter.pop_clip(p)
    if cx1 > cx0 {
        painter.rect(p, {cx0, base, cx1 - cx0, 2}, ACCENT)
    }

    step := max(1, int(_nice_step(f64(80 / v.bar_w))))
    for k := (i0 + step - 1) / step * step; k < i1; k += step {
        x := _strip_x(v, k) + bw * 0.5
        if x > plot.x + plot.w - 10 {
            continue
        }
        caption := _fmt_n(k)
        text_draw(b, x - text_width(b, caption) * 0.5, base + 7, caption, TEXT_FAINT, v.scale)
    }
    text_flush(b, p)
}

@(private = "file")
_ceiling_text :: proc(ns: f64) -> string {
    if ns >= 1e9 {
        return fmt.tprintf("%g s", ns / 1e9)
    }
    if abs(ns - BUDGET_NS) < 1 {
        return "16.6 ms"
    }
    tenths := math.round(ns / 1e5)
    if math.mod(tenths, 10) == 0 {
        return fmt.tprintf("%.0f ms", tenths / 10)
    }
    return fmt.tprintf("%.1f ms", tenths / 10)
}

@(private = "file")
_strip_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    events.stop_propagation(s)
    events.prevent_default(s)
    if e.y < v.strip.rect.y + STRIP_HEAD_H {
        h, ok := _hit_find(v.strip_hits[:], e.x, e.y)
        if !ok || e.button != 0 {
            return
        }
        #partial switch h.kind {
        case .Part:
            part := Part(h.value)
            v.part_on[part] = !v.part_on[part]
            if v.part_on == {} {
                v.part_on[part] = true
            }
        case .Unzone:
            v.has_zone = false
            _changed(v)
        }
        return
    }
    if v.count == 0 {
        return
    }
    input.set_capture(&p.win.input, cast(^node.BaseNode)v.strip)
    f := clamp(_strip_index(v, e.x), 0, v.count - 1)
    if e.button == 0 {
        v.drag = {kind = .Strip_Select, x0 = e.x, y0 = e.y, f0 = f, f1 = f}
    } else {
        v.drag = {kind = .Strip_Pan, x0 = e.x, y0 = e.y, strip0 = v.strip_start}
    }
}

@(private = "file")
_strip_move :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    d := &v.drag
    #partial switch d.kind {
    case .Strip_Pan:
        if abs(e.x - d.x0) > 2 {
            d.moved = true
            _detach(v)
        }
        v.strip_start = d.strip0 - f64((e.x - d.x0) / v.bar_w)
        _clamp_strip(v)
    case .Strip_Select:
        if abs(e.x - d.x0) > DRAG_SLOP {
            d.moved = true
        }
        d.f1 = clamp(_strip_index(v, e.x), 0, v.count - 1)
    }
}

@(private = "file")
_strip_up :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    d := v.drag
    if d.kind != .Strip_Select && d.kind != .Strip_Pan {
        return
    }
    v.drag = {}
    if d.kind != .Strip_Select {
        return
    }
    if !d.moved {
        _select_frame(v, d.f0, .Push)
        return
    }
    a, z := min(d.f0, d.f1), max(d.f0, d.f1)
    _detach(v)
    v.sel_frame = -1
    v.has_call = false
    v.range_a = _pos(v, a)
    v.range_b = _frame_end(v, z)
    v.has_range = true
    span := v.range_b - v.range_a
    _push_view(v, v.range_a - span * 0.02, span * 1.04)
    _changed(v)
}

@(private = "file")
_strip_wheel :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Wheel_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    events.stop_propagation(s)
    events.prevent_default(s)
    if v.count == 0 {
        return
    }
    if .Shift in input.modifiers() || abs(e.delta_x) > abs(e.delta_y) {
        _detach(v)
        delta := e.delta_x if e.delta_x != 0 else e.delta_y
        v.strip_start -= f64(delta / v.bar_w)
        _clamp_strip(v)
        return
    }
    plot := _strip_plot(v)
    anchor := v.strip_start + f64((e.x - plot.x) / v.bar_w)
    v.bar_w *= f32(math.exp(f64(e.delta_y) * WHEEL_ZOOM))
    _clamp_strip(v)
    v.strip_start = anchor - f64((e.x - plot.x) / v.bar_w)
    _clamp_strip(v)
    if v.follow && f64(v.count) > v.strip_start + _strip_visible(v) + 0.5 {
        _detach(v)
    }
}

@(private)
_hit_timeline :: proc(v: ^Perf_View, x, y: f32) -> Timeline_Hit {
    c := _canvas(v)
    if v.count == 0 || !common.rect_intersect(c, x, y) {
        return {}
    }
    t := _t_of(v, c, x)
    tol := 2 * v.view.span / f64(max(c.w, 1))
    if y < c.y + RULER_H {
        return {kind = .Ruler, t = t}
    }
    if y < c.y + RULER_H + FRAME_LANE_H {
        i := _frame_at_time(v, t, tol)
        return {kind = .Frame if i >= 0 else .Empty, frame = i, t = t}
    }
    if v.memory_on && y < _memory_top(v) + MEM_LANE_H + 3 {
        return {kind = .Memory, frame = clamp(_lower_start(v, t) - 1, 0, v.count - 1), t = t}
    }
    d := int(math.floor((y - _lanes_top(v) + v.scroll_y) / LANE_H))
    i := _frame_at_time(v, t, tol)
    if i < 0 || d < 0 {
        return {kind = .Empty, frame = i, t = t}
    }
    pos := _pos(v, i)
    best, best_dist := -1, f64(1e18)
    for e, k in _events(i) {
        if int(e.depth) != d {
            continue
        }
        a := pos + f64(e.start)
        z := a + f64(e.dur)
        if t >= a - tol && t <= z + tol {
            dist := a - t if t < a else (t - z if t > z else 0)
            if dist < best_dist {
                best, best_dist = k, dist
            }
        }
    }
    if best >= 0 {
        return {kind = .Call, frame = i, event = best, t = t}
    }
    return {kind = .Empty, frame = i, t = t}
}

@(private = "file")
_timeline_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    events.stop_propagation(s)
    events.prevent_default(s)
    if e.y < v.timeline.rect.y + CRUMB_H {
        h, ok := _hit_find(v.crumb_hits[:], e.x, e.y)
        if !ok || e.button != 0 {
            return
        }
        #partial switch h.kind {
        case .Crumb_Frame:
            if v.sel_frame >= 0 {
                v.has_call = false
                to := _frame_fit(v, v.sel_frame)
                _push_view(v, to.start, to.span)
                _changed(v)
            }
        case .Crumb_Call:
            c := Call{v.sel_frame, h.value}
            _select_call(v, c)
            _zoom_to_call(v, c)
        }
        return
    }
    if v.count == 0 {
        return
    }
    input.set_capture(&p.win.input, cast(^node.BaseNode)v.timeline)
    if e.button == 0 {
        v.drag = {kind = .Range, x0 = e.x, y0 = e.y, t0 = _t_of(v, _canvas(v), e.x)}
    } else {
        v.drag = {kind = .Pan, x0 = e.x, y0 = e.y, view0 = v.view, scroll0 = v.scroll_y}
    }
}

@(private = "file")
_timeline_move :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    d := &v.drag
    c := _canvas(v)
    #partial switch d.kind {
    case .Pan:
        if abs(e.x - d.x0) + abs(e.y - d.y0) > 2 {
            d.moved = true
            _detach(v)
        }
        _set_view(v, d.view0.start - f64((e.x - d.x0) / c.w) * v.view.span, v.view.span)
        v.scroll_y = d.scroll0 - (e.y - d.y0)
        _clamp_scroll(v)
    case .Range:
        if abs(e.x - d.x0) > DRAG_SLOP {
            d.moved = true
        }
        t := _t_of(v, c, e.x)
        v.range_a, v.range_b = min(d.t0, t), max(d.t0, t)
    }
}

@(private = "file")
_timeline_up :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    d := v.drag
    if d.kind != .Range && d.kind != .Pan {
        return
    }
    v.drag = {}
    if d.kind == .Pan {
        return
    }
    if d.moved {
        _detach(v)
        v.has_range = true
        _changed(v)
        return
    }
    double := _double(v, e.x)
    h := _hit_timeline(v, e.x, e.y)
    in_range := v.has_range && h.t >= v.range_a && h.t <= v.range_b
    #partial switch h.kind {
    case .Call:
        _select_call(v, {h.frame, h.event})
        if double {
            _zoom_to_call(v, {h.frame, h.event})
        }
    case .Frame, .Memory:
        _select_frame(v, h.frame, .Push if double else .None)
    case .Empty:
        if double {
            if in_range {
                _push_view(v, v.range_a, v.range_b - v.range_a)
                v.has_range = false
                _changed(v)
            } else if i := _frame_at_time(v, h.t, v.view.span); i >= 0 {
                _select_frame(v, i, .Push)
            }
        } else if !in_range {
            v.has_range = false
            v.has_call = false
            _changed(v)
        }
    }
}

@(private = "file")
_timeline_wheel :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Wheel_Data)s.data
    if p == nil || e == nil {
        return
    }
    v := &p.perf
    events.stop_propagation(s)
    events.prevent_default(s)
    c := _canvas(v)
    if v.count == 0 || c.w <= 0 {
        return
    }
    if .Shift in input.modifiers() || abs(e.delta_x) > abs(e.delta_y) {
        _detach(v)
        delta := e.delta_x if e.delta_x != 0 else e.delta_y
        _set_view(v, v.view.start - f64(delta / c.w) * v.view.span, v.view.span)
        return
    }
    span := clamp(v.view.span * math.exp(-f64(e.delta_y) * WHEEL_ZOOM), MIN_SPAN_NS, _max_span(v))
    if span == v.view.span {
        return
    }
    anchor := _t_of(v, c, e.x)
    _set_view(v, anchor - f64((e.x - c.x) / c.w) * span, span)
    if v.follow {
        frac := (_frame_end(v, v.count - 1) - v.view.start) / v.view.span
        if frac < 0 || frac > 1 {
            _detach(v)
        } else {
            v.follow_frac = frac
        }
    }
}

@(private = "file")
_mix :: proc(c, to: Color, t: f32) -> Color {
    return {
        u8(f32(c.r) * (1 - t) + f32(to.r) * t),
        u8(f32(c.g) * (1 - t) + f32(to.g) * t),
        u8(f32(c.b) * (1 - t) + f32(to.b) * t),
        255,
    }
}

@(private = "file")
_ink_on :: proc(c: Color) -> Color {
    light := f32(c.r) * 0.3 + f32(c.g) * 0.59 + f32(c.b) * 0.11
    return ON_BAND if light > 110 else TEXT
}

@(private = "file")
_timeline_paint :: proc(v: ^Perf_View, r: common.Rect) {
    p := painter.get()
    painter.push_clip(p, r, .Scissor)
    defer painter.pop_clip(p)
    _paint_crumbs(v, p, r)
    painter.rect(p, {r.x, r.y + CRUMB_H - 1, r.w, 1}, LINE)

    c := _canvas(v)
    if v.count == 0 {
        return
    }
    painter.push_clip(p, c, .Scissor)
    defer painter.pop_clip(p)
    b := &v.flame_text
    right := c.x + c.w
    bottom := c.y + c.h

    painter.rect(p, {c.x, c.y, c.w, RULER_H}, PANEL)
    origin := _pos(v, v.sel_frame) if v.sel_frame >= 0 else _pos(v, 0)
    step := _nice_step(v.view.span * f64(TICK_SPACING / c.w))
    tick := math.ceil((v.view.start - origin) / step) * step
    for ; origin + tick <= v.view.start + v.view.span; tick += step {
        x := math.round(_x_of(v, c, origin + tick))
        painter.rect(p, {x, c.y + RULER_H, 1, c.h - RULER_H}, LINE)
        text_draw(b, x + 4, c.y + 5, _time_text(tick, step), TEXT_FAINT, v.scale)
        for m in 1 ..< MINOR_TICKS {
            mx := x + f32(f64(m) * step / MINOR_TICKS / v.view.span * f64(c.w))
            painter.rect(p, {mx, c.y + RULER_H - 4, 1, 4}, C_OTHER)
        }
    }
    text_flush(b, p)

    lane_y := c.y + RULER_H
    top := _lanes_top(v)
    view_end := v.view.start + v.view.span
    hz, has_hz := v.zone_only, v.has_zone
    last_px: [telemetry.MAX_DEPTH + 1]f32
    for &px in last_px {
        px = -1e9
    }
    last_frame_px := f32(-1e9)
    for i := max(0, _lower_start(v, v.view.start) - 1); i < v.count; i += 1 {
        pos := _pos(v, i)
        if pos >= view_end {
            break
        }
        f := _frame_of(i)
        fx0 := _x_of(v, c, pos)
        fx1 := _x_of(v, c, pos + f64(f.total))
        if fx1 < c.x {
            continue
        }
        fw := max(1, fx1 - fx0)
        same_px := fx1 - fx0 < 1 && math.floor(fx0) == math.floor(last_frame_px)
        fill := Color{53, 54, 58, 255} if i % 2 == 0 else LINE
        if work_ns(f) > BUDGET_NS {
            fill = C_REC
        }
        if i == v.sel_frame {
            fill = BTN_ON
        }
        if !same_px {
            painter.rect(p, {fx0, lane_y + 1, fw - (1 if fw > 3 else 0), FRAME_LANE_H - 2}, fill, RADIUS_SM if fw > 8 else 0)
        }
        if fw > 14 {
            vx := max(fx0, c.x) + 5
            room := min(fx1, right) - vx - 5
            name := fmt.tprintf("Frame %d", i)
            for caption in ([3]string{fmt.tprintf("%s  %s", name, _fmt_t(work_ns(f))), name, name[len("Frame "):]}) {
                if text_width(b, caption) <= room {
                    text_draw(b, vx, _text_y(b, lane_y + FRAME_LANE_H * 0.5), caption, TEXT, v.scale)
                    break
                }
            }
        }
        if same_px {
            continue
        }
        last_frame_px = fx0
        text_flush(b, p)

        painter.push_clip(p, {c.x, top, c.w, bottom - top}, .Scissor)
        for e in _events(i) {
            x0 := _x_of(v, c, pos + f64(e.start))
            x1 := x0 + f32(f64(e.dur) / v.view.span * f64(c.w))
            if x1 < c.x {
                continue
            }
            if x0 > right {
                break
            }
            d := int(e.depth)
            y := _lane_y(v, d)
            if y + LANE_H < top || y > bottom {
                continue
            }
            color := ZONE_COLOR[e.zone]
            dim := has_hz && e.zone != hz
            if dim {
                color = _mix(color, BG, 0.75)
            }
            if x1 - x0 < 1 {
                if x0 < last_px[d] {
                    continue
                }
                painter.rect(p, {math.floor(x0), y, 1, LANE_H - 2}, color)
                last_px[d] = math.floor(x0) + 1
                continue
            }
            a := max(x0, c.x - 2)
            w := min(x1, right + 2) - a
            painter.rect(p, {a, y, w - (1 if w > 3 else 0), LANE_H - 2}, color, 2 if w > 8 else 0)
            last_px[d] = x1
            if w > 20 {
                tx := max(a, c.x) + 5
                room := min(x1, right) - tx - 5
                name := _event_bar_label(v, e)
                for caption in ([3]string{fmt.tprintf("%s  %s", name, _fmt_t(f64(e.dur))), name, _zone_label(v, e.zone, e.owner)}) {
                    if text_width(b, caption) <= room {
                        text_draw(b, tx, _text_y(b, y + (LANE_H - 2) * 0.5), caption, TEXT_FAINT if dim else _ink_on(color), v.scale)
                        break
                    }
                }
            }
        }
        text_flush(b, p)
        painter.pop_clip(p)
    }
    text_flush(b, p)
    if v.memory_on {
        _memory_lane(v, p, c)
    }

    painter.push_clip(p, {c.x, top, c.w, bottom - top}, .Scissor)
    outline :: proc(v: ^Perf_View, p: painter.Painter, c: common.Rect, call: Call, color: Color, width: f32) {
        e, ok := _call_event(v, call)
        if !ok {
            return
        }
        x0 := _x_of(v, c, _pos(v, call.frame) + f64(e.start))
        w := max(2, f32(f64(e.dur) / v.view.span * f64(c.w)))
        painter.border(p, {x0, _lane_y(v, int(e.depth)), w, LANE_H - 2}, color, width)
    }
    hover := v.tl_hover
    if hover.kind == .Call && !(v.has_call && v.call == Call{hover.frame, hover.event}) {
        outline(v, p, c, {hover.frame, hover.event}, Color{255, 255, 255, 150}, 1)
    }
    if v.has_call {
        outline(v, p, c, v.call, TEXT, 2)
    }
    painter.pop_clip(p)

    if v.has_range || (v.drag.kind == .Range && v.drag.moved) {
        a := _x_of(v, c, v.range_a)
        z := _x_of(v, c, v.range_b)
        ry := c.y + RULER_H
        painter.rect(p, {a, ry, max(z - a, 1), bottom - ry}, C_RANGE)
        painter.rect(p, {a, ry, 1, bottom - ry}, BTN_ON)
        painter.rect(p, {z - 1, ry, 1, bottom - ry}, BTN_ON)
        caption := _fmt_t(v.range_b - v.range_a)
        w := text_width(&v.body_text, caption) + 12
        mx := (a + z - w) * 0.5
        painter.rect(p, {mx, ry + 2, w, 16}, BTN_ON)
        text_draw(&v.body_text, mx + 6, ry + 3, caption, TEXT, v.scale)
        text_flush(&v.body_text, p)
    }
}

@(private)
_series :: proc(f: ^telemetry.Frame, series: Memory_Series) -> f64 {
    switch series {
    case .Heap:
        return f64(f.memory.live_bytes)
    case .Private:
        return f64(f.memory.private_bytes)
    }
    return 0
}

@(private = "file")
_memory_lane :: proc(v: ^Perf_View, p: painter.Painter, c: common.Rect) {
    y0 := _memory_top(v)
    h := MEM_LANE_H
    painter.rect(p, {c.x, y0, c.w, h}, SURFACE_WELL)
    a := max(0, _lower_start(v, v.view.start) - 1)
    z := min(v.count - 1, max(0, _lower_start(v, v.view.start + v.view.span) - 1))
    if z < a {
        return
    }
    stride := max(1, (z - a) / int(max(c.w * 2, 1)))
    painter.push_clip(p, {c.x, y0, c.w, h}, .Scissor)
    defer painter.pop_clip(p)
    for series in Memory_Series {
        color := C_HEAP if series == .Heap else C_PRIVATE
        lo, hi := f64(1e300), f64(-1e300)
        for i := a; i <= z; i += stride {
            value := _series(_frame_of(i), series)
            lo, hi = min(lo, value), max(hi, value)
        }
        pad := max((hi - lo) * 0.15, hi * 0.002, 1)
        lo -= pad
        hi += pad
        prev_y := f32(-1)
        for i := a; i <= z; i += stride {
            x := _x_of(v, c, _pos(v, i))
            next := i + stride
            until := _pos(v, next) if next < v.count else _frame_end(v, i)
            x2 := max(x, _x_of(v, c, until))
            y := y0 + h - 4 - f32((_series(_frame_of(i), series) - lo) / (hi - lo)) * (h - 8)
            if prev_y >= 0 && prev_y != y {
                painter.line(p, {x, prev_y}, {x, y}, color, 1.25)
            }
            painter.line(p, {max(x, c.x - 2), y}, {x2, y}, color, 1.25)
            prev_y = y
        }
    }
}

@(private = "file")
_memory_legend :: proc(v: ^Perf_View, p: painter.Painter, right, cy, left: f32) -> f32 {
    if !v.memory_on || v.count == 0 {
        return right
    }
    b := &v.body_text
    i := clamp(_lower_start(v, v.view.start + v.view.span) - 1, 0, v.count - 1)
    if v.tl_hover.kind == .Memory {
        i = v.tl_hover.frame
    } else if v.sel_frame >= 0 {
        i = v.sel_frame
    }
    m := _frame_of(i).memory
    parts := [2]string{fmt.tprintf("Heap %s", _bytes(m.live_bytes)), fmt.tprintf("Private %s", _bytes(i64(m.private_bytes)))}
    colors := [2]Color{C_HEAP, C_PRIVATE}
    x := right
    if right - text_width(b, parts[0]) - text_width(b, parts[1]) - 50 < left {
        return right
    }
    #reverse for part, k in parts {
        x -= text_width(b, part)
        text_draw(b, x, _text_y(b, cy), part, TEXT_DIM, v.scale)
        x -= 13
        painter.rect(p, {x, cy - 4, 8, 8}, colors[k], 2)
        x -= 12
    }
    return x
}

@(private = "file")
_chip :: proc(v: ^Perf_View, p: painter.Painter, x: ^f32, cy: f32, caption: string, on: bool, kind: Hit_Kind, value: int) {
    b := &v.body_text
    w := text_width(b, caption) + 16
    rect := common.Rect{x^, cy - 10, w, 20}
    hot := _hover(v, rect)
    if on {
        painter.rect(p, rect, ROW_SELECT, RADIUS_MD)
    } else if hot {
        painter.rect(p, rect, C_BTN_HOVER, RADIUS_MD)
    }
    text_draw(b, x^ + 8, _text_y(b, cy), caption, TEXT if on || hot else TEXT_DIM, v.scale)
    _hit_add(&v.crumb_hits, rect, kind, value)
    x^ += w + 2
}

@(private = "file")
_frames_shown :: proc(v: ^Perf_View) -> (from, to: int) {
    end := v.view.start + v.view.span
    from = max(0, _lower_start(v, v.view.start) - 1)
    if from < v.count - 1 && _frame_end(v, from) < v.view.start {
        from += 1
    }
    to = clamp(_lower_start(v, end) - 1, from, v.count - 1)
    return
}

@(private = "file")
_paint_crumbs :: proc(v: ^Perf_View, p: painter.Painter, r: common.Rect) {
    b := &v.body_text
    clear(&v.crumb_hits)
    cy := r.y + CRUMB_H * 0.5
    ty := _text_y(b, cy)

    path: [telemetry.MAX_DEPTH]int
    n := 0
    evs: []telemetry.Event
    used := r.x + 12 + text_width(b, "Timeline") + 9
    if v.sel_frame >= 0 {
        used += text_width(b, fmt.tprintf("Frame %s", _fmt_n(v.sel_frame))) + 18
        if v.has_call {
            evs = _events(v.call.frame)
            n = _ancestors(evs, v.call.event, path[:])
            for at in path[:n] {
                used += text_width(b, _zone_label(v, evs[at].zone, evs[at].owner)) + 28
            }
        }
    }
    back := "Esc to step back"
    right := _memory_legend(v, p, r.x + r.w - 12, cy, used + 16)
    if v.stack_len > 0 && right - text_width(b, back) - 22 > used {
        right -= text_width(b, back) + 6
        text_draw(b, right, ty, back, TEXT_FAINT, v.scale)
    }

    x := r.x + 12
    text_strong(b, x, ty, "Timeline", TEXT, v.scale)
    x += text_width(b, "Timeline") + 9
    if v.sel_frame < 0 {
        if v.count > 0 {
            from, to := _frames_shown(v)
            caption := fmt.tprintf("Frame %s", _fmt_n(from)) if from == to else fmt.tprintf("Frames %s to %s", _fmt_n(from), _fmt_n(to))
            span := _fmt_t(v.view.span)
            if x + text_width(b, caption) + 8 + text_width(b, span) < right {
                text_draw(b, x, ty, caption, TEXT_DIM, v.scale)
                text_draw(b, x + text_width(b, caption) + 8, ty, span, TEXT_FAINT, v.scale)
            }
        }
        text_flush(b, p)
        return
    }
    _chip(v, p, &x, cy, fmt.tprintf("Frame %s", _fmt_n(v.sel_frame)), !v.has_call, .Crumb_Frame, 0)
    if v.has_call {
        room := right - 16 - x
        first := 0
        for first < n - 1 {
            need := text_width(b, "...") + 12 if first > 0 else 0
            for d in first ..< n {
                ev := evs[path[d]]
                need += 10 + text_width(b, _zone_label(v, ev.zone, ev.owner)) + 18
            }
            if need <= room {
                break
            }
            first += 1
        }
        if first > 0 {
            _crumb_arrow(p, x, cy)
            text_draw(b, x + 12, ty, "...", TEXT_FAINT, v.scale)
            x += 12 + text_width(b, "...") + 6
        }
        for d in first ..< n {
            _crumb_arrow(p, x, cy)
            x += 10
            ev := evs[path[d]]
            _chip(v, p, &x, cy, _zone_label(v, ev.zone, ev.owner), d == n - 1, .Crumb_Call, path[d])
        }
    }
    text_flush(b, p)
}

@(private = "file")
_crumb_arrow :: proc(p: painter.Painter, x, cy: f32) {
    painter.line(p, {x + 3, cy - 3}, {x + 6, cy}, TEXT_FAINT, 1.1)
    painter.line(p, {x + 6, cy}, {x + 3, cy + 3}, TEXT_FAINT, 1.1)
}

@(private = "file")
_tips_paint :: proc(v: ^Perf_View, r: common.Rect) {
    if v.drag.kind != .None {
        return
    }
    tools_tip_paint(&v.tools, v.root.rect)
    lines := make([dynamic]string, 0, 8, context.temp_allocator)
    switch {
    case v.side_hover.kind == .Zone:
        zone := telemetry.Zone(v.side_hover.value)
        append(&lines, _zone_name(zone))
        append(&lines, fmt.tprintf("avg %s ms per frame", _ms_num(_avg(v, zone))))
        append(&lines, fmt.tprintf("peak %s ms in frame %d", _ms_num(v.stats.peak[zone]), v.stats.peak_at[zone]))
        append(&lines, "click: show per frame   double-click: open peak frame")
    case v.side_hover.kind == .Memory_Row && v.side_frame >= 0 && v.side_frame < v.count:
        f := _frame_of(v.side_frame)
        switch v.side_hover.value {
        case 0:
            peak := i64(0)
            for i in 0 ..= v.side_frame {
                peak = max(peak, _frame_of(i).memory.live_bytes)
            }
            append(&lines, "Banana heap")
            append(&lines, fmt.tprintf("peak %s", _bytes(peak)))
            append(&lines, fmt.tprintf("%d blocks, %d allocations in this frame", f.memory.live_blocks, f.memory.allocs))
        case 1:
            append(&lines, "Capture")
            append(&lines, "This recording, counted in the blocks reserved for it")
        case 2:
            append(&lines, "Driver and runtime")
            append(&lines, "Process private minus the Banana heap and the capture")
        case:
            append(&lines, "Process private")
            append(&lines, "What the OS charges the app")
        }
    case v.strip_hover >= 0 && v.strip_hover < v.count:
        _frame_tip(v, &lines, v.strip_hover)
    case v.tl_hover.kind == .Frame:
        _frame_tip(v, &lines, v.tl_hover.frame)
    case v.tl_hover.kind == .Memory:
        i := v.tl_hover.frame
        f := _frame_of(i)
        append(&lines, fmt.tprintf("Memory at frame %d", i))
        append(&lines, fmt.tprintf("Banana heap %s   %d blocks", _bytes(f.memory.live_bytes), f.memory.live_blocks))
        append(&lines, fmt.tprintf("%d allocs this frame", f.memory.allocs))
        append(&lines, fmt.tprintf("process private %s", _bytes(i64(f.memory.private_bytes))))
        append(&lines, "click: open frame")
    case v.tl_hover.kind == .Call:
        i := v.tl_hover.frame
        evs := _events(i)
        e := evs[v.tl_hover.event]
        f := _frame_of(i)
        append(&lines, _event_bar_label(v, e))
        if comp_id, cname := _owner_component(v, e.owner); comp_id != 0 {
            if src := _owner_source(v, comp_id); src != "" {
                append(&lines, fmt.tprintf("%s  (%s)", cname, src))
            }
        }
        append(&lines, fmt.tprintf("duration %s   self %s", _fmt_t(f64(e.dur)), _fmt_t(f64(_self_time(evs, v.tl_hover.event)))))
        append(&lines, fmt.tprintf("%.1f%% of frame %d work", f64(e.dur) / max(work_ns(f), 1) * 100, i))
        append(&lines, fmt.tprintf("starts %s into the frame", _fmt_t(f64(e.start))))
        if e.zone == .Poll && _self_time(evs, v.tl_hover.event) < e.dur {
            append(&lines, "work inside ran from a platform callback while polling")
        }
        append(&lines, "click: select   double-click: zoom to it")
    }
    if len(lines) > 0 {
        _tip(v, painter.get(), lines[:])
    }
}

@(private = "file")
_frame_tip :: proc(v: ^Perf_View, lines: ^[dynamic]string, i: int) {
    f := _frame_of(i)
    append(lines, fmt.tprintf("Frame %d", i))
    append(lines, fmt.tprintf("CPU work %s", _fmt_t(work_ns(f))))
    append(lines, fmt.tprintf("dispatch %s   layout %s   paint %s   gpu wait %s", _fmt_t(part_ns(f, .Dispatch)), _fmt_t(part_ns(f, .Layout)), _fmt_t(part_ns(f, .Paint)), _fmt_t(part_ns(f, .GPU_Wait))))
    append(lines, fmt.tprintf("span %s   idle before %s", _fmt_t(f64(f.total)), _fmt_t(f64(f.idle_before))))
    if _inside_poll(i) {
        append(lines, "rendered inside Poll")
    }
}

@(private = "file")
_tip :: proc(v: ^Perf_View, p: painter.Painter, lines: []string) {
    w := f32(0)
    for line in lines {
        w = max(w, text_width(&v.tip_text, line))
    }
    line_h := v.tip_text.size + 6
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
        text_draw(&v.tip_text, x + 10, y + 6 + f32(i) * line_h, line, TEXT if i == 0 else TEXT_DIM, v.scale)
    }
    text_flush(&v.tip_text, p)
}

@(private = "file")
_nice_step :: proc(raw: f64) -> f64 {
    if raw <= 0 {
        return 1
    }
    power := math.pow(10, math.floor(math.log10(raw)))
    for m in ([3]f64{1, 2, 5}) {
        if m * power >= raw {
            return m * power
        }
    }
    return 10 * power
}

@(private = "file")
_time_text :: proc(ns, step: f64) -> string {
    unit, name := f64(1e3), "us"
    if step >= 1e9 {
        unit, name = 1e9, "s"
    } else if step >= 1e6 {
        unit, name = 1e6, "ms"
    }
    switch max(0, -int(math.floor(math.log10(step / unit) + 1e-9))) {
    case 0:
        return fmt.tprintf("%.0f %s", ns / unit, name)
    case 1:
        return fmt.tprintf("%.1f %s", ns / unit, name)
    case 2:
        return fmt.tprintf("%.2f %s", ns / unit, name)
    }
    return fmt.tprintf("%.3f %s", ns / unit, name)
}

@(private)
_fmt_t :: proc(ns: f64) -> string {
    a := abs(ns)
    switch {
    case a < 1e3:
        return fmt.tprintf("%.0f ns", ns)
    case a < 1e4:
        return fmt.tprintf("%.2f us", ns / 1e3)
    case a < 1e6:
        return fmt.tprintf("%.1f us", ns / 1e3)
    case a < 1e9:
        return fmt.tprintf("%.2f ms", ns / 1e6)
    }
    return fmt.tprintf("%.2f s", ns / 1e9)
}

@(private)
_ms_num :: proc(ns: f64) -> string {
    ms := ns / 1e6
    return fmt.tprintf("%.0f", ms) if ms >= 100 else fmt.tprintf("%.2f", ms)
}

@(private)
_count_num :: proc(n: int) -> string {
    switch {
    case n >= 1_000_000:
        return fmt.tprintf("%.1fM", f64(n) / 1e6)
    case n >= 10_000:
        return fmt.tprintf("%dk", (n + 500) / 1000)
    }
    return fmt.tprintf("%d", n)
}

@(private)
_bytes :: proc(n: i64) -> string {
    v := f64(n)
    switch {
    case abs(v) >= 1 << 30:
        return fmt.tprintf("%.2f GB", v / (1 << 30))
    case abs(v) >= 1 << 20:
        return fmt.tprintf("%.1f MB", v / (1 << 20))
    case abs(v) >= 1 << 10:
        return fmt.tprintf("%.1f KB", v / (1 << 10))
    }
    return fmt.tprintf("%d B", n)
}

perf_side_title :: proc(v: ^Perf_View) -> string {
    return string(v.side_chars[v.side_title[0]:v.side_title[1]])
}

@(private)
_avg :: proc(v: ^Perf_View, zone: telemetry.Zone) -> f64 {
    return v.stats.sum[zone] / f64(max(v.count, 1))
}

perf_sync :: proc(p: ^Panel, dt: f32) {
    when !telemetry.ENABLED {
        return
    }
    v := &p.perf
    v.scale = p.win.scale if p.win.scale > 0 else 1
    mx, my := p.win.input.mouse_x, p.win.input.mouse_y
    v.mouse = {mx, my}
    tools_sync(&v.tools, v.mouse, v.scale, dt)

    bar_h := tools_bar_height(v.info)
    if v.bar.rect.h != bar_h {
        v.bar->style()->set_height(bar_h)
    }
    side_w := clamp(v.root.rect.w * 0.28, SIDE_MIN_W, SIDE_MAX_W)
    if abs(side_w - v.side_w) >= 1 {
        v.side_w = side_w
        v.side->style()->set_width(side_w)
    }
    _clamp_strip(v)
    if v.follow {
        _apply_follow(v)
    }

    v.strip_hover = -1
    v.tl_hover = {}
    v.side_hover = {}
    if v.drag.kind == .None && v.tools.popup == .None {
        if common.rect_intersect(_strip_plot(v), mx, my) {
            i := _strip_index(v, mx)
            if i >= 0 && i < v.count {
                v.strip_hover = i
            }
        }
        v.tl_hover = _hit_timeline(v, mx, my)
        body := v.side_body.rect
        if common.rect_intersect(v.side.rect, mx, my) {
            if h, ok := _hit_find(v.side_hits[:], mx, my, body.x, body.y); ok {
                v.side_hover = h
            }
        }
    }

    v.side_timer -= dt
    over_side := common.rect_intersect(v.side.rect, mx, my)
    if v.side_dirty && v.side_timer <= 0 && (!over_side || v.side_mode != .Summary) {
        _side_build(v)
        v.side_dirty = false
        v.side_timer = SIDE_REFRESH
    }
}

@(private = "file")
_side_batch :: proc(v: ^Perf_View, font: Side_Font) -> ^Text_Batch {
    switch font {
    case .Title:
        return &v.title_text
    case .Small:
        return &v.small_text
    case .Body:
    }
    return &v.body_text
}

@(private = "file")
_side_line_h :: proc(font: Side_Font) -> f32 {
    switch font {
    case .Title:
        return 18
    case .Small:
        return 13
    case .Body:
    }
    return 15
}

Side_Builder :: struct {
    v:     ^Perf_View,
    y:     f32,
    left:  f32,
    right: f32,
}

@(private = "file")
_sb_text :: proc(sb: ^Side_Builder, x, y: f32, s: string, color: Color, font := Side_Font.Body) -> f32 {
    v := sb.v
    at := len(v.side_chars)
    append(&v.side_chars, s)
    w := text_width(_side_batch(v, font), s)
    append(&v.side_items, Side_Item{kind = .Text, font = font, rect = {x, y, w, _side_line_h(font)}, color = color, text = {at, len(v.side_chars)}})
    return w
}

@(private = "file")
_sb_right :: proc(sb: ^Side_Builder, right, y: f32, s: string, color: Color, font := Side_Font.Body) -> f32 {
    w := text_width(_side_batch(sb.v, font), s)
    _sb_text(sb, right - w, y, s, color, font)
    return w
}

@(private = "file")
_sb_rect :: proc(sb: ^Side_Builder, r: common.Rect, color: Color) {
    append(&sb.v.side_items, Side_Item{kind = .Rect, rect = r, color = color})
}

@(private = "file")
_sb_hit :: proc(sb: ^Side_Builder, r: common.Rect, kind: Hit_Kind, value := 0, peak := 0, key: u64 = 0, row := false) {
    append(&sb.v.side_hits, Hit{rect = r, kind = kind, value = value, peak = peak, key = key, row = row})
}

@(private = "file")
_sb_link :: proc(sb: ^Side_Builder, x, y: f32, s: string, frame: int) -> f32 {
    w := _sb_text(sb, x, y, s, ACCENT)
    append(&sb.v.side_items, Side_Item{kind = .Dots, rect = {x, y + 14, w, 1}, color = ACCENT})
    _sb_hit(sb, {x, y - 2, w, 18}, .Frame, frame)
    return w
}

@(private = "file")
_sb_header :: proc(sb: ^Side_Builder, title, meta: string, frame := -1, rest := "") {
    sb.v.side_title = {len(sb.v.side_chars), len(sb.v.side_chars) + len(title)}
    _sb_text(sb, sb.left, sb.y, title, TEXT, .Title)
    sb.y += 22
    x := sb.left
    if frame >= 0 {
        x += _sb_link(sb, x, sb.y, meta, frame)
        _sb_text(sb, x, sb.y, rest, TEXT_DIM)
    } else {
        _sb_text(sb, x, sb.y, text_fit(&sb.v.body_text, meta, sb.right - sb.left), TEXT_DIM)
    }
    sb.y += 30
}

Fact :: struct {
    key:   string,
    value: string,
    frame: int,
    note:  string,
}

@(private = "file")
_sb_counters :: proc(sb: ^Side_Builder, f: ^telemetry.Frame) {
    facts := make([dynamic]Fact, context.temp_allocator)
    for c in telemetry.Counter {
        if f.counters[c] == 0 {
            continue
        }
        name, _ := strings.replace_all(fmt.tprint(c), "_", " ", context.temp_allocator)
        append(&facts, Fact{name, fmt.tprintf("%d", f.counters[c]), -1, ""})
    }
    if len(facts) == 0 {
        return
    }
    _sb_section(sb, "Counters", "")
    _sb_facts(sb, facts[:])
}

@(private = "file")
_sb_facts :: proc(sb: ^Side_Builder, facts: []Fact) {
    for fact in facts {
        _sb_text(sb, sb.left, sb.y, fact.key, TEXT_DIM)
        if fact.frame >= 0 {
            link_w := text_width(&sb.v.body_text, fact.value)
            note_w := text_width(&sb.v.body_text, fact.note) + 8 if fact.note != "" else 0
            _sb_link(sb, sb.right - link_w - note_w, sb.y, fact.value, fact.frame)
            if fact.note != "" {
                _sb_right(sb, sb.right, sb.y, fact.note, TEXT)
            }
        } else {
            _sb_right(sb, sb.right, sb.y, fact.value, TEXT)
        }
        sb.y += 20
    }
}

@(private = "file")
_sb_section :: proc(sb: ^Side_Builder, title, column: string, second := "") {
    sb.y += 18
    _sb_text(sb, sb.left, sb.y, title, TEXT)
    _sb_text(sb, sb.left + 0.45, sb.y, title, TEXT)
    right := sb.right
    if second != "" {
        _sb_right(sb, right, sb.y + 1, second, TEXT_FAINT, .Small)
        right -= 48
    }
    if column != "" {
        _sb_right(sb, right, sb.y + 1, column, TEXT_FAINT, .Small)
    }
    sb.y += 22
}

@(private)
_build_tree :: proc(v: ^Perf_View, a, b: int, t0, t1: f64, ranged: bool) -> [dynamic]Tree_Node {
    nodes := make([dynamic]Tree_Node, 0, 64, context.temp_allocator)
    append(&nodes, Tree_Node{parent = -1, child = -1, last = -1, next = -1})
    stack: [telemetry.MAX_DEPTH + 2]i32
    for f in a ..= b {
        pos := _pos(v, f)
        for e in _events(f) {
            d := int(e.depth)
            parent := stack[d]
            found := nodes[parent].child
            elabel := _zone_label(v, e.zone, e.owner) if e.zone == .Component else ""
            for found >= 0 {
                if nodes[found].zone == e.zone {
                    if e.zone != .Component || _zone_label(v, .Component, nodes[found].owner) == elabel {
                        break
                    }
                }
                found = nodes[found].next
            }
            if found < 0 {
                found = i32(len(nodes))
                key := nodes[parent].key * 131 + u64(e.zone) + 1
                if e.zone == .Component {
                    for ch in elabel {
                        key = key * 31 + u64(ch)
                    }
                }
                append(&nodes, Tree_Node{zone = e.zone, owner = e.owner, parent = parent, child = -1, last = -1, next = -1, key = key})
                if nodes[parent].last >= 0 {
                    nodes[nodes[parent].last].next = found
                } else {
                    nodes[parent].child = found
                }
                nodes[parent].last = found
            }
            start := pos + f64(e.start)
            if !ranged || (start >= t0 && start < t1) {
                nodes[found].ns += f64(e.dur)
                nodes[found].calls += 1
            }
            stack[d + 1] = found
        }
    }
    for i := len(nodes) - 1; i > 0; i -= 1 {
        n := &nodes[i]
        n.any = n.any || n.calls > 0
        if n.any {
            nodes[n.parent].any = true
        }
    }
    return nodes
}

@(private = "file")
_sb_zones :: proc(sb: ^Side_Builder, title: string, a, b: int, t0, t1: f64, mode: Tree_Mode) {
    v := sb.v
    _sb_section(sb, title, "ms / frame" if mode == .Window else "ms", "calls")
    nodes := _build_tree(v, a, b, t0, t1, mode == .Range)
    frames := f64(b - a + 1)
    walk :: proc(sb: ^Side_Builder, nodes: []Tree_Node, at: i32, depth: int, frames: f64, mode: Tree_Mode) {
        v := sb.v
        for c := nodes[at].child; c >= 0; c = nodes[c].next {
            n := nodes[c]
            if !n.any {
                continue
            }
            open := !v.collapsed[n.key]
            kids := false
            for k := n.child; k >= 0; k = nodes[k].next {
                if nodes[k].any {
                    kids = true
                    break
                }
            }
            ns := n.ns / frames if mode == .Window else n.ns
            expect := _avg(v, n.zone) * (frames if mode == .Range else 1)
            hot := mode != .Window && ns > expect * HOT_FACTOR && ns > HOT_FLOOR_NS
            calls := _count_num(n.calls)
            if mode == .Window {
                per := f64(n.calls) / frames
                calls = fmt.tprintf("%.1f", per)
                if strings.has_suffix(calls, ".0") {
                    calls = calls[:len(calls) - 2]
                }
                if n.calls > 0 && per < 0.05 {
                    calls = "<0.1"
                }
            }
            y := sb.y
            row := common.Rect{sb.left - 6, y, sb.right - sb.left + 12, SIDE_ROW_H}
            if v.has_zone && v.zone_only == n.zone {
                _sb_rect(sb, row, ROW_SELECT)
            }
            indent := sb.left + f32(depth) * 12
            if kids {
                append(&v.side_items, Side_Item{kind = .Caret, rect = {indent, y + 5, 12, 12}, color = TEXT_FAINT, open = open})
                _sb_hit(sb, {indent - 2, y, 16, SIDE_ROW_H}, .Fold, key = n.key)
            }
            _sb_rect(sb, {indent + 12, y + 5, 3, 12}, ZONE_COLOR[n.zone])
            ink := C_OVER if hot else TEXT
            _sb_text(sb, indent + 22, y + 4, _zone_label(v, n.zone, n.owner), ink)
            if n.calls > 0 {
                _sb_right(sb, sb.right - 48, y + 4, _ms_num(ns), ink)
            }
            _sb_right(sb, sb.right, y + 4, calls, TEXT_FAINT)
            _sb_hit(sb, row, .Zone, int(n.zone), v.stats.peak_at[n.zone], n.key, true)
            sb.y += SIDE_ROW_H
            if open {
                walk(sb, nodes, c, depth + 1, frames, mode)
            }
        }
    }
    walk(sb, nodes[:], 0, 0, frames, mode)
}

@(private = "file")
_sb_memory :: proc(sb: ^Side_Builder, i: int) {
    v := sb.v
    v.side_frame = i
    a, b := _strip_window(v)
    f := _frame_of(i)
    heap := f.memory.live_bytes
    capture := f.memory.capture_bytes
    private := i64(f.memory.private_bytes)
    other := max(private - heap - capture, 0)
    _sb_section(sb, "Memory", fmt.tprintf("frame %d", i))
    track := common.Rect{sb.left, sb.y + 2, sb.right - sb.left, 6}
    _sb_rect(sb, track, LINE)
    if private > 0 {
        heap_w := track.w * f32(min(f64(heap) / f64(private), 1))
        capture_w := min(track.w * f32(f64(capture) / f64(private)), track.w - heap_w)
        _sb_rect(sb, {track.x, track.y, heap_w, track.h}, C_HEAP)
        _sb_rect(sb, {track.x + heap_w, track.y, capture_w, track.h}, C_CAPTURE)
        _sb_rect(sb, {track.x + heap_w + capture_w, track.y, track.w - heap_w - capture_w, track.h}, C_OTHER)
    }
    sb.y += 16
    row :: proc(sb: ^Side_Builder, color: Color, name: string, value: string, series: int, spark: bool, a, b, mark: int, total: bool) {
        v := sb.v
        y := sb.y
        x := sb.left
        if total {
            _sb_rect(sb, {sb.left, y + 2, sb.right - sb.left, 1}, LINE)
            y += 6
            x += 10
            _sb_text(sb, x, y + 4, name, TEXT)
        } else {
            _sb_rect(sb, {x, y + 5, 3, 12}, color)
            _sb_text(sb, x + 10, y + 4, name, TEXT_DIM)
        }
        if spark {
            append(&v.side_items, Side_Item{kind = .Spark, rect = {sb.right - 80 - SPARK_W, y + 3, SPARK_W, SPARK_H}, color = color, series = .Private if total else .Heap, a = a, b = b, mark = mark})
        }
        _sb_right(sb, sb.right, y + 4, value, TEXT)
        _sb_hit(sb, {sb.left - 6, y, sb.right - sb.left + 12, SIDE_ROW_H}, .Memory_Row, series)
        sb.y = y + SIDE_ROW_H
    }
    row(sb, C_HEAP, "Banana heap", _bytes(heap), 0, true, a, b, i, false)
    row(sb, C_CAPTURE, "Capture", _bytes(capture), 1, false, a, b, i, false)
    row(sb, C_OTHER, "Driver and runtime", _bytes(other) if private > 0 else "unknown", 2, false, a, b, i, false)
    row(sb, C_PRIVATE, "Process private", _bytes(private) if private > 0 else "unknown", 3, private > 0, a, b, i, true)
}

@(private)
_worst_frame :: proc(v: ^Perf_View, a, b: int) -> int {
    w := a
    for i in a ..= b {
        if work_ns(_frame_of(i)) > work_ns(_frame_of(w)) {
            w = i
        }
    }
    return w
}

@(private = "file")
_side_build :: proc(v: ^Perf_View) {
    clear(&v.side_items)
    clear(&v.side_hits)
    clear(&v.side_chars)
    v.side_title = {}
    width := v.side_body.rect.w if v.side_body.rect.w > 0 else v.side_w
    sb := Side_Builder{v = v, y = 14, left = SIDE_PAD, right = width - max(SIDE_PAD, SCROLLBAR_GUTTER)}
    v.side_frame = -1

    switch {
    case v.count == 0:
        v.side_mode = .Empty
        _sb_header(&sb, "No recording", "Waiting for frames. Press Stop or Space to pause." if v.info.capturing else "Press Record or Space to capture frames.")
    case v.has_range:
        v.side_mode = .Range
        t0, t1 := v.range_a, v.range_b
        a := max(0, _lower_start(v, t0) - 1)
        if _frame_end(v, a) < t0 {
            a += 1
        }
        a = min(a, v.count - 1)
        b := max(a, _lower_start(v, t1) - 1)
        work := 0.0
        for i in a ..= b {
            work += work_ns(_frame_of(i))
        }
        w := _worst_frame(v, a, b)
        dh := _frame_of(b).memory.live_bytes - _frame_of(a).memory.live_bytes
        _sb_header(&sb, "Selection", fmt.tprintf("%s, frames %d to %d", _fmt_t(t1 - t0), a, b))
        _sb_facts(&sb, {
            {"CPU work", _fmt_t(work), -1, ""},
            {"Frames", fmt.tprintf("%d", b - a + 1), -1, ""},
            {"Slowest frame", fmt.tprintf("Frame %d", w), w, _fmt_t(work_ns(_frame_of(w)))},
            {"Heap change", fmt.tprintf("%s%s", "+" if dh >= 0 else "-", _bytes(abs(dh))), -1, ""},
        })
        _sb_zones(&sb, "Zones", a, b, t0, t1, .Range)
        _sb_memory(&sb, b)
    case v.has_call:
        v.side_mode = .Call
        f := v.call.frame
        evs := _events(f)
        e := evs[v.call.event]
        z := e.zone
        path: [telemetry.MAX_DEPTH]int
        n := _ancestors(evs, v.call.event, path[:])
        in_poll := false
        for k in 0 ..< max(n - 1, 0) {
            if evs[path[k]].zone == .Poll {
                in_poll = true
            }
        }
        label := _zone_label(v, z, e.owner)
        rest := fmt.tprintf(", depth %d%s", e.depth, ", inside Poll" if in_poll else "")
        _sb_header(&sb, label, fmt.tprintf("Frame %d", f), f, rest)
        work := work_ns(_frame_of(f))
        if comp_id, cname := _owner_component(v, e.owner); comp_id != 0 {
            if z != .Component && cname != "" {
                _sb_facts(&sb, {{"Component", cname, -1, ""}})
            }
            if src := _owner_source(v, comp_id); src != "" {
                _sb_facts(&sb, {{"Source", src, -1, ""}})
            }
            if e.owner != comp_id && int(e.owner) < len(v.owners) && v.owners[e.owner].name != "" {
                _sb_facts(&sb, {{"Node", v.owners[e.owner].name, -1, ""}})
            }
        }
        _sb_facts(&sb, {
            {"Duration", _fmt_t(f64(e.dur)), -1, ""},
            {"Self", _fmt_t(f64(_self_time(evs, v.call.event))), -1, ""},
            {"Share of frame", fmt.tprintf("%.1f%%", f64(e.dur) / max(work, 1) * 100), -1, ""},
            {"Starts at", _fmt_t(f64(e.start)), -1, ""},
        })
        same := make([dynamic]int, 0, 16, context.temp_allocator)
        total := 0.0
        for c, k in evs {
            if c.zone == z && (z != .Component || _zone_label(v, .Component, c.owner) == label) {
                append(&same, k)
                total += f64(c.dur)
            }
        }
        for k in 1 ..< len(same) {
            for j := k; j > 0 && evs[same[j]].dur > evs[same[j - 1]].dur; j -= 1 {
                same[j], same[j - 1] = same[j - 1], same[j]
            }
        }
        _sb_section(&sb, label, "")
        worst := v.stats.peak_at[z]
        _sb_facts(&sb, {
            {"In this frame", fmt.tprintf("%s   %d %s", _fmt_t(total), len(same), "call" if len(same) == 1 else "calls"), -1, ""},
            {"Average per frame", _fmt_t(_avg(v, z)), -1, ""},
            {"Worst frame", fmt.tprintf("Frame %d", worst), worst, _fmt_t(v.stats.peak[z])},
        })
        _sb_section(&sb, "Slowest in this frame", "ms")
        for k in same[:min(len(same), 10)] {
            y := sb.y
            row := common.Rect{sb.left - 6, y, sb.right - sb.left + 12, SIDE_ROW_H}
            if k == v.call.event {
                _sb_rect(&sb, row, ROW_SELECT)
            }
            _sb_rect(&sb, {sb.left, y + 5, 3, 12}, ZONE_COLOR[z])
            row_label := fmt.tprintf("at %s", _fmt_t(f64(evs[k].start)))
            if _, cname := _owner_component(v, evs[k].owner); cname != "" {
                row_label = fmt.tprintf("%s  at %s", cname, _fmt_t(f64(evs[k].start)))
            }
            _sb_text(&sb, sb.left + 10, y + 4, row_label, TEXT_DIM)
            _sb_right(&sb, sb.right, y + 4, _ms_num(f64(evs[k].dur)), TEXT)
            _sb_hit(&sb, row, .Call, k, row = true)
            sb.y += SIDE_ROW_H
        }
    case v.sel_frame >= 0:
        v.side_mode = .Frame
        i := v.sel_frame
        f := _frame_of(i)
        _sb_header(&sb, fmt.tprintf("Frame %d", i), fmt.tprintf("%s CPU, %s", _fmt_t(work_ns(f)), "rendered inside Poll" if _inside_poll(i) else "rendered after polling"))
        _sb_facts(&sb, {
            {"Frame span", _fmt_t(f64(f.total)), -1, ""},
            {"Idle before", _fmt_t(f64(f.idle_before)), -1, ""},
            {"Calls", fmt.tprintf("%d", f.event_count), -1, ""},
            {"Allocations", fmt.tprintf("%d", f.memory.allocs), -1, ""},
        })
        _sb_zones(&sb, "Zones", i, i, 0, 0, .Frame)
        _sb_counters(&sb, f)
        _sb_memory(&sb, i)
    case:
        v.side_mode = .Summary
        sum, over := 0.0, 0
        works := make([]f64, v.count, context.temp_allocator)
        for i in 0 ..< v.count {
            w := work_ns(_frame_of(i))
            works[i] = w
            sum += w
            if w > BUDGET_NS {
                over += 1
            }
        }
        worst := _worst_frame(v, 0, v.count - 1)
        sorted := slice.clone(works, context.temp_allocator)
        slice.sort(sorted)
        p95 := sorted[min(len(sorted) - 1, int(f64(len(sorted)) * 0.95))]
        from, to := _data_bounds(v)
        _sb_header(&sb, "Recording", fmt.tprintf("%s frames in %s, %s calls", _fmt_n(v.count), _fmt_t(to - from), _fmt_n(int(v.info.events))))
        sb.y -= 14
        _sb_section(&sb, "Frame time", "")
        _sb_facts(&sb, {
            {"Average", _fmt_t(sum / f64(v.count)), -1, ""},
            {"95th percentile", _fmt_t(p95), -1, ""},
            {"Slowest", fmt.tprintf("Frame %d", worst), worst, _fmt_t(works[worst])},
        })
        _sb_text(&sb, sb.left, sb.y, "Over 16.6 ms", TEXT_DIM)
        _sb_right(&sb, sb.right, sb.y, fmt.tprintf("%s of %s", _fmt_n(over), _fmt_n(v.count)), C_OVER if over > 0 else TEXT)
        sb.y += 20
        a := max(0, v.count - SUMMARY_FRAMES)
        _sb_zones(&sb, fmt.tprintf("Zones, last %d frames", v.count - a), a, v.count - 1, 0, 0, .Window)
        _sb_memory(&sb, v.count - 1)
    }
    sb.y += 20
    if abs(v.side_body.rect.h - sb.y) >= 1 {
        v.side_body->style()->set_height(sb.y)
    }
}

@(private = "file")
_side_paint :: proc(v: ^Perf_View, r: common.Rect) {
    p := painter.get()
    ox, oy := r.x, r.y
    for h in v.side_hits {
        if h.row && _hover(v, {h.rect.x + ox, h.rect.y + oy, h.rect.w, h.rect.h}) {
            painter.rect(p, {h.rect.x + ox, h.rect.y + oy, h.rect.w, h.rect.h}, ROW_HOVER, 3)
        }
    }
    for item in v.side_items {
        rect := common.Rect{item.rect.x + ox, item.rect.y + oy, item.rect.w, item.rect.h}
        switch item.kind {
        case .Rect:
            if item.color == ROW_SELECT {
                painter.rect(p, rect, item.color, 3)
            } else if rect.w <= 3 {
                painter.rect(p, rect, item.color, 1)
            } else {
                painter.rect(p, rect, item.color)
            }
        case .Text:
            b := _side_batch(v, item.font)
            text_draw(b, rect.x, rect.y, string(v.side_chars[item.text[0]:item.text[1]]), item.color, v.scale)
        case .Dots:
            color := TEXT if _hover(v, {rect.x, rect.y - 16, rect.w, 18}) else item.color
            for x := rect.x; x < rect.x + rect.w; x += 3 {
                painter.rect(p, {x, rect.y, 1, 1}, color)
            }
        case .Caret:
            _caret(p, rect, item.color, item.open)
        case .Spark:
            _spark(v, p, rect, item)
        case .Icon, .Cap:
        }
    }
    text_flush(&v.title_text, p)
    text_flush(&v.body_text, p)
    text_flush(&v.small_text, p)
}

@(private)
_caret :: proc(p: painter.Painter, r: common.Rect, color: Color, open: bool) {
    cx := r.x + 4
    cy := r.y + r.h * 0.5
    points: [3][2]f32
    if open {
        points = {{cx - 3.5, cy - 2}, {cx + 3.5, cy - 2}, {cx, cy + 2.5}}
    } else {
        points = {{cx - 2, cy - 3.5}, {cx + 2.5, cy}, {cx - 2, cy + 3.5}}
    }
    painter.triangles(p, points[:], []u32{0, 1, 2}, color)
}

@(private = "file")
_spark :: proc(v: ^Perf_View, p: painter.Painter, r: common.Rect, item: Side_Item) {
    a, b := item.a, min(item.b, v.count - 1)
    if b < a {
        return
    }
    n := min(64, b - a + 1)
    values: [64]f64
    lo, hi := f64(1e300), f64(-1e300)
    for k in 0 ..< n {
        i := a + k * (b - a + 1) / n
        values[k] = _series(_frame_of(i), item.series)
        lo, hi = min(lo, values[k]), max(hi, values[k])
    }
    pad := max((hi - lo) * 0.1, hi * 0.002, 1)
    lo -= pad
    hi += pad
    if item.mark >= a && item.mark <= b {
        x := r.x + f32(item.mark - a) / f32(max(b - a, 1)) * r.w
        painter.rect(p, {x, r.y, 1, r.h}, Color{255, 255, 255, 24})
    }
    prev: [2]f32
    for k in 0 ..< n {
        pt := [2]f32{r.x + f32(k) / f32(max(n - 1, 1)) * r.w, r.y + r.h - 1 - f32((values[k] - lo) / (hi - lo)) * (r.h - 2)}
        if k > 0 {
            painter.line(p, prev, pt, item.color, 1.2)
        }
        prev = pt
    }
}

@(private = "file")
_side_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Mouse_Data)s.data
    if p == nil || e == nil || e.button != 0 {
        return
    }
    v := &p.perf
    body := v.side_body.rect
    h, ok := _hit_find(v.side_hits[:], e.x, e.y, body.x, body.y)
    double := _double(v, e.x)
    if !ok {
        return
    }
    events.stop_propagation(s)
    #partial switch h.kind {
    case .Fold:
        v.collapsed[h.key] = !v.collapsed[h.key]
        _changed(v)
    case .Frame:
        v.has_range = false
        _select_frame(v, h.value, .Push)
    case .Zone:
        zone := telemetry.Zone(h.value)
        if double {
            v.zone_only = zone
            v.has_zone = true
            v.has_range = false
            _select_frame(v, h.peak, .Push)
        } else {
            if v.has_zone && v.zone_only == zone {
                v.has_zone = false
            } else {
                v.zone_only = zone
                v.has_zone = true
            }
            _changed(v)
        }
    case .Call:
        c := Call{v.call.frame, h.value}
        _select_call(v, c)
        _zoom_to_call(v, c)
    }
}
