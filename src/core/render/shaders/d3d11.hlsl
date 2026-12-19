// SV_Position is top-left, so clip matrices dont need the flip gl_FragCoord need

cbuffer Params : register(b0) {
    float2 u_resolution;
    int    u_has_tex;
    int    u_clip_count;
    float4 u_transform[3];     // mat3 columns
    float4 u_clip[12];         // 4 mat3s, 3 columns each
    float4 u_clip_size[4];
    float4 u_clip_radius[4];
    float4 u_clip_radius_y[4];
    float4 u_color[4];         // rows of the effect color matrix
    float4 u_offset;
    float4 u_tint;
    float2 u_step;
    int    u_taps;
    float  u_sigma;
    int    u_shadow;
    int    u_robin_width;
    float  u_px_range;
    int    u_samples;
};

Texture2D            u_tex      : register(t0);
Buffer<float2>       u_curves   : register(t1);
Buffer<float2>       u_robin    : register(t2);
Texture2DMS<float4>  u_ms       : register(t3);
Texture2D            u_aux      : register(t4);
SamplerState         u_sampler  : register(s0);

struct Quad_In {
    float2 pos   : POSITION;
    float2 uv    : TEXCOORD0;
    float4 color : COLOR;
    uint   mode  : MODE;
};

struct Glyph_In {
    float2 pos    : POSITION;
    float2 uv     : TEXCOORD0;
    float4 color  : COLOR;
    uint2  curves : CURVES;
};

struct V2P {
    float4 pos   : SV_Position;
    float2 uv    : TEXCOORD0;
    float4 color : COLOR;
    nointerpolation uint2 extra : EXTRA;
};

float3 srgb_to_linear(float3 c) {
    return lerp(c / 12.92, pow((c + 0.055) / 1.055, 2.4), step(0.04045, c));
}

float4 to_clip(float2 p) {
    float2 pos = u_transform[0].xy * p.x + u_transform[1].xy * p.y + u_transform[2].xy;
    float2 ndc = pos / u_resolution * 2.0 - 1.0;
    return float4(ndc.x, -ndc.y, 0.0, 1.0);
}

V2P vs_quad(Quad_In i) {
    V2P o;
    o.pos = to_clip(i.pos);
    o.uv = i.uv;
    o.color = i.color;
    o.extra = uint2(i.mode & 0xFFFFu, i.mode >> 16);
    return o;
}

V2P vs_glyph(Glyph_In i) {
    V2P o;
    o.pos = to_clip(i.pos);
    o.uv = i.uv;
    o.color = i.color;
    o.extra = i.curves;
    return o;
}

V2P vs_robin(Glyph_In i) {
    V2P o;
    o.pos = to_clip(i.pos);
    o.uv = i.uv;
    o.color = float4(srgb_to_linear(i.color.rgb), i.color.a);
    float luma = dot(i.color.rgb, float3(0.2126, 0.7152, 0.0722));
    o.extra = uint2(i.curves.x, asuint(luma));
    return o;
}

float clip_coverage(float2 frag) {
    float a = 1.0;
    for (int i = 0; i < 4; i++) {
        if (i >= u_clip_count) break;
        float2 q = u_clip[i * 3].xy * frag.x + u_clip[i * 3 + 1].xy * frag.y + u_clip[i * 3 + 2].xy;
        float2 sz = u_clip_size[i].xy;
        float4 rx = u_clip_radius[i];
        float4 ry = u_clip_radius_y[i];
        float sd = max(max(-q.x, q.x - sz.x), max(-q.y, q.y - sz.y));
        if (any(rx > 0.0)) {
            float4 dx = float4(rx.x - q.x, q.x - (sz.x - rx.y), q.x - (sz.x - rx.z), rx.w - q.x);
            float4 dy = float4(ry.x - q.y, ry.y - q.y, q.y - (sz.y - ry.z), q.y - (sz.y - ry.w));
            float4 hit = step(0.0, dx) * step(0.0, dy) * step(1e-6, rx) * step(1e-6, ry);
            float2 cd = float2(dot(dx, hit), dot(dy, hit));
            float2 cr = float2(dot(rx, hit), dot(ry, hit));
            if (cr.x > 0.0) {
                float2 n = cd / cr;
                float k = length(n);
                sd = max(sd, (k - 1.0) * k / max(length(n / cr), 1e-6));
            }
        }
        a *= saturate(0.5 - sd);
    }
    return a;
}

