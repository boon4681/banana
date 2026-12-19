package text

// CPU preprocessing for Raster of Bezier Intersection
// Neighbourhoods (ROBIN), by James T. Griffin:
// https://github.com/jamesthomasgriffin/robin

import "base:runtime"
import "core:math"

Robin_Cell :: struct {
    partial_winding: i16,
    first:           u32,
    count:           u16,
}

Robin_Raster :: struct {
    cells:         []Robin_Cell,
    memberships:   []u32,
    min, max:      [2]f32,
    width, height: int,
    allocator:     runtime.Allocator,
}

@(private)
Robin_Curve :: struct {
    p1, p2, p3: [2]f32,
    a, b, c:    [2]f32,
    // x-root solve, specialised once per curve.
    linear:     bool, // |a.x| below the threshold: the x-equation degenerates
    inv_2ax:    f32,  // 1 / (2 * a.x), quadratic branch
    bx_sq:      f32,  // b.x * b.x, quadratic branch
    inv_bx:     f32,  // 1 / b.x, linear branch
    degenerate: bool, // linear branch with b.x ~ 0: no usable root
}

@(private="file")
Robin_Bounds :: struct {
    mn, mx: [2]f32,
}

@(private="file", optimization_mode="favor_size")
_robin_root_eligibility :: #force_inline proc(y1, y2, y3, y: f32) -> u32 {
    shift := u32(0)
    if y > y1 do shift |= 1
    if y > y2 do shift |= 2
    if y > y3 do shift |= 4
    return (0x2E74 >> shift) & 0x0101
}

@(private="file", optimization_mode="favor_size")
_robin_eval :: #force_inline proc(a, b, c: f32, t: f32) -> f32 {
    return (a * t + b) * t + c
}

@(private)
_robin_curve_prepare :: proc(p1, p2, p3: [2]f32) -> Robin_Curve {
    rc := Robin_Curve{
        p1 = p1,
        p2 = p2,
        p3 = p3,
        a  = p1 - 2 * p2 + p3,
        b  = 2 * (p2 - p1),
        c  = p1,
    }
    if abs(rc.a.x) < 1.0 / 65536.0 {
        rc.linear = true
        rc.degenerate = abs(rc.b.x) < 1e-12
        if !rc.degenerate do rc.inv_bx = 1 / rc.b.x
    } else {
        rc.inv_2ax = 1 / (2 * rc.a.x)
        rc.bx_sq = rc.b.x * rc.b.x
    }
    return rc
}

// L-shaped crossing count used by the ROBIN shader.
// Summed over a closed outline it is the ordinary non-zero winding number.
@(private, optimization_mode="favor_size")
_robin_curve_crossing_prepared :: proc(rc: Robin_Curve, line_y: f32, q: [2]f32) -> i32 {
    change: i32 = 0
    if rc.p1.x < q.x && rc.p1.y < line_y do change += 1
    if rc.p3.x < q.x && rc.p3.y < line_y do change -= 1

    v_code := _robin_root_eligibility(rc.p1.x, rc.p2.x, rc.p3.x, q.x)
    if v_code == 0 do return change

    roots: [2]f32
    if rc.linear {
        if rc.degenerate do return change
        t := -(rc.c.x - q.x) * rc.inv_bx
        roots = {t, t}
    } else {
        d := math.sqrt(max(rc.bx_sq - 4 * rc.a.x * (rc.c.x - q.x), 0))
        roots = {(-rc.b.x - d) * rc.inv_2ax, (-rc.b.x + d) * rc.inv_2ax}
    }

    if v_code & 1 != 0 {
        y := _robin_eval(rc.a.y, rc.b.y, rc.c.y, roots[0])
        if y < q.y do change += 1
    }
    if v_code > 1 {
        y := _robin_eval(rc.a.y, rc.b.y, rc.c.y, roots[1])
        if y < q.y do change -= 1
    }
    return change
}

