package style

import "core:math"

// css color 4 math for color-mix() whose colors are only known at cascade
// the compiler fold every color-mix() it can, this is the same math as src/ts/css/colors.ts

@(private)
Triple :: [3]f32

@(private)
EPSILON_LAB :: f32(216.0 / 24389.0)

@(private)
KAPPA_LAB :: f32(24389.0 / 27.0)

@(private)
D50_WHITE :: Triple{0.3457 / 0.3585, 1, (1 - 0.3457 - 0.3585) / 0.3585}

@(private, rodata)
XYZ_TO_LINEAR := matrix[3, 3]f32{
    3.2409699419045226, -1.537383177570094, -0.4986107602930034,
    -0.9692436362808796, 1.8759675015077202, 0.04155505740717559,
    0.05563007969699366, -0.20397695888897652, 1.0569715142428786,
}

@(private, rodata)
LINEAR_TO_XYZ := matrix[3, 3]f32{
    0.41239079926595934, 0.357584339383878, 0.1804807884018343,
    0.21263900587151027, 0.715168678767756, 0.07219231536073371,
    0.01933081871559182, 0.11919477979462598, 0.9505321522496607,
}

@(private, rodata)
D50_TO_D65 := matrix[3, 3]f32{
    0.955473421488075, -0.02309845494876471, 0.06325924320057072,
    -0.0283697093338637, 1.0099953980813041, 0.021041441191917323,
    0.012314014864481998, -0.020507649298898964, 1.330365926242124,
}

@(private, rodata)
D65_TO_D50 := matrix[3, 3]f32{
    1.0479298208405488, 0.022946793341019088, -0.05019222954313557,
    0.029627815688159344, 0.990434484573249, -0.01707382502938514,
    -0.009243058152591178, 0.015055144896577895, 0.7518742899580008,
}

@(private)
decode :: proc(channel: f32) -> f32 {
    magnitude := abs(channel)
    if magnitude <= 0.04045 {
        return math.sign(channel) * magnitude / 12.92
    }
    return math.sign(channel) * math.pow((magnitude + 0.055) / 1.055, 2.4)
}

@(private)
encode :: proc(channel: f32) -> f32 {
    magnitude := abs(channel)
    if magnitude <= 0.0031308 {
        return math.sign(channel) * magnitude * 12.92
    }
    return math.sign(channel) * (1.055 * math.pow(magnitude, 1 / 2.4) - 0.055)
}

@(private)
to_linear :: proc(rgb: Triple) -> Triple {
    return {decode(rgb.x), decode(rgb.y), decode(rgb.z)}
}

@(private)
from_linear :: proc(linear: Triple) -> Triple {
    return {encode(linear.x), encode(linear.y), encode(linear.z)}
}

@(private)
linear_to_oklab :: proc(c: Triple) -> Triple {
    long := cube_root(0.4122214708 * c.x + 0.5363325363 * c.y + 0.0514459929 * c.z)
    medium := cube_root(0.2119034982 * c.x + 0.6806995451 * c.y + 0.1073969566 * c.z)
    short := cube_root(0.0883024619 * c.x + 0.2817188376 * c.y + 0.6299787005 * c.z)
    return {
        0.2104542553 * long + 0.793617785 * medium - 0.0040720468 * short,
        1.9779984951 * long - 2.428592205 * medium + 0.4505937099 * short,
        0.0259040371 * long + 0.7827717662 * medium - 0.808675766 * short,
    }
}

@(private)
oklab_to_linear :: proc(c: Triple) -> Triple {
    long := math.pow(c.x + 0.3963377774 * c.y + 0.2158037573 * c.z, 3)
    medium := math.pow(c.x - 0.1055613458 * c.y - 0.0638541728 * c.z, 3)
    short := math.pow(c.x - 0.0894841775 * c.y - 1.291485548 * c.z, 3)
    return {
        4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short,
        -1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short,
        -0.0041960863 * long - 0.7034186147 * medium + 1.707614701 * short,
    }
}

// core:math has no cube root, and pow alone lose the sign of a negative channel
@(private)
cube_root :: proc(x: f32) -> f32 {
    return math.sign(x) * math.pow(abs(x), 1.0 / 3.0)
}

@(private)
lab_f :: proc(t: f32) -> f32 {
    if t > EPSILON_LAB {
        return cube_root(t)
    }
    return (KAPPA_LAB * t + 16) / 116
}

@(private)
linear_to_lab :: proc(c: Triple) -> Triple {
    xyz := D65_TO_D50 * (LINEAR_TO_XYZ * c)
    f := Triple{lab_f(xyz.x / D50_WHITE.x), lab_f(xyz.y / D50_WHITE.y), lab_f(xyz.z / D50_WHITE.z)}
    return {116 * f.y - 16, 500 * (f.x - f.y), 200 * (f.y - f.z)}
}

