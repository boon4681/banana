#+build !js
package audio

import "base:runtime"
import "core:sync"
import ma "vendor:miniaudio"

DEVICE_CHANNELS :: 2

@(private="file")
SCRATCH_FRAMES :: 1024

Source :: struct {
    channels:    int,
    sample_rate: int,
    ring:        []f32,
    read_at:     u64,
    write_at:    u64,
    consumed:    u64,
    volume:      f32,
    muted:       bool,
    paused:      bool,
    converter:   ma.data_converter,
}

@(private="file")
_State :: struct {
    device:  ma.device,
    mutex:   sync.Mutex,
    sources: [dynamic]^Source,
    refs:    int,
    running: bool,
    scratch: [SCRATCH_FRAMES * DEVICE_CHANNELS]f32,
}

@(private="file")
_state: _State

acquire :: proc() -> bool {
    sync.mutex_lock(&_state.mutex)
    defer sync.mutex_unlock(&_state.mutex)
    if _state.refs > 0 {
        _state.refs += 1
        return true
    }
    config := ma.device_config_init(.playback)
    config.playback.format = .f32
    config.playback.channels = DEVICE_CHANNELS
    config.dataCallback = _on_data
    if ma.device_init(nil, &config, &_state.device) != .SUCCESS {
        return false
    }
    if ma.device_start(&_state.device) != .SUCCESS {
        ma.device_uninit(&_state.device)
        return false
    }
    _state.refs = 1
    _state.running = true
    return true
}

release :: proc() {
    sync.mutex_lock(&_state.mutex)
    if _state.refs == 0 {
        sync.mutex_unlock(&_state.mutex)
        return
    }
    _state.refs -= 1
    stop := _state.refs == 0
    if stop do _state.running = false
    sync.mutex_unlock(&_state.mutex)
    if stop {
        ma.device_uninit(&_state.device)
        delete(_state.sources)
        _state.sources = nil
    }
}

device_rate :: proc() -> int {
    return int(_state.device.sampleRate)
}

source_create :: proc(channels, sample_rate: int, seconds: f64 = 1) -> ^Source {
    if channels <= 0 || sample_rate <= 0 do return nil
    if !_state.running do return nil
    s := new(Source)
    s.channels = channels
    s.sample_rate = sample_rate
    s.volume = 1
    s.ring = make([]f32, max(int(seconds * f64(sample_rate)), SCRATCH_FRAMES) * channels)
    config := ma.data_converter_config_init(
        .f32,
        .f32,
        u32(channels),
        DEVICE_CHANNELS,
        u32(sample_rate),
        _state.device.sampleRate,
    )
    if ma.data_converter_init(&config, nil, &s.converter) != .SUCCESS {
        delete(s.ring)
        free(s)
        return nil
    }
    sync.mutex_lock(&_state.mutex)
    append(&_state.sources, s)
    sync.mutex_unlock(&_state.mutex)
    return s
}

source_destroy :: proc(s: ^Source) {
    if s == nil do return
    sync.mutex_lock(&_state.mutex)
    for other, i in _state.sources {
        if other == s {
            ordered_remove(&_state.sources, i)
            break
        }
    }
    sync.mutex_unlock(&_state.mutex)
    ma.data_converter_uninit(&s.converter, nil)
    delete(s.ring)
    free(s)
}

source_free_frames :: proc(s: ^Source) -> int {
    used := sync.atomic_load(&s.write_at) - sync.atomic_load(&s.read_at)
    return (len(s.ring) - int(used)) / s.channels
}

source_buffered_frames :: proc(s: ^Source) -> int {
    used := sync.atomic_load(&s.write_at) - sync.atomic_load(&s.read_at)
    return int(used) / s.channels
}

source_write :: proc(s: ^Source, samples: []f32) -> int {
    if s == nil do return 0
    frames := min(len(samples) / s.channels, source_free_frames(s))
    count := frames * s.channels
    at := sync.atomic_load(&s.write_at)
    cap := u64(len(s.ring))
    for i in 0 ..< count {
        s.ring[(at + u64(i)) % cap] = samples[i]
    }
    sync.atomic_store(&s.write_at, at + u64(count))
    return count
}

source_seconds :: proc(s: ^Source) -> f64 {
    if s == nil do return 0
    played := f64(sync.atomic_load(&s.consumed)) / f64(s.sample_rate)
    return max(played - _latency(), 0)
}

source_flush :: proc(s: ^Source) {
    if s == nil do return
    sync.mutex_lock(&_state.mutex)
    defer sync.mutex_unlock(&_state.mutex)
    sync.atomic_store(&s.read_at, sync.atomic_load(&s.write_at))
    sync.atomic_store(&s.consumed, 0)
    ma.data_converter_reset(&s.converter)
}

source_set_volume :: proc(s: ^Source, volume: f32) {
    if s == nil do return
    sync.mutex_lock(&_state.mutex)
    s.volume = clamp(volume, 0, 1)
    sync.mutex_unlock(&_state.mutex)
}

source_set_muted :: proc(s: ^Source, muted: bool) {
    if s == nil do return
    sync.mutex_lock(&_state.mutex)
    s.muted = muted
    sync.mutex_unlock(&_state.mutex)
}

source_set_paused :: proc(s: ^Source, paused: bool) {
    if s == nil do return
    sync.mutex_lock(&_state.mutex)
    s.paused = paused
    sync.mutex_unlock(&_state.mutex)
}

@(private="file")
_latency :: proc() -> f64 {
    rate := _state.device.sampleRate
    if rate == 0 do return 0
    frames := _state.device.playback.internalPeriodSizeInFrames * _state.device.playback.internalPeriods
    return f64(frames) / f64(rate)
}

@(private="file")
_on_data :: proc "c" (device: ^ma.device, output, input: rawptr, frame_count: u32) {
    context = runtime.default_context()
    if !sync.mutex_try_lock(&_state.mutex) do return
    defer sync.mutex_unlock(&_state.mutex)

    out := ([^]f32)(output)[:frame_count * DEVICE_CHANNELS]
    for s in _state.sources {
        if s.paused do continue
        gain := s.muted ? 0 : s.volume
        done := 0
        for done < int(frame_count) {
            produced := _convert(s, min(int(frame_count) - done, SCRATCH_FRAMES))
            if produced == 0 do break
            base := done * DEVICE_CHANNELS
            for i in 0 ..< produced * DEVICE_CHANNELS {
                out[base + i] += _state.scratch[i] * gain
            }
            done += produced
        }
    }
}

@(private="file")
_convert :: proc(s: ^Source, want: int) -> int {
    read := sync.atomic_load(&s.read_at)
    available := int(sync.atomic_load(&s.write_at) - read) / s.channels
    if available == 0 do return 0
    cap := len(s.ring)
    start := int(read % u64(cap))
    contiguous := min(available, (cap - start) / s.channels)

    frames_in := u64(contiguous)
    frames_out := u64(want)
    ma.data_converter_process_pcm_frames(&s.converter, &s.ring[start], &frames_in, &_state.scratch[0], &frames_out)
    sync.atomic_store(&s.read_at, read + frames_in * u64(s.channels))
    sync.atomic_add(&s.consumed, frames_in)
    return int(frames_out)
}
