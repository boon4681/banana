package telemetry

import "base:runtime"
import "core:sync"
import "core:time"

ENABLED :: #config(BANANA_TELEMETRY, false)

MAX_DEPTH        :: 64
FRAME_CHUNK      :: 4096
EVENT_CHUNK      :: 1 << 20
MAX_CHUNKS       :: 8192
MAX_FRAME_EVENTS :: EVENT_CHUNK / 4
CAPTURE_LIMIT    :: i64(2) << 30
PROCESS_SAMPLE   :: time.Duration(10 * time.Millisecond)
CHECKPOINT_EVERY :: 512

Zone :: enum u8 {
    Poll,
    Dispatch,
    Hit_Test,
    Layout,
    Paint,
    Build_Ctx,
    Node_Draw,
    Text_Draw,
    Submit,
    GPU_Wait,
    Swap,
    Color_Bitmap,
    MSDF_Glyph,
    MSDF_Generate,
    Glyph_Outline,
    Ensure_Shaped,
    Ensure_Lines,
    Auto_Min_Size,
    Yoga_Calculate,
    Cache_Rects,
    Notify_Layout,
    Node_Process,
    Inspector,
    Event_Loop,
    Signal_Flush,
    Deferred,
    Style_Flush,
    Style_Settle,
    Scroll_Update,
    Paint_Clear,
    Paint_Walk,
    Clip,
    Layer_Push,
    Layer_Pop,
    Scroll_Draw,
    Texture_Upload,
    Mesh_Upload,
    Present,
    Sticky,
    Settle_Damage,
    Release_Pins,
    Layer_Alloc,
    Style_Sync,
    Style_Cascade,
    Style_Apply,
    Style_Events,
    Font_Faces,
    Glyph_Build,
    Component,
}

Counter :: enum u8 {
    Cache_Hit,
    Miss_Valid,
    Miss_Rect_W,
    Miss_Rect_H,
    Miss_Font,
    Miss_Size,
    Miss_Weight,
    Miss_Line_H,
    Miss_Scale,
    Reline_Invalid,
    Reline_Width,
    Outline_Hit,
    Outline_Miss,
    Layout_Size_Changed,
    Layout_Scale_Changed,
    Layout_Root_Dirty,
    Layout_Settle_Again,
    Layout_Nodes,
    Layout_Scrolled,
    Deferred_Calls,
    Nodes_Freed,
    Style_Full_Restyle,
    Style_Animating,
    Style_Bindings,
    Style_State_Change,
    Style_Tree_Change,
    Style_Text_Change,
    Style_Inline_Change,
    Style_Changes,
    Style_Layout_Changes,
    Style_Applied,
    Style_Reapply,
    Layer_Slots_Live,
    Draw_Calls,
}

Event :: struct {
    start: u32,
    dur:   u32,
    zone:  Zone,
    depth: u8,
    owner: u32,
}

Zone_Total :: struct {
    ns:    u32,
    calls: u32,
}

Frame :: struct {
    index:       u64,
    start:       time.Tick,
    total:       u32,
    idle_before: u32,
    ticks:       u32,
    reason:      runtime.Source_Code_Location,
    event_first: u64,
    event_count: u32,
    ledger_first: [Ledger]u64,
    ledger_count: [Ledger]u32,
    dropped:     u32,
    zones:       [Zone]Zone_Total,
    counters:    [Counter]u32,
    memory:      Frame_Memory,
}

Frame_Memory :: struct {
    allocs:        u32,
    frees:         u32,
    alloc_bytes:   u64,
    free_bytes:    u64,
    live_bytes:    i64,
    live_blocks:   i64,
    private_bytes: u64,
    capture_bytes: i64,
    subsystems:    [Subsystem]i64,
}

Ledger :: enum u8 {
    Sites,
    Owners,
}

Held :: struct {
    bytes:  i64,
    blocks: i64,
}

Activity :: struct {
    allocs: u64,
    frees:  u64,
}

