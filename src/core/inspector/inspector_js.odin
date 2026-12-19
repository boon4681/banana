#+build js
package inspector

import "base:intrinsics"
import "base:runtime"
import "core:mem"
import "core:time"
import "src:core/platform"
import "src:core/telemetry"
import "src:core/text"
import "src:polyfill"

DEFAULT_FONTS :: []string{}

PANEL_FONT :: #load("fonts/Inter-Regular.ttf")

PANEL_URL :: "./inspector.html"

APP_HANDLE   :: u32(1)
PANEL_HANDLE :: u32(0)

Host :: struct {
    handle: u32,
    linked: bool,
    mirror: Mirror,
    out:    [dynamic]byte,
    font_fallback: bool,
    tables_at: time.Tick,
}

TABLES_EVERY :: 500 * time.Millisecond

@(private = "file")
_remote: ^Inspector

@(private = "file")
_remote_panel: ^Panel

New :: proc(app: ^platform.Window, opts: Options = {}) -> ^Inspector {
    insp := _attach_app(app, opts)
    if insp == nil do return nil
    insp.host.handle = APP_HANDLE
    _watch()
    when telemetry.ENABLED {
        telemetry.capture_set(false)
        telemetry.frame_sink = _stream_frame
    }
    polyfill.open_inspector_window(APP_HANDLE, platform.canvas_id(app), PANEL_URL)
    return insp
}

destroy :: proc(insp: ^Inspector) {
    if insp == nil do return
    if telemetry.frame_sink == _stream_frame do telemetry.frame_sink = nil
    polyfill.close_inspector_window(insp.host.handle)
    delete(insp.host.out)
    _detach_app(insp)
}

Text_Arena :: struct {
    arena: mem.Dynamic_Arena,
    ready: bool,
}

text_arena_allocator :: proc(a: ^Text_Arena) -> runtime.Allocator {
    if !a.ready {
        mem.dynamic_arena_init(&a.arena)
        a.ready = true
    }
    return mem.dynamic_arena_allocator(&a.arena)
}

text_arena_destroy :: proc(a: ^Text_Arena) {
    if a.ready do mem.dynamic_arena_destroy(&a.arena)
    a.ready = false
}

js_font_fallback :: proc(insp: ^Inspector, enabled: bool) {
    if insp == nil do return
    insp.host.font_fallback = enabled
    _send_font_fallback(insp)
}

@(private = "file")
_send_font_fallback :: proc(insp: ^Inspector) {
    if !insp.host.linked do return
    wire_encode_font_fallback(&insp.host.out, insp.host.font_fallback)
    polyfill.post_inspector_window(insp.host.handle, insp.host.out[:])
}

remote_open :: proc(opts: Options = {}) -> bool {
    if _remote != nil do return true
    insp := new(Inspector)
    insp.opts = opts
    _apply_defaults(&insp.opts)
    insp.write = new(Snapshot)
    insp.ready = new(Snapshot)
    insp.read = new(Snapshot)
    insp.host.handle = PANEL_HANDLE
    when telemetry.ENABLED do telemetry.remote_tables()
    _remote = insp
    _watch()
    _remote_panel = panel_open(insp)
    return _remote_panel != nil
}

remote_step :: proc() -> bool {
    insp, p := _remote, _remote_panel
    if insp == nil || p == nil do return false
    alive := panel_step(p)
    _host_sync(insp)
    return alive
}

