package common

// Radii for css styling 
Radii :: [4][2]f32

radii_fit :: proc(r: Radii, w, h: f32) -> Radii {
    out: Radii
    for corner, i in r {
        if corner.x > 0 && corner.y > 0 do out[i] = corner
    }
    scale: f32 = 1
    sides := [4][2]f32{
        {out[0].x + out[1].x, w}, {out[1].y + out[2].y, h},
        {out[2].x + out[3].x, w}, {out[3].y + out[0].y, h},
    }
    for side in sides {
        if side[0] > side[1] && side[0] > 0 do scale = min(scale, max(side[1], 0) / side[0])
    }
    return out * scale
}

radii_resolve :: proc(r, percent: Radii, w, h: f32) -> Radii {
    out := r
    for &corner, i in out do corner += percent[i] * [2]f32{w, h} / 100
    return out
}

radii_circular :: proc(r: Radii) -> bool {
    for corner in r {
        if corner.x != corner.y do return false
    }
    return true
}

radii_max :: proc(r: Radii) -> (largest: f32) {
    for corner in r do largest = max(largest, corner.x, corner.y)
    return
}

radii_min :: proc(r: Radii) -> f32 {
    smallest := min(r[0].x, r[0].y)
    for corner in r do smallest = min(smallest, corner.x, corner.y)
    return smallest
}

rounded_rect_contains :: proc(r: Rect, radii: Radii, x, y: f32) -> bool {
    if x < r.x || y < r.y || x >= r.x + r.w || y >= r.y + r.h do return false
    if radii == 0 do return true
    fit := radii_fit(radii, r.w, r.h)
    if fit[0].x > 0 && fit[0].y > 0 && x < r.x + fit[0].x && y < r.y + fit[0].y {
        dx := (r.x + fit[0].x - x) / fit[0].x
        dy := (r.y + fit[0].y - y) / fit[0].y
        if dx * dx + dy * dy > 1 do return false
    }
    if fit[1].x > 0 && fit[1].y > 0 && x > r.x + r.w - fit[1].x && y < r.y + fit[1].y {
        dx := (x - (r.x + r.w - fit[1].x)) / fit[1].x
        dy := (r.y + fit[1].y - y) / fit[1].y
        if dx * dx + dy * dy > 1 do return false
    }
    if fit[2].x > 0 && fit[2].y > 0 && x > r.x + r.w - fit[2].x && y > r.y + r.h - fit[2].y {
        dx := (x - (r.x + r.w - fit[2].x)) / fit[2].x
        dy := (y - (r.y + r.h - fit[2].y)) / fit[2].y
        if dx * dx + dy * dy > 1 do return false
    }
    if fit[3].x > 0 && fit[3].y > 0 && x < r.x + fit[3].x && y > r.y + r.h - fit[3].y {
        dx := (r.x + fit[3].x - x) / fit[3].x
        dy := (y - (r.y + r.h - fit[3].y)) / fit[3].y
        if dx * dx + dy * dy > 1 do return false
    }
    return true
}

radii_inset :: proc(r: Radii, d: f32) -> Radii {
    out: Radii
    for corner, i in r {
        if corner.x > d && corner.y > d do out[i] = corner - d
    }
    return out
}

// top, right, bottom, left.
radii_inset_sides :: proc(r: Radii, d: [4]f32) -> Radii {
    by := Radii{{d[3], d[0]}, {d[1], d[0]}, {d[1], d[2]}, {d[3], d[2]}}
    out: Radii
    for corner, i in r {
        if corner.x > by[i].x && corner.y > by[i].y do out[i] = corner - by[i]
    }
    return out
}

radii_grow :: proc(r: Radii, d: f32) -> Radii {
    out: Radii
    for corner, i in r {
        if corner.x > 0 && corner.y > 0 do out[i] = {max(corner.x + d, 0), max(corner.y + d, 0)}
    }
    return out
}
