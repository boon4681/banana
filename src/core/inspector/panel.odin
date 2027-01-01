package inspector

import "base:intrinsics"
import "core:fmt"
import "core:strings"
import "core:time"
import "src:core/common"
import "src:core/events"
import "src:core/input"
import "src:core/layout"
import "src:core/node"
import "src:core/paint"
import "src:core/painter"
import "src:core/platform"
import "src:core/text"
import "src:ui/box"
import "src:ui/button"
import ui_input "src:ui/input"

MAX_CRUMBS :: 10

CUSTOM_TITLE_BAR :: ODIN_OS == .Windows

TITLE_BAR_H  :: f32(32)
BAR_BG       :: SURFACE_WELL
BAR_TEXT     :: TEXT
BTN_IDLE     :: Color{0, 0, 0, 1}
BTN_HOT      :: BTN_HOVER
BTN_DOWN     :: BTN_BG
CLOSE_HOT    :: Color{196, 43, 28, 255}
CLOSE_DOWN   :: Color{176, 38, 25, 255}

Panel :: struct {
    insp:     ^Inspector,
    win:      ^platform.Window,
    font:     ^text.Font_Set,
    user_ctx: rawptr,

    caption:   ^box.Box,
    btn_min:   ^button.Button,
    btn_max:   ^button.Button,
    btn_close: ^button.Button,

    pick_button: ^box.Box,
    pick_icon:   ^Icon,
    pin_button:  ^box.Box,
    pin_icon:    ^Icon,
    pinned:      bool,
    title:       Label,
    stats:       Label,
    crumb_bar:   ^box.Box,
    crumbs:      [MAX_CRUMBS]Label,

    tree:   Tree_View,
    styles: Style_View,
    perf:   Perf_View,
    memory: Memory_View,

    view:         Panel_View,
    tab_elements: ^box.Box,
    tab_perf:     ^box.Box,
    tab_memory:   ^box.Box,
    tab_labels:     [Panel_View]Label,
    tab_lines:      [Panel_View]^box.Box,
    tab_line_view:  int,
    elements:       ^box.Box,
    elements_side:  ^box.Box,
    elements_side_w: f32,
    search_divider: ^box.Box,
    crumb_divider:  ^box.Box,

    search:      ^ui_input.Input,
    search_info: Label,
    matches:     [dynamic]Node_Id,
    match_at:    int,

    snap:          ^Snapshot,
    frame_index:   int,
    selected:      Node_Id,
    last_epoch:    u64,
    refresh_timer: f32,
    last_tick:     time.Tick,
}

Panel_View :: enum {
    Elements,
    Performance,
    Memory,
}

@(private, thread_local)
_panel: ^Panel

select_node :: proc(p: ^Panel, id: Node_Id) {
    if id != p.selected do editor_end(p)
    p.selected = id
    intrinsics.atomic_store(&p.insp.selected_id, id)
    if p.snap != nil {
        tree_reveal(&p.tree, p.snap, id)
        tree_flatten(&p.tree, p.snap)
        styles_update(&p.styles, p.snap, id)
        _sync_crumbs(p)
    }
}

@(private)
// Set this to a path and the panel saves a picture of itself once it has settled.
SHOT_VARIABLE :: "BANANA_INSPECTOR_SHOT"
SHOT_FRAME    :: 180
// Steps run before the picture, split by `;`: find:text, key:Down, select-text,
// edit:width, style:width=300, text:hello, view:performance.
SCRIPT_VARIABLE :: "BANANA_INSPECTOR_SCRIPT"
SCRIPT_FRAME    :: 60
SCRIPT_STEP     :: 12

