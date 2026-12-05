package telemetry

Process_Memory :: struct {
    known:         bool,
    private_bytes: u64,
    working_set:   u64,
}

Process_Interface :: struct #all_or_none {
    memory: proc() -> Process_Memory,
}

process_memory :: proc() -> Process_Memory {
    return PROCESS.memory()
}