@(private)
Checkpoint :: struct {
    frame: int,
    first: [Ledger]int,
    count: [Ledger]int,
}

@(private)
Series :: struct {
    records:   [dynamic]Record,
    live:      map[u32]Held,
    snapshots: [dynamic]Indexed_Held,
}

@(private)
Indexed_Held :: struct {
    index: u32,
    held:  Held,
}

Capture_Info :: struct {
    frames:     int,
    events:     u64,
    bytes:      i64,
    reserved:   i64,
    capturing:  bool,
    limited:    bool,
    limit_hit:  bool,
    generation: u64,
}

@(private)
Recorder :: struct {
    frame:      Frame,
    events:     [dynamic]Event,
    records:    [Ledger][dynamic]Record,
    painted:    bool,
    has_reason: bool,
    depth:             int,
    open:              [MAX_DEPTH]i32,
    owner_zone_depth:  int,
    owner_zone_starts: [MAX_DEPTH]time.Tick,
    owner_zone_active: [MAX_DEPTH]bool,
    paint_end:         time.Tick,
    prev_end:   time.Tick,
    sampled_at: time.Tick,
    private:    u64,
}

@(private)
Frame_Chunk :: [FRAME_CHUNK]Frame

@(private)
Event_Chunk :: [EVENT_CHUNK]Event

@(private)
Store :: struct {
    mu:          sync.Mutex,
    frames:      [MAX_CHUNKS]^Frame_Chunk,
    events:      [MAX_CHUNKS]^Event_Chunk,
    frame_count: int,
    event_chunk: int,
    event_used:  int,
    bytes:       i64,
    reserved:    i64,
    chunk_bytes: i64,
    series:      [Ledger]Series,
    checkpoints: [dynamic]Checkpoint,
    gap:         bool,
    capturing:   bool,
    unlimited:   bool,
    limit_hit:   bool,
    generation:  u64,
}

@(private)
_store := Store {
    capturing = true,
}

@(private)
_limit_bytes := CAPTURE_LIMIT

@(private, thread_local)
_rec: ^Recorder

@(private)
_ns :: proc(from, to: time.Tick) -> u32 {
    d := time.tick_diff(from, to)
    if d <= 0 {
        return 0
    }
    return u32(min(i64(d), i64(max(u32))))
}

record_this_thread :: proc() {
    when ENABLED {
        if _rec != nil {
            return
        }
        _rec = new(Recorder, runtime.default_allocator())
        _rec.events = make([dynamic]Event, 0, 4096, runtime.default_allocator())
        for &records in _rec.records {
            records = make([dynamic]Record, 0, 256, runtime.default_allocator())
        }
        _reset(_rec, time.tick_now())
    }
}

stop_recording :: proc() {
    when ENABLED {
        if _rec == nil {
            return
        }
        delete(_rec.events)
        for records in _rec.records {
            delete(records)
        }
        free(_rec, runtime.default_allocator())
        _rec = nil
    }
}

recording :: proc() -> bool {
    when ENABLED {
        return _rec != nil
    } else {
        return false
    }
}

@(private)
_reset :: proc(r: ^Recorder, now: time.Tick) {
    f := &r.frame
    f.start = now
    f.dropped = 0
    f.zones = {}
    f.counters = {}
    clear(&r.events)
    r.depth = 0
    r.owner_zone_depth = 0
    for i in 0 ..< MAX_DEPTH {
        r.open[i] = -1
        r.owner_zone_active[i] = false
    }
}

frame_begin :: proc(at := time.Tick{}) {
    when ENABLED {
        r := _rec
        if r == nil {
            return
        }
        now := at if at != {} else time.tick_now()
        if r.painted {
            _commit(r)
        }
        r.frame.ticks += 1
        _reset(r, now)
    }
}

frame_painted :: proc(at := time.Tick{}) {
    when ENABLED {
        r := _rec
        if r == nil {
            return
        }
        r.painted = true
        r.paint_end = at if at != {} else time.tick_now()
    }
}

