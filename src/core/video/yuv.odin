#+build !js
package core_video

import "base:intrinsics"
import "base:runtime"
import "core:simd"
import "core:sync"
import "core:thread"

@(private="file")
Coefficients :: struct {
    y_offset: i32,
    y_scale:  i32,
    rv:       i32,
    gu:       i32,
    gv:       i32,
    bu:       i32,
}

@(private="file")
COEFFICIENTS := [Color_Matrix]Coefficients {
    .BT601      = {16, 76309, 104597, 25675, 53279, 132201},
    .BT709      = {16, 76309, 117489, 13975, 34925, 138438},
    .BT601_Full = {0, 65536, 91881, 22554, 46802, 116130},
    .BT709_Full = {0, 65536, 103206, 12276, 30679, 121609},
}

@(private="file")
BAND_COUNT :: 4

@(private="file")
Band :: struct {
    planes:       Planes,
    width:        int,
    height:       int,
    color_matrix: Color_Matrix,
    out:          []u8,
    first:        int,
    last:         int,
}

@(private="file")
Workers :: struct {
    once:       sync.Once,
    caller:     sync.Mutex,
    mutex:      sync.Mutex,
    start:      sync.Cond,
    done:       sync.Cond,
    bands:      [BAND_COUNT]Band,
    generation: u64,
    pending:    int,
}

@(private="file")
_workers: Workers

nv12_to_bgra :: proc(planes: Planes, width, height: int, color_matrix: Color_Matrix, out: []u8) {
    sync.once_do(&_workers.once, _start_workers)
    sync.mutex_lock(&_workers.caller)
    defer sync.mutex_unlock(&_workers.caller)

    rows := ((height + BAND_COUNT - 1) / BAND_COUNT + 1) &~ 1
    sync.mutex_lock(&_workers.mutex)
    for &band, i in _workers.bands {
        band = Band {
            planes       = planes,
            width        = width,
            height       = height,
            color_matrix = color_matrix,
            out          = out,
            first        = min(i * rows, height),
            last         = min((i + 1) * rows, height),
        }
    }
    _workers.generation += 1
    _workers.pending = BAND_COUNT - 1
    sync.cond_broadcast(&_workers.start)
    sync.mutex_unlock(&_workers.mutex)

    _convert_band(_workers.bands[0])

    sync.mutex_lock(&_workers.mutex)
    for _workers.pending > 0 {
        sync.cond_wait(&_workers.done, &_workers.mutex)
    }
    sync.mutex_unlock(&_workers.mutex)
}

@(private="file")
_start_workers :: proc() {
    context.allocator = runtime.heap_allocator()
    for index in 1 ..< BAND_COUNT {
        thread.create_and_start_with_poly_data(index, _worker, self_cleanup = true)
    }
}

@(private="file")
_worker :: proc(index: int) {
    seen: u64
    for {
        sync.mutex_lock(&_workers.mutex)
        for _workers.generation == seen {
            sync.cond_wait(&_workers.start, &_workers.mutex)
        }
        seen = _workers.generation
        band := _workers.bands[index]
        sync.mutex_unlock(&_workers.mutex)

        _convert_band(band)

        sync.mutex_lock(&_workers.mutex)
        _workers.pending -= 1
        if _workers.pending == 0 do sync.cond_signal(&_workers.done)
        sync.mutex_unlock(&_workers.mutex)
    }
}

@(private="file")
_convert_band :: proc(band: Band) {
    nv12_to_bgra_rows(band.planes, band.width, band.height, band.color_matrix, band.out, band.first, band.last)
}

@(private="file")
LANES :: 16

@(private="file")
Lanes :: #simd[LANES]i32

@(private="file")
Wide :: #simd[LANES]u32

