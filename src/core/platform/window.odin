package platform

import "base:runtime"
import "core:time"
import "src:core/common"
import "src:core/eventloop"
import "src:core/node"
import "src:core/painter"
import "src:core/input"
import "src:core/input/mouse"
import "src:core/platform/mouse_path"
import "src:core/platform/raw_mouse"
import "src:core/hit_test"
import "src:core/events"
import "src:core/redraw"
import "src:core/render"
import "src:core/telemetry"
import "core:fmt"

IDLE_INTERVAL :: 100 * time.Millisecond
IDLE_AFTER    :: time.Second

Window_On_Proc :: proc(
    w:        ^Window,
    type:     string,
    callback: events.Callback,
    capture := false,
    once := false,
) -> uint

Window_Off_Proc :: proc(w: ^Window, type: string, callback: events.Callback)

// Context holder for platform; similar to application context
Window :: struct {
    platform_state: rawptr,
    renderer_state: rawptr,
    painter_state:  rawptr,
    painter:        painter.Painter,
    images:         [dynamic]^render.Image,
    allocator:      runtime.Allocator,
    root:           ^node.Node,
    bus:            events.Bus,
    loop:           ^eventloop.Loop,
    frame:          rawptr, // native frame, use rawptr cuz cyclic import
    width:          int,
    height:         int,
    scale:          f32,
    awaken:         bool,
    // Application-owned callback context. Window never frees this pointer.
    state:          rawptr,
    on_refresh:     proc(w: ^Window),
    on:             Window_On_Proc,
    off:            Window_Off_Proc,
    input:          input.Input_State,
    queue:          [dynamic]EVENT,

    queued_moves: [dynamic][2]f32,
    mouse_path:   mouse_path.State,

    redraw_state:   redraw.State,
    frame_interval: time.Duration,
    tick_at:        time.Tick,
    input_at:       time.Tick,
    text_revision:  u64,
}

@(private, thread_local)
_active_window: ^Window

New :: proc(opts: Init_Options = DEFAULT_OPTIONS) -> ^Window {
    w := new(Window)
    fmt.println(render.RENDERER_NAME)
    w.allocator = context.allocator
    w.width = opts.width
    w.height = opts.height
    w.scale = 1
    w.queue = make([dynamic]EVENT)
    w.queued_moves = make([dynamic][2]f32)
    w.images = make([dynamic]^render.Image, w.allocator)
    events.bus_init(&w.bus)
    w.loop = eventloop.create(w.allocator)
    w.on = _window_on
    w.off = _window_off
    w.redraw_state.mode = opts.frame_mode
    w.redraw_state.dirty = true
    redraw.set_current(&w.redraw_state)

    w.platform_state = PLATFORM.create_state(context.allocator)
    PLATFORM.set_active_state(w.platform_state)
    glue := PLATFORM.init(w.platform_state, opts, context.allocator)

    w.renderer_state = render.RENDERER.create_state(context.allocator)
    render.RENDERER.set_active_state(w.renderer_state)
    render.RENDERER.init(
        w.renderer_state,
        glue,
        opts.width,
        opts.height,
        {
            vsync        = opts.vsync,
            msaa_samples = max(opts.msaa_samples, 0),
            transparent  = opts.transparent,
            retained     = opts.frame_mode == .On_Demand || opts.msaa_samples > 1,
        },
        context.allocator,
    )
    w.redraw_state.partial = opts.frame_mode == .On_Demand && render.RENDERER.retained()

    w.painter_state = painter.create_state(context.allocator)
    w.painter = painter.Painter{state = w.painter_state}
    painter.init(w.painter, context.allocator)

    w.scale = PLATFORM.content_scale()
    w.redraw_state.scale = w.scale
    w.frame_interval = _frame_interval()

    w.root = node.New()
    input.init(&w.input, w.root, &w.bus, w)
    node.freed_hook = _forget_freed_node
    input.set_clipboard_procs({get = PLATFORM.clipboard_get, set = PLATFORM.clipboard_set})
    PLATFORM.set_window_user_ptr(w.platform_state, cast(rawptr)(w))
    DROP.enable(w)
    return w
}

@(private)
_forget_freed_node :: proc(n: ^node.BaseNode) {
    if w := cast(^Window)n.window; w != nil do input.forget(&w.input, n)
}

@(private)
_push_event :: proc(w: ^Window, ev: EVENT) {
    if w != nil do append(&w.queue, ev)
}

