package inspector

import "base:runtime"
import "core:mem"
import "src:core/telemetry"

Wire_Telemetry :: struct {
    kind: Wire_Kind,
    body: []byte,
}

@(private = "file")
_put_str :: proc(out: ^[dynamic]byte, s: string) {
    _put(out, u32(len(s)))
    append(out, s)
}

@(private = "file")
_take_str :: proc(bytes: ^[]byte) -> (s: string, ok: bool) {
    n := _take(bytes, u32) or_return
    if len(bytes) < int(n) do return
    s = telemetry.remote_intern(string(bytes[:n]))
    bytes^ = bytes[n:]
    return s, true
}

@(private = "file")
_put_slice :: proc(out: ^[dynamic]byte, items: []$T) {
    _put(out, u32(len(items)))
    append(out, ..mem.slice_to_bytes(items))
}

@(private = "file")
_take_slice :: proc(bytes: ^[]byte, $T: typeid) -> (items: []T, ok: bool) {
    n := int(_take(bytes, u32) or_return)
    size := n * size_of(T)
    if len(bytes) < size do return
    items = make([]T, n, context.temp_allocator)
    if size > 0 do mem.copy(raw_data(items), raw_data(bytes^), size)
    bytes^ = bytes[size:]
    return items, true
}

@(private = "file")
_put_location :: proc(out: ^[dynamic]byte, loc: runtime.Source_Code_Location) {
    _put_str(out, loc.file_path)
    _put_str(out, loc.procedure)
    _put(out, loc.line)
    _put(out, loc.column)
}

@(private = "file")
_take_location :: proc(bytes: ^[]byte) -> (loc: runtime.Source_Code_Location, ok: bool) {
    loc.file_path = _take_str(bytes) or_return
    loc.procedure = _take_str(bytes) or_return
    loc.line = _take(bytes, i32) or_return
    loc.column = _take(bytes, i32) or_return
    return loc, true
}

wire_encode_telemetry_reset :: proc(out: ^[dynamic]byte) {
    _begin(out, .Telemetry_Reset)
    live := make([dynamic]telemetry.Live_Entry, context.temp_allocator)
    for ledger in telemetry.Ledger {
        telemetry.live_read(ledger, &live)
        _put_slice(out, live[:])
    }
}

wire_encode_telemetry_frame :: proc(out: ^[dynamic]byte, f: ^telemetry.Frame, events: []telemetry.Event, records: ^[telemetry.Ledger][dynamic]telemetry.Record) {
    _begin(out, .Telemetry_Frame)
    frame := f^
    frame.reason = {}
    _put(out, frame)
    _put_location(out, f.reason)
    _put_slice(out, events)
    for ledger in telemetry.Ledger do _put_slice(out, records[ledger][:])
}

wire_encode_telemetry_tables :: proc(out: ^[dynamic]byte) {
    _begin(out, .Telemetry_Tables)
    _put(out, telemetry.memory_stats())

    sites := make([dynamic]telemetry.Site, context.temp_allocator)
    telemetry.sites_read(&sites)
    _put(out, u32(len(sites)))
    for site in sites {
        _put_location(out, site.location)
        _put(out, site.subsystem)
        _put(out, site.tally)
    }

    owners := make([dynamic]telemetry.Owner, context.temp_allocator)
    telemetry.owners_read(&owners)
    _put(out, u32(len(owners)))
    for owner in owners {
        _put(out, owner.kind)
        _put(out, u64(owner.address))
        _put_str(out, owner.name)
        _put_str(out, owner.key)
        _put_str(out, owner.file)
        _put(out, i64(owner.line))
        _put(out, owner.parent)
        _put(out, owner.alive)
        _put(out, i64(owner.born))
        _put(out, i64(owner.died))
        _put(out, owner.tally)
    }

    held := make(map[telemetry.Census_Key]telemetry.Held, allocator = context.temp_allocator)
    telemetry.census(&held)
    _put(out, u32(len(held)))
    for key, value in held {
        _put(out, key)
        _put(out, value)
    }

    bad := make([dynamic]telemetry.Bad_Free, context.temp_allocator)
    telemetry.bad_frees_read(&bad)
    _put(out, u32(len(bad)))
    for entry in bad {
        _put_location(out, entry.location)
        _put_location(out, entry.first_freed)
        _put(out, u64(entry.address))
        _put(out, entry.subsystem)
        _put(out, entry.owner)
        _put(out, i64(entry.thread))
        _put(out, entry.main_thread)
        _put(out, entry.twice)
        _put(out, i64(entry.count))
        _put(out, i64(entry.first))
        _put(out, i64(entry.last))
    }
}

