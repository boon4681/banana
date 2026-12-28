#+build !js
package platform

import "base:intrinsics"
import "base:runtime"
import "core:c"
import "core:math"
import "core:strings"
import "src:core/common"
import "src:core/render"
import "src:core/events"
import "src:core/platform/raw_mouse"
import "src:core/platform/wheel"
import glfw "vendor:glfw"

@(private = "file")
DIRECTX :: render.RENDERER_NAME == "d3d11"

@(private = "file")
GLFW_State :: struct {
    handle:   glfw.WindowHandle,
    visible:  bool,
    vsync:    bool,
    windowed: [4]i32,
}

GLFW_STATE   :: GLFW_State // this is exceptional for native_frame
GLFW_RELEASE :: glfw.RELEASE
GLFW_PRESS   :: glfw.PRESS
GLFW_REPEAT  :: glfw.REPEAT

@(private = "file", thread_local)
_active: ^GLFW_State // active state for one thread multiple windows

@(private = "file")
_live_windows: int // counter for internal

when ODIN_OS == .Windows {
    foreign import _winmm "system:Winmm.lib"
    @(default_calling_convention = "system")
    foreign _winmm {
        timeBeginPeriod :: proc(uPeriod: u32) -> u32 ---
        timeEndPeriod   :: proc(uPeriod: u32) -> u32 ---
    }
}

// "c" create a memory leak cuz the heap context is not the same
// so odin free the wrong memory create segfault or memory corrupt
@(private = "file", thread_local)
_callback_context: runtime.Context

// MakeContextCurrent is a expensive, so this is a cache if the binding to the same resource.
@(private="file", thread_local)
_current_context: rawptr

@(private = "file")
_create_state :: proc(allocator: runtime.Allocator) -> rawptr {
    return new(GLFW_State, allocator)
}

@(private = "file")
_free_state :: proc(state: rawptr, allocator: runtime.Allocator) {
    if state != nil do runtime.mem_free(state, allocator)
}

@(private="file")
_get_active_state :: proc()->rawptr {
    return _active
}

@(private = "file")
_set_active_state :: proc(state: rawptr) {
    _active = cast(^GLFW_State)(state)
}

@(private = "file")
_init :: proc(
	state:     rawptr,
	opts:      Init_Options,
	allocator: runtime.Allocator,
) -> render.Render_Interface {
    _active = cast(^GLFW_State)(state)
    _active^ = {}

    if !glfw.Init() do panic("window glfw: Init failed")
    glfw.WindowHint(glfw.CONTEXT_VERSION_MAJOR, 3)
    glfw.WindowHint(glfw.CONTEXT_VERSION_MINOR, 3)
    glfw.WindowHint(glfw.OPENGL_PROFILE, glfw.OPENGL_CORE_PROFILE)
    glfw.WindowHint(glfw.OPENGL_FORWARD_COMPAT, 1)
    direct := !opts.transparent && opts.frame_mode != .On_Demand && opts.msaa_samples <= 1
    samples := i32(opts.msaa_samples) if direct && opts.msaa_samples > 1 else 0
    glfw.WindowHint(glfw.SAMPLES, samples)
    glfw.WindowHint(glfw.SRGB_CAPABLE, direct ? 1 : 0)
    glfw.WindowHint(glfw.STENCIL_BITS, direct ? 8 : 0)
    glfw.WindowHint(glfw.DEPTH_BITS, 0)
    glfw.WindowHint(glfw.DECORATED, is_decorated(opts) ? 1 : 0)
    glfw.WindowHint(glfw.TRANSPARENT_FRAMEBUFFER, opts.transparent ? 1 : 0)
    _active.visible = false
    glfw.WindowHint(glfw.VISIBLE, 0)
    glfw.WindowHint(glfw.CLIENT_API, glfw.NO_API if DIRECTX else glfw.OPENGL_API)
    _active.handle = glfw.CreateWindow(i32(opts.width), i32(opts.height), opts.title, nil, nil)
    if _active.handle == nil do panic("window glfw: CreateWindow failed")
    when ODIN_OS == .Windows && DIRECTX {
        region := CreateRectRgn(0, 0, -1, -1)
        blur := DWM_BLURBEHIND{dwFlags = 0x1 | 0x2, fEnable = 1, hRgnBlur = region} // ENABLE | BLURREGION
        DwmEnableBlurBehindWindow(glfw.GetWin32Window(_active.handle), &blur)
        DeleteObject(region)
    }
    if intrinsics.atomic_add(&_live_windows, 1) == 0 {
        when ODIN_OS == .Windows {
            timeBeginPeriod(1)
        }
    }

    return render.Render_Interface {
        state            = cast(rawptr)(_active),
        make_context     = _make_context,
        make_current     = _make_current,
        present          = _present,
        resize           = _resize,
        destroy          = _destroy,
        get_proc_address = _get_proc_address,
        native_window    = _native_window,
    }
}

