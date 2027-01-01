#+build !js
package tracy

import "core:debug/trace"
import "core:mem"

BACKTRACE :: #config(BANANA_BACKTRACE, false)

@(private = "file")
backing_allocator: mem.Allocator

@(private = "file")
profiled: Profiled_Allocator

@(private = "file")
tracked: trace.Tracking_Allocator

@(require_results)
init :: proc(app_name := "", backing := context.allocator) -> mem.Allocator {
	backing_allocator = backing
	allocator := backing

	when TRACY_ENABLE {
		profiled_allocator_init(&profiled, allocator)
		allocator = profiled_allocator(&profiled)

		SetThreadName("main")
		if app_name != "" {
			AppInfo(app_name)
		}
	}

	when BACKTRACE {
		register_crash_handler()
		trace.tracking_allocator_init(&tracked, allocator, backing)
		tracked.bad_free_callback = trace.tracking_allocator_bad_free_callback_add_to_array
		allocator = trace.tracking_allocator(&tracked)
	}

	return allocator
}

destroy :: proc() {
	when BACKTRACE {
		context.allocator = backing_allocator
		trace.tracking_allocator_print_results(&tracked)
		trace.tracking_allocator_destroy(&tracked)
	}
}
