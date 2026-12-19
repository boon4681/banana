package text

import "core:math"

ROBIN_TEXT_ENABLED :: #config(BANANA_TEXT_ROBIN, true)            // ENABLE by default
ROBIN_GPU_UNSAFE   :: #config(BANANA_TEXT_ROBIN_GPU_UNSAFE, true) // ENABLE by default
// backend_gl and backend_webgl both implement the ROBIN program; the WebGL2
// path needs EXT_color_buffer_float for its RG32F cell texture.
ROBIN_TEXT_ACTIVE :: ROBIN_TEXT_ENABLED && ROBIN_GPU_UNSAFE
ROBIN_GRID        :: 16
ROBIN_PADDING_EM :: 0.1

Robin_Glyph :: struct {
    // Padded glyph bounds in em: left, bottom, right, top.
    plane: [4]f32,
    // Index of the first of ROBIN_GRID^2 cell records in robin_render_data.
    cell_base: u32,
}

@(private="file")
_Robin_Key :: struct {
    face:   ^Face,
    gid:    u32,
    embold: u16,
}

@(private="file", thread_local) _robin_glyphs: map[_Robin_Key]Robin_Glyph
@(private="file", thread_local) _robin_gpu_data: [dynamic][2]f32
@(private="file", thread_local) _robin_gpu_version: u64

robin_render_data :: proc() -> ([][2]f32, u64) {
    return _robin_gpu_data[:], _robin_gpu_version
}

// Glyph entries are keyed by face, but the packed cell/curve buffer is shared across every face,
// so this only runs once the whole set is going away.
@(private)
_robin_destroy :: proc() {
    delete(_robin_glyphs)
    _robin_glyphs = nil
    delete(_robin_gpu_data)
    _robin_gpu_data = nil
    _robin_gpu_version += 1
}

