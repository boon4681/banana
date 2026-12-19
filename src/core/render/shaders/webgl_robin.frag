#version 300 es
// port of jamesthomasgriffin/robin
precision highp float;
precision highp int;
precision highp sampler2D;

in vec2 v_uv;
in vec4 v_color;
flat in uvec2 v_robin;
out vec4 frag;
uniform sampler2D u_robin_data;
uniform int u_robin_data_width;

vec2 data_point(int i) {
    return texelFetch(u_robin_data, ivec2(i % u_robin_data_width, i / u_robin_data_width), 0).xy;
}

float step_below(float edge, float x) { return x < edge ? 1.0 : 0.0; }
float closest(float a, float b) { return abs(a) < abs(b) ? a : b; }

uint eligibility(float y1, float y2, float y3, float y) {
    uint shift = uint(y > y1) | (uint(y > y2) << 1) | (uint(y > y3) << 2);
    return (0x2E74u >> shift) & 0x0101u;
}

bool solve_quadratic(float a, float b, float c, out vec2 roots, out bool double_root) {
    if (abs(a) < 1.0 / 65536.0) {
        if (abs(b) < 1e-12) return false;
        roots = vec2(-c / b);
        double_root = false;
        return true;
    }
    float d = sqrt(max(b * b - 4.0 * a * c, 0.0));
    roots = vec2(-b - d, -b + d) / (2.0 * a);
    double_root = d == 0.0;
    return true;
}

// get the signed crossing count of the L-path in .x
// and in .yz the signed pixel distance of q to the curve along each axis, used for AA
vec3 curve_crossing(vec2 p1, vec2 p2, vec2 p3, float line_y, vec2 q) {
    float change = step_below(q.x, p1.x) * step_below(line_y, p1.y)
                 - step_below(q.x, p3.x) * step_below(line_y, p3.y);
    uint v_code = eligibility(p1.x, p2.x, p3.x, q.x);
    uint h_code = eligibility(p1.y, p2.y, p3.y, q.y);
    if ((v_code | h_code) == 0u) return vec3(change, 3.4e38, 3.4e38);
    vec2 a = p1 - 2.0 * p2 + p3;
    vec2 b = 2.0 * (p2 - p1);
    float prox_x = 3.4e38;
    float prox_y = 3.4e38;
    if (v_code != 0u) {
        vec2 roots; bool dbl;
        if (solve_quadratic(a.x, b.x, p1.x - q.x, roots, dbl)) {
            if ((v_code & 1u) != 0u) {
                float yx = (a.y * roots.x + b.y) * roots.x + p1.y;
                change += step_below(q.y, yx);
                if (!dbl) prox_y = closest(prox_y, q.y - yx);
            }
            if (v_code > 1u) {
                float yy = (a.y * roots.y + b.y) * roots.y + p1.y;
                change -= step_below(q.y, yy);
                if (!dbl) prox_y = closest(prox_y, yy - q.y);
            }
        }
    }
    if (h_code != 0u) {
        vec2 roots; bool dbl;
        if (solve_quadratic(a.y, b.y, p1.y - q.y, roots, dbl) && !dbl) {
            if ((h_code & 1u) != 0u) {
                float xx = (a.x * roots.x + b.x) * roots.x + p1.x;
                prox_x = closest(prox_x, q.x - xx);
            }
            if (h_code > 1u) {
                float xy = (a.x * roots.y + b.x) * roots.y + p1.x;
                prox_x = closest(prox_x, xy - q.x);
            }
        }
    }
    return vec3(change, prox_x, prox_y);
}