float3 linear_to_srgb(float3 c) {
    c = max(c, 0.0);
    return lerp(c * 12.92, 1.055 * pow(c, 1.0 / 2.4) - 0.055, step(0.0031308, c));
}

float median3(float r, float g, float b) {
    return max(min(r, g), min(max(r, g), b));
}

float edge_coverage(float2 uv) {
    float2 e = min(uv, 1.0 - uv) / max(fwidth(uv), 1e-6) + 0.5;
    return saturate(e.x) * saturate(e.y);
}

float3 yuv_to_rgb(float y, float2 uv, uint matrix_code) {
    uv -= 0.5;
    if (matrix_code < 2) {
        y = (y - 16.0 / 255.0) * (255.0 / 219.0);
        uv *= 255.0 / 224.0;
    }
    float3 rgb;
    if (matrix_code == 0 || matrix_code == 2) {
        rgb = float3(y + 1.402 * uv.y, y - 0.344136 * uv.x - 0.714136 * uv.y, y + 1.772 * uv.x);
    } else {
        rgb = float3(y + 1.5748 * uv.y, y - 0.187324 * uv.x - 0.468124 * uv.y, y + 1.8556 * uv.x);
    }
    return saturate(rgb);
}

float4 ps_quad(V2P i) : SV_Target {
    float4 c = i.color;
    uint mode = i.extra.x;
    float inner = float(i.extra.y) / 65535.0;
    if (mode == 1) {
        c *= u_tex.Sample(u_sampler, i.uv);
    } else if (mode == 2) {
        float3 s = u_tex.Sample(u_sampler, i.uv).rgb;
        float signed_distance = median3(s.r, s.g, s.b) - 0.5;
        float w, h;
        u_tex.GetDimensions(w, h);
        float2 unit_range = 4.0 / float2(w, h);
        float2 screen_tex_size = 1.0 / fwidth(i.uv);
        float screen_px_range = max(0.5 * dot(unit_range, screen_tex_size), 1.0);
        c.a *= saturate(screen_px_range * signed_distance + 0.5);
    } else if (mode == 3) {
        float d = length(i.uv);
        float2 normal = i.uv / max(d, 1e-6);
        float2 gradient = float2(dot(normal, ddx(i.uv)), dot(normal, ddy(i.uv)));
        float px = max(length(gradient), 1e-6);
        float dist = (1.0 - d) / px;
        float coverage;
        if (inner > 0.0) {
            dist = min(dist, (d - inner) / px);
            float width = min((1.0 - inner) / px, 1.0);
            coverage = saturate(width * (dist + 1.0 - 0.5 * width));
        } else {
            coverage = saturate(dist + 0.5);
        }
        c.a *= coverage;
    } else if (mode == 4) {
        c.a *= edge_coverage(i.uv);
    } else if (mode == 5) {
        c *= u_tex.Sample(u_sampler, saturate(i.uv));
        c.a *= edge_coverage(i.uv);
    } else if (mode == 6) {
        c.a *= 1.0 - smoothstep(inner, 1.0, length(i.uv));
    } else if (mode == 7) {
        c.rgb = c.a > 0.0 ? c.rgb / c.a : float3(0.0, 0.0, 0.0);
    } else if (mode == 8) {
        c.rgb *= yuv_to_rgb(u_tex.Sample(u_sampler, i.uv).r, u_aux.Sample(u_sampler, i.uv).rg, i.extra.y);
    }
    if (u_clip_count > 0) c.a *= clip_coverage(i.pos.xy);
    c.rgb = srgb_to_linear(c.rgb);
    return c;
}

float4 ps_effect(V2P i) : SV_Target {
    float4 sum = u_tex.Sample(u_sampler, i.uv);
    if (u_taps > 0) {
        float total = 1.0;
        for (int t = 1; t <= 24; t++) {
            if (t > u_taps) break;
            float w = exp(-0.5 * float(t * t) / (u_sigma * u_sigma));
            sum += (u_tex.Sample(u_sampler, i.uv + u_step * float(t)) + u_tex.Sample(u_sampler, i.uv - u_step * float(t))) * w;
            total += 2.0 * w;
        }
        sum /= total;
    }
    float4 c;
    if (u_shadow != 0) {
        float3 tint = u_tint.a > 0.0 ? srgb_to_linear(u_tint.rgb / u_tint.a) * u_tint.a : 0.0;
        c = float4(tint, u_tint.a) * sum.a;
    } else {
        float4 straight = sum.a > 0.0 ? float4(sum.rgb / sum.a, sum.a) : 0.0;
        straight.rgb = linear_to_srgb(straight.rgb);
        c = saturate(float4(dot(u_color[0], straight), dot(u_color[1], straight), dot(u_color[2], straight), dot(u_color[3], straight)) + u_offset);
        c.rgb = srgb_to_linear(c.rgb);
        c.rgb *= c.a;
    }
    c *= i.color.a;
    if (u_clip_count > 0) c *= clip_coverage(i.pos.xy);
    return c;
}