@(private)
lab_to_linear :: proc(c: Triple) -> Triple {
    fy := (c.x + 16) / 116
    fx := fy + c.y / 500
    fz := fy - c.z / 200
    x := fx * fx * fx if fx * fx * fx > EPSILON_LAB else (116 * fx - 16) / KAPPA_LAB
    y := fy * fy * fy if c.x > KAPPA_LAB * EPSILON_LAB else c.x / KAPPA_LAB
    z := fz * fz * fz if fz * fz * fz > EPSILON_LAB else (116 * fz - 16) / KAPPA_LAB
    return XYZ_TO_LINEAR * (D50_TO_D65 * (Triple{x, y, z} * D50_WHITE))
}

@(private)
to_polar :: proc(c: Triple) -> Triple {
    hue := math.to_degrees(math.atan2(c.z, c.y))
    return {c.x, math.hypot(c.y, c.z), math.mod(hue + 360, 360)}
}

@(private)
from_polar :: proc(c: Triple) -> Triple {
    radians := math.to_radians(c.z)
    return {c.x, c.y * math.cos(radians), c.y * math.sin(radians)}
}

@(private)
hsl_to_rgb :: proc(hue, saturation, lightness: f32) -> Triple {
    h := math.mod(math.mod(hue, 360) + 360, 360)
    a := saturation * min(lightness, 1 - lightness)
    rgb: Triple
    for n, i in ([3]f32{0, 8, 4}) {
        k := math.mod(n + h / 30, 12)
        rgb[i] = lightness - a * max(-1, min(k - 3, 9 - k, 1))
    }
    return rgb
}

@(private)
rgb_to_hsl :: proc(rgb: Triple) -> Triple {
    high := max(rgb.x, rgb.y, rgb.z)
    low := min(rgb.x, rgb.y, rgb.z)
    lightness := (high + low) / 2
    delta := high - low
    if delta == 0 {
        return {0, 0, lightness}
    }
    saturation: f32 = 0
    if lightness > 0 && lightness < 1 {
        saturation = (high - lightness) / min(lightness, 1 - lightness)
    }
    hue: f32
    if high == rgb.x {
        hue = (rgb.y - rgb.z) / delta + (6 if rgb.y < rgb.z else 0)
    } else if high == rgb.y {
        hue = (rgb.z - rgb.x) / delta + 2
    } else {
        hue = (rgb.x - rgb.y) / delta + 4
    }
    return {hue * 60, saturation, lightness}
}

@(private)
hwb_to_rgb :: proc(hue, white, black: f32) -> Triple {
    if white + black >= 1 {
        gray := white / (white + black)
        return {gray, gray, gray}
    }
    return hsl_to_rgb(hue, 1, 0.5) * (1 - white - black) + white
}

@(private)
into_space :: proc(space: Mix_Space, rgb: Triple) -> Triple {
    switch space {
    case .None, .Srgb: return rgb
    case .Srgb_Linear: return to_linear(rgb)
    case .Oklab:       return linear_to_oklab(to_linear(rgb))
    case .Oklch:       return to_polar(linear_to_oklab(to_linear(rgb)))
    case .Lab:         return linear_to_lab(to_linear(rgb))
    case .Lch:         return to_polar(linear_to_lab(to_linear(rgb)))
    case .Hsl:         return rgb_to_hsl(rgb)
    case .Hwb:
        hsl := rgb_to_hsl(rgb)
        return {hsl.x, min(rgb.x, rgb.y, rgb.z), 1 - max(rgb.x, rgb.y, rgb.z)}
    case .Xyz_D65:     return LINEAR_TO_XYZ * to_linear(rgb)
    case .Xyz_D50:     return D65_TO_D50 * (LINEAR_TO_XYZ * to_linear(rgb))
    }
    return rgb
}

@(private)
out_of_space :: proc(space: Mix_Space, c: Triple) -> Triple {
    switch space {
    case .None, .Srgb: return c
    case .Srgb_Linear: return from_linear(c)
    case .Oklab:       return from_linear(oklab_to_linear(c))
    case .Oklch:       return from_linear(oklab_to_linear(from_polar(c)))
    case .Lab:         return from_linear(lab_to_linear(c))
    case .Lch:         return from_linear(lab_to_linear(from_polar(c)))
    case .Hsl:         return hsl_to_rgb(c.x, c.y, c.z)
    case .Hwb:         return hwb_to_rgb(c.x, c.y, c.z)
    case .Xyz_D65:     return from_linear(XYZ_TO_LINEAR * c)
    case .Xyz_D50:     return from_linear(XYZ_TO_LINEAR * (D50_TO_D65 * c))
    }
    return c
}