@(private = "file")
_shutdown :: proc() {
    if _active == nil || _active.handle == nil do return
    glfw.SetWindowUserPointer(_active.handle, nil)
    glfw.SetWindowRefreshCallback(_active.handle, nil)
    glfw.SetWindowFocusCallback(_active.handle, nil)
    glfw.SetCursorPosCallback(_active.handle, nil)
    glfw.SetCursorEnterCallback(_active.handle, nil)
    glfw.SetMouseButtonCallback(_active.handle, nil)
    glfw.SetScrollCallback(_active.handle, nil)
    glfw.SetKeyCallback(_active.handle, nil)
    glfw.SetCharCallback(_active.handle, nil)
    glfw.MakeContextCurrent(nil)
    _current_context = nil
    glfw.DestroyWindow(_active.handle)
    _active.handle = nil
    if intrinsics.atomic_sub(&_live_windows, 1) == 1 {
        when ODIN_OS == .Windows {
            timeEndPeriod(1)
        }
        glfw.Terminate()
    }
}

@(private = "file")
_should_close :: proc() -> bool {
    if _active == nil || _active.handle == nil do panic("doesn have active glfw window")
    return cast(bool)(glfw.WindowShouldClose(_active.handle))
}

@(private = "file")
_poll_events :: proc() {
    raw_mouse.RAW_MOUSE.read()
    glfw.PollEvents()
}

@(private = "file")
_wait_events :: proc(seconds: f64) {
    raw_mouse.RAW_MOUSE.read()
    if seconds <= 0 {
        glfw.PollEvents()
        return
    }
    glfw.WaitEventsTimeout(seconds)
}

@(private = "file")
_refresh_rate :: proc() -> int {
    monitor := glfw.GetPrimaryMonitor()
    if monitor == nil do return 0
    mode := glfw.GetVideoMode(monitor)
    return int(mode.refresh_rate) if mode != nil else 0
}

@(private = "file")
_poll_size :: proc() -> (int, int) {
    w, h := glfw.GetFramebufferSize(_active.handle)
    return int(w), int(h)
}

@(private = "file")
_content_scale :: proc() -> f32 {
    sx, _ := glfw.GetWindowContentScale(_active.handle)
    return sx > 0 ? sx : 1
}

@(private = "file")
_client_to_screen :: proc(place: [2]f32) -> (at: [2]i32, ok: bool) {
    if _active == nil || _active.handle == nil do panic("window glfw: client_to_screen needs an active window")
    when ODIN_OS == .Windows {
        if glfw.GetWindowAttrib(_active.handle, glfw.VISIBLE) == 0 do return
        x, y := glfw.GetWindowPos(_active.handle)
        return {x + i32(math.round(place.x)), y + i32(math.round(place.y))}, true
    } else {
        return
    }
}

@(private = "file")
_request_close :: proc() {
    glfw.SetWindowShouldClose(_active.handle, true)
}

