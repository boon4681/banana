package tracy

import "base:runtime"
import "core:debug/trace"
import "core:fmt"
import "core:mem"
import win "core:sys/windows"

@(private)
register_crash_handler :: proc() {
	win.SetUnhandledExceptionFilter(proc "stdcall" (info: ^win.EXCEPTION_POINTERS) -> win.LONG {
		context = runtime.default_context()

		space: [16 * mem.Kilobyte]byte
		arena: mem.Arena
		mem.arena_init(&arena, space[:])
		allocator := mem.arena_allocator(&arena)
		context.allocator = allocator
		context.temp_allocator = allocator

		if info.ExceptionRecord != nil {
			fmt.eprintfln(
				"Exception (Type: %x, Flags: %x)",
				info.ExceptionRecord.ExceptionCode,
				info.ExceptionRecord.ExceptionFlags,
			)
		}

		locations, err := trace.resolve(trace.capture(), allocator, allocator)
		if err != nil {
			fmt.eprintfln("Could not get backtrace: %v", err)
			return win.EXCEPTION_CONTINUE_SEARCH
		}

		fmt.eprintln("[back trace]")
		trace.print(locations)

		return win.EXCEPTION_CONTINUE_SEARCH
	})
}