@(private)
_host_sync :: proc(insp: ^Inspector) {
    host := &insp.host
    if !host.linked do return

    if state, changed := mirror_collect(insp, &host.mirror); changed {
        wire_encode_state(&host.out, state)
        polyfill.post_inspector_window(host.handle, host.out[:])
    }

    if insp.app != nil {
        if snap, fresh := acquire(insp); fresh {
            wire_encode_snapshot(&host.out, snap)
            polyfill.post_inspector_window(host.handle, host.out[:])
        }
        when telemetry.ENABLED {
            if now := time.tick_now(); host.tables_at == {} || time.tick_diff(host.tables_at, now) >= TABLES_EVERY {
                host.tables_at = now
                wire_encode_telemetry_tables(&host.out)
                polyfill.post_inspector_window(host.handle, host.out[:])
            }
        }
        return
    }

    if intrinsics.atomic_exchange(&insp.want_snapshot, 0) == 1 {
        wire_encode_want_snapshot(&host.out)
        polyfill.post_inspector_window(host.handle, host.out[:])
    }
    pending := take_commands(insp)
    for command in pending {
        wire_encode_command(&host.out, command)
        polyfill.post_inspector_window(host.handle, host.out[:])
        delete(command.value)
    }
    delete(pending)
}

@(private)
_load_panel_fonts :: proc(set: ^text.Font_Set, paths: []string) {
    text.set_register(set, PANEL_FONT)
    for path in paths do text.load_font(set, path)
}

@(private)
_env :: proc(name: string) -> string {
    return ""
}

@(private)
_capture :: proc(w: ^platform.Window, path: string) {}

@(private = "file")
_watch :: proc() {
    polyfill.watch_inspector_windows({
        opened  = _opened,
        message = _message,
        closed  = _closed,
    })
}

@(private = "file")
_inspector_of :: proc(handle: u32) -> ^Inspector {
    if handle == APP_HANDLE do return _app
    if handle == PANEL_HANDLE do return _remote
    return nil
}

@(private = "file")
_opened :: proc(handle: u32, user: rawptr) {
    insp := _inspector_of(handle)
    if insp == nil do return
    insp.host.linked = true
    insp.host.mirror = {}
    if insp.app != nil {
        insp.host.mirror.send_all = true
        intrinsics.atomic_store(&insp.want_snapshot, 1)
        intrinsics.atomic_store(&insp.panel_alive, 1)
        if insp.overlay_shown == false {
            insp.overlay_shown = true
            insp.overlay.root->style()->set_display(.Flex)
        }
        _send_font_fallback(insp)
        when telemetry.ENABLED {
            insp.host.tables_at = {}
            wire_encode_telemetry_reset(&insp.host.out)
            polyfill.post_inspector_window(insp.host.handle, insp.host.out[:])
        }
    }
}

@(private = "file")
_stream_frame :: proc(f: ^telemetry.Frame, events: []telemetry.Event, records: ^[telemetry.Ledger][dynamic]telemetry.Record) {
    insp := _app
    if insp == nil || !insp.host.linked do return
    wire_encode_telemetry_frame(&insp.host.out, f, events, records)
    polyfill.post_inspector_window(insp.host.handle, insp.host.out[:])
}

@(private = "file")
_closed :: proc(handle: u32, user: rawptr) {
    insp := _inspector_of(handle)
    if insp == nil do return
    insp.host.linked = false
    if insp.app != nil {
        intrinsics.atomic_store(&insp.pick_mode, 0)
        intrinsics.atomic_store(&insp.hover_id, Node_Id(0))
        intrinsics.atomic_store(&insp.panel_alive, 0)
    }
}

@(private = "file")
_message :: proc(handle: u32, bytes: []byte, user: rawptr) {
    insp := _inspector_of(handle)
    if insp == nil do return
    message, ok := wire_decode(bytes)
    if !ok do return
    switch m in message {
    case Wire_State:
        mirror_apply(insp, &insp.host.mirror, m)
    case Wire_Want_Snapshot:
        if insp.app != nil do intrinsics.atomic_store(&insp.want_snapshot, 1)
    case Wire_Snapshot_Bytes:
        if insp.app == nil do publish_snapshot(insp, m)
    case Command:
        if insp.app != nil do push_command(insp, m)
    case Wire_Font_Fallback:
        if insp.app == nil do text.js_font_fallback(m.enabled)
    case Wire_Telemetry:
        if insp.app == nil do wire_apply_telemetry(m)
    }
}