@(private = "file")
_cancel_close :: proc() {
    glfw.SetWindowShouldClose(_active.handle, false)
}

@(private = "file")
_set_title :: proc(title: string) {
    cs := strings.clone_to_cstring(title, context.temp_allocator)
    glfw.SetWindowTitle(_active.handle, cs)
}

@(private = "file")
_get_position :: proc() -> (x, y: int) {
    px, py := glfw.GetWindowPos(_active.handle)
    return int(px), int(py)
}

@(private = "file")
_set_position :: proc(x, y: int) {
    glfw.SetWindowPos(_active.handle, i32(x), i32(y))
}

@(private = "file")
_set_size :: proc(w, h: int) {
    glfw.SetWindowSize(_active.handle, i32(w), i32(h))
}

@(private = "file")
_set_size_limits :: proc(min_w, min_h, max_w, max_h: int) {
    if _active == nil || _active.handle == nil do return
    glfw.SetWindowSizeLimits(
        _active.handle,
        _limit(min_w),
        _limit(min_h),
        _limit(max_w),
        _limit(max_h),
    )
}

@(private = "file")
_limit :: proc(v: int) -> i32 {
    return i32(v) if v > 0 else glfw.DONT_CARE
}

@(private = "file", thread_local)
_cursors: [Cursor]glfw.CursorHandle

@(private = "file")
_set_cursor :: proc(shape: Cursor) {
    if _active == nil || _active.handle == nil do return
    mode := i32(glfw.CURSOR_HIDDEN) if shape == .None else i32(glfw.CURSOR_NORMAL)
    if glfw.GetInputMode(_active.handle, glfw.CURSOR) != mode do glfw.SetInputMode(_active.handle, glfw.CURSOR, mode)
    if shape == .None do return
    if _cursors[shape] == nil {
        glfw_shape: i32
        switch shape {
        case .None:
        case .Arrow:     glfw_shape = glfw.ARROW_CURSOR
        case .Hand:      glfw_shape = glfw.POINTING_HAND_CURSOR
        case .Text:      glfw_shape = glfw.IBEAM_CURSOR
        case .Resize_EW:   glfw_shape = glfw.RESIZE_EW_CURSOR
        case .Resize_NS:   glfw_shape = glfw.RESIZE_NS_CURSOR
        case .Resize_NWSE: glfw_shape = glfw.RESIZE_NWSE_CURSOR
        case .Resize_NESW: glfw_shape = glfw.RESIZE_NESW_CURSOR
        }
        _cursors[shape] = glfw.CreateStandardCursor(glfw_shape)
    }
    glfw.SetCursor(_active.handle, _cursors[shape])
}

@(private = "file")
_minimize :: proc() {
    glfw.IconifyWindow(_active.handle)
}

@(private = "file")
_is_maximized :: proc() -> bool {
    if _active == nil || _active.handle == nil do return false
    return glfw.GetWindowAttrib(_active.handle, glfw.MAXIMIZED) != 0
}

@(private = "file")
_is_minimized :: proc() -> bool {
    if _active == nil || _active.handle == nil do return false
    return glfw.GetWindowAttrib(_active.handle, glfw.ICONIFIED) != 0
}

@(private = "file")
_toggle_maximize :: proc() {
    if glfw.GetWindowAttrib(_active.handle, glfw.MAXIMIZED) != 0 {
        glfw.RestoreWindow(_active.handle)
    } else {
        glfw.MaximizeWindow(_active.handle)
    }
}

@(private = "file")
_is_fullscreen :: proc() -> bool {
    if _active == nil || _active.handle == nil do return false
    return glfw.GetWindowMonitor(_active.handle) != nil
}

