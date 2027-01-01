package telemetry

import "base:runtime"
import "core:strings"
import "core:sync"

Tally :: struct {
    live_bytes:   i64,
    live_blocks:  i64,
    allocs:       u64,
    frame_allocs: u32,
    frame_frees:  u32,
    touched:      bool,
}

Site :: struct {
    location:    runtime.Source_Code_Location,
    subsystem:   Subsystem,
    using tally: Tally,
}

Owner_Kind :: enum u8 {
    None,
    Node,
    Component,
}

OWNER_SHIFT :: 4

owner_key :: proc "contextless" (owner: u32, subsystem: Subsystem) -> u32 {
    return owner << OWNER_SHIFT | u32(subsystem)
}

owner_of_key :: proc "contextless" (key: u32) -> (owner: u32, subsystem: Subsystem) {
    return key >> OWNER_SHIFT, Subsystem(key & (1 << OWNER_SHIFT - 1))
}

Owner :: struct {
    kind:        Owner_Kind,
    address:     uintptr,
    name:        string,
    key:         string,
    file:        string,
    line:        int,
    parent:      u32,
    alive:       bool,
    born:        int,
    died:        int,
    using tally: Tally,
}

Record :: struct {
    index:  u32,
    allocs: u32,
    frees:  u32,
    blocks: i32,
    bytes:  i64,
}

Memory_Stats :: struct {
    tracking:    bool,
    live_bytes:  i64,
    live_blocks: i64,
    peak_bytes:  i64,
    sites:       int,
    owners:      int,
}

BAD_FREE_SITES :: 256
RECENT_FREES   :: 2048

FORWARD_DOUBLE_FREES :: #config(BANANA_BACKTRACE, false)

Bad_Free :: struct {
    location:    runtime.Source_Code_Location,
    address:     uintptr,
    subsystem:   Subsystem,
    owner:       u32,
    thread:      int,
    main_thread: bool,
    twice:       bool,
    first_freed: runtime.Source_Code_Location,
    count:       int,
    first:       int,
    last:        int,
}

@(private)
Recent_Free :: struct {
    ptr:      rawptr,
    location: runtime.Source_Code_Location,
}

@(private)
Site_Key :: struct {
    file:   rawptr,
    line:   i32,
    column: i32,
}

@(private)
Block :: struct {
    size:  int,
    site:  u32,
    owner: u32,
}

Tracker :: struct {
    backing:     runtime.Allocator,
    mu:          sync.Mutex,
    blocks:      map[rawptr]Block,
    site_index:  map[Site_Key]u32,
    sites:       [dynamic]Site,
    owners:      [dynamic]Owner,
    owned:       map[u32]Tally,
    touched:     [Ledger][dynamic]u32,
    subsystems:  [Subsystem]i64,
    live_bytes:  i64,
    live_blocks: i64,
    peak_bytes:  i64,
    frame:       Frame_Memory,
    bad_frees:   [dynamic]Bad_Free,
    recent:      []Recent_Free,
    recent_at:   int,
    main_thread: int,
}

@(private)
_tracker: ^Tracker

@(private, thread_local)
_owner_now: u32

Pending_Component :: struct {
    name: string,
    file: string,
    line: int,
    set:  bool,
}

@(private, thread_local)
_pending: Pending_Component

tracker_init :: proc(t: ^Tracker, backing: runtime.Allocator) {
    t.backing = backing
    t.blocks = make(map[rawptr]Block, allocator = backing)
    t.site_index = make(map[Site_Key]u32, allocator = backing)
    t.sites = make([dynamic]Site, allocator = backing)
    t.owners = make([dynamic]Owner, allocator = backing)
    t.owned = make(map[u32]Tally, allocator = backing)
    append(&t.owners, Owner{name = "Unowned", alive = true})
    for &list in t.touched {
        list = make([dynamic]u32, allocator = backing)
    }
    t.bad_frees = make([dynamic]Bad_Free, allocator = backing)
    t.recent = make([]Recent_Free, RECENT_FREES, backing)
    t.main_thread = sync.current_thread_id()
    _tracker = t
}