handle :: proc(w: ^Window, ev: EVENT, queued: [][2]f32 = nil) {
    #partial switch e in ev {
    case MOUSE_MOVED:
        input.on_mouse_move(&w.input, e.x, e.y, _mouse_path_to(w, {e.x, e.y}, queued))
    case MOUSE_LEFT:
        if w.input.pressed == nil do mouse_path.forget(&w.mouse_path)
        input.on_mouse_leave(&w.input)
    case MOUSE_BUTTON:
        w.input.mouse_x, w.input.mouse_y = e.x, e.y
        if e.action == PRESS {
            _mouse_start_path(w, {e.x, e.y})
            input.on_mouse_down(&w.input, e.button, e.mods)
        } else if e.action == RELEASE {
            input.on_mouse_up(&w.input, e.button, _mouse_path_to(w, {e.x, e.y}))
        }
    case MOUSE_WHEEL:
        w.input.mouse_x, w.input.mouse_y = e.x, e.y
        input.on_wheel(&w.input, e.dx, e.dy)
    case KEY:
        if e.action == PRESS || e.action == REPEAT {
            input.on_key_down(&w.input, e.code, e.key, e.mods, e.action == REPEAT)
        } else if e.action == RELEASE {
            input.on_key_up(&w.input, e.code, e.key, e.mods)
        }
    case TYPED:
        input.on_text(&w.input, e.codepoint)
    case FOCUS_CHANGED:
        if !e.focused do input.autoscroll_stop(&w.input)
        event_type := events.WINDOW_FOCUS_EVENT if e.focused else events.WINDOW_BLUR_EVENT
        _emit_window(w, event_type)
    case TRAY:
        tray_event := e.event
        _emit_window(w, e.type, &tray_event)
    }
}

update :: proc(w: ^Window) -> bool {
    make_current(w)
    if !_continue_after_close_request(w) do return false
    telemetry.frame_begin()
    poll_start := common.profile_begin(.Poll)
    _pace(w)
    common.profile_end(.Poll, poll_start)

    if !_continue_after_close_request(w) do return false
    sync_size(w)
    input.set_context(&w.input)

    hit_test.invalidate()
    selected, selection := w.input.selection.valid, w.input.selection.range
    defer if w.input.selection.valid != selected || w.input.selection.range != selection do redraw.mark()
    input.selection_tick(&w.input, time.tick_now())
    input.autoscroll_tick(&w.input, time.tick_now())
    input.scroll_tick(&w.input, time.tick_now())
    dispatch_start := common.profile_begin(.Dispatch)
    for ev, i in w.queue {
        if move, is_move := ev.(MOUSE_MOVED); is_move && _mouse_move_follows(w.queue[i + 1:]) {
            append(&w.queued_moves, [2]f32{move.x, move.y})
            continue
        }
        handle(w, ev, w.queued_moves[:])
        clear(&w.queued_moves)
    }
    clear(&w.queue)
    input.drag_tick(&w.input, time.tick_now())
    raw_mouse.RAW_MOUSE.sync()
    mouse.publish()
    sync_click_through(w)
    common.profile_end(.Dispatch, dispatch_start)
    return true
}

@(private = "file")
_mouse_moves_to :: proc(w: ^Window, place: [2]f32, buffer: []mouse_path.Move) -> []mouse_path.Move {
    if w.platform_state == nil do return nil
    PLATFORM.set_active_state(w.platform_state)
    at, ok := PLATFORM.client_to_screen(place * w.scale)
    if !ok do return nil
    return mouse_path.moves_to(at, buffer)
}

@(private = "file")
_mouse_start_path :: proc(w: ^Window, place: [2]f32) {
    buffer: [mouse_path.REMEMBERED]mouse_path.Move
    mouse_path.start(&w.mouse_path, _mouse_moves_to(w, place, buffer[:]))
}

@(private = "file")
_mouse_path_to :: proc(w: ^Window, place: [2]f32, queued: [][2]f32 = nil) -> [][2]f32 {
    buffer: [mouse_path.REMEMBERED]mouse_path.Move
    moves := _mouse_moves_to(w, place, buffer[:])
    return mouse_path.take(&w.mouse_path, moves, place, w.scale, queued)
}

@(private = "file")
_mouse_move_follows :: proc(rest: []EVENT) -> bool {
    if len(rest) == 0 do return false
    _, is_move := rest[0].(MOUSE_MOVED)
    return is_move
}

