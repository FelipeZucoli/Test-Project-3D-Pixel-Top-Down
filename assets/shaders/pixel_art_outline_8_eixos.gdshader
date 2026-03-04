shader_type spatial;
render_mode unshaded;

// ============================================================
//  PIXEL ART OUTLINE SHADER v2 — Godot 4
//  Kernel 8-tap (cruz + diagonal) para capturar cantos
//  côncavos e arestas internas que v1 perdia.
// ============================================================

// --- Texturas (não altere)
uniform sampler2D DEPTH_TEXTURE   : hint_depth_texture,             filter_linear_mipmap;
uniform sampler2D SCREEN_TEXTURE  : hint_screen_texture,            filter_nearest;
uniform sampler2D NORMAL_TEXTURE  : hint_normal_roughness_texture,  filter_nearest;

// ============================================================
//  GRUPO: CONTORNO EXTERNO  (bordas de profundidade)
// ============================================================

/// Liga/desliga bordas de profundidade
uniform bool  depth_edge_enabled    = true;

/// Sensibilidade — maiores valores capturam mudanças menores de profundidade
/// Sugerido: 0.05 ~ 2.0
uniform float depth_sensitivity     = 0.35;

/// Suavidade da transição (0 = dura, 0.5 = bem suave)
uniform float depth_edge_softness   = 0.04;

/// Cor e opacidade da borda externa
uniform vec4  depth_edge_color      : source_color = vec4(0.0, 0.0, 0.0, 1.0);

/// Intensidade da borda externa  0.0 ~ 1.0
uniform float depth_edge_strength   = 1.0;

// ============================================================
//  GRUPO: CONTORNO INTERNO  (normais — chanfros, dobras)
// ============================================================

/// Liga/desliga bordas de normais
uniform bool  normal_edge_enabled   = true;

/// Sensibilidade das normais — maior = detecta ângulos menores
/// Sugerido: 0.5 ~ 4.0
uniform float normal_sensitivity    = 1.8;

/// Cor e opacidade da borda interna
uniform vec4  normal_edge_color     : source_color = vec4(0.0, 0.0, 0.0, 1.0);

/// Intensidade da borda interna  0.0 ~ 1.0
uniform float normal_edge_strength  = 0.85;

// ============================================================
//  GRUPO: CANTOS CÔNCAVOS / ARESTAS INTERNAS
//  (as marcações em vermelho na imagem)
// ============================================================

/// Liga/desliga detecção extra de concavidade
uniform bool  concave_edge_enabled  = true;

/// Threshold de concavidade — menor = detecta curvaturas menores
/// Sugerido: 0.1 ~ 1.5
uniform float concave_sensitivity   = 0.6;

/// Cor e opacidade da borda côncava (pode ser diferente das outras!)
uniform vec4  concave_edge_color    : source_color = vec4(0.0, 0.0, 0.0, 1.0);

/// Intensidade da borda côncava  0.0 ~ 1.0
uniform float concave_edge_strength = 0.75;

// ============================================================
//  GRUPO: ILUMINAÇÃO TOON
// ============================================================

/// Clareia pixels perto de bordas internas
/// Sugerido: 0.0 ~ 0.4
uniform float highlight_amount      = 0.0;

/// Escurece pixels na borda externa
/// Sugerido: 0.0 ~ 0.8
uniform float shadow_amount         = 0.45;

// ============================================================
//  GRUPO: AJUSTES GERAIS
// ============================================================

/// Espessura do kernel em texels  (1 = fino, 2 = blocky)
uniform int   edge_thickness        = 1;

/// Peso dos vizinhos diagonais vs. vizinhos em cruz
/// 0.0 = apenas cruz,  1.0 = diagonal com mesmo peso da cruz
/// Sugerido: 0.4 ~ 0.8
uniform float diagonal_weight       = 0.6;

/// Fade global entre a cena original e o resultado
/// 0.0 = sem efeito,  1.0 = efeito completo
uniform float blend_amount          = 1.0;

// ============================================================
//  UTILITÁRIOS
// ============================================================

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

float GetLinearDepth(vec2 uv, mat4 inv_proj) {
	float raw  = texture(DEPTH_TEXTURE, uv).x;
	vec3  ndc  = vec3(uv * 2.0 - 1.0, raw);
	vec4  view = inv_proj * vec4(ndc, 1.0);
	view /= view.w;
	return -view.z;
}

vec3 GetNormal(vec2 uv) {
	return normalize(texture(NORMAL_TEXTURE, uv).rgb * 2.0 - 1.0);
}

// Divergência de normais (positivo = convexo, negativo = côncavo)
float NormalDivergence(vec3 n, vec3 neighbor) {
	return 1.0 - clamp(dot(n, neighbor), 0.0, 1.0);
}

// ============================================================
//  FRAGMENT
// ============================================================

