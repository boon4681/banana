#version 330 core
in vec2 v_uv;
in vec4 v_color;
in float v_kind;
in float v_inner;
out vec4 frag;
uniform sampler2D u_tex;
uniform sampler2D u_aux;
uniform bool u_has_tex;
uniform int u_clip_count;
uniform mat3 u_clip[4];
uniform vec2 u_clip_size[4];
uniform vec4 u_clip_radius[4];
uniform vec4 u_clip_radius_y[4];

float median3(float r, float g, float b) {
	return max(min(r, g), min(max(r, g), b));
}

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

float edge_coverage() {
	vec2 e = min(v_uv, 1.0 - v_uv) / max(fwidth(v_uv), vec2(1e-6)) + 0.5;
	return clamp(e.x, 0.0, 1.0) * clamp(e.y, 0.0, 1.0);
}

// convert an sRGB color to linear, alpha and coverage are already linear
vec3 srgb_to_linear(vec3 c) {
    return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 yuv_to_rgb(float y, vec2 uv, int matrix_code) {
	uv -= 0.5;
	if (matrix_code < 2) {
		y = (y - 16.0 / 255.0) * (255.0 / 219.0);
		uv *= 255.0 / 224.0;
	}
	vec3 rgb;
	if (matrix_code == 0 || matrix_code == 2) {
		rgb = vec3(y + 1.402 * uv.y, y - 0.344136 * uv.x - 0.714136 * uv.y, y + 1.772 * uv.x);
	} else {
		rgb = vec3(y + 1.5748 * uv.y, y - 0.187324 * uv.x - 0.468124 * uv.y, y + 1.8556 * uv.x);
	}
	return clamp(rgb, 0.0, 1.0);
}

void main() {
	vec4 c = v_color;
	int mode = int(v_kind + 0.5);
	if (mode == 1) {
		c *= texture(u_tex, v_uv);
	} else if (mode == 2) {
		vec3 sample_rgb = texture(u_tex, v_uv).rgb;
		float signed_distance = median3(sample_rgb.r, sample_rgb.g, sample_rgb.b) - 0.5;
		vec2 unit_range = vec2(4.0) / vec2(textureSize(u_tex, 0));
		vec2 screen_tex_size = vec2(1.0) / fwidth(v_uv);
		float screen_px_range = max(0.5 * dot(unit_range, screen_tex_size), 1.0);
		float coverage = clamp(screen_px_range * signed_distance + 0.5, 0.0, 1.0);
		c.a *= coverage;
	} else if (mode == 3) {
		float d = length(v_uv);
		vec2 normal = v_uv / max(d, 1e-6);
		vec2 gradient = vec2(dot(normal, dFdx(v_uv)), dot(normal, dFdy(v_uv)));
		float px = max(length(gradient), 1e-6);
		float dist = (1.0 - d) / px;
		float coverage;
		if (v_inner > 0.0) {
			// evaluate the ring once, separate edge fades lose coverage on thin strokes
			dist = min(dist, (d - v_inner) / px);
			float width = min((1.0 - v_inner) / px, 1.0);
			coverage = clamp(width * (dist + 1.0 - 0.5 * width), 0.0, 1.0);
		} else {
			coverage = clamp(dist + 0.5, 0.0, 1.0);
		}
		c.a *= coverage;
	} else if (mode == 4) {
		c.a *= edge_coverage();
	} else if (mode == 5) {
		c *= texture(u_tex, clamp(v_uv, 0.0, 1.0));
		c.a *= edge_coverage();
	} else if (mode == 6) {
		c.a *= 1.0 - smoothstep(v_inner, 1.0, length(v_uv));
	} else if (mode == 7) {
		c.rgb = c.a > 0.0 ? c.rgb / c.a : vec3(0.0);
	} else if (mode == 8) {
		c.rgb *= yuv_to_rgb(texture(u_tex, v_uv).r, texture(u_aux, v_uv).rg, int(v_inner * 65535.0 + 0.5));
	}
	if (u_clip_count > 0) c.a *= clip_coverage();
	c.rgb = srgb_to_linear(c.rgb);
	frag = c;
}