note_reason :: proc(loc: runtime.Source_Code_Location) {
    when ENABLED {
        r := _rec
        if r == nil || r.has_reason {
            return
        }
        r.frame.reason = loc
        r.has_reason = true
    }
}

count :: proc(c: Counter, by := 1) {
    when ENABLED {
        if r := _rec; r != nil {
            r.frame.counters[c] += u32(by)
        }
    }
}

zone_begin :: proc(zone: Zone, now: time.Tick, owner: u32 = 0) {
    when ENABLED {
        r := _rec
        if r == nil {
            return
        }
        d := r.depth
        r.depth += 1
        if d >= MAX_DEPTH {
            return
        }
        if len(r.events) >= MAX_FRAME_EVENTS {
            r.open[d] = -1
            r.frame.dropped += 1
            return
        }
        r.open[d] = i32(len(r.events))
        actual_owner := owner if owner != 0 else _owner_now
        append(&r.events, Event{start = _ns(r.frame.start, now), zone = zone, depth = u8(d), owner = actual_owner})
    }
}

owner_zone_begin :: proc(owner: u32) {
    when ENABLED {
        r := _rec
        if r == nil {
            return
        }
        d := r.owner_zone_depth
        r.owner_zone_depth += 1
        if d >= MAX_DEPTH {
            return
        }
        if owner == 0 {
            r.owner_zone_active[d] = false
            return
        }
        now := time.tick_now()
        r.owner_zone_active[d] = true
        r.owner_zone_starts[d] = now
        zone_begin(.Component, now, owner)
    }
}

owner_zone_end :: proc() {
    when ENABLED {
        r := _rec
        if r == nil || r.owner_zone_depth == 0 {
            return
        }
        r.owner_zone_depth -= 1
        d := r.owner_zone_depth
        if d >= MAX_DEPTH || !r.owner_zone_active[d] {
            return
        }
        r.owner_zone_active[d] = false
        zone_end(.Component, r.owner_zone_starts[d], time.tick_now())
    }
}

zone_end :: proc(zone: Zone, start, now: time.Tick) {
    when ENABLED {
        r := _rec
        if r == nil || r.depth == 0 {
            return
        }
        r.depth -= 1
        took := _ns(start, now)
        total := &r.frame.zones[zone]
        total.ns += took
        total.calls += 1
        d := r.depth
        if d >= MAX_DEPTH {
            return
        }
        index := r.open[d]
        if index < 0 {
            return
        }
        r.events[index].dur = took
        r.open[d] = -1
    }
}


@(private)
_commit :: proc(r: ^Recorder) {
    f := &r.frame
    f.total = _ns(f.start, r.paint_end)
    f.idle_before = _ns(r.prev_end, f.start) if r.prev_end != {} else 0
    for &records in r.records {
        clear(&records)
    }
    f.memory = memory_take_frame(&r.records)
    if r.sampled_at == {} || time.tick_diff(r.sampled_at, r.paint_end) >= PROCESS_SAMPLE {
        r.sampled_at = r.paint_end
        r.private = process_memory().private_bytes
    }
    f.memory.private_bytes = r.private
    f.event_count = u32(len(r.events))

    if frame_sink != nil do frame_sink(f, r.events[:], &r.records)

    sync.mutex_lock(&_store.mu)
    _store_frame(f, r.events[:], &r.records)
    sync.mutex_unlock(&_store.mu)

    r.prev_end = r.paint_end
    r.painted = false
    r.has_reason = false
    f.reason = {}
    f.ticks = 0
}