// Fast direct-to-GPU 16x16 ROBIN builder: zero heap/temp allocations per glyph,
// 2D prefix-sum winding, and writes packed curve-offset pairs straight into _robin_gpu_data.
@(private="file", optimization_mode="favor_size")
_robin_build_16_gpu :: proc(pts: [][2]f32, margin: [2]f32) -> (global_base: u32, ok: bool) {
    #no_bounds_check {
        G :: ROBIN_GRID
        CELL_COUNT :: G * G
        STRIDE :: G + 1

        curve_count := len(pts) / 3
        if curve_count == 0 do return 0, false

        counts: [CELL_COUNT + 1]u32
        diff:   [STRIDE * STRIDE]i32

        Curve_Span :: struct {
            x0, x1, y0, y1:     u8,
            ex0, ex1, ey0, ey1: u8,
        }
        STACK_CURVES :: 256
        span_stack: [STACK_CURVES]Curve_Span
        spans: []Curve_Span
        if curve_count <= STACK_CURVES {
            spans = span_stack[:curve_count]
        } else {
            spans = make([]Curve_Span, curve_count, context.temp_allocator)
        }
        defer if curve_count > STACK_CURVES do delete(spans, context.temp_allocator)

        mx, my := margin.x, margin.y
        for curve in 0 ..< curve_count {
            i := curve * 3
            p1, p2, p3 := pts[i], pts[i + 1], pts[i + 2]

            mnx := min(p1.x, min(p2.x, p3.x))
            mxx := max(p1.x, max(p2.x, p3.x))
            mny := min(p1.y, min(p2.y, p3.y))
            mxy := max(p1.y, max(p2.y, p3.y))

            ex0 := clamp(int(mnx), 0, G - 1)
            ex1 := clamp(int(mxx), 0, G - 1)
            ey0 := clamp(int(mny), 0, G - 1)
            ey1 := clamp(int(mxy), 0, G - 1)

            x0 := clamp(int(mnx - mx), 0, G - 1)
            x1 := clamp(int(mxx + mx), 0, G - 1)
            y0 := clamp(int(mny - my), 0, G - 1)
            y1 := clamp(int(mxy + my), 0, G - 1)

            spans[curve] = {u8(x0), u8(x1), u8(y0), u8(y1), u8(ex0), u8(ex1), u8(ey0), u8(ey1)}

            for cy in y0 ..= y1 {
                row := cy * G
                for cx in ex0 ..= ex1 do counts[row + cx] += 1
            }
            for cy in ey0 ..= ey1 {
                row := cy * G
                for cx in x0 ..< ex0 do counts[row + cx] += 1
                for cx in ex1 + 1 ..= x1 do counts[row + cx] += 1
            }

            // Endpoint p1 (+1 where p1.x < x + 0.5 && p1.y < y)
            xp1 := clamp(int(p1.x + 0.5), 0, G)
            if xp1 > 0 && p1.x < f32(xp1) - 0.5 do xp1 -= 1
            yp1 := clamp(int(p1.y) + 1, 0, G)
            if xp1 < G && yp1 < G {
                diff[yp1 * STRIDE + xp1] += 1
                lx0 := max(ex0, xp1)
                ly0 := max(y0, yp1)
                if lx0 <= ex1 && ly0 <= y1 {
                    diff[ly0 * STRIDE + lx0] -= 1
                    diff[ly0 * STRIDE + ex1 + 1] += 1
                    diff[(y1 + 1) * STRIDE + lx0] += 1
                    diff[(y1 + 1) * STRIDE + ex1 + 1] -= 1
                }
                rx0 := max(ex1 + 1, xp1)
                ry0 := max(ey0, yp1)
                if rx0 <= x1 && ry0 <= ey1 {
                    diff[ry0 * STRIDE + rx0] -= 1
                    diff[ry0 * STRIDE + x1 + 1] += 1
                    diff[(ey1 + 1) * STRIDE + rx0] += 1
                    diff[(ey1 + 1) * STRIDE + x1 + 1] -= 1
                }
            }

            // Endpoint p3 (-1 where p3.x < x + 0.5 && p3.y < y)
            xp3 := clamp(int(p3.x + 0.5), 0, G)
            if xp3 > 0 && p3.x < f32(xp3) - 0.5 do xp3 -= 1
            yp3 := clamp(int(p3.y) + 1, 0, G)
            if xp3 < G && yp3 < G {
                diff[yp3 * STRIDE + xp3] -= 1
                lx0 := max(ex0, xp3)
                ly0 := max(y0, yp3)
                if lx0 <= ex1 && ly0 <= y1 {
                    diff[ly0 * STRIDE + lx0] += 1
                    diff[ly0 * STRIDE + ex1 + 1] -= 1
                    diff[(y1 + 1) * STRIDE + lx0] -= 1
                    diff[(y1 + 1) * STRIDE + ex1 + 1] += 1
                }
                rx0 := max(ex1 + 1, xp3)
                ry0 := max(ey0, yp3)
                if rx0 <= x1 && ry0 <= ey1 {
                    diff[ry0 * STRIDE + rx0] += 1
                    diff[ry0 * STRIDE + x1 + 1] -= 1
                    diff[(ey1 + 1) * STRIDE + rx0] -= 1
                    diff[(ey1 + 1) * STRIDE + x1 + 1] += 1
                }
            }

            // Only solve quadratic if the curve's X span actually straddles at least one cell center (x + 0.5).
            cx0 := max(int(mnx + 0.5), 0)
            cx1 := min(int(mxx - 0.5), G - 1) if mxx >= 0.5 else -1
            if cx0 <= cx1 {
                a := p1 - 2 * p2 + p3
                b := 2 * (p2 - p1)
                linear := abs(a.x) < 1.0 / 65536.0
                if linear && abs(b.x) < 1e-12 do continue
                inv_bx := 1 / b.x if linear else 0
                inv_2ax := 1 / (2 * a.x) if !linear else 0
                bx_sq := b.x * b.x

                for x in cx0 ..= cx1 {
                    qx := f32(x) + 0.5
                    shift := u32(qx > p1.x) | (u32(qx > p2.x) << 1) | (u32(qx > p3.x) << 2)
                    v_code := (0x2E74 >> shift) & 0x0101
                    if v_code == 0 do continue

                    r0, r1: f32
                    if linear {
                        t := -(p1.x - qx) * inv_bx
                        r0, r1 = t, t
                    } else {
                        d := math.sqrt(max(bx_sq - 4 * a.x * (p1.x - qx), 0))
                        r0 = (-b.x - d) * inv_2ax
                        r1 = (-b.x + d) * inv_2ax
                    }

                    if v_code & 1 != 0 {
                        yv := (a.y * r0 + b.y) * r0 + p1.y
                        ry := clamp(int(yv + 0.5), 0, G) if yv >= -0.5 else 0
                        if ry > 0 && yv < f32(ry) - 0.5 do ry -= 1
                        if ry < y0 {
                            diff[ry * STRIDE + x] += 1
                            diff[ry * STRIDE + x + 1] -= 1
                            diff[y0 * STRIDE + x] -= 1
                            diff[y0 * STRIDE + x + 1] += 1
                            if y1 + 1 < G {
                                diff[(y1 + 1) * STRIDE + x] += 1
                                diff[(y1 + 1) * STRIDE + x + 1] -= 1
                            }
                        } else if ys := max(ry, y1 + 1); ys < G {
                            diff[ys * STRIDE + x] += 1
                            diff[ys * STRIDE + x + 1] -= 1
                        }
                    }
                    if v_code > 1 {
                        yv := (a.y * r1 + b.y) * r1 + p1.y
                        ry := clamp(int(yv + 0.5), 0, G) if yv >= -0.5 else 0
                        if ry > 0 && yv < f32(ry) - 0.5 do ry -= 1
                        if ry < y0 {
                            diff[ry * STRIDE + x] -= 1
                            diff[ry * STRIDE + x + 1] += 1
                            diff[y0 * STRIDE + x] += 1
                            diff[y0 * STRIDE + x + 1] -= 1
                            if y1 + 1 < G {
                                diff[(y1 + 1) * STRIDE + x] -= 1
                                diff[(y1 + 1) * STRIDE + x + 1] += 1
                            }
                        } else if ys := max(ry, y1 + 1); ys < G {
                            diff[ys * STRIDE + x] -= 1
                            diff[ys * STRIDE + x + 1] += 1
                        }
                    }
                }
            }
        }

        // Prefix sum counts -> pair offsets directly inside _robin_gpu_data!
        pair_starts: [CELL_COUNT]u32
        cell_counts: [CELL_COUNT]u16
        total_pairs: u32
        for ci in 0 ..< CELL_COUNT {
            c := counts[ci]
            if c > 255 do return 0, false
            cell_counts[ci] = u16(c)
            pair_starts[ci] = total_pairs
            total_pairs += (c + 1) >> 1
        }

        if _robin_gpu_data == nil do _robin_gpu_data = make([dynamic][2]f32)
        gbase := len(_robin_gpu_data)
        curve_base := gbase + CELL_COUNT
        pairs_base := curve_base + len(pts)
        total_end := pairs_base + int(total_pairs)
        if total_end >= 1 << 24 do return 0, false

        if cap(_robin_gpu_data) < total_end {
            reserve(&_robin_gpu_data, max(total_end, cap(_robin_gpu_data) * 2, 16384))
        }
        resize(&_robin_gpu_data, total_end)
        out := _robin_gpu_data[:]

        // Copy transformed curve control points directly into GPU buffer.
        copy(out[curve_base:], pts)

        // Write curve-offset pairs directly into out[pairs_base..total_end] in a single pass!
        // cursor[ci] counts how many curves have been written into cell ci so far.
        written: [CELL_COUNT]u16
        for curve in 0 ..< curve_count {
            s := spans[curve]
            x0, x1, y0, y1 := int(s.x0), int(s.x1), int(s.y0), int(s.y1)
            ex0, ex1, ey0, ey1 := int(s.ex0), int(s.ex1), int(s.ey0), int(s.ey1)
            fbase := f32(curve_base + curve * 3)
            for cy in y0 ..= y1 {
                row := cy * G
                for cx in ex0 ..= ex1 {
                    ci := row + cx
                    k := written[ci]
                    written[ci] = k + 1
                    pi := pairs_base + int(pair_starts[ci]) + int(k >> 1)
                    if (k & 1) == 0 {
                        out[pi] = {fbase, 0}
                    } else {
                        out[pi].y = fbase
                    }
                }
            }
            for cy in ey0 ..= ey1 {
                row := cy * G
                for cx in x0 ..< ex0 {
                    ci := row + cx
                    k := written[ci]
                    written[ci] = k + 1
                    pi := pairs_base + int(pair_starts[ci]) + int(k >> 1)
                    if (k & 1) == 0 {
                        out[pi] = {fbase, 0}
                    } else {
                        out[pi].y = fbase
                    }
                }
                for cx in ex1 + 1 ..= x1 {
                    ci := row + cx
                    k := written[ci]
                    written[ci] = k + 1
                    pi := pairs_base + int(pair_starts[ci]) + int(k >> 1)
                    if (k & 1) == 0 {
                        out[pi] = {fbase, 0}
                    } else {
                        out[pi].y = fbase
                    }
                }
            }
        }

        // 2D prefix sum of diff -> write 256 cell records directly into out[gbase..curve_base].
        for y in 0 ..< G {
            row := y * STRIDE
            prev_row := (y - 1) * STRIDE
            acc: i32
            for x in 0 ..< G {
                acc += diff[row + x]
                pw := acc
                if y > 0 do pw += diff[prev_row + x]
                diff[row + x] = pw
                ci := y * G + x
                packed := (clamp(pw, -128, 127) + 128) * 256 + i32(cell_counts[ci])
                out[gbase + ci] = {f32(packed), f32(pairs_base + int(pair_starts[ci]))}
            }
        }

        return u32(gbase), true
    }
}

