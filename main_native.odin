#+build !js
package test

import "core:fmt"
import "core:os"
import "core:time"
import "src:core/common"
import "src:core/input"
import "src:core/layout"
import "src:core/platform"
import "src:core/redraw"
import "src:core/render"
import "src:core/scroll"
import "src:core/telemetry"
import "src:core/text"
import "src:ui/box"
import back "./.tools/back"
import "src:tracy"

BACKTRACE :: #config(BANANA_BACKTRACE, false)
TEMP_PLOT :: cstring("temp allocator")

main :: proc() {
    when BACKTRACE {
        back.register_segfault_handler()
        track: back.Tracking_Allocator
        back.tracking_allocator_init(&track, context.allocator)
        defer back.tracking_allocator_destroy(&track)
        context.allocator = back.tracking_allocator(&track)
        defer back.tracking_allocator_print_results(&track)
    }
    when tracy.TRACY_ENABLE {
        tracy_alloc: tracy.Profiled_Allocator
        tracy.profiled_allocator_init(&tracy_alloc, context.allocator)
        context.allocator = tracy.profiled_allocator(&tracy_alloc)

        tracy.SetThreadName("main")
        tracy.AppInfo("banana")
    }
    when telemetry.ENABLED {
        heap: telemetry.Tracker
        telemetry.tracker_init(&heap, context.allocator)
        defer telemetry.tracker_destroy(&heap)
        context.allocator = telemetry.tracker_allocator(&heap)
    }
    layout.scheduler_setup()
    defer layout.scheduler_shutdown()

    ui_font = text.set_create()
    defer text.set_destroy(ui_font)
    text.load_font(ui_font, "C:/Windows/Fonts/segoeui.ttf")
    text.load_font(ui_font, "C:/Windows/Fonts/leelawui.ttf")
    text.load_font(ui_font, "C:/Windows/Fonts/msyh.ttc")

    shot_path, scroll_shot_path, dynamic_shot_path: string
    benchmark, dynamic_benchmark, scroll_benchmark, continuous := false, false, false, false
    still := false
    probing := false
    on_demand := false
    for arg, i in os.args {
        if arg == "--shot" && i + 1 < len(os.args) do shot_path = os.args[i + 1]
        if arg == "--shot-scroll" && i + 1 < len(os.args) do scroll_shot_path = os.args[i + 1]
        if arg == "--shot-dynamic" && i + 1 < len(os.args) do dynamic_shot_path = os.args[i + 1]
        if arg == "--bench" do benchmark = true
        if arg == "--bench-dynamic" do dynamic_benchmark = true
        if arg == "--bench-scroll" do scroll_benchmark = true
        if arg == "--continuous" do continuous = true
        if arg == "--still" do still = true
        if arg == "--probe" do probing = true
        if arg == "--on-demand" do on_demand = true
    }
    measured := benchmark || dynamic_benchmark || scroll_benchmark ||
                shot_path != "" || scroll_shot_path != "" || dynamic_shot_path != ""

    MSAA :: #config(BANANA_MSAA, 8)
    window := platform.New({
        width        = 1600 if probing else 960,
        height       = 1000 if probing else 640,
        title        = "Banana layout test",
        msaa_samples = MSAA,
        vsync        = !measured,
        frame_mode   = .Continuous
    })
    defer platform.free(window)
    build_ui(window.root)
    layout.awake_window(window)

    if shot_path != "" {
        platform.update(window); render_frame(window)
        if !platform.capture(window, shot_path) do os.exit(1)
        return
    }
    if scroll_shot_path != "" {
        platform.update(window); render_frame(window)
        scroll.to(scroll_panel, 0, scroll.range(scroll_panel).y * 0.5)
        platform.update(window); render_frame(window)
        if !platform.capture(window, scroll_shot_path) do os.exit(1)
        return
    }
    if dynamic_shot_path != "" {
        stress_text->set_text(dynamic_stress_text(1))
        platform.update(window); render_frame(window)
        if !platform.capture(window, dynamic_shot_path) do os.exit(1)
        return
    }
    if benchmark || dynamic_benchmark || scroll_benchmark {
        if dynamic_benchmark do stress_text->set_text(dynamic_stress_text(0))
        for _ in 0 ..< 120 { if !platform.update(window) do return; render_frame(window) }
        start := time.tick_now(); frame_count := 3000
        for frame in 0 ..< frame_count {
            if dynamic_benchmark && frame % 60 == 0 do stress_text->set_text(dynamic_stress_text(1 + frame / 60))
            if scroll_benchmark {
                phase := f32(frame % 600) / 599
                if (frame / 600) % 2 == 1 do phase = 1 - phase
                scroll.to(scroll_panel, 0, phase * scroll.range(scroll_panel).y)
            }
            if !platform.update(window) do return
            render_frame(window)
        }
        elapsed := time.duration_seconds(time.tick_diff(start, time.tick_now()))
        name := dynamic_benchmark ? "dynamic" : (scroll_benchmark ? "scroll" : "steady")
        fmt.printfln("{} benchmark: {} frames in {:.3f}s = {:.0f} FPS ({:.3f} ms/frame)", name, frame_count, elapsed, f64(frame_count) / elapsed, elapsed * 1000 / f64(frame_count))
        return
    }
    if still {
        photo->pause()
    } else {
        watch_frames(window)
    }
    window.on_refresh = render_frame
    for platform.update(window) do render_frame(window)
}