@(private)
_store_frame :: proc(f: ^Frame, events: []Event, records: ^[Ledger][dynamic]Record = nil) {
    s := &_store
    context.allocator = runtime.default_allocator()
    if records != nil {
        for ledger in Ledger {
            series := &s.series[ledger]
            for r in records[ledger] {
                if r.blocks == 0 && r.bytes == 0 {
                    delete_key(&series.live, r.index)
                } else {
                    series.live[r.index] = {r.bytes, i64(r.blocks)}
                }
            }
        }
    }
    if !s.capturing {
        s.gap = true
        return
    }
    checkpoint := s.gap || s.frame_count % CHECKPOINT_EVERY == 0
    cost := i64(size_of(Frame)) + i64(len(events)) * size_of(Event)
    for ledger in Ledger {
        if records != nil {
            cost += i64(len(records[ledger])) * size_of(Record)
        }
        if checkpoint {
            cost += i64(len(s.series[ledger].live)) * size_of(Indexed_Held)
        }
    }
    if !s.unlimited && s.bytes + cost > _limit_bytes {
        s.capturing = false
        s.limit_hit = true
        s.gap = true
        return
    }
    chunk := s.frame_count / FRAME_CHUNK
    if chunk >= MAX_CHUNKS {
        s.capturing = false
        s.limit_hit = true
        s.gap = true
        return
    }
    if s.frames[chunk] == nil {
        s.frames[chunk] = _chunk(Frame_Chunk)
        s.chunk_bytes += size_of(Frame_Chunk)
    }
    if s.events[s.event_chunk] == nil || s.event_used + len(events) > EVENT_CHUNK {
        if s.events[s.event_chunk] != nil {
            if s.event_chunk + 1 >= MAX_CHUNKS {
                s.capturing = false
                s.limit_hit = true
                s.gap = true
                return
            }
            s.event_chunk += 1
        }
        s.events[s.event_chunk] = _chunk(Event_Chunk)
        s.chunk_bytes += size_of(Event_Chunk)
        s.event_used = 0
    }
    f.index = u64(s.frame_count)
    point := Checkpoint{frame = s.frame_count}
    s.reserved = s.chunk_bytes + i64(cap(s.checkpoints)) * size_of(Checkpoint)
    for ledger in Ledger {
        series := &s.series[ledger]
        f.ledger_first[ledger] = u64(len(series.records))
        f.ledger_count[ledger] = 0
        if records != nil {
            f.ledger_count[ledger] = u32(len(records[ledger]))
            append(&series.records, ..records[ledger][:])
        }
        if checkpoint {
            point.first[ledger] = len(series.snapshots)
            point.count[ledger] = len(series.live)
            for index, held in series.live {
                append(&series.snapshots, Indexed_Held{index, held})
            }
        }
        s.reserved += i64(cap(series.records)) * size_of(Record) + i64(cap(series.snapshots)) * size_of(Indexed_Held)
    }
    if checkpoint {
        append(&s.checkpoints, point)
        s.gap = false
        s.reserved += size_of(Checkpoint)
    }
    f.memory.capture_bytes = s.reserved
    f.event_first = u64(s.event_chunk) * EVENT_CHUNK + u64(s.event_used)
    copy(s.events[s.event_chunk][s.event_used:], events)
    s.event_used += len(events)
    s.frames[chunk][s.frame_count % FRAME_CHUNK] = f^
    s.bytes += cost
    sync.atomic_store(&s.frame_count, s.frame_count + 1)
}

@(private)
_chunk :: proc($T: typeid) -> ^T {
    data, _ := runtime.mem_alloc_non_zeroed(size_of(T), align_of(T), runtime.default_allocator())
    return cast(^T)raw_data(data)
}

capture_set :: proc(on: bool) -> bool {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    if on && !_store.unlimited && _store.bytes >= _limit_bytes {
        _store.limit_hit = true
        return false
    }
    _store.capturing = on
    if on {
        _store.limit_hit = false
    }
    return true
}

capture_limit_set :: proc(on: bool) {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    _store.unlimited = !on
    if !on {
        _store.limit_hit = false
    }
}