void fragment() {
	vec2  texel = 1.0 / VIEWPORT_SIZE.xy;
	float t     = float(edge_thickness);

	// --- 8 vizinhos: 4 em cruz + 4 diagonais
	//     índices 0-3 = cruz, 4-7 = diagonal
	vec2 off[8];
	off[0] = SCREEN_UV + vec2( 0.0, -t) * texel;   // cima
	off[1] = SCREEN_UV + vec2( 0.0,  t) * texel;   // baixo
	off[2] = SCREEN_UV + vec2( t,  0.0) * texel;   // direita
	off[3] = SCREEN_UV + vec2(-t,  0.0) * texel;   // esquerda
	off[4] = SCREEN_UV + vec2( t,  -t)  * texel;   // diagonal ↗
	off[5] = SCREEN_UV + vec2(-t,  -t)  * texel;   // diagonal ↖
	off[6] = SCREEN_UV + vec2( t,   t)  * texel;   // diagonal ↘
	off[7] = SCREEN_UV + vec2(-t,   t)  * texel;   // diagonal ↙

	// Pesos: cruz = 1.0, diagonal = diagonal_weight
	float w[8];
	w[0] = 1.0; w[1] = 1.0; w[2] = 1.0; w[3] = 1.0;
	w[4] = diagonal_weight; w[5] = diagonal_weight;
	w[6] = diagonal_weight; w[7] = diagonal_weight;
	float w_total_cross = 4.0;
	float w_total_all   = 4.0 + 4.0 * diagonal_weight;

	// ==========================================================
	//  PROFUNDIDADE
	// ==========================================================
	float depth_edge = 0.0;

	if (depth_edge_enabled) {
		float depth = GetLinearDepth(SCREEN_UV, INV_PROJECTION_MATRIX);
		float diff  = 0.0;
		for (int i = 0; i < 8; i++) {
			float d = GetLinearDepth(off[i], INV_PROJECTION_MATRIX);
			diff   += clamp(d - depth, 0.0, 1.0) * w[i];
		}
		diff /= w_total_all;
		float sens = depth_sensitivity * 0.25; // normaliza pela quantidade de taps
		float lo   = max(0.0, sens - depth_edge_softness * 0.5);
		float hi   = sens + depth_edge_softness * 0.5;
		depth_edge = smoothstep(lo, hi, diff);
	}

	// ==========================================================
	//  NORMAIS — bordas internas gerais
	// ==========================================================
	float normal_edge  = 0.0;
	float concave_edge = 0.0;
	vec3  n            = GetNormal(SCREEN_UV);

	if (normal_edge_enabled || concave_edge_enabled) {
		float diff_conv  = 0.0; // divergência geral
		float diff_conc  = 0.0; // sinal côncavo (dot < 0 entre normal e vizinho)

		for (int i = 0; i < 8; i++) {
			vec3  nb  = GetNormal(off[i]);
			float div = NormalDivergence(n, nb);
			diff_conv += div * w[i];

			// Concavidade: dot negativo + normal do vizinho aponta "para dentro"
			float concave_signal = clamp(-dot(n, nb) + 0.1, 0.0, 1.0);
			diff_conc += concave_signal * w[i];
		}
		diff_conv /= w_total_all;
		diff_conc /= w_total_all;

		// Escala com sensibilidade
		float lo_n = max(0.0, normal_sensitivity * 0.04 - 0.01);
		float hi_n = normal_sensitivity * 0.04 + 0.01;
		normal_edge = clamp(smoothstep(lo_n, hi_n, diff_conv * normal_sensitivity * 0.3), 0.0, 1.0);
		normal_edge = clamp(normal_edge - depth_edge * 0.6, 0.0, 1.0);

		float lo_c = max(0.0, concave_sensitivity * 0.02 - 0.008);
		float hi_c = concave_sensitivity * 0.02 + 0.008;
		concave_edge = clamp(smoothstep(lo_c, hi_c, diff_conc * concave_sensitivity * 0.4), 0.0, 1.0);
		// Cantos côncavos: onde normais e profundidade concordam há uma aresta real
		concave_edge = clamp(concave_edge * (1.0 + depth_edge * 0.5), 0.0, 1.0);
	}

	// ==========================================================
	//  COMPOSIÇÃO FINAL
	// ==========================================================
	vec3 scene  = texture(SCREEN_TEXTURE, SCREEN_UV).rgb;
	vec3 result = scene;

	// Sombra nas bordas externas
	result = mix(result,
	             result * (1.0 - shadow_amount),
	             depth_edge * float(depth_edge_enabled));

	// Highlight nas bordas internas
	result = mix(result,
	             result + highlight_amount,
	             normal_edge * float(normal_edge_enabled));

	// Cor: borda externa (profundidade)
	result = mix(result,
	             mix(result, depth_edge_color.rgb, depth_edge_color.a),
	             depth_edge * depth_edge_strength * float(depth_edge_enabled));

	// Cor: borda interna (normais)
	result = mix(result,
	             mix(result, normal_edge_color.rgb, normal_edge_color.a),
	             normal_edge * normal_edge_strength * float(normal_edge_enabled));

	// Cor: borda côncava / canto interno  ← NOVO
	result = mix(result,
	             mix(result, concave_edge_color.rgb, concave_edge_color.a),
	             concave_edge * concave_edge_strength * float(concave_edge_enabled));

	// Blend global
	ALBEDO = mix(scene, result, blend_amount);
}
