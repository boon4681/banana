package asset

State :: enum {
    Idle, // no request, or its result was already taken
    Loading,
    Ready,
    Failed,
}

// Called once when a request that was Loading is done. Never called after `cancel`.
Wake :: proc(user: rawptr)