@(private = "file")
_frame_interval :: proc() -> time.Duration {
    rate := PLATFORM.refresh_rate()
    if rate <= 0 do rate = 60
    return time.Second / time.Duration(rate)
}

// A frame that paints nothing does not wait for the display, so the wait happens
// here: one tick per display frame, or per IDLE_INTERVAL once nothing has
// happened for IDLE_AFTER.
@(private = "file")
_pace :: proc(w: ^Window) {
    s := &w.redraw_state
    if s.mode == .Continuous || ODIN_OS == .JS {
        PLATFORM.poll_events()
        if len(w.queue) > 0 do w.input_at = time.tick_now()
        return
    }

    // A shown window that just painted already waited for the display in its swap. A timed
    // wait on top of that is rounded up to the system timer period, which drops display
    // frames and makes an animation stutter. A minimized window's swap waits for nothing.
    minimized := PLATFORM.is_minimized() || !PLATFORM.is_visible()
    if !minimized && time.tick_diff(w.tick_at, s.last_paint) >= 0 {
        PLATFORM.poll_events()
        w.tick_at = time.tick_now()
        if len(w.queue) > 0 do w.input_at = w.tick_at
        return
    }

    now := time.tick_now()
    soonest := time.tick_add(w.tick_at, w.frame_interval)
    wake := soonest
    active := w.input_at if time.tick_diff(w.input_at, s.last_paint) < 0 else s.last_paint
    idle := minimized || (!redraw.dirty() && time.tick_diff(active, now) > IDLE_AFTER)
    if idle {
        wake = time.tick_add(w.tick_at, IDLE_INTERVAL)
        if due, ok := eventloop.next_due(w.loop); ok && time.tick_diff(due, wake) > 0 do wake = due
        if time.tick_diff(wake, soonest) > 0 do wake = soonest
    }
    for {
        left := time.tick_diff(time.tick_now(), wake)
        if left <= 0 do break
        PLATFORM.wait_events(time.duration_seconds(left))
        if idle && (len(w.queue) > 0 || (!minimized && redraw.dirty())) do wake = soonest
    }
    PLATFORM.poll_events()
    w.tick_at = time.tick_now()
    if len(w.queue) > 0 do w.input_at = w.tick_at
}

// block window from closing if the app refuse to close
// this got report from application layer via event bubble
@(private = "file")
_continue_after_close_request :: proc(w: ^Window) -> bool {
    if !PLATFORM.should_close() do return true
    close_request := _emit_window(w, events.WINDOW_CLOSE_REQUEST_EVENT)
    if !close_request.cancelled do return false
    PLATFORM.cancel_close()
    return true
}

make_current :: proc(w: ^Window) {
    _active_window = w
    input.set_context(&w.input)
    redraw.set_current(&w.redraw_state)
    PLATFORM.set_active_state(w.platform_state)
    render.RENDERER.set_active_state(w.renderer_state)
    render.RENDERER.make_current()
}

@(private)
scoped_current :: proc(w: ^Window) -> (prev: ^Window) {
    prev = _active_window
    make_current(w)
    return
}

@(private)
restore_current :: proc(prev: ^Window) {
    if prev != nil && prev != _active_window do make_current(prev)
}

@(private="file")
sync_size :: proc(w: ^Window) {
    nw, nh := PLATFORM.poll_size()
    next_scale := PLATFORM.content_scale()
    if nw != w.width || nh != w.height || next_scale != w.scale {
        w.width = nw
        w.height = nh
        w.scale = next_scale
        w.redraw_state.scale = next_scale
        w.frame_interval = _frame_interval()
        redraw.mark()
        render.RENDERER.resize(nw, nh)
        resize_event := events.Window_Resize_Data {
            width  = nw,
            height = nh,
            scale  = next_scale,
        }
        _emit_window(w, events.WINDOW_RESIZE_EVENT, &resize_event)
    }
}

// Called by the platform during window resize
refresh :: proc(w: ^Window) {
    prev := scoped_current(w)
    defer restore_current(prev)
    sync_size(w)
    redraw.mark()
    _emit_window(w, events.WINDOW_REFRESH_EVENT)
    if w.on_refresh != nil do w.on_refresh(w)
}

// Asks for a paint from any thread, for a change the window's own thread cannot see.
request_frame :: proc(w: ^Window) {
    if w != nil do redraw.request(&w.redraw_state)
}

