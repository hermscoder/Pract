// World-space prototype grid. 1 cell = 1 meter, bold line every 4 m.
// Lets you judge distances and speed while tuning movement.
shader_type spatial;

uniform vec3 base_color : source_color = vec3(0.55, 0.57, 0.62);
uniform vec3 line_color : source_color = vec3(0.25, 0.27, 0.32);
uniform float cell = 1.0;
uniform float line_width = 0.025;

varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

float grid(vec2 uv, float size, float width) {
	vec2 g = abs(fract(uv / size - 0.5) - 0.5) * size;
	return 1.0 - smoothstep(0.0, width, min(g.x, g.y));
}

void fragment() {
	vec3 n = abs(world_normal);
	vec2 uv = n.y > 0.5 ? world_pos.xz : (n.x > 0.5 ? world_pos.zy : world_pos.xy);
	float minor = grid(uv, cell, line_width) * 0.45;
	float major = grid(uv, cell * 4.0, line_width * 2.0);
	ALBEDO = mix(base_color, line_color, max(minor, major));
	ROUGHNESS = 0.85;
}
