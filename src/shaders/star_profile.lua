-- Perfil fotométrico compartido por el lote de estrellas y el shader individual.
local StarProfile = {}

function StarProfile.radius(projected)
    local excess = math.max(0, projected - 6)
    return math.min(projected, 6) + excess / (1 + excess / 6)
end

function StarProfile.diameter(radius, detail)
    return 2 * (2 + math.max(0, radius) * 1.35) * (1 + 0.80 * detail)
end

-- El radio proyectado tiende a 12 px al acercar la cámara.
StarProfile.maxExtent = math.ceil(StarProfile.diameter(12, 1) / 2) + 1

StarProfile.glsl = [[
vec4 stellarLight(vec2 delta, float radius, float kind, float brightness, float coreFlux, float haloScale,
                  vec4 tint, float detail) {
    float d2 = dot(delta, delta);
    // La anchura mínima representa la huella de un píxel al proyectar una fuente puntual.
    float magnitude = smoothstep(0.5, 1.75, brightness);
    float accent = smoothstep(1.14, 1.67, brightness);
    float width2 = 0.40 + (0.18 + 0.16 * magnitude) * radius * radius;
    float core = exp2(-d2 / width2);
    vec3 hue = tint.rgb;
    vec3 light = mix(hue, vec3(1.0), core * (0.18 + 0.49 * accent))
               * (0.46 + 0.78 * magnitude) * core * coreFlux;
    // El hombro de color pertenece al cuerpo de la estrella incluso con detalle mínimo.
    float haloWidth2 = (1.0 + (0.76 + 0.38 * magnitude) * radius * radius) * haloScale * haloScale;
    float shoulder = exp2(-d2 / haloWidth2);
    light += hue * shoulder * (0.095 + 0.22 * magnitude) * haloScale;

    if (detail > 0.001) {
        float glow = exp2(-d2 / (2.6 * haloWidth2));
        light += hue * glow * (0.04 + 0.17 * accent) * detail * haloScale;
        if (kind >= 3.0 && accent > 0.0) {
            vec2 p = delta;
            if (kind == 3.0 || kind == 5.0) p = vec2(p.x + p.y, p.x - p.y) * 0.707107;
            vec2 a = abs(p);
            float ray = exp2(-min(a.x, a.y) * 2.4 - max(a.x, a.y) / ((0.9 + 0.93 * radius) * haloScale));
            light += hue * (0.65 * accent * detail * ray);
        }
    }
    float reach = (2.0 + radius * 1.35) * (1.0 + 0.8 * detail);
    float edge = 1.0 - smoothstep(0.70 * reach * reach, reach * reach, d2);
    return vec4(light * edge, tint.a);
}
]]

return StarProfile
