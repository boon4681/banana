#+build js
package asset

import "src:polyfill"

// One file being read.
Request :: struct {
    id: u32,
}

// Starts reading `path`, replacing any earlier request.
begin :: proc(r: ^Request, path: string, wake: Wake = nil, user: rawptr = nil) {
    cancel(r)
    r.id = polyfill.web_asset_open(path, polyfill.Web_Asset_Wake(wake), user)
}

// Ready and Failed are reported once. The caller then frees `data`.
poll :: proc(r: ^Request) -> (data: []byte, state: State) {
    if r.id == 0 do return nil, .Idle
    switch polyfill.web_asset_state(r.id) {
    case .Loading:
        return nil, .Loading
    case .Ready:
        ok: bool
        data, ok = polyfill.web_asset_read(r.id)
        state = .Ready if ok else .Failed
    case .Failed:
        state = .Failed
    }
    cancel(r)
    return
}

cancel :: proc(r: ^Request) {
    if r.id != 0 do polyfill.web_asset_close(r.id)
    r^ = {}
}