uniform int u_clip_count;
uniform mat3 u_clip[4];
uniform vec2 u_clip_size[4];
uniform vec4 u_clip_radius[4];
uniform vec4 u_clip_radius_y[4];
float clip_coverage() {
    float a = 1.0;
    for (int i = 0; i < 4; i++) {
        if (i >= u_clip_count) break;
        vec2 q = (u_clip[i] * vec3(gl_FragCoord.xy, 1.0)).xy;
        vec2 sz = u_clip_size[i];
        vec4 rx = u_clip_radius[i];
        vec4 ry = u_clip_radius_y[i];
        float sd = max(max(-q.x, q.x - sz.x), max(-q.y, q.y - sz.y));
        vec2 cd = vec2(0.0);
        vec2 cr = vec2(0.0);
        if (q.x < rx.x && q.y < ry.x) { cd = vec2(rx.x - q.x, ry.x - q.y); cr = vec2(rx.x, ry.x); }
        else if (q.x > sz.x - rx.y && q.y < ry.y) { cd = vec2(q.x - (sz.x - rx.y), ry.y - q.y); cr = vec2(rx.y, ry.y); }
        else if (q.x > sz.x - rx.z && q.y > sz.y - ry.z) { cd = vec2(q.x - (sz.x - rx.z), q.y - (sz.y - ry.z)); cr = vec2(rx.z, ry.z); }
        else if (q.x < rx.w && q.y > sz.y - ry.w) { cd = vec2(rx.w - q.x, q.y - (sz.y - ry.w)); cr = vec2(rx.w, ry.w); }
        if (cr.x > 0.0 && cr.y > 0.0) {
            vec2 n = cd / cr;
            float k = length(n);
            sd = max(sd, (k - 1.0) * k / max(length(n / cr), 1e-6));
        }
        a *= clamp(0.5 - sd, 0.0, 1.0);
    }
    return a;
}

// convert an sRGB color to linear, alpha and coverage are already linear
vec3 srgb_to_linear(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

float text_coverage(float a, vec3 rgb) {
    float luma = dot(rgb, vec3(0.2126, 0.7152, 0.0722));
    return mix(1.0 - pow(1.0 - a, 1.8), pow(a, 1.8), luma);
}

void main() {
    vec2 pixels_per_unit = 1.2 / fwidth(v_uv);
    ivec2 cell = ivec2(floor(clamp(v_uv, vec2(0.0), vec2(15.999))));
    int cell_index = int(v_robin.x) + cell.y * 16 + cell.x;
    vec2 record = data_point(cell_index);
    uint encoded = uint(round(record.x));
    float winding = float(int((encoded >> 8) & 255u) - 128);
    int count = int(encoded & 255u);
    int p = int(round(record.y));
    float line_y = float(cell.y);
    float prox_x = 3.4e38;
    float prox_y = 3.4e38;
    vec2 pair = vec2(0.0);
    for (int i = 0; i < count; i++) {
        if ((i & 1) == 0) pair = data_point(p++);
        int base = int(round((i & 1) == 0 ? pair.x : pair.y));
        vec3 cnb = curve_crossing(
            data_point(base), data_point(base + 1), data_point(base + 2),
            line_y, v_uv);
        winding += cnb.x;
        prox_x = closest(prox_x, cnb.y);
        prox_y = closest(prox_y, cnb.z);
    }
    float proximity = closest(prox_x * pixels_per_unit.x, -prox_y * pixels_per_unit.y);
    float alpha;
    if (winding == 0.0)       alpha = max(0.5 - 0.5 * abs(proximity), 0.0);
    else if (winding == 1.0)  alpha = (proximity > 0.0) ? 1.0 : min(0.5 - proximity, 1.0);
    else if (winding == -1.0) alpha = (proximity < 0.0) ? 1.0 : min(0.5 + proximity, 1.0);
    else                      alpha = 1.0;
    if (alpha <= 0.0) discard;
    float cov = alpha >= 1.0 ? 1.0 : text_coverage(alpha, v_color.rgb);
    float ca = u_clip_count > 0 ? clip_coverage() : 1.0;
    frag = vec4(srgb_to_linear(v_color.rgb), v_color.a * cov * ca);
}