tracker_destroy :: proc(t: ^Tracker) {
    if _tracker == t {
        _tracker = nil
    }
    for o in t.owners {
        delete(o.key, t.backing)
    }
    delete(t.blocks)
    delete(t.site_index)
    delete(t.sites)
    delete(t.owners)
    delete(t.owned)
    for list in t.touched {
        delete(list)
    }
    delete(t.bad_frees)
    delete(t.recent, t.backing)
}

tracker_allocator :: proc(t: ^Tracker) -> runtime.Allocator {
    return {procedure = _tracker_proc, data = t}
}

@(private)
_tracker_proc :: proc(
    data: rawptr,
    mode: runtime.Allocator_Mode,
    size, alignment: int,
    old_memory: rawptr,
    old_size: int,
    loc := #caller_location,
) -> ([]byte, runtime.Allocator_Error) {
    t := cast(^Tracker)data
    if mode == .Free {
        return _tracker_free(t, old_memory, old_size, loc)
    }
    result, err := t.backing.procedure(t.backing.data, mode, size, alignment, old_memory, old_size, loc)
    if err != nil {
        return result, err
    }
    switch mode {
    case .Alloc, .Alloc_Non_Zeroed:
        sync.mutex_lock(&t.mu)
        _track(t, raw_data(result), size, loc)
        sync.mutex_unlock(&t.mu)
    case .Resize, .Resize_Non_Zeroed:
        sync.mutex_lock(&t.mu)
        owner := _owner_now
        if old_memory != nil {
            if block, found := t.blocks[old_memory]; found {
                owner = block.owner
            }
            _untrack(t, old_memory)
        }
        if result != nil && size > 0 {
            _track(t, raw_data(result), size, loc, owner)
        }
        sync.mutex_unlock(&t.mu)
    case .Free_All:
        sync.mutex_lock(&t.mu)
        clear(&t.blocks)
        for &site, i in t.sites {
            site.live_bytes = 0
            site.live_blocks = 0
            _touch(t, .Sites, u32(i))
        }
        for &owner in t.owners {
            owner.live_bytes = 0
            owner.live_blocks = 0
        }
        for key, &tally in t.owned {
            tally.live_bytes = 0
            tally.live_blocks = 0
            _touch(t, .Owners, key)
        }
        t.subsystems = {}
        t.live_bytes = 0
        t.live_blocks = 0
        sync.mutex_unlock(&t.mu)
    case .Free, .Query_Features, .Query_Info:
    }
    return result, err
}

@(private)
_tracker_free :: proc(t: ^Tracker, ptr: rawptr, size: int, loc: runtime.Source_Code_Location) -> ([]byte, runtime.Allocator_Error) {
    sync.mutex_lock(&t.mu)
    defer sync.mutex_unlock(&t.mu)
    if ptr != nil && ptr not_in t.blocks {
        twice := _note_bad_free(t, ptr, loc)
        if twice && !FORWARD_DOUBLE_FREES {
            return nil, nil
        }
    }
    result, err := t.backing.procedure(t.backing.data, .Free, 0, 0, ptr, size, loc)
    if err == nil && ptr in t.blocks {
        _untrack(t, ptr)
        t.recent[t.recent_at] = {ptr = ptr, location = loc}
        t.recent_at = (t.recent_at + 1) % len(t.recent)
    }
    return result, err
}