capture_clear :: proc() {
    _bad_frees_clear()
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    s := &_store
    for &chunk in s.frames {
        if chunk != nil {
            free(chunk, runtime.default_allocator())
            chunk = nil
        }
    }
    for &chunk in s.events {
        if chunk != nil {
            free(chunk, runtime.default_allocator())
            chunk = nil
        }
    }
    sync.atomic_store(&s.frame_count, 0)
    s.event_chunk = 0
    s.event_used = 0
    for &series in s.series {
        delete(series.records)
        delete(series.snapshots)
        series.records = nil
        series.snapshots = nil
    }
    delete(s.checkpoints)
    s.checkpoints = nil
    s.gap = true
    s.bytes = 0
    s.reserved = 0
    s.chunk_bytes = 0
    s.limit_hit = false
    s.generation += 1
}

capture_info :: proc() -> Capture_Info {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    s := &_store
    return {
        frames     = s.frame_count,
        events     = u64(s.event_chunk) * EVENT_CHUNK + u64(s.event_used),
        bytes      = s.bytes,
        reserved   = s.reserved,
        capturing  = s.capturing,
        limited    = !s.unlimited,
        limit_hit  = s.limit_hit,
        generation = s.generation,
    }
}

frame_count :: proc() -> int {
    return sync.atomic_load(&_store.frame_count)
}

frame_at :: proc(i: int) -> ^Frame {
    return &_store.frames[i / FRAME_CHUNK][i % FRAME_CHUNK]
}

frame_events :: proc(f: ^Frame) -> []Event {
    chunk := _store.events[f.event_first / EVENT_CHUNK]
    if chunk == nil {
        return nil
    }
    at := int(f.event_first % EVENT_CHUNK)
    return chunk[at:][:f.event_count]
}

frames_written :: proc() -> u64 {
    return u64(frame_count())
}

read_frames :: proc(out: []Frame, after: u64) -> (copied: int, next: u64) {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    written := u64(_store.frame_count)
    first := min(after, written)
    last := min(written, first + u64(len(out)))
    for i := first; i < last; i += 1 {
        out[copied] = frame_at(int(i))^
        copied += 1
    }
    return copied, last
}

read_events :: proc(f: ^Frame, out: ^[dynamic]Event) -> bool {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    clear(out)
    if f.index >= u64(_store.frame_count) || frame_at(int(f.index)).event_first != f.event_first {
        return false
    }
    append(out, ..frame_events(f))
    return true
}

held_at :: proc(ledger: Ledger, frame: int, out: ^map[u32]Held) -> bool {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    s := &_store
    series := &s.series[ledger]
    clear(out)
    if frame < 0 || frame >= s.frame_count || len(s.checkpoints) == 0 {
        return false
    }
    lo, hi := 0, len(s.checkpoints) - 1
    for lo < hi {
        mid := (lo + hi + 1) / 2
        if s.checkpoints[mid].frame <= frame {
            lo = mid
        } else {
            hi = mid - 1
        }
    }
    c := s.checkpoints[lo]
    if c.frame > frame {
        return false
    }
    for e in series.snapshots[c.first[ledger]:][:c.count[ledger]] {
        out[e.index] = e.held
    }
    for i in c.frame + 1 ..= frame {
        f := frame_at(i)
        for r in series.records[f.ledger_first[ledger]:][:f.ledger_count[ledger]] {
            if r.blocks == 0 && r.bytes == 0 {
                delete_key(out, r.index)
            } else {
                out[r.index] = {r.bytes, i64(r.blocks)}
            }
        }
    }
    return true
}

activity_in :: proc(ledger: Ledger, a, b: int, out: ^map[u32]Activity) {
    sync.mutex_lock(&_store.mu)
    defer sync.mutex_unlock(&_store.mu)
    s := &_store
    series := &s.series[ledger]
    clear(out)
    for i in max(a, 0) ..= min(b, s.frame_count - 1) {
        f := frame_at(i)
        for r in series.records[f.ledger_first[ledger]:][:f.ledger_count[ledger]] {
            if r.allocs == 0 && r.frees == 0 {
                continue
            }
            a := out[r.index]
            a.allocs += u64(r.allocs)
            a.frees += u64(r.frees)
            out[r.index] = a
        }
    }
}
