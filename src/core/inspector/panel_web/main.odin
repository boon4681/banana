#+build js
package inspector_panel_web

import "src:core/inspector"

main :: proc() {
    inspector.remote_open()
}

@(export)
step :: proc(delta_time: f64) -> bool {
    _ = delta_time
    return inspector.remote_step()
}
