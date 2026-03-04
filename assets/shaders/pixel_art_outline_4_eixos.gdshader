shader_type spatial;
render_mode unshaded;

// ============================================================
//  PIXEL ART OUTLINE SHADER — Godot 4
//  Detecta bordas via profundidade + normais.
//  Compatível com SubViewport pixelado para efeito retro.
// ============================================================

// --- Texturas (não altere)
uniform sampler2D DEPTH_TEXTURE   : hint_depth_texture,          filter_linear_mipmap;
uniform sampler2D SCREEN_TEXTURE  : hint_screen_texture,         filter_nearest;
uniform sampler2D NORMAL_TEXTURE  : hint_normal_roughness_texture, filter_nearest;

// ============================================================
//  GRUPO: CONTORNO EXTERNO (bordas de profundidade)
// ============================================================

/// Ativa/desativa bordas de profundidade
uniform bool  depth_edge_enabled   = true;

/// Sensibilidade da detecção — valores maiores capturam mudanças menores de profundidade
/// Intervalo sugerido: 0.05 ~ 2.0
uniform float depth_sensitivity    = 0.4;

/// Suavidade da transição da borda (0 = dura, 1 = suave)
/// Intervalo sugerido: 0.0 ~ 0.5
uniform float depth_edge_softness  = 0.05;

/// Cor das bordas de profundidade
uniform vec4  depth_edge_color     : source_color = vec4(0.0, 0.0, 0.0, 1.0);

/// Intensidade da cor da borda de profundidade
/// Intervalo sugerido: 0.0 ~ 1.0
uniform float depth_edge_strength  = 1.0;

// ============================================================
//  GRUPO: CONTORNO INTERNO (bordas de normal / chanfro)
// ============================================================

/// Ativa/desativa bordas de normais (detalhes internos de geometria)
uniform bool  normal_edge_enabled  = true;

/// Sensibilidade das normais — valores altos detectam ângulos menores
/// Intervalo sugerido: 0.1 ~ 3.0
uniform float normal_sensitivity   = 1.0;

/// Cor das bordas internas
uniform vec4  normal_edge_color    : source_color = vec4(0.0, 0.0, 0.0, 1.0);

/// Intensidade da cor da borda interna
/// Intervalo sugerido: 0.0 ~ 1.0
uniform float normal_edge_strength = 0.7;

// ============================================================
//  GRUPO: ILUMINAÇÃO TOON (highlight e sombra de contorno)
// ============================================================

/// Clareia pixels próximos a bordas (efeito de luz na borda)
/// Intervalo sugerido: 0.0 ~ 0.5
uniform float highlight_amount     = 0.0;

/// Escurece pixels na borda de profundidade (sombra projetada)
/// Intervalo sugerido: 0.0 ~ 0.8
uniform float shadow_amount        = 0.45;

// ============================================================
//  GRUPO: AJUSTES GERAIS
// ============================================================

/// Espessura do kernel de detecção em texels
/// 1 = borda fina, 2 = borda dupla/grossa
uniform int   edge_thickness       = 1;

/// Mistura entre a cena original e o resultado com bordas
/// 0.0 = só cena original, 1.0 = efeito completo
uniform float blend_amount         = 1.0;

// ============================================================
//  UTILITÁRIOS
// ============================================================

void vertex() {
	// Fullscreen pass — não mover
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float GetLinearDepth(vec2 uv, mat4 inv_proj) {
	float raw   = texture(DEPTH_TEXTURE, uv).x;
	vec3  ndc   = vec3(uv * 2.0 - 1.0, raw);
	vec4  view  = inv_proj * vec4(ndc, 1.0);
	view /= view.w;
	return -view.z;
}

vec3 GetNormal(vec2 uv) {
	return normalize(texture(NORMAL_TEXTURE, uv).rgb * 2.0 - 1.0);
}

// Retorna [0,1]: 1 = diferença grande de normais => borda
float NormalEdge(vec3 n, vec3 n_neighbor, float depth_diff) {
	float nd  = dot(n - n_neighbor, vec3(1.0));
	float ni  = clamp(smoothstep(-0.01, 0.01, nd), 0.0, 1.0);
	float di  = clamp(sign(depth_diff * 0.25 + 0.0025), 0.0, 1.0);
	return (1.0 - dot(n, n_neighbor)) * di * ni;
}

// ============================================================
//  FRAGMENT
// ============================================================

void fragment() {
	vec2 texel = 1.0 / VIEWPORT_SIZE.xy;
	float t    = float(edge_thickness);

	// Vizinhos em cruz
	vec2 offsets[4];
	offsets[0] = SCREEN_UV + vec2( 0.0, -t) * texel;
	offsets[1] = SCREEN_UV + vec2( 0.0,  t) * texel;
	offsets[2] = SCREEN_UV + vec2( t,  0.0) * texel;
	offsets[3] = SCREEN_UV + vec2(-t,  0.0) * texel;

	// ---- PROFUNDIDADE ----------------------------------------
	float depth_edge = 0.0;

	if (depth_edge_enabled) {
		float depth = GetLinearDepth(SCREEN_UV, INV_PROJECTION_MATRIX);
		float diff  = 0.0;
		for (int i = 0; i < 4; i++) {
			float d = GetLinearDepth(offsets[i], INV_PROJECTION_MATRIX);
			diff   += clamp(d - depth, 0.0, 1.0);
		}
		float lo = max(0.0, depth_sensitivity - depth_edge_softness);
		float hi = depth_sensitivity + depth_edge_softness;
		depth_edge = smoothstep(lo, hi, diff);
	}

	// ---- NORMAIS ---------------------------------------------
	float normal_edge = 0.0;

	if (normal_edge_enabled) {
		vec3  n    = GetNormal(SCREEN_UV);
		float diff = 0.0;
		for (int i = 0; i < 4; i++) {
			vec3 n2  = GetNormal(offsets[i]);
			diff    += NormalEdge(n, n2, depth_edge);
		}
		float lo = max(0.0, normal_sensitivity * 0.1 - 0.02);
		float hi = normal_sensitivity * 0.1 + 0.02;
		normal_edge = clamp(smoothstep(lo, hi, diff * normal_sensitivity * 0.5), 0.0, 1.0);
		// Suprime normais onde já há borda de profundidade forte
		normal_edge = clamp(normal_edge - depth_edge * 0.8, 0.0, 1.0);
	}

	// ---- COR BASE --------------------------------------------
	vec3 scene = texture(SCREEN_TEXTURE, SCREEN_UV).rgb;

	// ---- COMPOSIÇÃO ------------------------------------------
	vec3 result = scene;

	// Sombra na borda de profundidade
	result = mix(result, result * (1.0 - shadow_amount), depth_edge * float(depth_edge_enabled));

	// Highlight nas bordas internas
	result = mix(result, result + highlight_amount, normal_edge * float(normal_edge_enabled));

	// Cor das bordas de profundidade
	result = mix(result,
	             mix(result, depth_edge_color.rgb, depth_edge_color.a),
	             depth_edge * depth_edge_strength * float(depth_edge_enabled));

	// Cor das bordas de normais
	result = mix(result,
	             mix(result, normal_edge_color.rgb, normal_edge_color.a),
	             normal_edge * normal_edge_strength * float(normal_edge_enabled));

	// Blend global com a cena original
	ALBEDO = mix(scene, result, blend_amount);
}
