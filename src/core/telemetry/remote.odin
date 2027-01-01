package telemetry

import "base:runtime"
import "core:strings"
import "core:sync"

Frame_Sink :: proc(f: ^Frame, events: []Event, records: ^[Ledger][dynamic]Record)

frame_sink: Frame_Sink

Live_Entry :: struct {
    index: u32,
    held:  Held,
}

Remote_Tables :: struct {
    sites:     [dynamic]Site,
    owners:    [dynamic]Owner,
    census:    map[Census_Key]Held,
    bad_frees: [dynamic]Bad_Free,
    stats:     Memory_Stats,
    strings:   map[string]string,
}

@(private)
_remote: ^Remote_Tables

live_read :: proc(ledger: Ledger, out: ^[dynamic]Live_Entry) {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    clear(out)
    for index, held in _store.series[ledger].live {
        append(out, Live_Entry{index, held})
    }
}

remote_tables :: proc() -> ^Remote_Tables {
    if _remote == nil {
        _remote = new(Remote_Tables, runtime.default_allocator())
        _remote.sites = make([dynamic]Site, runtime.default_allocator())
        _remote.owners = make([dynamic]Owner, runtime.default_allocator())
        _remote.census = make(map[Census_Key]Held, runtime.default_allocator())
        _remote.bad_frees = make([dynamic]Bad_Free, runtime.default_allocator())
        _remote.strings = make(map[string]string, runtime.default_allocator())
    }
    return _remote
}

remote_drop :: proc() {
    t := _remote
    if t == nil do return
    _remote = nil
    context.allocator = runtime.default_allocator()
    for kept in t.strings do delete(kept)
    delete(t.strings)
    delete(t.sites)
    delete(t.owners)
    delete(t.census)
    delete(t.bad_frees)
    free(t)
}

remote_intern :: proc(s: string) -> string {
    t := remote_tables()
    if len(s) == 0 do return ""
    if kept, ok := t.strings[s]; ok do return kept
    kept := strings.clone(s, runtime.default_allocator())
    t.strings[kept] = kept
    return kept
}

remote_reset :: proc(live: [Ledger][]Live_Entry) {
    remote_tables()
    capture_clear()
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    context.allocator = runtime.default_allocator()
    for ledger in Ledger {
        series := &_store.series[ledger]
        clear(&series.live)
        for entry in live[ledger] do series.live[entry.index] = entry.held
    }
}

remote_store_frame :: proc(f: Frame, events: []Event, records: [Ledger][]Record) {
    frame := f
    frame.event_count = u32(len(events))
    kept: [Ledger][dynamic]Record
    for ledger in Ledger {
        kept[ledger] = make([dynamic]Record, 0, len(records[ledger]), context.temp_allocator)
        append(&kept[ledger], ..records[ledger])
    }
    sync.mutex_lock(&_store.mu)
    _store_frame(&frame, events, &kept)
    sync.mutex_unlock(&_store.mu)
}