// Generates synchronously, just like the MSDF cache.
robin_glyph :: proc(face: ^Face, gid: u32, embold: f32 = 0) -> (Robin_Glyph, bool) {
    when !ROBIN_TEXT_ACTIVE do return {}, false
    if face == nil do return {}, false
    if _robin_glyphs == nil do _robin_glyphs = make(map[_Robin_Key]Robin_Glyph)
    key := _Robin_Key{face, gid, embolden_steps(embold)}
    if cached, ok := _robin_glyphs[key]; ok do return cached, true

    g := glyph(face, gid, embold)
    if g.curve_count == 0 do return {}, false
    curves, _ := curve_data()
    source := curves[int(g.curve_base) * 3:][:int(g.curve_count) * 3]

    plane_min := g.min - ROBIN_PADDING_EM
    plane_max := g.max + ROBIN_PADDING_EM
    span := plane_max - plane_min
    if span.x <= 0 || span.y <= 0 do return {}, false

    transformed_stack: [768][2]f32
    transformed: [][2]f32
    if len(source) <= len(transformed_stack) {
        transformed = transformed_stack[:len(source)]
    } else {
        transformed = make([][2]f32, len(source), context.temp_allocator)
    }
    defer if len(source) > len(transformed_stack) do delete(transformed, context.temp_allocator)
    #no_bounds_check for p, i in source {
        t := (p - plane_min) / span * f32(ROBIN_GRID)
        if abs(t.y - f32(int(t.y + 0.5))) < 1e-5 do t.y += 3e-5
        transformed[i] = t
    }

    global_base, ok := _robin_build_16_gpu(transformed, ROBIN_PADDING_EM / span * f32(ROBIN_GRID))
    if !ok do return {}, false

    out := Robin_Glyph{
        plane     = {plane_min.x, plane_min.y, plane_max.x, plane_max.y},
        cell_base = global_base,
    }
    _robin_glyphs[key] = out
    _robin_gpu_version += 1
    return out, true
}
