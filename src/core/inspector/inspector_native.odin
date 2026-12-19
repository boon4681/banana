#+build !js
package inspector

import "base:intrinsics"
import "base:runtime"
import "core:mem/virtual"
import "core:os"
import "core:sync"
import "core:thread"
import "core:time"
import "src:core/platform"
import "src:core/text"

WINDOWS_FONTS :: []string {
    "C:/Windows/Fonts/segoeui.ttf",
    "C:/Windows/Fonts/consola.ttf",
    "C:/Windows/Fonts/arial.ttf",
}

MAC_FONTS :: []string {
    "/System/Library/Fonts/SFNS.ttf",
    "/System/Library/Fonts/Helvetica.ttc",
    "/System/Library/Fonts/Supplemental/Arial.ttf",
    "/System/Library/Fonts/Menlo.ttc",
}

LINUX_FONTS :: []string {
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/TTF/DejaVuSans.ttf",
    "/usr/share/fonts/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    "/usr/share/fonts/liberation-sans/LiberationSans-Regular.ttf",
    "/usr/share/fonts/truetype/noto/NotoSans-Regular.ttf",
    "/usr/share/fonts/noto/NotoSans-Regular.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf",
}

when ODIN_OS == .Windows {
    DEFAULT_FONTS :: WINDOWS_FONTS
} else when ODIN_OS == .Darwin {
    DEFAULT_FONTS :: MAC_FONTS
} else {
    DEFAULT_FONTS :: LINUX_FONTS
}

Host :: struct {
    booted: sync.Sema,
    worker: ^thread.Thread,
}

New :: proc(app: ^platform.Window, opts: Options = {}) -> ^Inspector {
    insp := _attach_app(app, opts)
    if insp == nil do return nil

    insp.host.worker = thread.create_and_start_with_data(rawptr(insp), _panel_thread)
    if !sync.sema_wait_with_timeout(&insp.host.booted, 10 * time.Second) {
        intrinsics.atomic_store(&insp.quit, 1)
    }
    return insp
}

destroy :: proc(insp: ^Inspector) {
    if insp == nil do return
    intrinsics.atomic_store(&insp.quit, 1)
    if insp.host.worker != nil {
        thread.join(insp.host.worker)
        thread.destroy(insp.host.worker)
        insp.host.worker = nil
    }
    _detach_app(insp)
}

js_font_fallback :: proc(insp: ^Inspector, enabled: bool) {}

Text_Arena :: virtual.Arena

text_arena_allocator :: proc(a: ^Text_Arena) -> runtime.Allocator {
    return virtual.arena_allocator(a)
}

text_arena_destroy :: proc(a: ^Text_Arena) {
    virtual.arena_destroy(a)
}

@(private)
_host_sync :: proc(insp: ^Inspector) {}

@(private)
_load_panel_fonts :: proc(set: ^text.Font_Set, paths: []string) {
    for path in paths do text.load_font(set, path)
}

@(private)
_env :: proc(name: string) -> string {
    return os.get_env(name, context.temp_allocator)
}

@(private)
_capture :: proc(w: ^platform.Window, path: string) {
    platform.capture(w, path)
}

@(private)
_panel_thread :: proc(data: rawptr) {
    insp := cast(^Inspector)data
    p := panel_open(insp)
    sync.sema_post(&insp.host.booted)
    if p == nil do return
    for intrinsics.atomic_load(&insp.quit) == 0 {
        if !panel_step(p) do break
    }
    panel_close(p)
}