@(private="file")
_robin_curve_bounds :: proc(points: [][2]f32, curve: int) -> Robin_Bounds {
    i := curve * 3
    b := Robin_Bounds{{math.F32_MAX, math.F32_MAX}, {-math.F32_MAX, -math.F32_MAX}}
    for p in points[i:][:3] {
        b.mn.x = min(b.mn.x, p.x); b.mn.y = min(b.mn.y, p.y)
        b.mx.x = max(b.mx.x, p.x); b.mx.y = max(b.mx.y, p.y)
    }
    return b
}

@(private="file")
_add_rect :: #force_inline proc(diff: []i32, stride: int, x0, x1, y0, y1: int, val: i32) {
    if x0 > x1 || y0 > y1 do return
    diff[y0 * stride + x0] += val
    diff[y0 * stride + x1 + 1] -= val
    diff[(y1 + 1) * stride + x0] -= val
    diff[(y1 + 1) * stride + x1 + 1] += val
}

@(private="file")
_add_col_suffix :: #force_inline proc(diff: []i32, stride, height, x, y_start: int, val: i32) {
    if y_start >= height do return
    diff[y_start * stride + x] += val
    diff[y_start * stride + x + 1] -= val
}

// Build ROBIN raster.
@(optimization_mode="favor_size")
robin_build_raster :: proc(
    points: [][2]f32,
    bounds_min, bounds_max: [2]f32,
    width:  int = 16,
    height: int = 16,
    allocator := context.allocator,
    margin: [2]f32 = {},
) -> Robin_Raster {
    r := Robin_Raster{
        min       = bounds_min,
        max       = bounds_max,
        width     = width,
        height    = height,
        allocator = allocator,
    }
    if width <= 0 || height <= 0 || len(points) < 3 do return r

    cell_count := width * height
    r.cells = make([]Robin_Cell, cell_count, allocator)
    span := bounds_max - bounds_min
    curve_count := len(points) / 3
    inv_cell := [2]f32{f32(width) / span.x, f32(height) / span.y}
    cell_size := [2]f32{span.x / f32(width), span.y / f32(height)}

    // Use stack storage for the standard 16x16 grid to avoid per-glyph allocator churn.
    STACK_DIM :: 16
    use_stack := width <= STACK_DIM && height <= STACK_DIM

    counts_stack: [STACK_DIM * STACK_DIM + 1]u32
    cursor_stack: [STACK_DIM * STACK_DIM]u32
    diff_stack:   [(STACK_DIM + 1) * (STACK_DIM + 1)]i32

    counts: []u32
    cursor: []u32
    diff:   []i32
    stride := width + 1
    if use_stack {
        counts = counts_stack[:cell_count + 1]
        cursor = cursor_stack[:cell_count]
        diff = diff_stack[:(height + 1) * stride]
    } else {
        counts = make([]u32, cell_count + 1, context.temp_allocator)
        cursor = make([]u32, cell_count, context.temp_allocator)
        diff = make([]i32, (height + 1) * stride, context.temp_allocator)
    }
    defer if !use_stack {
        delete(counts, context.temp_allocator)
        delete(cursor, context.temp_allocator)
        delete(diff, context.temp_allocator)
    }

    Curve_Span :: struct {
        x0, x1, y0, y1:     u8,
        ex0, ex1, ey0, ey1: u8,
    }
    STACK_CURVES :: 256
    span_stack: [STACK_CURVES]Curve_Span
    curve_span: []Curve_Span
    if use_stack && curve_count <= STACK_CURVES {
        curve_span = span_stack[:curve_count]
    } else {
        curve_span = make([]Curve_Span, curve_count, context.temp_allocator)
    }
    defer if !(use_stack && curve_count <= STACK_CURVES) {
        delete(curve_span, context.temp_allocator)
    }

    for curve in 0 ..< curve_count {
        i := curve * 3
        p1, p2, p3 := points[i], points[i + 1], points[i + 2]

        mnx := min(p1.x, min(p2.x, p3.x))
        mxx := max(p1.x, max(p2.x, p3.x))
        mny := min(p1.y, min(p2.y, p3.y))
        mxy := max(p1.y, max(p2.y, p3.y))

        ex0 := clamp(int(math.floor((mnx - bounds_min.x) * inv_cell.x)), 0, width - 1)
        ex1 := clamp(int(math.floor((mxx - bounds_min.x) * inv_cell.x)), 0, width - 1)
        ey0 := clamp(int(math.floor((mny - bounds_min.y) * inv_cell.y)), 0, height - 1)
        ey1 := clamp(int(math.floor((mxy - bounds_min.y) * inv_cell.y)), 0, height - 1)

        x0 := clamp(int((mnx - margin.x - bounds_min.x) * inv_cell.x), 0, width - 1)
        x1 := clamp(int((mxx + margin.x - bounds_min.x) * inv_cell.x), 0, width - 1)
        y0 := clamp(int((mny - margin.y - bounds_min.y) * inv_cell.y), 0, height - 1)
        y1 := clamp(int((mxy + margin.y - bounds_min.y) * inv_cell.y), 0, height - 1)

        curve_span[curve] = {u8(x0), u8(x1), u8(y0), u8(y1), u8(ex0), u8(ex1), u8(ey0), u8(ey1)}

        // Count '+'-cross cell memberships.
        for cy in y0 ..= y1 {
            row := cy * width
            for cx in ex0 ..= ex1 do counts[row + cx] += 1
        }
        for cy in ey0 ..= ey1 {
            row := cy * width
            for cx in x0 ..< ex0 do counts[row + cx] += 1
            for cx in ex1 + 1 ..= x1 do counts[row + cx] += 1
        }

        // Endpoint contributions to partial_winding = total - local.
        // p1 contributes +1 where p1.x < q.x && p1.y < lo_y; p3 contributes -1.
        xp1 := clamp(int(math.floor((p1.x - bounds_min.x) * inv_cell.x - 0.5)) + 1, 0, width)
        for xp1 > 0 && p1.x < bounds_min.x + (f32(xp1) - 0.5) * cell_size.x do xp1 -= 1
        for xp1 < width && !(p1.x < bounds_min.x + (f32(xp1) + 0.5) * cell_size.x) do xp1 += 1
        yp1 := clamp(int(math.floor((p1.y - bounds_min.y) * inv_cell.y)) + 1, 0, height)
        for yp1 > 0 && p1.y < bounds_min.y + f32(yp1 - 1) * cell_size.y do yp1 -= 1
        for yp1 < height && !(p1.y < bounds_min.y + f32(yp1) * cell_size.y) do yp1 += 1
        if xp1 < width && yp1 < height {
            // Total suffix [xp1..width-1] x [yp1..height-1]
            diff[yp1 * stride + xp1] += 1
            // Subtract local on vertical bar [max(ex0, xp1)..ex1] x [max(y0, yp1)..y1]
            _add_rect(diff, stride, max(ex0, xp1), ex1, max(y0, yp1), y1, -1)
            // Subtract local on right wing [max(ex1+1, xp1)..x1] x [max(ey0, yp1)..ey1]
            _add_rect(diff, stride, max(ex1 + 1, xp1), x1, max(ey0, yp1), ey1, -1)
        }

        xp3 := clamp(int(math.floor((p3.x - bounds_min.x) * inv_cell.x - 0.5)) + 1, 0, width)
        for xp3 > 0 && p3.x < bounds_min.x + (f32(xp3) - 0.5) * cell_size.x do xp3 -= 1
        for xp3 < width && !(p3.x < bounds_min.x + (f32(xp3) + 0.5) * cell_size.x) do xp3 += 1
        yp3 := clamp(int(math.floor((p3.y - bounds_min.y) * inv_cell.y)) + 1, 0, height)
        for yp3 > 0 && p3.y < bounds_min.y + f32(yp3 - 1) * cell_size.y do yp3 -= 1
        for yp3 < height && !(p3.y < bounds_min.y + f32(yp3) * cell_size.y) do yp3 += 1
        if xp3 < width && yp3 < height {
            diff[yp3 * stride + xp3] -= 1
            _add_rect(diff, stride, max(ex0, xp3), ex1, max(y0, yp3), y1, 1)
            _add_rect(diff, stride, max(ex1 + 1, xp3), x1, max(ey0, yp3), ey1, 1)
        }

        // Solve vertical-ray x-roots ONCE per crossed column x in ex0..=ex1 (not 16x per row!).
        a := p1 - 2 * p2 + p3
        b := 2 * (p2 - p1)
        linear := abs(a.x) < 1.0 / 65536.0
        degenerate := linear && abs(b.x) < 1e-12
        inv_bx := 1 / b.x if (linear && !degenerate) else 0
        inv_2ax := 1 / (2 * a.x) if !linear else 0
        bx_sq := b.x * b.x

        for x in ex0 ..= ex1 {
            qx := bounds_min.x + (f32(x) + 0.5) * cell_size.x
            v_code := _robin_root_eligibility(p1.x, p2.x, p3.x, qx)
            if v_code == 0 || degenerate do continue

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
                ry := clamp(int(math.floor((yv - bounds_min.y) * inv_cell.y - 0.5)) + 1, 0, height)
                for ry > 0 && yv < bounds_min.y + (f32(ry) - 0.5) * cell_size.y do ry -= 1
                for ry < height && !(yv < bounds_min.y + (f32(ry) + 0.5) * cell_size.y) do ry += 1
                if ry < y0 {
                    _add_rect(diff, stride, x, x, ry, y0 - 1, 1)
                    _add_col_suffix(diff, stride, height, x, y1 + 1, 1)
                } else {
                    _add_col_suffix(diff, stride, height, x, max(ry, y1 + 1), 1)
                }
            }
            if v_code > 1 {
                yv := (a.y * r1 + b.y) * r1 + p1.y
                ry := clamp(int(math.floor((yv - bounds_min.y) * inv_cell.y - 0.5)) + 1, 0, height)
                for ry > 0 && yv < bounds_min.y + (f32(ry) - 0.5) * cell_size.y do ry -= 1
                for ry < height && !(yv < bounds_min.y + (f32(ry) + 0.5) * cell_size.y) do ry += 1
                if ry < y0 {
                    _add_rect(diff, stride, x, x, ry, y0 - 1, -1)
                    _add_col_suffix(diff, stride, height, x, y1 + 1, -1)
                } else {
                    _add_col_suffix(diff, stride, height, x, max(ry, y1 + 1), -1)
                }
            }
        }
    }

    offsets := counts
    running: u32
    for i in 0 ..< cell_count + 1 {
        n := offsets[i]
        offsets[i] = running
        running += n
    }

    members := make([]u32, int(running), allocator)
    copy(cursor, offsets[:cell_count])
    for curve in 0 ..< curve_count {
        s := curve_span[curve]
        x0, x1, y0, y1 := int(s.x0), int(s.x1), int(s.y0), int(s.y1)
        ex0, ex1, ey0, ey1 := int(s.ex0), int(s.ex1), int(s.ey0), int(s.ey1)
        u := u32(curve)
        for cy in y0 ..= y1 {
            row := cy * width
            for cx in ex0 ..= ex1 {
                ci := row + cx
                members[cursor[ci]] = u
                cursor[ci] += 1
            }
        }
        for cy in ey0 ..= ey1 {
            row := cy * width
            for cx in x0 ..< ex0 {
                ci := row + cx
                members[cursor[ci]] = u
                cursor[ci] += 1
            }
            for cx in ex1 + 1 ..= x1 {
                ci := row + cx
                members[cursor[ci]] = u
                cursor[ci] += 1
            }
        }
    }

    // 2D prefix sum of diff -> partial_winding for every cell.
    for y in 0 ..< height {
        row := y * stride
        prev_row := (y - 1) * stride
        acc: i32
        for x in 0 ..< width {
            acc += diff[row + x]
            pw := acc
            if y > 0 {
                pw += diff[prev_row + x]
            }
            diff[row + x] = pw
            ci := y * width + x
            first := offsets[ci]
            count := int(offsets[ci + 1] - first)
            r.cells[ci] = {
                partial_winding = i16(pw),
                first           = first,
                count           = u16(min(count, int(max(u16)))),
            }
        }
    }

    r.memberships = members[:]
    return r
}