@(private = "file")
_set_fullscreen :: proc(fullscreen: bool) {
    if _active == nil || _active.handle == nil || fullscreen == _is_fullscreen() do return
    handle := _active.handle
    if !fullscreen {
        r := _active.windowed
        glfw.SetWindowMonitor(handle, nil, r[0], r[1], r[2], r[3], glfw.DONT_CARE)
        return
    }
    monitor := _monitor_under(handle)
    if monitor == nil do return
    mode := glfw.GetVideoMode(monitor)
    if mode == nil do return
    x, y := glfw.GetWindowPos(handle)
    w, h := glfw.GetWindowSize(handle)
    _active.windowed = {x, y, w, h}
    glfw.SetWindowAttrib(handle, glfw.AUTO_ICONIFY, 0)
    glfw.SetWindowMonitor(handle, monitor, 0, 0, mode.width, mode.height, mode.refresh_rate)
}

@(private = "file")
_set_always_on_top :: proc(on_top: bool) {
    if _active == nil || _active.handle == nil do return
    glfw.SetWindowAttrib(_active.handle, glfw.FLOATING, on_top ? 1 : 0)
}

@(private = "file")
_is_always_on_top :: proc() -> bool {
    if _active == nil || _active.handle == nil do return false
    return glfw.GetWindowAttrib(_active.handle, glfw.FLOATING) != 0
}

@(private = "file")
_monitor_under :: proc(handle: glfw.WindowHandle) -> glfw.MonitorHandle {
    x, y := glfw.GetWindowPos(handle)
    w, h := glfw.GetWindowSize(handle)
    cx, cy := x + w / 2, y + h / 2
    for monitor in glfw.GetMonitors() {
        mx, my := glfw.GetMonitorPos(monitor)
        mode := glfw.GetVideoMode(monitor)
        if mode == nil do continue
        if cx >= mx && cx < mx + mode.width && cy >= my && cy < my + mode.height do return monitor
    }
    return glfw.GetPrimaryMonitor()
}

@(private = "file")
_set_visible :: proc(visible: bool) {
    if _active == nil || _active.handle == nil do return
    // first paint would show it again
    _active.visible = true
    if !visible {
        glfw.HideWindow(_active.handle)
        return
    }
    glfw.ShowWindow(_active.handle)
    if glfw.GetWindowAttrib(_active.handle, glfw.ICONIFIED) != 0 do glfw.RestoreWindow(_active.handle)
    glfw.FocusWindow(_active.handle)
}

@(private = "file")
_is_visible :: proc() -> bool {
    if _active == nil || _active.handle == nil do return false
    if !_active.visible do return true
    return glfw.GetWindowAttrib(_active.handle, glfw.VISIBLE) != 0
}

@(private = "file")
_set_window_user_ptr :: proc(state: rawptr, ptr: rawptr) {
    _callback_context = context
    _active = cast(^GLFW_State)(state)
    glfw.SetWindowUserPointer(_active.handle, ptr)
    glfw.SetWindowRefreshCallback(_active.handle, _refresh_callback)
    glfw.SetWindowFocusCallback(_active.handle, _window_focus_callback)
    glfw.SetCursorPosCallback(_active.handle, _cursor_pos_callback)
    glfw.SetCursorEnterCallback(_active.handle, _cursor_enter_callback)
    glfw.SetMouseButtonCallback(_active.handle, _mouse_button_callback)
    glfw.SetScrollCallback(_active.handle, _scroll_callback)
    glfw.SetKeyCallback(_active.handle, _key_callback)
    glfw.SetCharCallback(_active.handle, _char_callback)
}

@(private = "file")
_window_focus_callback :: proc "c" (handle: glfw.WindowHandle, focused: c.int) {
    context = _callback_context
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w != nil do _push_event(w, FOCUS_CHANGED{focused = focused != 0})
}

@(private="file")
_key_callback :: proc "c" (handle: glfw.WindowHandle, key, scancode, action, mods: c.int) {
    context = _callback_context
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w == nil do return
    _push_event(w, KEY{
        code     = _map_key(key),
        key      = _key_char(key, scancode),
        scancode = int(scancode),
        action   = int(action),
        mods     = _map_mods(mods),
    })
}