@(private = "file")
_script_step :: proc(p: ^Panel, index: int) {
    script := _env(SCRIPT_VARIABLE)
    steps := strings.split(script, ";", context.temp_allocator)
    if script == "" || index >= len(steps) || p.snap == nil do return
    name, _, argument := strings.partition(strings.trim_space(steps[index]), ":")
    switch name {
    case "find":
        p.search->set_value(argument)
        p.match_at = 0
        search_run(p)
        if len(p.matches) > 0 {
            select_node(p, p.matches[0])
            tree_scroll_to(&p.tree, p.snap, p.selected)
        }
    case "key":
        key, _ := css_keyword(events.Key, strings.to_lower(argument, context.temp_allocator))
        input.on_key_down(&p.win.input, key, 0, {}, false)
    case "tree-edit":
        tree_edit_begin(p, p.selected)
    case "type":
        if p.tree.editing != 0 do p.tree.field->set_value(argument)
    case "commit":
        if p.tree.editing != 0 do p.tree.field->onenter(p.tree.field->get_value())
    case "select-text":
        if p.styles.editor.text_id != 0 do select_node(p, p.styles.editor.text_id)
    case "edit":
        for key in Prop_Key {
            if PROP_NAMES[key] == argument do editor_begin(p, .Style, key, p.selected, p.styles.props[key].value.text->get_text())
        }
    case "style":
        prop, _, value := strings.partition(argument, "=")
        for key in Prop_Key {
            if PROP_NAMES[key] == prop do push_command(p.insp, {kind = .Style, id = p.selected, prop = key, value = value})
        }
    case "text":
        push_command(p.insp, {kind = .Text, id = p.styles.editor.text_id, value = argument})
    case "view":
        switch argument {
        case "performance":
            show_view(p, .Performance)
        case "memory":
            show_view(p, .Memory)
        case:
            show_view(p, .Elements)
        }
    }
}

panel_open :: proc(insp: ^Inspector) -> ^Panel {
    layout.scheduler_setup()

    p := new(Panel)
    _panel = p
    p.insp = insp

    p.font = text.set_create()
    _load_panel_fonts(p.font, insp.opts.font_paths)
    if len(p.font.faces) == 0 {
        fmt.eprintln("inspector: no font found in", insp.opts.font_paths, "; pass Options.font_paths to get readable text")
    }

    p.win = platform.New({
        width        = insp.opts.width,
        height       = insp.opts.height,
        title        = insp.opts.title,
        vsync        = true,
        msaa_samples = 1,
    })
    _build(p)
    if insp.opts.on_open != nil {
        p.user_ctx = insp.opts.on_open(p.win, insp.opts.user_data)
    }
    when CUSTOM_TITLE_BAR {
        platform.enable_native_frame(p.win)->
            set_title_bar({
                caption_node    = auto_cast(p.caption),
                minimize_button = auto_cast(p.btn_min),
                maximize_button = auto_cast(p.btn_max),
                close_button    = auto_cast(p.btn_close),
            })->
            set_resize_border(8)->
            set_clamp_maximized(true)->
            set_background_erase(false)
    }
    layout.awake_window(p.win)
    p.win.state = p
    p.win.on_refresh = _refresh

    intrinsics.atomic_store(&insp.panel_alive, 1)
    return p
}

panel_step :: proc(p: ^Panel) -> bool {
    if !platform.update(p.win) do return false
    _frame(p)
    return true
}

panel_close :: proc(p: ^Panel) {
    insp := p.insp
    if insp.opts.on_close != nil {
        insp.opts.on_close(p.win, p.user_ctx)
        p.user_ctx = nil
    }
    intrinsics.atomic_store(&insp.pick_mode, 0)
    intrinsics.atomic_store(&insp.panel_alive, 0)
    if p.tree.field != nil && p.tree.field_row == nil {
        p.tree.field->free()
    }
    platform.free(p.win)
    perf_destroy(&p.perf)
    memory_destroy(&p.memory)
    delete(p.tree.rows)
    delete(p.tree.order)
    delete(p.tree.folded)
    delete(p.tree.matched)
    delete(p.matches)
    text.set_destroy(p.font)
    if _panel == p do _panel = nil
    free(p)
    layout.scheduler_shutdown()
}

@(private = "file")
_refresh :: proc(w: ^platform.Window) {
    p := cast(^Panel)w.state
    if p != nil do _frame(p)
}

