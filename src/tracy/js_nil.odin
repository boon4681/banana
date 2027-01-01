#+build js
package tracy

import "core:mem"

TRACY_ENABLE    :: false
TRACY_AUTO      :: false
TRACY_CALLSTACK :: i32(0)
BACKTRACE       :: false

@(require_results)
init :: proc(app_name := "", backing := context.allocator) -> mem.Allocator {
	return backing
}

destroy :: proc() {}

ZoneCtx :: struct {}

ZoneBegin :: proc(active: bool, depth: i32, loc := #caller_location) -> ZoneCtx {
	return {}
}

ZoneName  :: proc(ctx: ZoneCtx, name: string) {}
ZoneEnd   :: proc(ctx: ZoneCtx) {}
FrameMark :: proc(name: cstring = nil) {}

IsConnected :: proc() -> bool { return false }