@(private="file")
_key_char :: proc(key, scancode: c.int) -> rune {
    name := glfw.GetKeyName(key, scancode)
    if len(name) == 0 do return 0
    for r in name do return r
    return 0
}

@(private="file")
_map_mods :: proc "contextless" (mods: c.int) -> events.Mods {
    out: events.Mods
    if mods & glfw.MOD_SHIFT != 0     do out += {.Shift}
    if mods & glfw.MOD_CONTROL != 0   do out += {.Ctrl}
    if mods & glfw.MOD_ALT != 0       do out += {.Alt}
    if mods & glfw.MOD_SUPER != 0     do out += {.Super}
    if mods & glfw.MOD_CAPS_LOCK != 0 do out += {.Caps_Lock}
    if mods & glfw.MOD_NUM_LOCK != 0  do out += {.Num_Lock}
    return out
}

@(private="file")
_map_key :: proc "contextless" (key: c.int) -> events.Key {
    Key :: events.Key
    switch key {
    case glfw.KEY_A ..= glfw.KEY_Z:      return Key.A + Key(key - glfw.KEY_A)
    case glfw.KEY_0 ..= glfw.KEY_9:      return Key.N0 + Key(key - glfw.KEY_0)
    case glfw.KEY_F1 ..= glfw.KEY_F12:   return Key.F1 + Key(key - glfw.KEY_F1)
    case glfw.KEY_KP_0 ..= glfw.KEY_KP_9: return Key.KP_0 + Key(key - glfw.KEY_KP_0)
    case glfw.KEY_SPACE:         return .Space
    case glfw.KEY_APOSTROPHE:    return .Apostrophe
    case glfw.KEY_COMMA:         return .Comma
    case glfw.KEY_MINUS:         return .Minus
    case glfw.KEY_PERIOD:        return .Period
    case glfw.KEY_SLASH:         return .Slash
    case glfw.KEY_SEMICOLON:     return .Semicolon
    case glfw.KEY_EQUAL:         return .Equal
    case glfw.KEY_LEFT_BRACKET:  return .Left_Bracket
    case glfw.KEY_BACKSLASH:     return .Backslash
    case glfw.KEY_RIGHT_BRACKET: return .Right_Bracket
    case glfw.KEY_GRAVE_ACCENT:  return .Grave
    case glfw.KEY_ESCAPE:        return .Escape
    case glfw.KEY_ENTER:         return .Enter
    case glfw.KEY_TAB:           return .Tab
    case glfw.KEY_BACKSPACE:     return .Backspace
    case glfw.KEY_INSERT:        return .Insert
    case glfw.KEY_DELETE:        return .Delete
    case glfw.KEY_RIGHT:         return .Right
    case glfw.KEY_LEFT:          return .Left
    case glfw.KEY_DOWN:          return .Down
    case glfw.KEY_UP:            return .Up
    case glfw.KEY_PAGE_UP:       return .Page_Up
    case glfw.KEY_PAGE_DOWN:     return .Page_Down
    case glfw.KEY_HOME:          return .Home
    case glfw.KEY_END:           return .End
    case glfw.KEY_CAPS_LOCK:     return .Caps_Lock
    case glfw.KEY_SCROLL_LOCK:   return .Scroll_Lock
    case glfw.KEY_NUM_LOCK:      return .Num_Lock
    case glfw.KEY_PRINT_SCREEN:  return .Print_Screen
    case glfw.KEY_PAUSE:         return .Pause
    case glfw.KEY_KP_DECIMAL:    return .KP_Decimal
    case glfw.KEY_KP_DIVIDE:     return .KP_Divide
    case glfw.KEY_KP_MULTIPLY:   return .KP_Multiply
    case glfw.KEY_KP_SUBTRACT:   return .KP_Subtract
    case glfw.KEY_KP_ADD:        return .KP_Add
    case glfw.KEY_KP_ENTER:      return .KP_Enter
    case glfw.KEY_KP_EQUAL:      return .KP_Equal
    case glfw.KEY_LEFT_SHIFT:    return .Left_Shift
    case glfw.KEY_LEFT_CONTROL:  return .Left_Ctrl
    case glfw.KEY_LEFT_ALT:      return .Left_Alt
    case glfw.KEY_LEFT_SUPER:    return .Left_Super
    case glfw.KEY_RIGHT_SHIFT:   return .Right_Shift
    case glfw.KEY_RIGHT_CONTROL: return .Right_Ctrl
    case glfw.KEY_RIGHT_ALT:     return .Right_Alt
    case glfw.KEY_RIGHT_SUPER:   return .Right_Super
    case glfw.KEY_MENU:          return .Menu
    }
    return .Unknown
}