@(private = "file")
_build :: proc(p: ^Panel) {
    root := p.win.root
    root->style()->
        set_flex_direction(.Column)->
        set_align_items(.Stretch)->
        set_font(p.font)->
        set_font_size(FONT_SIZE)->
        set_color(TEXT)->
        set_user_select(.None)

    when CUSTOM_TITLE_BAR do root->add(_build_title_bar(p, string(p.insp.opts.title)))

    bar := row_box("toolbar")
    bar->style()->
        set_width(100, node.percent)->
        set_height(32)->
        set_padding_inline(8)->
        set_gap(4)->
        set_align_items(.Center)
    bar->style().background = PANEL

    p.pick_button = box.New({radius = RADIUS_MD}, "pick")
    p.pick_button->style()->
        set_width(24)->
        set_height(24)->
        set_flex_shrink(0)->
        set_align_content(.Center)->
        set_justify_content(.Center)
    p.pick_icon = icon(.Picker, 14, TEXT_DIM)
    p.pick_button->add(p.pick_icon)
    p.pick_button->on(events.MOUSE_DOWN_EVENT, _pick_down)

    p.tab_line_view = -1
    p.title = label("Elements", TEXT, FONT_SIZE)
    p.tab_elements = _tab(p, p.title, .Elements)
    p.tab_perf = _tab(p, label("Performance", TEXT, FONT_SIZE), .Performance)
    p.tab_memory = _tab(p, label("Memory", TEXT, FONT_SIZE), .Memory)
    p.stats = label("", TEXT_FAINT, FONT_SIZE)
    p.stats.root->style()->set_white_space(.No_Wrap)
    p.search = input_field("Find tag, key, class or text", "search")
    p.search->style()->set_width(210)->set_flex_shrink(1)
    p.search.oninput = _search_input
    p.search.onenter = _search_enter
    p.search_info = label("", TEXT_FAINT, FONT_SIZE)
    p.search_divider = divider(true)
    bar->add(p.pick_button, divider(true), p.tab_elements, p.tab_perf, p.tab_memory, p.search_divider, p.search, p.search_info.root, spacer(), p.stats.root)
    when ODIN_OS != .JS {
        p.pin_button = box.New({radius = RADIUS_MD}, "pin")
        p.pin_button->style()->
            set_width(24)->
            set_height(24)->
            set_flex_shrink(0)->
            set_align_content(.Center)->
            set_justify_content(.Center)
        p.pin_icon = icon(.Pin, 14, TEXT_DIM)
        p.pin_button->add(p.pin_icon)
        p.pin_button->on(events.MOUSE_DOWN_EVENT, _pin_down)
        bar->add(divider(true), p.pin_button)
    }

    p.win->on(events.KEY_DOWN_EVENT, _panel_key, true)

    body := row_box("body")
    body->style()->
        set_width(100, node.percent)->
        set_flex_grow(1)->
        set_flex_shrink(1)->
        set_align_items(.Stretch)

    side := box.New({background = PANEL}, "styles-side")
    p.elements_side = side
    p.elements_side_w = SIDE_MIN_W
    side->style()->
        set_width(SIDE_MIN_W)->
        set_flex_shrink(0)->
        set_flex_direction(.Column)->
        set_align_items(.Stretch)->
        set_height(100, node.percent)
    side->add(styles_build(&p.styles))

    edge := box.New({background = LINE}, "split")
    edge->style()->set_width(1)->set_flex_shrink(0)->set_height(100, node.percent)

    body->add(tree_build(&p.tree), edge, side)
    p.elements = body

    p.crumb_bar = row_box("breadcrumbs")
    p.crumb_bar->style()->
        set_width(100, node.percent)->
        set_height(24)->
        set_padding_inline(10)->
        set_gap(4)->
        set_align_items(.Center)->
        set_overflow(.Hidden)
    p.crumb_bar->style().background = SURFACE_WELL
    for i in 0 ..< MAX_CRUMBS {
        p.crumbs[i] = label("", TEXT_DIM, FONT_SIZE_SM)
        p.crumbs[i].root->style()->set_display(.None)->set_white_space(.No_Wrap)
        p.crumb_bar->add(p.crumbs[i].root)
    }

    p.crumb_divider = divider(false)
    root->add(bar, divider(false), body, perf_build(&p.perf, p.font), memory_build(&p.memory, p.font), p.crumb_divider, p.crumb_bar)
}

@(private = "file")
_tab :: proc(p: ^Panel, title: Label, view: Panel_View) -> ^box.Box {
    tab := box.New({radius = 0}, "tab")
    tab->style()->
        set_height(32)->
        set_flex_shrink(0)->
        set_flex_direction(.Column)->
        set_align_items(.Stretch)->
        set_overflow(.Hidden)
    caption := row_box("tab-caption")
    caption->style()->
        set_flex_grow(1)->
        set_padding_inline(10)->
        set_align_items(.Center)->
        set_justify_content(.Center)
    caption->add(title.root)
    line := box.New({background = ACCENT}, "tab-line")
    line->style()->set_height(2)->set_flex_shrink(0)->set_display(.None)
    tab->add(caption, line)
    p.tab_labels[view] = title
    p.tab_lines[view] = line
    tab->on(events.MOUSE_DOWN_EVENT, _tab_down)
    return tab
}

