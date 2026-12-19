#+build !js
package core_video

import "core:sync"
import "core:thread"
import "core:time"
import "src:core/audio"

@(private="file")
SLOT_COUNT :: 5

@(private="file")
AUDIO_WAIT :: 5 * time.Millisecond

@(private="file")
Slot_State :: enum {
    Free,
    Filling,
    Ready,
    Shown,
}

@(private="file")
Slot :: struct {
    planes:  Planes,
    bgra:    []u8,
    surface: rawptr,
    on_gpu:  bool,
    time:    f64,
    state:   Slot_State,
}

Player :: struct {
    source:  Source,
    output:  Output,
    codec:   Decoder_Interface,
    device:  rawptr,
    decoder: rawptr,
    info:    Info,
    state:   State,
    err:     Error,

    thread: ^thread.Thread,
    mutex:  sync.Mutex,
    cond:   sync.Cond,
    stop:   bool,

    slots:  [SLOT_COUNT]Slot,
    frames: int,

    sound:      ^audio.Source,
    has_device: bool,
    audio_done: bool,

    generation:   u64,
    seek_pending: bool,
    seek_to:      f64,
    drop_before:  f64,
    eos:          bool,
    stale:        bool,
    shown:        int,
    dropped:      int,

    paused:     bool,
    base:       f64,
    wall_base:  f64,
    wall_start: time.Tick,
    last_frame: f64,
    volume:     f32,
    muted:      bool,

    wake:      proc(user: rawptr),
    wake_user: rawptr,
}

player_open :: proc(source: Source, output: Output, device: rawptr = nil, wake: proc(user: rawptr) = nil, wake_user: rawptr = nil) -> ^Player {
    p := new(Player)
    p.output = output
    p.device = device if output == .Texture else nil
    switch s in source {
    case string:
        p.source = clone_string(s)
    case []u8:
        p.source = clone_bytes(s)
    }
    p.paused = true
    p.volume = 1
    p.wake = wake
    p.wake_user = wake_user
    p.wall_start = time.tick_now()
    p.thread = thread.create_and_start_with_poly_data(p, _run)
    return p
}

player_close :: proc(p: ^Player) {
    if p == nil do return
    sync.mutex_lock(&p.mutex)
    p.stop = true
    sync.cond_broadcast(&p.cond)
    sync.mutex_unlock(&p.mutex)
    thread.join(p.thread)
    thread.destroy(p.thread)
    if p.sound != nil do audio.source_destroy(p.sound)
    if p.has_device do audio.release()
    for &slot in p.slots {
        planes_delete(slot.planes)
        delete(slot.bgra)
        p.codec.release_surface(slot.surface)
    }
    switch s in p.source {
    case string:
        delete(s)
    case []u8:
        delete(s)
    }
    free(p)
}

player_state :: proc(p: ^Player) -> (State, Info, Error) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    return p.state, p.info, p.err
}

player_play :: proc(p: ^Player) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    if !p.paused do return
    p.paused = false
    p.wall_start = time.tick_now()
    if p.sound != nil do audio.source_set_paused(p.sound, false)
}

player_pause :: proc(p: ^Player) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    if p.paused do return
    p.wall_base = _clock(p)
    p.paused = true
    if p.sound != nil do audio.source_set_paused(p.sound, true)
}

player_is_paused :: proc(p: ^Player) -> bool {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    return p.paused
}

player_seek :: proc(p: ^Player, seconds: f64) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    target := max(seconds, 0)
    if p.info.duration > 0 do target = min(target, p.info.duration)
    p.generation += 1
    p.seek_pending = true
    p.seek_to = target
    p.eos = false
    p.audio_done = false
    p.base = target
    p.wall_base = target
    p.wall_start = time.tick_now()
    p.last_frame = target
    p.stale = true
    for &slot in p.slots {
        if slot.state == .Ready do slot.state = .Free
    }
    if p.sound != nil do audio.source_flush(p.sound)
    sync.cond_broadcast(&p.cond)
}

player_time :: proc(p: ^Player) -> f64 {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    return _clock(p)
}

player_set_volume :: proc(p: ^Player, volume: f32) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    p.volume = volume
    if p.sound != nil do audio.source_set_volume(p.sound, volume)
}