@(private="file")
_char_callback :: proc "c" (handle: glfw.WindowHandle, codepoint: rune) {
    context = _callback_context
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w == nil do return
    _push_event(w, TYPED{codepoint = codepoint})
}

@(private="file")
_clipboard_get :: proc(allocator: runtime.Allocator) -> string {
    s := glfw.GetClipboardString(_active.handle)
    return strings.clone(string(s), allocator)
}

@(private="file")
_clipboard_set :: proc(text: string) {
    cs := strings.clone_to_cstring(text, context.temp_allocator)
    glfw.SetClipboardString(_active.handle, cs)
}

@(private="file")
_refresh_callback :: proc "c" (handle: glfw.WindowHandle) {
    context = _callback_context
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w != nil do refresh(w)
}

@(private="file")
_cursor_pos_callback :: proc "c" (handle: glfw.WindowHandle, xpos, ypos: f64) {
    context = _callback_context
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w == nil do return
    fb_w, fb_h := glfw.GetFramebufferSize(handle)
    win_w, win_h := glfw.GetWindowSize(handle)
    sx := win_w > 0 ? f32(fb_w) / f32(win_w) : 1.0
    sy := win_h > 0 ? f32(fb_h) / f32(win_h) : 1.0
    // Divide out the content scale so hit-testing matches node rects.
    cs, _ := glfw.GetWindowContentScale(handle)
    if cs <= 0 do cs = 1
    w.input.mouse_x = f32(xpos) * sx / cs
    w.input.mouse_y = f32(ypos) * sy / cs
    _push_event(w, MOUSE_MOVED {
        x = w.input.mouse_x,
        y = w.input.mouse_y,
    })
}

@(private="file")
_cursor_enter_callback :: proc "c" (handle: glfw.WindowHandle, entered: c.int) {
    context = _callback_context
    if entered != 0 do return
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w == nil do return
    _push_event(w, MOUSE_LEFT{})
}

@(private="file")
_mouse_button_callback :: proc "c" (handle: glfw.WindowHandle, button, action, mods: c.int) {
    context = _callback_context
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w == nil do return
    _push_event(w, MOUSE_BUTTON {
        button = int(button),
        action = int(action),
        mods   = _map_mods(mods),
        x      = w.input.mouse_x,
        y      = w.input.mouse_y,
    })
}

@(private="file")
_scroll_callback :: proc "c" (handle: glfw.WindowHandle, dx, dy: f64) {
    context = _callback_context
    w := cast(^Window)(glfw.GetWindowUserPointer(handle))
    if w == nil do return
    scale := w.scale if w.scale > 0 else 1
    scroll_dx, scroll_dy := wheel._normalize_wheel(dx, dy, f32(w.width) / scale, f32(w.height) / scale)
    _push_event(w, MOUSE_WHEEL{
        dx = scroll_dx,
        dy = scroll_dy,
        x  = w.input.mouse_x,
        y  = w.input.mouse_y,
    })
}