@(private = "file")
_tab_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    n := cast(^node.BaseNode)s.current_target
    if p == nil || n == nil {
        return
    }
    switch n {
    case cast(^node.BaseNode)p.tab_elements:
        show_view(p, .Elements)
    case cast(^node.BaseNode)p.tab_perf:
        show_view(p, .Performance)
    case cast(^node.BaseNode)p.tab_memory:
        show_view(p, .Memory)
    }
    events.stop_propagation(s)
}

show_view :: proc(p: ^Panel, view: Panel_View) {
    if p.view == view {
        return
    }
    if view != .Elements {
        editor_end(p)
        tree_edit_end(p)
    }
    p.view = view
    elements := view == .Elements
    p.elements->style()->set_display(.Flex if elements else .None)
    p.crumb_bar->style()->set_display(.Flex if elements else .None)
    p.crumb_divider->style()->set_display(.Flex if elements else .None)
    p.search_divider->style()->set_display(.Flex if elements else .None)
    p.search->style()->set_display(.Flex if elements else .None)
    p.search_info.root->style()->set_display(.Flex if elements else .None)
    perf_show(&p.perf, view == .Performance)
    memory_show(&p.memory, view == .Memory)
}

@(private = "file")
_typing :: proc(p: ^Panel) -> bool {
    focused := p.win.input.focused
    if focused == nil do return false
    return focused == cast(^node.BaseNode)p.search || focused == memory_filter_field(&p.memory) || focused == cast(^node.BaseNode)p.styles.editor.field || focused == cast(^node.BaseNode)p.tree.field
}

@(private = "file")
_panel_key :: proc(s: ^events.Event_Signal) {
    p := _panel
    e := cast(^events.Key_Data)s.data
    if p == nil || e == nil do return
    if e.code == .Escape {
        editor_end(p)
        tree_edit_end(p)
        focus_node(p.win, nil)
        if p.view == .Performance do perf_escape(&p.perf)
        if p.view == .Memory do memory_escape(&p.memory)
        return
    }
    if p.view == .Performance {
        if perf_key(&p.perf, e.code, e.mods) do events.prevent_default(s)
        return
    }
    if p.view == .Memory {
        if e.code == .F && .Ctrl in e.mods {
            focus_node(p.win, memory_filter_field(&p.memory))
            return
        }
        if _typing(p) do return
        if memory_key(&p.memory, e.code, e.mods) do events.prevent_default(s)
        return
    }
    if e.code == .F && .Ctrl in e.mods {
        focus_node(p.win, p.search)
        return
    }
    if _typing(p) do return
    if e.code == .Enter || e.code == .F2 {
        tree_edit_begin(p, p.selected)
        return
    }
    if tree_navigate(p, e.code) do events.prevent_default(s)
}

search_run :: proc(p: ^Panel) {
    clear(&p.matches)
    clear(&p.tree.matched)
    query := strings.to_lower(strings.trim_space(p.search->get_value()), context.temp_allocator)
    if query == "" || p.snap == nil {
        label_set(p.search_info, "")
        return
    }
    for entry in p.snap.nodes {
        fields := [4]string{str(p.snap, entry.name), str(p.snap, entry.key), str(p.snap, entry.classes), str(p.snap, entry.text)}
        for field in fields {
            if !strings.contains(strings.to_lower(field, context.temp_allocator), query) do continue
            id := entry.id
            if entry.text_like && entry.parent >= 0 && p.snap.nodes[entry.parent].child_count == 1 {
                id = p.snap.nodes[entry.parent].id
            }
            if !p.tree.matched[id] do append(&p.matches, id)
            p.tree.matched[id] = true
            break
        }
    }
    p.match_at = clamp(p.match_at, 0, max(0, len(p.matches) - 1))
    if len(p.matches) == 0 {
        label_set(p.search_info, "no match")
    } else {
        label_set(p.search_info, fmt.tprintf("%d of %d", p.match_at + 1, len(p.matches)))
    }
}

@(private = "file")
_search_input :: proc(self: ^ui_input.Input, value: string) {
    p := _panel
    if p == nil do return
    p.match_at = 0
    search_run(p)
    _search_show(p)
}

@(private = "file")
_search_enter :: proc(self: ^ui_input.Input, value: string) {
    p := _panel
    if p == nil || len(p.matches) == 0 do return
    p.match_at = (p.match_at + 1) % len(p.matches)
    search_run(p)
    _search_show(p)
}