frame_stats :: proc(w: ^Window) -> Frame_Stats {
    return w.redraw_state.stats if w != nil else {}
}

close :: proc(w: ^Window) {
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.request_close()
}

@(private = "file")
_window_on :: proc(
    w:        ^Window,
    type:     string,
    callback: events.Callback,
    capture := false,
    once := false,
) -> uint {
    if w == nil do return 0
    return events.on(&w.bus, type, callback, capture, once)
}

@(private = "file")
_window_off :: proc(w: ^Window, type: string, callback: events.Callback) {
    if w == nil do return
    events.off(&w.bus, type, callback)
}

@(private = "file")
_emit_window :: proc(w: ^Window, type: string, data: rawptr = nil) -> events.Event_Signal {
    signal := events.signal(type, data)
    signal.target = w
    signal.current_target = w
    signal.phase = .Target
    if w != nil do events.emit_local(&w.bus, &signal)
    return signal
}

set_title :: proc(w: ^Window, title: string) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_title(title)
}

// Screen-space position of the window's top-left corner.
get_position :: proc(w: ^Window) -> (x, y: int) {
    if w == nil do return 0, 0
    PLATFORM.set_active_state(w.platform_state)
    return PLATFORM.get_position()
}

// Moves the window. Dragging a custom title bar is this plus the cursor delta.
set_position :: proc(w: ^Window, x, y: int) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_position(x, y)
}

set_size :: proc(w: ^Window, width, height: int) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_size(width, height)
}

// Constrains interactive resizing. Logical pixels, as with set_size.
set_size_limits :: proc(w: ^Window, min_width, min_height, max_width, max_height: int) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_size_limits(min_width, min_height, max_width, max_height)
}

set_min_size :: proc(w: ^Window, width, height: int) {
    set_size_limits(w, width, height, 0, 0)
}

set_cursor :: proc(w: ^Window, shape: Cursor) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_cursor(shape)
}

minimize :: proc(w: ^Window) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    begin_self_hide(w)
    if !SHELL.minimize(w) do PLATFORM.minimize()
    end_self_hide(w)
}

is_maximized :: proc(w: ^Window) -> bool {
    if w == nil do return false
    PLATFORM.set_active_state(w.platform_state)
    return PLATFORM.is_maximized()
}

toggle_maximize :: proc(w: ^Window) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.toggle_maximize()
}

set_fullscreen :: proc(w: ^Window, fullscreen: bool) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_fullscreen(fullscreen)
}

is_fullscreen :: proc(w: ^Window) -> bool {
    if w == nil do return false
    PLATFORM.set_active_state(w.platform_state)
    return PLATFORM.is_fullscreen()
}

set_always_on_top :: proc(w: ^Window, on_top: bool) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_always_on_top(on_top)
}

is_always_on_top :: proc(w: ^Window) -> bool {
    if w == nil do return false
    PLATFORM.set_active_state(w.platform_state)
    return PLATFORM.is_always_on_top()
}

hide :: proc(w: ^Window) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    begin_self_hide(w)
    PLATFORM.set_visible(false)
    end_self_hide(w)
}

show :: proc(w: ^Window) {
    if w == nil do return
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.set_visible(true)
    request_frame(w)
}

is_visible :: proc(w: ^Window) -> bool {
    if w == nil do return false
    PLATFORM.set_active_state(w.platform_state)
    return PLATFORM.is_visible()
}

free :: proc(w: ^Window) {
    if w == nil do return
    prev := scoped_current(w)
    SHELL.forget_window(w)
    DROP.disable(w)
    disable_native_frame(w)
    if w.root != nil do w.root->free()
    painter.shutdown(w.painter)
    for image in w.images do _free_image(image, w.allocator)
    clear(&w.images)
    render.RENDERER.shutdown()
    PLATFORM.set_active_state(w.platform_state)
    PLATFORM.shutdown()
    delete(w.queue)
    delete(w.queued_moves)
    delete(w.images)
    PLATFORM.free_state(w.platform_state, w.allocator)
    render.RENDERER.free_state(w.renderer_state, w.allocator)
    painter.free_state(w.painter_state, w.allocator)
    input.destroy(&w.input)
    events.bus_destroy(&w.bus)
    eventloop.destroy(w.loop)
    redraw.destroy(&w.redraw_state)
    runtime.mem_free(w)

    if prev != w {
        restore_current(prev)
    } else {
        _active_window = nil
        input.set_context(nil)
    }
}