@(private="file")
_make_context :: proc(state: rawptr, opts: render.Init_Options) -> bool {
    s := cast(^GLFW_State)(state)
    s.vsync = opts.vsync
    when DIRECTX do return true
    glfw.MakeContextCurrent(s.handle)
    _current_context = state
    glfw.SwapInterval(opts.vsync ? 1 : 0)
    return true
}

@(private="file")
_make_current :: proc(state: rawptr) {
    when DIRECTX do return
    if _current_context == state do return
    glfw.MakeContextCurrent((cast(^GLFW_State)(state)).handle)
    _current_context = state
}

@(private="file")
_present :: proc(state: rawptr) {
    s := cast(^GLFW_State)(state)
    when DIRECTX {
        _show_once(s)
        return
    }
    swap_start := common.profile_begin(.Swap)
    glfw.SwapBuffers(s.handle)
    common.profile_end(.Swap, swap_start)
    _show_once(s)
}

@(private="file")
_show_once :: proc(s: ^GLFW_State) {
    if s.visible do return
    glfw.ShowWindow(s.handle)
    s.visible = true
}

@(private="file")
_resize :: proc(state: rawptr, w, h: i32) {}

@(private="file")
_destroy :: proc(state: rawptr) {}

@(private="file")
_native_window :: proc(state: rawptr) -> rawptr {
    when ODIN_OS == .Windows do return rawptr(glfw.GetWin32Window((cast(^GLFW_State)(state)).handle))
    else do return nil
}

when ODIN_OS == .Windows {
    foreign import dwmapi "system:Dwmapi.lib"
    foreign import gdi32 "system:Gdi32.lib"

    @(default_calling_convention = "system", private = "file")
    foreign dwmapi {
        DwmEnableBlurBehindWindow :: proc(hwnd: rawptr, bb: ^DWM_BLURBEHIND) -> i32 ---
    }

    @(default_calling_convention = "system", private = "file")
    foreign gdi32 {
        CreateRectRgn :: proc(x1, y1, x2, y2: i32) -> rawptr ---
        DeleteObject  :: proc(object: rawptr) -> i32 ---
    }

    @(private = "file")
    DWM_BLURBEHIND :: struct {
        dwFlags:                u32,
        fEnable:                i32,
        hRgnBlur:               rawptr,
        fTransitionOnMaximized: i32,
    }
}

@(private="file")
_get_proc_address :: proc(state: rawptr, name: cstring) -> rawptr {
    return glfw.GetProcAddress(name)
}

PLATFORM_GLFW :: Platform_Interface{
    create_state        = _create_state,
    free_state          = _free_state,
    get_active_state    = _get_active_state,
    set_active_state    = _set_active_state,
    init                = _init,
    shutdown            = _shutdown,
    should_close        = _should_close,
    poll_events         = _poll_events,
    wait_events         = _wait_events,
    refresh_rate        = _refresh_rate,
    poll_size           = _poll_size,
    content_scale       = _content_scale,
    client_to_screen    = _client_to_screen,
    request_close       = _request_close,
    cancel_close        = _cancel_close,
    set_title           = _set_title,
    get_position        = _get_position,
    set_position        = _set_position,
    set_size            = _set_size,
    set_size_limits     = _set_size_limits,
    set_cursor          = _set_cursor,
    minimize            = _minimize,
    is_maximized        = _is_maximized,
    is_minimized        = _is_minimized,
    toggle_maximize     = _toggle_maximize,
    set_fullscreen      = _set_fullscreen,
    is_fullscreen       = _is_fullscreen,
    set_always_on_top   = _set_always_on_top,
    is_always_on_top    = _is_always_on_top,
    set_visible         = _set_visible,
    is_visible          = _is_visible,
    set_window_user_ptr = _set_window_user_ptr,
    clipboard_get       = _clipboard_get,
    clipboard_set       = _clipboard_set,
}