nv12_to_bgra_rows :: proc(planes: Planes, width, height: int, color_matrix: Color_Matrix, out: []u8, first, last: int) #no_bounds_check {
    chroma_width, _ := chroma_size(width, height)
    if len(out) < width * height * 4 || len(planes.y) < width * height do return
    if len(planes.uv) < chroma_width * ((height + 1) / 2) * 2 do return
    k := COEFFICIENTS[color_matrix]
    y_offset := Lanes(k.y_offset)
    y_scale := Lanes(k.y_scale)
    rounding := Lanes(32768)
    chroma_offset := Lanes(128)
    rv := Lanes(k.rv)
    gu := Lanes(k.gu)
    gv := Lanes(k.gv)
    bu := Lanes(k.bu)
    zero := Lanes(0)
    full := Lanes(255)
    alpha := Wide(0xFF000000)
    fraction := Wide(16)
    green_shift := Wide(8)
    red_shift := Wide(16)
    simd_width := width &~ (LANES - 1)
    for y in first ..< last {
        luma := raw_data(planes.y[y * width:])
        chroma := raw_data(planes.uv[(y / 2) * chroma_width * 2:])
        row := raw_data(out[y * width * 4:])
        for x := 0; x < simd_width; x += LANES {
            luma_bytes := intrinsics.unaligned_load(cast(^#simd[LANES]u8)&luma[x])
            chroma_bytes := intrinsics.unaligned_load(cast(^#simd[LANES]u8)&chroma[x])
            u := cast(Lanes)simd.swizzle(chroma_bytes, 0, 0, 2, 2, 4, 4, 6, 6, 8, 8, 10, 10, 12, 12, 14, 14) - chroma_offset
            v := cast(Lanes)simd.swizzle(chroma_bytes, 1, 1, 3, 3, 5, 5, 7, 7, 9, 9, 11, 11, 13, 13, 15, 15) - chroma_offset
            l := (cast(Lanes)luma_bytes - y_offset) * y_scale + rounding
            blue := simd.clamp(simd.shr(l + bu * u, fraction), zero, full)
            green := simd.clamp(simd.shr(l - gu * u - gv * v, fraction), zero, full)
            red := simd.clamp(simd.shr(l + rv * v, fraction), zero, full)
            pixels := cast(Wide)blue | simd.shl(cast(Wide)green, green_shift) | simd.shl(cast(Wide)red, red_shift) | alpha
            intrinsics.unaligned_store(cast(^Wide)&row[x * 4], pixels)
        }
        _convert_pixels(luma, chroma, row, k, simd_width, width)
    }
}

nv12_to_bgra_rows_scalar :: proc(planes: Planes, width, height: int, color_matrix: Color_Matrix, out: []u8, first, last: int) #no_bounds_check {
    chroma_width, _ := chroma_size(width, height)
    if len(out) < width * height * 4 || len(planes.y) < width * height do return
    if len(planes.uv) < chroma_width * ((height + 1) / 2) * 2 do return
    k := COEFFICIENTS[color_matrix]
    for y in first ..< last {
        luma := raw_data(planes.y[y * width:])
        chroma := raw_data(planes.uv[(y / 2) * chroma_width * 2:])
        row := raw_data(out[y * width * 4:])
        _convert_pixels(luma, chroma, row, k, 0, width)
    }
}

@(private="file")
_convert_pixels :: proc(luma, chroma, row: [^]u8, k: Coefficients, first, last: int) #no_bounds_check {
    for x in first ..< last {
        u := i32(chroma[x &~ 1]) - 128
        v := i32(chroma[x | 1]) - 128
        l := (i32(luma[x]) - k.y_offset) * k.y_scale + 32768
        pixel := row[x * 4:]
        pixel[0] = _clamp_byte((l + k.bu * u) >> 16)
        pixel[1] = _clamp_byte((l - k.gu * u - k.gv * v) >> 16)
        pixel[2] = _clamp_byte((l + k.rv * v) >> 16)
        pixel[3] = 255
    }
}

@(private="file")
_clamp_byte :: #force_inline proc(value: i32) -> u8 {
    return u8(clamp(value, 0, 255))
}
