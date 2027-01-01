#+build linux, darwin
package tracy

import "base:runtime"
import "core:debug/trace"
import "core:fmt"
import "core:mem"
import "core:sys/posix"

@(private)
register_crash_handler :: proc() {
	posix.signal(.SIGSEGV, proc "c" (code: posix.Signal) {
		context = runtime.default_context()

		space: [16 * mem.Kilobyte]byte
		arena: mem.Arena
		mem.arena_init(&arena, space[:])
		allocator := mem.arena_allocator(&arena)
		context.allocator = allocator
		context.temp_allocator = allocator

		fmt.eprintfln("Exception (Code: %i)", code)

		locations, err := trace.resolve(trace.capture(), allocator, allocator)
		if err != nil {
			fmt.eprintfln("Could not get backtrace: %v", err)
		} else {
			fmt.eprintln("[back trace]")
			trace.print(locations)
		}

		runtime.exit(int(code))
	})
}
