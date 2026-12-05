#+build !windows
package telemetry

PROCESS :: Process_Interface {
    memory = proc() -> Process_Memory {
        return {}
    },
}