@(private)
_note_bad_free :: proc(t: ^Tracker, ptr: rawptr, loc: runtime.Source_Code_Location) -> (twice: bool) {
    before: runtime.Source_Code_Location
    for i in 1 ..= len(t.recent) {
        recent := t.recent[(t.recent_at - i + len(t.recent)) % len(t.recent)]
        if recent.ptr == nil {
            break
        }
        if recent.ptr == ptr {
            twice = true
            before = recent.location
            break
        }
    }
    frame := frame_count()
    thread := sync.current_thread_id()
    entry := Bad_Free{
        location    = loc,
        address     = uintptr(ptr),
        subsystem   = subsystem_of(loc.file_path),
        owner       = _owner_now,
        thread      = thread,
        main_thread = thread == t.main_thread,
        twice       = twice,
        first_freed = before,
        count       = 1,
        first       = frame,
        last        = frame,
    }
    for &seen in t.bad_frees {
        if seen.location.line == loc.line && seen.location.column == loc.column && seen.twice == twice && seen.location.file_path == loc.file_path {
            entry.count = seen.count + 1
            entry.first = seen.first
            seen = entry
            return
        }
    }
    if len(t.bad_frees) < BAD_FREE_SITES {
        append(&t.bad_frees, entry)
    }
    return
}

bad_frees_read :: proc(out: ^[dynamic]Bad_Free) {
    clear(out)
    if _remote != nil {
        append(out, .._remote.bad_frees[:])
        return
    }
    t := _tracker
    if t == nil {
        return
    }
    found: [BAD_FREE_SITES]Bad_Free
    sync.mutex_lock(&t.mu)
    n := copy(found[:], t.bad_frees[:])
    sync.mutex_unlock(&t.mu)
    append(out, ..found[:n])
}

@(private)
_bad_frees_clear :: proc() {
    if _remote != nil {
        clear(&_remote.bad_frees)
        return
    }
    t := _tracker
    if t == nil {
        return
    }
    sync.mutex_lock(&t.mu)
    clear(&t.bad_frees)
    sync.mutex_unlock(&t.mu)
}

@(private)
_tally :: proc(t: ^Tracker, ledger: Ledger, index: u32) -> ^Tally {
    switch ledger {
    case .Sites:
        return &t.sites[index].tally
    case .Owners:
        if index not_in t.owned {
            t.owned[index] = {}
        }
        return &t.owned[index]
    }
    return nil
}

@(private)
_touch :: proc(t: ^Tracker, ledger: Ledger, index: u32) {
    tally := _tally(t, ledger, index)
    if !tally.touched {
        tally.touched = true
        append(&t.touched[ledger], index)
    }
}

@(private)
_gain :: proc(t: ^Tracker, ledger: Ledger, index: u32, size: int) {
    tally := _tally(t, ledger, index)
    tally.live_bytes += i64(size)
    tally.live_blocks += 1
    tally.allocs += 1
    tally.frame_allocs += 1
    _touch(t, ledger, index)
}

@(private)
_lose :: proc(t: ^Tracker, ledger: Ledger, index: u32, size: int) {
    tally := _tally(t, ledger, index)
    tally.live_bytes -= i64(size)
    tally.live_blocks -= 1
    tally.frame_frees += 1
    _touch(t, ledger, index)
}

@(private)
_track :: proc(t: ^Tracker, ptr: rawptr, size: int, loc: runtime.Source_Code_Location, owner: u32 = max(u32)) {
    if ptr == nil {
        return
    }
    if _, stale := t.blocks[ptr]; stale {
        _untrack(t, ptr)
    }
    key := Site_Key{raw_data(loc.file_path), loc.line, loc.column}
    site, known := t.site_index[key]
    if !known {
        site = u32(len(t.sites))
        append(&t.sites, Site{location = loc, subsystem = subsystem_of(loc.file_path)})
        t.site_index[key] = site
    }
    who := _owner_now if owner == max(u32) else owner
    if int(who) >= len(t.owners) {
        who = 0
    }
    t.blocks[ptr] = {size = size, site = site, owner = who}
    sub := t.sites[site].subsystem
    _gain(t, .Sites, site, size)
    _gain(t, .Owners, owner_key(who, sub), size)
    o := &t.owners[who]
    o.live_bytes += i64(size)
    o.live_blocks += 1
    o.allocs += 1
    t.subsystems[sub] += i64(size)
    t.live_bytes += i64(size)
    t.live_blocks += 1
    t.peak_bytes = max(t.peak_bytes, t.live_bytes)
    t.frame.allocs += 1
    t.frame.alloc_bytes += u64(size)
}

