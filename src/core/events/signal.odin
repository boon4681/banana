package events;

Phase :: enum {
    None,
    Capture, // root -> target
    Target,
    Bubble, // target -> root
}

Event_Signal :: struct {
    type:                          string,
    target:                        rawptr, // ^Node
    current_target:                rawptr, // ^Node
    phase:                         Phase,
    cancelled:                     bool, // preventDefault
    propagation_stopped:           bool, // stopPropagation
    immediate_propagation_stopped: bool, // stopImmediatePropagation
    data:                          rawptr,

    prevent_default:            proc(self: ^Event_Signal),
    stop_propagation:           proc(self: ^Event_Signal),
    stop_immediate_propagation: proc(self: ^Event_Signal),
}

signal :: proc(type: string, data: rawptr = nil) -> Event_Signal {
    return {
        type                       = type,
        data                       = data,
        prevent_default            = prevent_default,
        stop_propagation           = stop_propagation,
        stop_immediate_propagation = stop_immediate_propagation,
    }
}

stop_propagation :: proc(s: ^Event_Signal) {
    s.propagation_stopped = true
}

stop_immediate_propagation :: proc(s: ^Event_Signal) {
    s.propagation_stopped = true
    s.immediate_propagation_stopped = true
}

prevent_default :: proc(s: ^Event_Signal) {
    s.cancelled = true
}