// glyph pipeline adapted from GreenLightning/gpu-font-rendering (MIT)
float compute_coverage(float inverse_diameter, float2 p0, float2 p1, float2 p2) {
    uint code = (0x2E74u >> (((p0.y > 0.0) ? 2u : 0u) + ((p1.y > 0.0) ? 4u : 0u) + ((p2.y > 0.0) ? 8u : 0u))) & 3u;
    if (code == 0u) return 0.0;
    float2 a = p0 - 2.0 * p1 + p2;
    float2 b = p0 - p1;
    float2 c = p0;
    float t0, t1;
    if (abs(a.y) >= 1e-5) {
        float s = sqrt(max(b.y * b.y - a.y * c.y, 0.0));
        t0 = (b.y - s) / a.y;
        t1 = (b.y + s) / a.y;
    } else {
        t0 = c.y / (2.0 * b.y);
        t1 = t0;
    }
    float alpha = 0.0;
    if ((code & 1u) != 0u) {
        float x = (a.x * t0 - 2.0 * b.x) * t0 + c.x;
        alpha += saturate(x * inverse_diameter + 0.5);
    }
    if (code > 1u) {
        float x = (a.x * t1 - 2.0 * b.x) * t1 + c.x;
        alpha -= saturate(x * inverse_diameter + 0.5);
    }
    return alpha;
}

float2 rotate90(float2 v) { return float2(v.y, -v.x); }

float4 ps_glyph(V2P i) : SV_Target {
    float alpha = 0.0;
    float2 inverse_diameter = 1.0 / fwidth(i.uv);
    int base = int(i.extra.x) * 3;
    int count = int(i.extra.y);
    for (int k = 0; k < count; k++) {
        float2 p0 = u_curves.Load(base + 3 * k) - i.uv;
        float2 p1 = u_curves.Load(base + 3 * k + 1) - i.uv;
        float2 p2 = u_curves.Load(base + 3 * k + 2) - i.uv;
        alpha += compute_coverage(inverse_diameter.x, p0, p1, p2);
        alpha += compute_coverage(inverse_diameter.y, rotate90(p0), rotate90(p1), rotate90(p2));
    }
    alpha = saturate(alpha * 0.5);
    return float4(srgb_to_linear(i.color.rgb), i.color.a * alpha * clip_coverage(i.pos.xy));
}

// port of jamesthomasgriffin/robin
float step_below(float edge, float x) { return x < edge ? 1.0 : 0.0; }
float closest(float a, float b) { return abs(a) < abs(b) ? a : b; }

uint eligibility(float y1, float y2, float y3, float y) {
    uint shift = uint(y > y1) | (uint(y > y2) << 1) | (uint(y > y3) << 2);
    return (0x2E74u >> shift) & 0x0101u;
}

bool solve_quadratic(float a, float b, float c, out float2 roots, out bool double_root) {
    roots = 0.0;
    double_root = false;
    if (abs(a) < 1.0 / 65536.0) {
        if (abs(b) < 1e-12) return false;
        roots = -c / b;
        return true;
    }
    float d = sqrt(max(b * b - 4.0 * a * c, 0.0));
    roots = float2(-b - d, -b + d) / (2.0 * a);
    double_root = d == 0.0;
    return true;
}