player_set_muted :: proc(p: ^Player, muted: bool) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    p.muted = muted
    if p.sound != nil do audio.source_set_muted(p.sound, muted)
}

player_frame :: proc(p: ^Player) -> (frame: Frame, changed: bool) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    now := _clock(p)
    shown := -1
    for slot, i in p.slots {
        if slot.state == .Shown do shown = i
    }
    pick := -1
    for slot, i in p.slots {
        if slot.state != .Ready || slot.time > now do continue
        if pick < 0 || slot.time > p.slots[pick].time do pick = i
    }
    if pick < 0 && (shown < 0 || p.stale) {
        for slot, i in p.slots {
            if slot.state != .Ready do continue
            if pick < 0 || slot.time < p.slots[pick].time do pick = i
        }
    }
    if pick < 0 {
        if shown >= 0 do return _slot_frame(&p.slots[shown]), false
        return {}, false
    }
    p.stale = false
    for &slot, i in p.slots {
        if i == pick do continue
        if slot.state == .Shown {
            slot.state = .Free
        } else if slot.state == .Ready && slot.time < p.slots[pick].time {
            slot.state = .Free
            p.dropped += 1
        }
    }
    p.shown += 1
    p.slots[pick].state = .Shown
    p.last_frame = p.slots[pick].time
    sync.cond_broadcast(&p.cond)
    return _slot_frame(&p.slots[pick]), true
}

@(private="file")
_slot_frame :: proc(slot: ^Slot) -> Frame {
    if slot.on_gpu do return Frame{surface = slot.surface}
    return Frame {
        planes = slot.planes,
        bgra   = slot.bgra,
    }
}

player_quality :: proc(p: ^Player) -> (shown, dropped: int) {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    return p.shown, p.dropped
}

player_ended :: proc(p: ^Player) -> bool {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    if !p.eos do return false
    for slot in p.slots {
        if slot.state == .Ready do return false
    }
    if p.sound != nil && !p.audio_done do return false
    return true
}

@(private="file")
_clock :: proc(p: ^Player) -> f64 {
    if p.paused do return p.wall_base
    if p.sound != nil && !p.audio_done {
        played := p.base + audio.source_seconds(p.sound)
        if p.eos && audio.source_buffered_frames(p.sound) == 0 {
            p.audio_done = true
            p.wall_base = played
            p.wall_start = time.tick_now()
        }
        return played
    }
    elapsed := time.duration_seconds(time.tick_diff(p.wall_start, time.tick_now()))
    return p.wall_base + elapsed
}

@(private="file")
_signal_wake :: proc(p: ^Player) {
    if p.wake != nil do p.wake(p.wake_user)
}

@(private="file")
_run :: proc(p: ^Player) {
    decoder, info, err := _open_decoder(p)
    sync.mutex_lock(&p.mutex)
    if err != .None {
        p.state = .Failed
        p.err = err
        sync.mutex_unlock(&p.mutex)
        _signal_wake(p)
        return
    }
    p.decoder = decoder
    p.info = info
    if info.has_video {
        for &slot in p.slots {
            switch p.output {
            case .BGRA:
                slot.bgra = make([]u8, info.width * info.height * 4)
            case .NV12:
                slot.planes = planes_make(info.width, info.height)
            case .Texture:
            }
        }
    }
    if info.has_audio {
        if audio.acquire() {
            p.has_device = true
            p.sound = audio.source_create(info.channels, info.sample_rate)
            if p.sound != nil {
                audio.source_set_paused(p.sound, p.paused)
                audio.source_set_volume(p.sound, p.volume)
                audio.source_set_muted(p.sound, p.muted)
            }
        } else {
            p.err = .Audio_Device_Failed
        }
    }
    p.state = .Ready
    sync.mutex_unlock(&p.mutex)
    _signal_wake(p)

    scratch := planes_make(info.width, info.height)
    defer planes_delete(scratch)
    for {
        sync.mutex_lock(&p.mutex)
        for !p.stop && p.eos && !p.seek_pending {
            sync.cond_wait(&p.cond, &p.mutex)
        }
        if p.stop {
            sync.mutex_unlock(&p.mutex)
            break
        }
        if p.seek_pending {
            p.seek_pending = false
            p.drop_before = p.seek_to
            target := p.seek_to
            sync.mutex_unlock(&p.mutex)
            p.codec.seek(decoder, target)
            sync.mutex_lock(&p.mutex)
        }
        generation := p.generation
        drop_before := p.drop_before
        sync.mutex_unlock(&p.mutex)

        packet: Packet
        if p.codec.read(decoder, scratch, &packet) != .None {
            packet.kind = .End
        }
        switch packet.kind {
        case .None:
        case .End:
            sync.mutex_lock(&p.mutex)
            if generation == p.generation do p.eos = true
            sync.mutex_unlock(&p.mutex)
            _signal_wake(p)
        case .Video:
            if packet.time + 0.001 < drop_before do continue
            _push_frame(p, scratch, &packet, generation)
            _signal_wake(p)
        case .Audio:
            _push_audio(p, packet, generation, drop_before)
        }
    }
    p.codec.close(decoder)
}