@(private)
_untrack :: proc(t: ^Tracker, ptr: rawptr) {
    if ptr == nil {
        return
    }
    block, found := t.blocks[ptr]
    if !found {
        return
    }
    delete_key(&t.blocks, ptr)
    sub := t.sites[block.site].subsystem
    _lose(t, .Sites, block.site, block.size)
    _lose(t, .Owners, owner_key(block.owner, sub), block.size)
    o := &t.owners[block.owner]
    o.live_bytes -= i64(block.size)
    o.live_blocks -= 1
    t.subsystems[sub] -= i64(block.size)
    t.live_bytes -= i64(block.size)
    t.live_blocks -= 1
    t.frame.frees += 1
    t.frame.free_bytes += u64(block.size)
}

memory_take_frame :: proc(records: ^[Ledger][dynamic]Record = nil) -> (m: Frame_Memory) {
    t := _tracker
    if t == nil {
        return
    }
    sync.mutex_lock(&t.mu)
    m = t.frame
    m.live_bytes = t.live_bytes
    m.live_blocks = t.live_blocks
    m.subsystems = t.subsystems
    t.frame = {}
    for ledger in Ledger {
        for i in t.touched[ledger] {
            tally := _tally(t, ledger, i)
            if records != nil {
                append(&records[ledger], Record{index = i, allocs = tally.frame_allocs, frees = tally.frame_frees, blocks = i32(tally.live_blocks), bytes = tally.live_bytes})
            }
            tally.frame_allocs = 0
            tally.frame_frees = 0
            tally.touched = false
            if ledger == .Owners && tally.live_blocks == 0 {
                delete_key(&t.owned, i)
            }
        }
        clear(&t.touched[ledger])
    }
    sync.mutex_unlock(&t.mu)
    return
}

sites_read :: proc(out: ^[dynamic]Site) {
    clear(out)
    if _remote != nil {
        append(out, .._remote.sites[:])
        return
    }
    t := _tracker
    if t == nil {
        return
    }
    sync.mutex_lock(&t.mu)
    n := len(t.sites)
    sync.mutex_unlock(&t.mu)
    resize(out, n)
    sync.mutex_lock(&t.mu)
    copy(out[:], t.sites[:])
    sync.mutex_unlock(&t.mu)
}

owners_read :: proc(out: ^[dynamic]Owner) {
    clear(out)
    if _remote != nil {
        append(out, .._remote.owners[:])
        return
    }
    t := _tracker
    if t == nil {
        return
    }
    sync.mutex_lock(&t.mu)
    n := len(t.owners)
    sync.mutex_unlock(&t.mu)
    resize(out, n)
    sync.mutex_lock(&t.mu)
    copy(out[:], t.owners[:])
    sync.mutex_unlock(&t.mu)
}

owner_born :: proc(ptr: rawptr, name: string, key := "") -> u32 {
    when !ENABLED {
        return 0
    }
    t := _tracker
    if t == nil {
        return 0
    }
    sync.mutex_lock(&t.mu)
    defer sync.mutex_unlock(&t.mu)
    id := u32(len(t.owners))
    append(&t.owners, Owner{kind = .Node, address = uintptr(ptr), name = name, key = strings.clone(key, t.backing) if key != "" else "", alive = true, born = frame_count(), died = -1})
    if block, found := &t.blocks[ptr]; found && block.owner != id {
        sub := t.sites[block.site].subsystem
        _move(t, owner_key(block.owner, sub), block.size, -1)
        _move(t, owner_key(id, sub), block.size, 1)
        from := &t.owners[block.owner]
        from.live_bytes -= i64(block.size)
        from.live_blocks -= 1
        to := &t.owners[id]
        to.live_bytes += i64(block.size)
        to.live_blocks += 1
        block.owner = id
    }
    if _pending.set {
        owner := &t.owners[id]
        owner.kind = .Component
        owner.name = _pending.name
        owner.file = _pending.file
        owner.line = _pending.line
        _pending = {}
        _owner_now = id
    }
    return id
}