// where the hue sit in a polar space, -1 for the others
@(private)
hue_index :: proc(space: Mix_Space) -> int {
    #partial switch space {
    case .Hsl, .Hwb:   return 0
    case .Oklch, .Lch: return 2
    }
    return -1
}

// a gray has no hue of its own, so it take the other color's
@(private)
powerless :: proc(space: Mix_Space, c: Triple) -> bool {
    #partial switch space {
    case .Hsl:   return c.y < 1e-6 || c.z < 1e-6 || c.z > 1 - 1e-6
    case .Hwb:   return c.y + c.z >= 1 - 1e-6
    case .Oklch: return c.y < 4e-6
    }
    return c.y < 0.0015
}

@(private)
blend_hue :: proc(from, to, amount: f32, method: Hue_Method) -> f32 {
    delta := to - from
    switch method {
    case .Shorter:
        if delta > 180 {
            delta -= 360
        } else if delta < -180 {
            delta += 360
        }
    case .Longer:
        if delta > 0 && delta < 180 {
            delta -= 360
        } else if delta > -180 && delta <= 0 {
            delta += 360
        }
    case .Increasing:
        if delta < 0 {
            delta += 360
        }
    case .Decreasing:
        if delta > 0 {
            delta -= 360
        }
    }
    return math.mod(math.mod(from + delta * amount, 360) + 360, 360)
}

// blend two straight alpha srgb colors the way color-mix() does
// fail when both percents are zero, the mix is then invalid like in a browser
@(private)
mix_colors :: proc(m: Color_Mix, first, second: [4]f32) -> (mixed: [4]f32, ok: bool) {
    p1, p2 := m.percents[0], m.percents[1]
    if p1 < 0 && p2 < 0 {
        p1, p2 = 50, 50
    } else if p1 < 0 {
        p1 = 100 - p2
    } else if p2 < 0 {
        p2 = 100 - p1
    }
    sum := p1 + p2
    if sum <= 0 {
        return {}, false
    }
    // percents adding to less than 100 make the result that much more see-through
    multiplier: f32 = sum / 100 if sum < 100 else 1
    p1 /= sum
    p2 /= sum

    a := into_space(m.space, first.rgb)
    b := into_space(m.space, second.rgb)
    hue := hue_index(m.space)
    if hue >= 0 {
        a_powerless := powerless(m.space, a) || first.a == 0
        b_powerless := powerless(m.space, b) || second.a == 0
        if a_powerless && !b_powerless {
            a[hue] = b[hue]
        } else if b_powerless && !a_powerless {
            b[hue] = a[hue]
        }
    }
    alpha := first.a * p1 + second.a * p2
    blended: Triple
    for i in 0 ..< 3 {
        if i == hue {
            blended[i] = blend_hue(a[i], b[i], p2, m.hue)
            continue
        }
        // premultiplied, so a transparent side add no color of its own
        if alpha != 0 {
            blended[i] = (a[i] * first.a * p1 + b[i] * second.a * p2) / alpha
        }
    }
    rgb := out_of_space(m.space, blended)
    // colors from the cascade are already in srgb, so a mix of them only drift out by rounding
    return {clamp(rgb.x, 0, 1), clamp(rgb.y, 0, 1), clamp(rgb.z, 0, 1), clamp(alpha * multiplier, 0, 1)}, true
}

// the color currentColor stand for here, the parent's when the property is color itself
@(private)
current_color :: proc(c: Context, p: Property) -> (color: [4]f32, ok: bool) {
    own := c.node.presented[.Color] if c.presentation else c.node.pending[.Color]
    if p != .Color && own.kind == .Color {
        return own.color, true
    }
    if c.parent == nil {
        return initial(.Color).color, true
    }
    inherited := c.parent.presented[.Color] if c.presentation else c.parent.pending[.Color]
    return inherited.color, inherited.kind == .Color
}

@(private)
resolve_mix :: proc(c: Context, p: Property, d: Declaration, depth: int) -> (v: Value, ok: bool) {
    if len(d.tokens) != 2 {
        return {}, false
    }
    colors: [2][4]f32
    for i in 0 ..< 2 {
        flats: Flats
        substitute_tokens(c, d.tokens[i:i + 1], &flats, depth + 1) or_return
        if flats.count != 1 || flats.items[0].slash || flats.items[0].comma {
            return {}, false
        }
        value := resolve_flat(c, p, flats.items[0], depth) or_return
        if value.kind == .Color {
            colors[i] = value.color
        } else if is_keyword(value, .Current_Color) {
            colors[i] = current_color(c, p) or_return
        } else {
            return {}, false
        }
    }
    mixed := mix_colors(d.mix, colors[0], colors[1]) or_return
    return {kind = .Color, color = mixed}, true
}