@(private="file")
_push_frame :: proc(p: ^Player, decoded: Planes, packet: ^Packet, generation: u64) {
    slot := _claim_slot(p, generation)
    if slot == nil do return
    filled := true
    switch {
    case packet.surface != nil:
        filled = p.codec.copy_surface(p.decoder, packet, &slot.surface)
        slot.on_gpu = true
    case p.output == .BGRA:
        nv12_to_bgra(decoded, p.info.width, p.info.height, p.info.color_matrix, slot.bgra)
    case:
        if slot.planes.y == nil do slot.planes = planes_make(p.info.width, p.info.height)
        copy(slot.planes.y, decoded.y)
        copy(slot.planes.uv, decoded.uv)
        slot.on_gpu = false
    }
    at := packet.time
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    if !filled || generation != p.generation {
        slot.state = .Free
        return
    }
    slot.time = at
    slot.state = .Ready
}

@(private="file")
_claim_slot :: proc(p: ^Player, generation: u64) -> ^Slot {
    sync.mutex_lock(&p.mutex)
    defer sync.mutex_unlock(&p.mutex)
    for {
        if p.stop || generation != p.generation do return nil
        for &slot in p.slots {
            if slot.state != .Free do continue
            slot.state = .Filling
            return &slot
        }
        sync.cond_wait(&p.cond, &p.mutex)
    }
}

@(private="file")
_push_audio :: proc(p: ^Player, packet: Packet, generation: u64, drop_before: f64) {
    if p.sound == nil do return
    samples := packet.samples
    channels := p.sound.channels
    if packet.time < drop_before {
        skip := int((drop_before - packet.time) * f64(p.sound.sample_rate)) * channels
        if skip >= len(samples) do return
        samples = samples[skip:]
    }
    for len(samples) > 0 {
        sync.mutex_lock(&p.mutex)
        if p.stop || generation != p.generation {
            sync.mutex_unlock(&p.mutex)
            return
        }
        taken := audio.source_write(p.sound, samples)
        samples = samples[taken:]
        if len(samples) > 0 {
            sync.cond_wait_with_timeout(&p.cond, &p.mutex, AUDIO_WAIT)
        }
        sync.mutex_unlock(&p.mutex)
    }
}

@(private="file")
clone_string :: proc(s: string) -> string {
    out := make([]u8, len(s))
    copy(out, s)
    return string(out)
}

@(private="file")
clone_bytes :: proc(b: []u8) -> []u8 {
    out := make([]u8, len(b))
    copy(out, b)
    return out
}

@(private="file")
_open_decoder :: proc(p: ^Player) -> (decoder: rawptr, info: Info, err: Error) {
    err = .Unsupported_Codec
    for codec in DECODERS {
        candidate, candidate_info, candidate_err := codec.open(p.source, p.device)
        if candidate_err != .None {
            if decoder == nil do err = candidate_err
            continue
        }
        if decoder != nil {
            if !candidate_info.has_video {
                codec.close(candidate)
                continue
            }
            p.codec.close(decoder)
        }
        decoder, info, err = candidate, candidate_info, .None
        p.codec = codec
        if info.has_video do break
    }
    return
}