owner_next_component :: proc "contextless" (name, file: string, line: int) -> (previous: u32) {
    when ENABLED {
        previous = _owner_now
        _pending = {name = name, file = file, line = line, set = true}
    }
    return
}

owner_end_component :: proc "contextless" (previous: u32) {
    when ENABLED {
        _pending = {}
        _owner_now = previous
    }
}

@(private)
_move :: proc(t: ^Tracker, key: u32, size: int, sign: i64) {
    tally := _tally(t, .Owners, key)
    tally.live_bytes += sign * i64(size)
    tally.live_blocks += sign
    _touch(t, .Owners, key)
}

owner_component :: proc(id: u32, name: string, file := "", line := 0) {
    when !ENABLED {
        return
    }
    t := _tracker
    if t == nil || id == 0 {
        return
    }
    sync.mutex_lock(&t.mu)
    if int(id) < len(t.owners) {
        t.owners[id].kind = .Component
        t.owners[id].name = name
        t.owners[id].file = file
        t.owners[id].line = line
    }
    sync.mutex_unlock(&t.mu)
}

owner_parent :: proc(id, parent: u32) {
    when !ENABLED {
        return
    }
    t := _tracker
    if t == nil || id == 0 {
        return
    }
    sync.mutex_lock(&t.mu)
    if int(id) < len(t.owners) {
        t.owners[id].parent = parent
    }
    sync.mutex_unlock(&t.mu)
}

owner_freed :: proc(id: u32) {
    when !ENABLED {
        return
    }
    t := _tracker
    if t == nil || id == 0 {
        return
    }
    sync.mutex_lock(&t.mu)
    if int(id) < len(t.owners) {
        t.owners[id].alive = false
        t.owners[id].died = frame_count()
    }
    sync.mutex_unlock(&t.mu)
}

owner_enter :: proc "contextless" (id: u32) -> (previous: u32) {
    when ENABLED {
        previous = _owner_now
        _owner_now = id
    }
    return
}

owner_leave :: proc "contextless" (previous: u32) {
    when ENABLED {
        _owner_now = previous
    }
}

Census_Key :: struct {
    owner: u32,
    site:  u32,
}

census :: proc(out: ^map[Census_Key]Held) {
    clear(out)
    if _remote != nil {
        for key, held in _remote.census do out[key] = held
        return
    }
    t := _tracker
    if t == nil {
        return
    }
    context.allocator = runtime.default_allocator()
    sync.mutex_lock(&t.mu)
    defer sync.mutex_unlock(&t.mu)
    for _, block in t.blocks {
        held := out[{block.owner, block.site}]
        held.bytes += i64(block.size)
        held.blocks += 1
        out[{block.owner, block.site}] = held
    }
}

memory_stats :: proc() -> (s: Memory_Stats) {
    if _remote != nil do return _remote.stats
    t := _tracker
    if t == nil {
        return
    }
    sync.mutex_lock(&t.mu)
    s = {
        tracking    = true,
        live_bytes  = t.live_bytes,
        live_blocks = t.live_blocks,
        peak_bytes  = t.peak_bytes,
        sites       = len(t.sites),
        owners      = len(t.owners),
    }
    sync.mutex_unlock(&t.mu)
    return
}

top_sites :: proc(out: []Site) -> (count: int) {
    t := _tracker
    if t == nil || len(out) == 0 {
        return
    }
    sync.mutex_lock(&t.mu)
    defer sync.mutex_unlock(&t.mu)
    for site in t.sites {
        if site.live_bytes <= 0 {
            continue
        }
        if count == len(out) && site.live_bytes <= out[count - 1].live_bytes {
            continue
        }
        at := count if count < len(out) else len(out) - 1
        for at > 0 && out[at - 1].live_bytes < site.live_bytes {
            if at < len(out) {
                out[at] = out[at - 1]
            }
            at -= 1
        }
        out[at] = site
        if count < len(out) {
            count += 1
        }
    }
    return
}