wire_apply_telemetry :: proc(m: Wire_Telemetry) -> bool {
    rest := m.body
    switch m.kind {
    case .Telemetry_Reset:
        live: [telemetry.Ledger][]telemetry.Live_Entry
        for ledger in telemetry.Ledger do live[ledger] = _take_slice(&rest, telemetry.Live_Entry) or_return
        telemetry.remote_reset(live)
    case .Telemetry_Frame:
        frame := _take(&rest, telemetry.Frame) or_return
        frame.reason = _take_location(&rest) or_return
        events := _take_slice(&rest, telemetry.Event) or_return
        records: [telemetry.Ledger][]telemetry.Record
        for ledger in telemetry.Ledger do records[ledger] = _take_slice(&rest, telemetry.Record) or_return
        telemetry.remote_store_frame(frame, events, records)
    case .Telemetry_Tables:
        tables := telemetry.remote_tables()
        stats := _take(&rest, telemetry.Memory_Stats) or_return

        site_count := _take(&rest, u32) or_return
        clear(&tables.sites)
        for _ in 0 ..< site_count {
            site: telemetry.Site
            site.location = _take_location(&rest) or_return
            site.subsystem = _take(&rest, telemetry.Subsystem) or_return
            site.tally = _take(&rest, telemetry.Tally) or_return
            append(&tables.sites, site)
        }

        owner_count := _take(&rest, u32) or_return
        clear(&tables.owners)
        for _ in 0 ..< owner_count {
            owner: telemetry.Owner
            owner.kind = _take(&rest, telemetry.Owner_Kind) or_return
            owner.address = uintptr(_take(&rest, u64) or_return)
            owner.name = _take_str(&rest) or_return
            owner.key = _take_str(&rest) or_return
            owner.file = _take_str(&rest) or_return
            owner.line = int(_take(&rest, i64) or_return)
            owner.parent = _take(&rest, u32) or_return
            owner.alive = _take(&rest, bool) or_return
            owner.born = int(_take(&rest, i64) or_return)
            owner.died = int(_take(&rest, i64) or_return)
            owner.tally = _take(&rest, telemetry.Tally) or_return
            append(&tables.owners, owner)
        }

        census_count := _take(&rest, u32) or_return
        clear(&tables.census)
        for _ in 0 ..< census_count {
            key := _take(&rest, telemetry.Census_Key) or_return
            tables.census[key] = _take(&rest, telemetry.Held) or_return
        }

        bad_count := _take(&rest, u32) or_return
        clear(&tables.bad_frees)
        for _ in 0 ..< bad_count {
            entry: telemetry.Bad_Free
            entry.location = _take_location(&rest) or_return
            entry.first_freed = _take_location(&rest) or_return
            entry.address = uintptr(_take(&rest, u64) or_return)
            entry.subsystem = _take(&rest, telemetry.Subsystem) or_return
            entry.owner = _take(&rest, u32) or_return
            entry.thread = int(_take(&rest, i64) or_return)
            entry.main_thread = _take(&rest, bool) or_return
            entry.twice = _take(&rest, bool) or_return
            entry.count = int(_take(&rest, i64) or_return)
            entry.first = int(_take(&rest, i64) or_return)
            entry.last = int(_take(&rest, i64) or_return)
            append(&tables.bad_frees, entry)
        }
        tables.stats = stats
    case .State, .Want_Snapshot, .Snapshot, .Command, .Font_Fallback:
        return false
    }
    return len(rest) == 0
}
