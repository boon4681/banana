#+build !js
package asset

// One file being read. Native reads it inside `begin`, so it is never Loading.
Request :: struct {
    data:  []byte,
    state: State,
}

// Starts reading `path`, replacing any earlier request.
begin :: proc(r: ^Request, path: string, wake: Wake = nil, user: rawptr = nil) {
    cancel(r)
    data, ok := read(path)
    r^ = {data, .Ready if ok else .Failed}
}

// Ready and Failed are reported once. The caller then frees `data`.
poll :: proc(r: ^Request) -> (data: []byte, state: State) {
    data, state = r.data, r.state
    r^ = {}
    return
}

cancel :: proc(r: ^Request) {
    delete(r.data)
    r^ = {}
}