@(private = "file")
_search_show :: proc(p: ^Panel) {
    if len(p.matches) == 0 do return
    select_node(p, p.matches[p.match_at])
    tree_scroll_to(&p.tree, p.snap, p.selected)
}

@(private = "file")
_build_title_bar :: proc(p: ^Panel, title: string) -> ^box.Box {
    p.caption = row_box("titlebar")
    p.caption->style()->set_width(100, node.percent)->set_height(TITLE_BAR_H)
    p.caption->style().background = BAR_BG

    name := row_box("caption")
    name->style()->
        set_height(TITLE_BAR_H)->
        set_flex_grow(1)->
        set_padding_inline(12)->
        set_align_items(.Center)
    name->add(label(title, BAR_TEXT, 12).root)

    controls := row_box("window-controls")
    controls->style()->set_width(138)->set_height(TITLE_BAR_H)->set_flex_shrink(0)

    p.btn_min = _bar_button("─", BTN_HOT, BTN_DOWN, _on_minimize)
    p.btn_max = _bar_button("☐", BTN_HOT, BTN_DOWN, _on_maximize)
    p.btn_close = _bar_button("✕", CLOSE_HOT, CLOSE_DOWN, _on_close)
    controls->add(p.btn_min, p.btn_max, p.btn_close)

    p.caption->add(name, controls)
    return p.caption
}

@(private = "file")
_bar_button :: proc(glyph: string, hot, down: Color, click: proc(self: ^node.BaseNode, e: ^events.Mouse_Event)) -> ^button.Button {
    b := button.New(glyph, {background = BTN_IDLE, hover = hot, pressed = down})
    b->style()->set_width(46)->set_height(TITLE_BAR_H)->set_font_size(10)->set_color(BAR_TEXT)->set_padding(0)
    b->style().radius = 0
    b.onclick = click
    return b
}

@(private = "file")
_on_minimize :: proc(self: ^node.BaseNode, e: ^events.Mouse_Event) {
    if _panel != nil do platform.minimize(_panel.win)
}

@(private = "file")
_on_maximize :: proc(self: ^node.BaseNode, e: ^events.Mouse_Event) {
    if _panel != nil do platform.toggle_maximize(_panel.win)
}

@(private = "file")
_on_close :: proc(self: ^node.BaseNode, e: ^events.Mouse_Event) {
    if _panel != nil do platform.close(_panel.win)
}

@(private = "file")
_frame :: proc(p: ^Panel) {
    insp := p.insp
    w := p.win
    scale := w.scale if w.scale > 0 else 1

    now := time.tick_now()
    dt := f32(0.016)
    if p.last_tick != {} do dt = f32(time.duration_seconds(time.tick_diff(p.last_tick, now)))
    p.last_tick = now

    p.refresh_timer -= dt
    if p.refresh_timer <= 0 {
        intrinsics.atomic_store(&insp.want_snapshot, 1)
        p.refresh_timer = insp.opts.refresh
    }

    if snap, fresh := acquire(insp); fresh {
        p.snap = snap
        tree_flatten(&p.tree, snap)
        styles_update(&p.styles, snap, p.selected)
        _sync_crumbs(p)
        search_run(p)
    }

    if epoch := intrinsics.atomic_load(&insp.select_epoch); epoch != p.last_epoch {
        p.last_epoch = epoch
        show_view(p, .Elements)
        select_node(p, intrinsics.atomic_load(&insp.selected_id))
    }

    _sync_toolbar(p)
    perf_collect(&p.perf)
    memory_collect(&p.memory)
    if p.view == .Performance {
        perf_sync(p, dt)
    } else if p.view == .Memory {
        memory_sync(p, dt)
    } else {
        side_w := clamp(f32(w.width) / scale * 0.28, SIDE_MIN_W, SIDE_MAX_W)
        if abs(side_w - p.elements_side_w) >= 1 {
            p.elements_side_w = side_w
            p.elements_side->style()->set_width(side_w)
        }
        styles_hover(&p.styles, w.input.mouse_x, w.input.mouse_y)
        if p.snap != nil do tree_sync(p)
    }

    if insp.opts.on_frame != nil {
        insp.opts.on_frame(w, p.user_ctx, dt)
    }

    layout.update(w.root, f32(w.width) / scale, f32(w.height) / scale)

    painter.begin_frame(w.painter, BG)
    dpi := common.IDENTITY_TRANSFORM
    dpi.scale = {scale, scale}
    painter.push_transform(w.painter, dpi, {0, 0})
    paint.draw(w.painter, w.root)
    painter.pop_transform(w.painter)
    painter.end_frame(w.painter)

    if p.frame_index >= SCRIPT_FRAME && p.frame_index < SHOT_FRAME && (p.frame_index - SCRIPT_FRAME) % SCRIPT_STEP == 0 {
        _script_step(p, (p.frame_index - SCRIPT_FRAME) / SCRIPT_STEP)
    }
    if p.frame_index == SHOT_FRAME {
        if path := _env(SHOT_VARIABLE); path != "" do _capture(w, path)
    }
    p.frame_index += 1
    free_all(context.temp_allocator)
}