void accumulate_curve(int base, float line_y, float2 q, inout float winding, inout float prox_x, inout float prox_y) {
    float2 p1 = u_robin.Load(base);
    float2 p2 = u_robin.Load(base + 1);
    float2 p3 = u_robin.Load(base + 2);
    winding += step_below(q.x, p1.x) * step_below(line_y, p1.y) - step_below(q.x, p3.x) * step_below(line_y, p3.y);
    uint v_code = eligibility(p1.x, p2.x, p3.x, q.x);
    uint h_code = eligibility(p1.y, p2.y, p3.y, q.y);
    if ((v_code | h_code) == 0u) return;

    float2 a = p1 - 2.0 * p2 + p3;
    float2 b = 2.0 * (p2 - p1);
    if (v_code != 0u) {
        float2 roots; bool dbl;
        if (solve_quadratic(a.x, b.x, p1.x - q.x, roots, dbl)) {
            if ((v_code & 1u) != 0u) {
                float yx = (a.y * roots.x + b.y) * roots.x + p1.y;
                winding += step_below(q.y, yx);
                if (!dbl) prox_y = closest(prox_y, q.y - yx);
            }
            if (v_code > 1u) {
                float yy = (a.y * roots.y + b.y) * roots.y + p1.y;
                winding -= step_below(q.y, yy);
                if (!dbl) prox_y = closest(prox_y, yy - q.y);
            }
        }
    }
    if (h_code != 0u) {
        float2 roots; bool dbl;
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
}

float text_coverage_luma(float a, float luma) {
    return lerp(1.0 - pow(1.0 - a, 1.8), pow(a, 1.8), luma);
}

float4 ps_robin(V2P i) : SV_Target {
    float2 pixels_per_unit = 1.2 / fwidth(i.uv);
    int2 cell = int2(floor(clamp(i.uv, 0.0, 15.999)));
    int cell_index = int(i.extra.x) + cell.y * 16 + cell.x;
    float2 record = u_robin.Load(cell_index);
    uint encoded = uint(round(record.x));
    float winding = float(int((encoded >> 8) & 255u) - 128);
    int count = int(encoded & 255u);
    float prox_x = 3.4e38;
    float prox_y = 3.4e38;
    int p = int(round(record.y));
    float line_y = float(cell.y);
    float2 pair = 0.0;
    [loop]
    for (int k = 0; k < count; k++) {
        if ((k & 1) == 0) pair = u_robin.Load(p++);
        int base = int(round((k & 1) == 0 ? pair.x : pair.y));
        accumulate_curve(base, line_y, i.uv, winding, prox_x, prox_y);
    }
    float proximity = closest(prox_x * pixels_per_unit.x, -prox_y * pixels_per_unit.y);
    float alpha;
    if (winding == 0.0)       alpha = max(0.5 - 0.5 * abs(proximity), 0.0);
    else if (winding == 1.0)  alpha = (proximity > 0.0) ? 1.0 : min(0.5 - proximity, 1.0);
    else if (winding == -1.0) alpha = (proximity < 0.0) ? 1.0 : min(0.5 + proximity, 1.0);
    else                      alpha = 1.0;
    if (alpha <= 0.0) discard;
    float cov = alpha >= 1.0 ? 1.0 : text_coverage_luma(alpha, asfloat(i.extra.y));
    float ca = u_clip_count > 0 ? clip_coverage(i.pos.xy) : 1.0;
    return float4(i.color.rgb, i.color.a * cov * ca);
}

float4 ps_msdf(V2P i) : SV_Target {
    float3 s = u_tex.Sample(u_sampler, i.uv).rgb;
    float signed_distance = median3(s.r, s.g, s.b) - 0.5;
    float w, h;
    u_tex.GetDimensions(w, h);
    float2 unit_range = u_px_range / float2(w, h);
    float2 screen_tex_size = 1.0 / fwidth(i.uv);
    float screen_px_range = max(0.5 * dot(unit_range, screen_tex_size), 1.0);
    float coverage = saturate(screen_px_range * signed_distance + 0.5);
    return float4(srgb_to_linear(i.color.rgb), i.color.a * coverage * clip_coverage(i.pos.xy));
}

// a clear that respect the scissor, ClearRenderTargetView ignore it
float4 ps_clear(float4 pos : SV_Position) : SV_Target {
    return u_tint;
}

float4 vs_fullscreen(uint id : SV_VertexID) : SV_Position {
    float2 p = float2((id << 1) & 2, id & 2);
    return float4(p * 2.0 - 1.0, 0.0, 1.0);
}

// present through an sRGB view, so loads come back linear and premultiplied
float4 ps_present(float4 pos : SV_Position) : SV_Target {
    float4 c = u_tex.Load(int3(pos.xy, 0));
    float3 straight = c.a > 0.0 ? c.rgb / c.a : 0.0;
    return float4(linear_to_srgb(straight) * c.a, c.a);
}

// resolve averaged as light, a hardware resolve is up to the driver
float4 ps_resolve(float4 pos : SV_Position) : SV_Target {
    int2 at = int2(pos.xy);
    float4 sum = 0.0;
    for (int s = 0; s < u_samples; s++) sum += u_ms.Load(at, s);
    return sum / float(u_samples);
}
