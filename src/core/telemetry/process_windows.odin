#+build windows
package telemetry

import win32 "core:sys/windows"

PROCESS :: Process_Interface {
    memory = _memory,
}

@(private = "file")
_memory :: proc() -> Process_Memory {
    counters: win32.PROCESS_MEMORY_COUNTERS_EX
    counters.cb = size_of(counters)
    if !win32.GetProcessMemoryInfo(win32.GetCurrentProcess(), cast(win32.PPROCESS_MEMORY_COUNTERS)&counters, size_of(counters)) {
        return {}
    }
    return {
        known         = true,
        private_bytes = u64(counters.PrivateUsage),
        working_set   = u64(counters.WorkingSetSize),
    }
}