@(private = "file")
_sync_toolbar :: proc(p: ^Panel) {
    insp := p.insp
    picking := intrinsics.atomic_load(&insp.pick_mode) == 1
    hover := common.rect_intersect(p.pick_button.rect, p.win.input.mouse_x, p.win.input.mouse_y)

    bg := Color{0, 0, 0, 0}
    if picking {
        bg = BTN_ON
    } else if hover {
        bg = BTN_HOVER
    }
    p.pick_button->style().background = bg
    p.pick_icon.color = TEXT if picking else (TEXT_DIM if !hover else TEXT)

    if p.pin_button != nil {
        pin_hover := common.rect_intersect(p.pin_button.rect, p.win.input.mouse_x, p.win.input.mouse_y)
        pin_bg := Color{0, 0, 0, 0}
        if p.pinned {
            pin_bg = BTN_ON
        } else if pin_hover {
            pin_bg = BTN_HOVER
        }
        p.pin_button->style().background = pin_bg
        p.pin_icon.color = TEXT if (p.pinned || pin_hover) else TEXT_DIM
    }

    fps := transmute(f32)intrinsics.atomic_load(&insp.fps_bits)
    count := intrinsics.atomic_load(&insp.node_count)
    label_set(p.stats, fmt.tprintf("%s nodes   |   %.0f fps", _fmt_n(int(count)), fps))
    label_set(p.title, "Elements (picking)" if picking else "Elements")

    mx, my := p.win.input.mouse_x, p.win.input.mouse_y
    tabs := [Panel_View]^box.Box{.Elements = p.tab_elements, .Performance = p.tab_perf, .Memory = p.tab_memory}
    for tab, view in tabs {
        on := view == p.view
        hot := common.rect_intersect(tab.rect, mx, my)
        tab->style().background = ROW_HOVER if (on || hot) else Color{0, 0, 0, 0}
        ink := TEXT if on || hot else TEXT_DIM
        if view == .Elements && picking {
            ink = ACCENT
        }
        label_color(p.tab_labels[view], ink)
    }
    if p.tab_line_view != int(p.view) {
        for line, view in p.tab_lines {
            line->style()->set_display(.Flex if view == p.view else .None)
        }
        p.tab_line_view = int(p.view)
    }
}

@(private = "file")
_sync_crumbs :: proc(p: ^Panel) {
    for i in 0 ..< MAX_CRUMBS do p.crumbs[i].root->style()->set_display(.None)
    if p.snap == nil do return
    index := find_index(p.snap, p.selected)
    if index < 0 do return

    chain: [MAX_CRUMBS]int
    depth := 0
    for at := index; at >= 0 && depth < MAX_CRUMBS; at = int(p.snap.nodes[at].parent) {
        chain[depth] = at
        depth += 1
    }

    for slot in 0 ..< depth {
        entry := p.snap.nodes[chain[depth - 1 - slot]]
        text := selector_text(p.snap, entry)
        if slot > 0 do text = strings.concatenate({"> ", text}, context.temp_allocator)
        label_set(p.crumbs[slot], text)
        label_color(p.crumbs[slot], TEXT if slot == depth - 1 else TEXT_DIM)
        p.crumbs[slot].root->style()->set_display(.Flex)
    }
}

@(private = "file")
_pick_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    if p == nil do return
    now := intrinsics.atomic_load(&p.insp.pick_mode)
    intrinsics.atomic_store(&p.insp.pick_mode, 0 if now == 1 else 1)
    if now == 1 do intrinsics.atomic_store(&p.insp.hover_id, Node_Id(0))
    events.stop_propagation(s)
}

@(private = "file")
_pin_down :: proc(s: ^events.Event_Signal) {
    p := _panel
    if p == nil do return
    p.pinned = !p.pinned
    platform.set_always_on_top(p.win, p.pinned)
    events.stop_propagation(s)
}
