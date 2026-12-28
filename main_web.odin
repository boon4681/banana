#+build js
package test

import "src:core/inspector"
import "src:core/layout"
import "src:core/platform"
import "src:core/telemetry"
import "src:core/text"

INSPECT :: #config(BANANA_INSPECTOR, false)

web_window: ^platform.Window
heap: telemetry.Tracker

main :: proc() {
	when telemetry.ENABLED {
		telemetry.tracker_init(&heap, context.allocator)
		context.allocator = telemetry.tracker_allocator(&heap)
	}
	layout.scheduler_setup()
	ui_font = text.set_create()
	text.load_font(ui_font, "./fonts/segoeui.ttf") // Latin
	text.load_font(ui_font, "./fonts/leelawui.ttf") // Thai
	text.load_font(ui_font, "./fonts/msyh.ttc") // CJK
    
	web_window = platform.New({
		title        = "Banana WebGL",
		width        = 960,
		height       = 640,
		msaa_samples = 8,
		canvas       = "banana-canvas",
		frame_mode   = .On_Demand,
	})
	build_ui(web_window.root)
	layout.awake_window(web_window)
	watch_frames(web_window)
	web_window.on_refresh = render_frame
	when INSPECT {
		devtools = inspector.New(web_window, {overlay_font = ui_font})
		inspector.js_font_fallback(devtools, true)
	}
}

@(export)
step :: proc(delta_time: f64) -> bool {
	_ = delta_time
	when telemetry.ENABLED do context.allocator = telemetry.tracker_allocator(&heap)
	if web_window == nil || !platform.update(web_window) do return false
	render_frame(web_window)
	return true
}
