package common

import "core:math"

@(private = "file")
_through_corner :: proc(corner: [2]f32, circle: bool) -> [2]f32 {
    if circle {
        return math.sqrt(corner.x * corner.x + corner.y * corner.y)
    }
    return corner * math.SQRT_TWO
}

gradient_ellipse :: proc(r: Rect, g: Gradient) -> (center, radii: [2]f32) {
    size := [2]f32{r.w, r.h}
    center = [2]f32{r.x, r.y} + g.center_px + g.center_percent / 100 * size
    before := center - [2]f32{r.x, r.y}
    after := [2]f32{r.x + r.w, r.y + r.h} - center
    near := [2]f32{min(abs(before.x), abs(after.x)), min(abs(before.y), abs(after.y))}
    far := [2]f32{max(abs(before.x), abs(after.x)), max(abs(before.y), abs(after.y))}
    circle := g.shape == .Circle

    switch g.extent {
    case .Explicit:
        radii = g.size_px + g.size_percent / 100 * size
        if circle {
            radii.y = radii.x
        }
    case .Closest_Side:
        radii = near
        if circle {
            radii = min(near.x, near.y)
        }
    case .Farthest_Side:
        radii = far
        if circle {
            radii = max(far.x, far.y)
        }
    case .Closest_Corner:
        radii = _through_corner(near, circle)
    case .Farthest_Corner:
        radii = _through_corner(far, circle)
    }
    return
}

gradient_direction :: proc(r: Rect, g: Gradient) -> [2]f32 {
    angle := g.angle * math.PI / 180
    toward := [2]f32{math.sin(angle), -math.cos(angle)}
    side: [2]f32
    switch g.corner {
    case .None:
        return toward
    case .Top_Right:
        side = {1, -1}
    case .Bottom_Right:
        side = {1, 1}
    case .Bottom_Left:
        side = {-1, 1}
    case .Top_Left:
        side = {-1, -1}
    }
    d := side * [2]f32{r.h, r.w}
    length := math.sqrt(d.x * d.x + d.y * d.y)
    if length <= 0 {
        return toward
    }
    return d / length
}

gradient_line_ends :: proc(stops: []Gradient_Stop) -> (start, end: f32) {
    start, end = -1, 2
    if len(stops) == 0 {
        return
    }
    start = min(start, stops[0].position - 1)
    end = max(end, stops[len(stops) - 1].position + 1)
    return
}

gradient_tiles :: proc(r, origin: Rect) -> (first, count: [2]int) {
    if origin.w <= 0 || origin.h <= 0 {
        return
    }
    start := [2]f32{(r.x - origin.x) / origin.w, (r.y - origin.y) / origin.h}
    end := [2]f32{(r.x + r.w - origin.x) / origin.w, (r.y + r.h - origin.y) / origin.h}
    for axis in 0 ..< 2 {
        first[axis] = int(math.floor(start[axis] + 1e-4))
        count[axis] = max(int(math.ceil(end[axis] - 1e-4)) - first[axis], 1)
    }
    return
}

gradient_premultiply :: proc(c: [4]f32, alpha: f32 = 1) -> [4]f32 {
    a := c[3] * alpha
    return {c[0] * a, c[1] * a, c[2] * a, a}
}

gradient_sample :: proc(stops: []Gradient_Stop, t: f32, alpha: f32 = 1) -> [4]f32 {
    if len(stops) == 0 {
        return {}
    }
    if t < stops[0].position {
        return gradient_premultiply(stops[0].color, alpha)
    }
    for i in 1 ..< len(stops) {
        a, b := stops[i - 1], stops[i]
        if t >= b.position {
            continue
        }
        k := (t - a.position) / (b.position - a.position)
        from, to := gradient_premultiply(a.color, alpha), gradient_premultiply(b.color, alpha)
        return from + (to - from) * k
    }
    return gradient_premultiply(stops[len(stops) - 1].color, alpha)
}
