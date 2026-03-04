shader_type spatial;

uniform sampler2D DEPTH_TEXTURE: hint_depth_texture, filter_linear_mipmap;
uniform sampler2D SCREEN_TEXTURE: hint_screen_texture, filter_nearest;
uniform sampler2D NORMAL_TEXTURE: hint_normal_roughness_texture, filter_nearest;

uniform float line_high_light = 0.2;
uniform float line_shadow = 0.55;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float GetLinearDepth(vec2 s_uv, sampler2D depth_texture, mat4 inv_projection_mat) {
	float depth = texture(depth_texture, s_uv).x;
	vec3 ndc = vec3(s_uv * 2.0 - 1.0, depth);
	vec4 view = inv_projection_mat * vec4(ndc, 1.0);
	return -view.z; 
}

vec3 GetNormal(vec2 uv, sampler2D normal_texture) {
	vec3 normal = texture(normal_texture, uv).rgb;
	normal = normal * 2.0 - 1.0;
	return normal;
	
}

float NormalEdgeIndicator(vec3 normal_edge_bias, vec3 normal, vec3 neighbor_normal, float depth_difference){
	float normal_difference = dot(normal - neighbor_normal, normal_edge_bias);
	float normal_indicator = clamp(smoothstep(-.01, .01, normal_difference), 0.0, 1.0);
	float depth_indicator = clamp(sign(depth_difference * .25 + .0025), 0.0, 1.0);
	return (1.0 - dot(normal, neighbor_normal)) * depth_indicator * normal_indicator;
}

void fragment() {
	vec2 texel_size = 1.0 / VIEWPORT_SIZE.xy;
	
	vec2 uv_offset[4];
	uv_offset[0] = SCREEN_UV + vec2(0.0, -1.0) * texel_size;
	uv_offset[1] = SCREEN_UV + vec2(0.0, 1.0) * texel_size;
	uv_offset[2] = SCREEN_UV + vec2(1.0, 0.0) * texel_size;
	uv_offset[3] = SCREEN_UV + vec2(-1.0, 0.0) * texel_size;
	
	// ---- PROFUNDIDADE
	
	float depth_difference = 0.0;
	float inv_depth_difference = 0.5;
	float depth = GetLinearDepth(SCREEN_UV, DEPTH_TEXTURE, INV_PROJECTION_MATRIX);
	
	for (int i = 0; i < uv_offset.length(); i++) {
		float d_off = GetLinearDepth(uv_offset[i], DEPTH_TEXTURE, INV_PROJECTION_MATRIX);
		depth_difference += clamp(d_off - depth, 0.0, 1.0);
		inv_depth_difference += depth - d_off;
	}
	inv_depth_difference = clamp(inv_depth_difference, 0.0, 1.0);
	inv_depth_difference = clamp(smoothstep(0.9, 0.9, inv_depth_difference) * 10.0, 0.0, 1.0);
	depth_difference = smoothstep(0.25, 0.3, depth_difference); // Esse valor talvez precise ser mudado.b
	
	// ---- NORMAIS
	float normal_difference = 0.0;
	vec3 normal_edge_bias = (vec3(1.0, 1.0, 1.0));
	vec3 normal = GetNormal(SCREEN_UV, NORMAL_TEXTURE);
	
	for (int i = 0; i < uv_offset.length(); i++){
		vec3 n_off = GetNormal(uv_offset[i], NORMAL_TEXTURE);
		normal_difference +=NormalEdgeIndicator(normal_edge_bias, normal, n_off, depth_difference);
	}
	normal_difference = smoothstep(0.2, 0.2, normal_difference);
	normal_difference = clamp(normal_difference - inv_depth_difference, 0.0, 1.0);
	
	float inner_lines = clamp(normal_difference - depth_difference, 0.0, 1.0);
	
	ALBEDO = texture(SCREEN_TEXTURE, SCREEN_UV).rgb;
	
	ALBEDO += inner_lines * line_high_light;
	ALBEDO -= ALBEDO * depth_difference * line_shadow; 
}

