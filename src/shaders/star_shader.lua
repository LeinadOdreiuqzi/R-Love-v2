-- src/shaders/star_shader.lua
-- Módulo de shader para renderizar estrellas con halo y parpadeo (twinkle)

local StarProfile = require 'src.shaders.star_profile'
local StarShader = {}

local shader
local whiteImage
 
-- Ajustes globales de intensidad/control visual
StarShader.settings = {
    haloMultiplier = 1.0,
    flareMultiplier = 1.0,
    coreMultiplier = 1.0
}

-- OPTIMIZACIÓN: Cache de uniforms para evitar envíos redundantes
local uniformCache = {
    lastStarType = nil,
    lastHaloSize = nil,
    lastCoreSize = nil,
    lastFlareStrength = nil,
    lastCrossSharpness = nil,
    lastCorePower = nil,
    lastHaloPower = nil
}

function StarShader.setVisualConfig(cfg)
    if not cfg then return end
    if cfg.haloMultiplier then StarShader.settings.haloMultiplier = cfg.haloMultiplier end
    if cfg.flareMultiplier then StarShader.settings.flareMultiplier = cfg.flareMultiplier end
    if cfg.coreMultiplier then StarShader.settings.coreMultiplier = cfg.coreMultiplier end
end

-- Código del shader (GLSL ES compatible con LÖVE)
-- Se dibuja sobre un quad con coords 0..1; "texcoord" nos da posición local en el quad
-- El color final se modula por love_Color (setColor desde CPU)
local shaderCode = [[
    extern float u_haloSize;
    extern float u_coreSize;
    extern float u_flareStrength;
    extern float u_crossSharpness;
    extern float u_corePower;
    extern float u_haloPower;
    extern vec2 u_fieldAnimation; // tiempo de simulación y amplitud para las capas de fondo
    
    // High precision para cálculos de posición
     #ifdef GL_ES
    #ifdef GL_FRAGMENT_PRECISION_HIGH
    precision highp float;
    #else
    precision mediump float;
    #endif
    #else
    #define highp
    #define mediump
    #define lowp
    #endif
    
    // Función para convertir coordenadas a alta precisión
    vec2 toHighPrecision(vec2 pos) {
        // Ajustar la escala para mantener precisión con coordenadas grandes
        const float invScale = 0.1; // Ajustar según sea necesario
        return pos * invScale;
    }
    
    extern vec4 u_worldStar; // radio, tipo, brillo y modulación temporal
    extern vec3 u_worldQuad; // diámetro, detalle y escala animada del halo
]] .. StarProfile.glsl .. [[
    vec4 effect(vec4 vcolor, Image tex, vec2 texcoord, vec2 pixcoord) {
        if (u_worldStar.x > 0.0) {
            return stellarLight((texcoord - 0.5) * u_worldQuad.x, u_worldStar.x, u_worldStar.y,
                                u_worldStar.z, u_worldStar.w, u_worldQuad.z, vcolor, u_worldQuad.y);
        }
        // Usar coordenadas locales del quad (0..1) para el renderizado
        vec2 uv = texcoord;
        vec2 centered = uv - vec2(0.5);
        float r = length(centered) * 2.0; // 0..~1 al borde del quad

        // Halo suave
        float halo = smoothstep(u_haloSize, 0.0, r);

        // Núcleo más concentrado
        float core = smoothstep(u_coreSize, 0.0, r);

        // Starflare en cruz (simple)
        float angX = abs(centered.x);
        float angY = abs(centered.y);
        float flare = max(0.0, 1.0 - (angX * u_crossSharpness)) + 
                     max(0.0, 1.0 - (angY * u_crossSharpness));
        
        // Efecto de rombo sutil para crossSharpness muy bajo (tipo 3)
        if (u_crossSharpness < 3.0) {
            // Crear patrón de rombo usando distancia Manhattan
            float diamond = 1.0 - (angX + angY) * 4.0;
            diamond = max(0.0, diamond);
            flare = mix(flare, diamond * 0.8, 0.7);
        }
        
        flare *= u_flareStrength; // controlable

        // Calcular alpha final
        float alpha = clamp(core * u_corePower + halo * u_haloPower + flare, 0.0, 1.0);

        // El sampler sólo aporta un texel blanco (1x1), usamos vcolor como color base
        vec4 base = vcolor;
        if (u_fieldAnimation.y > 0.0) {
            float phase = vcolor.r * 6.2831853;
            float speed = mix(0.5, 1.5, vcolor.g);
            float intensity = 1.0 - u_fieldAnimation.y * (0.5 - 0.5 * sin(u_fieldAnimation.x * speed + phase));
            return vec4(vec3(1.0), base.a * alpha * intensity);
        }
        return vec4(base.rgb, base.a * alpha);
    }
]]

function StarShader.init()
    if not love or not love.graphics then return end
    if shader then return end

    local ok, compiled = pcall(love.graphics.newShader, shaderCode)
    if not ok then return nil, compiled end
    shader = compiled

    -- Valores por defecto (similar al estilo anterior básico)
    shader:send("u_haloSize", 1.2)
    shader:send("u_coreSize", 0.6)
    shader:send("u_flareStrength", 0.15)
    shader:send("u_crossSharpness", 8.0)
    shader:send("u_corePower", 0.9)
    shader:send("u_haloPower", 0.35)

    -- Imagen blanca 1x1 para dibujar quads con texcoords 0..1
    local data = love.image.newImageData(1, 1)
    data:setPixel(0, 0, 1, 1, 1, 1)
    whiteImage = love.graphics.newImage(data)
end

function StarShader.getShader()
    return shader
end

local worldStar, worldQuad = {0, 0, 0, 0}, {0, 0, 1}
function StarShader.drawWorldStar(x, y, radius, kind, brightness, coreFlux, detail, haloScale)
    local diameter = StarProfile.diameter(radius, detail)
    worldStar[1], worldStar[2], worldStar[3], worldStar[4] = radius, kind, brightness, coreFlux
    worldQuad[1], worldQuad[2], worldQuad[3] = diameter, detail, haloScale or 1
    shader:send("u_worldStar", worldStar)
    shader:send("u_worldQuad", worldQuad)
    love.graphics.draw(whiteImage, x - diameter / 2, y - diameter / 2, 0, diameter, diameter)
end

function StarShader.finishWorldStars()
    worldStar[1] = 0
    shader:send("u_worldStar", worldStar)
end

local fieldAnimation = {0, 0}
function StarShader.setFieldAnimation(time, amplitude)
    fieldAnimation[1], fieldAnimation[2] = time, amplitude
    shader:send("u_fieldAnimation", fieldAnimation)
end

function StarShader.getWhiteImage()
    if whiteImage and whiteImage.setFilter then
        whiteImage:setFilter("linear", "linear")
    end
    return whiteImage
end

-- Activar el shader una sola vez para dibujar en lote
function StarShader.begin()
    if shader then
        love.graphics.setShader(shader)
    end
end

-- Finalizar el lote (restaurar shader por defecto)
function StarShader.finish()
    love.graphics.setShader()
end

-- OPTIMIZACIÓN: Fijar uniforms según el tipo de estrella con cache
function StarShader.setType(starType)
    if not shader then return end
    starType = starType or 1
    
    -- Evitar reenvío si es el mismo tipo
    if uniformCache.lastStarType == starType then return end
    uniformCache.lastStarType = starType

    local haloSize = 1.2
    local coreSize = 0.6
    local flareStrength = 0.12
    local crossSharpness = 9.0
    local corePower = 0.95
    local haloPower = 0.33
    local quadMul = 2.8

    -- MEJORADO: Diferencias más marcadas entre tipos
    if starType == 1 then
        -- Estrella pequeña básica
        haloSize = 1.1
        coreSize = 0.7
        flareStrength = 0.05
        crossSharpness = 15.0
        corePower = 0.8
        haloPower = 0.25
        quadMul = 2.2
    elseif starType == 2 then
        -- Estrella mediana con efecto pulsante
        haloSize = 1.35
        coreSize = 0.5
        flareStrength = 0.08
        crossSharpness = 20.0
        corePower = 1.2
        haloPower = 0.45
        quadMul = 2.8
    elseif starType == 3 then
        -- Estrella con patrón de rombo sutil
        haloSize = 1.2
        coreSize = 0.7
        flareStrength = 0.35
        crossSharpness = 2.5
        corePower = 0.85
        haloPower = 0.25
        quadMul = 3.0
    elseif starType == 4 then
        -- Estrella super brillante con flares marcados
        haloSize = 0.0
        coreSize = 0.15
        flareStrength = 0.6
        crossSharpness = 3.0
        corePower = 1.8
        haloPower = 0.0
        quadMul = 0.8
    elseif starType == 5 then
        -- Estrella gigante
        haloSize = 1.5
        coreSize = 0.55
        flareStrength = 0.35
        crossSharpness = 6.0
        corePower = 1.1
        haloPower = 0.45
        quadMul = 3.8
    elseif starType == 6 then
        -- Estrella masiva
        haloSize = 0.0
        coreSize = 0.25
        flareStrength = 0.7
        crossSharpness = 2.5
        corePower = 2.2
        haloPower = 0.0
        quadMul = 0.9
    end

    -- Multiplicadores globales
    local haloMul = StarShader.settings.haloMultiplier or 1.0
    local flareMul = StarShader.settings.flareMultiplier or 1.0
    local coreMul = StarShader.settings.coreMultiplier or 1.0
    
    -- OPTIMIZACIÓN: Solo enviar uniforms si han cambiado
    local finalFlareStrength = flareStrength * flareMul
    local finalCorePower = corePower * coreMul
    local finalHaloPower = haloPower * haloMul
    
    if uniformCache.lastHaloSize ~= haloSize then
        shader:send("u_haloSize", haloSize)
        uniformCache.lastHaloSize = haloSize
    end
    if uniformCache.lastCoreSize ~= coreSize then
        shader:send("u_coreSize", coreSize)
        uniformCache.lastCoreSize = coreSize
    end
    if uniformCache.lastFlareStrength ~= finalFlareStrength then
        shader:send("u_flareStrength", finalFlareStrength)
        uniformCache.lastFlareStrength = finalFlareStrength
    end
    if uniformCache.lastCrossSharpness ~= crossSharpness then
        shader:send("u_crossSharpness", crossSharpness)
        uniformCache.lastCrossSharpness = crossSharpness
    end
    if uniformCache.lastCorePower ~= finalCorePower then
        shader:send("u_corePower", finalCorePower)
        uniformCache.lastCorePower = finalCorePower
    end
    if uniformCache.lastHaloPower ~= finalHaloPower then
        shader:send("u_haloPower", finalHaloPower)
        uniformCache.lastHaloPower = finalHaloPower
    end
end

-- Versión batched que NO reenvía uniforms (asume setType() ya llamado)
function StarShader.drawStarBatchedNoUniforms(x, y, size, color, brightness, twinkleIntensity, starType)
    if not shader or not whiteImage then return end

    -- El tamaño del quad depende del tipo (quadMul); replicamos los valores
    local quadMul = 2.8
    if starType == 4 then
        quadMul = 4.0
    elseif starType == 1 then
        quadMul = 2.6
    elseif starType == 2 then
        quadMul = 2.8
    elseif starType == 3 then
        quadMul = 3.0
    else
        quadMul = 3.0
    end

    local s = math.max(2, size * quadMul)
    local half = s * 0.5

    local r = (color[1] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local g = (color[2] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local b = (color[3] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local a = color[4] or 1

    love.graphics.setColor(r, g, b, a)
    love.graphics.draw(whiteImage, x - half, y - half, 0, s, s)
end

-- Dibuja una estrella con el shader. size = radio base en píxeles.
-- color = {r,g,b,a}, brightness y twinkleIntensity modulan el color final.
-- Para evitar problemas de precisión con coordenadas grandes, se recomienda usar coordenadas relativas a la cámara
function StarShader.drawStarBatched(x, y, size, color, brightness, twinkleIntensity, starType)
    if not shader or not whiteImage then return end

    local screenX, screenY = x, y
    -- Ajustes por tipo para replicar estilos previos
    starType = starType or 1

    -- Ajustar parámetros según el tipo de estrella
    local haloSize = 1.2
    local coreSize = 0.6
    local flareStrength = 0.12
    local crossSharpness = 9.0
    local corePower = 0.95
    local haloPower = 0.33
    local quadMul = 2.8

    if starType == 4 then
        -- Super brillante con flares en cruz marcados
        haloSize = 0.0
        coreSize = 0.55
        flareStrength = 0.25
        crossSharpness = 6.0
        corePower = 0.95
        haloPower = 0.0
        quadMul = 3.2
    elseif starType == 1 then
        -- Estrella básica (parecida a antes)
        haloSize = 1.25
        coreSize = 0.6
        flareStrength = 0.10
        crossSharpness = 10.0
        corePower = 0.9
        haloPower = 0.30
        quadMul = 2.6
    elseif starType == 2 then
        -- Estrella mediana con efecto pulsante
        haloSize = 1.35
        coreSize = 0.5
        flareStrength = 0.08
        crossSharpness = 20.0
        corePower = 1.2
        haloPower = 0.45
        quadMul = 2.8
    elseif starType == 3 then
        -- Estrella con patrón de rombo sutil
        haloSize = 1.2
        coreSize = 0.7
        flareStrength = 0.35
        crossSharpness = 2.5
        corePower = 0.85
        haloPower = 0.25
        quadMul = 3.0
    else
        -- Otros tipos: valores intermedios
        haloSize = 1.3
        coreSize = 0.58
        flareStrength = 0.18
        crossSharpness = 8.0
        corePower = 0.95
        haloPower = 0.35
        quadMul = 3.0
    end

    -- Aplicar multiplicadores globales desde settings
    local haloMul = StarShader.settings.haloMultiplier or 1.0
    local flareMul = StarShader.settings.flareMultiplier or 1.0
    local coreMul = StarShader.settings.coreMultiplier or 1.0

    shader:send("u_haloSize", haloSize)
    shader:send("u_coreSize", coreSize)
    shader:send("u_flareStrength", flareStrength * flareMul)
    shader:send("u_crossSharpness", crossSharpness)
    shader:send("u_corePower", corePower * coreMul)
    shader:send("u_haloPower", haloPower * haloMul)

    local s = math.max(2, size * quadMul) -- rectángulo ajustado al halo
    local half = s * 0.5

    -- Modulación del color final
    local r = (color[1] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local g = (color[2] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local b = (color[3] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local a = color[4] or 1

    love.graphics.setShader(shader)
    love.graphics.setColor(r, g, b, a)
    love.graphics.draw(whiteImage, x - half, y - half, 0, s, s)
    love.graphics.setShader()
end

-- Dibujar con uniforms por tipo SIN set/unset del shader (para uso dentro de begin/finish)
function StarShader.drawStarWithUniformsNoSet(x, y, size, color, brightness, twinkleIntensity, starType)
    if not shader or not whiteImage then return end
    starType = starType or 1

    -- Parámetros por tipo (idénticos a los usados en drawStarBatched)
    local haloSize = 1.2
    local coreSize = 0.6
    local flareStrength = 0.12
    local crossSharpness = 9.0
    local corePower = 0.95
    local haloPower = 0.33
    local quadMul = 2.8

    if starType == 4 then
        -- Super brillante con flares en cruz marcados (ajuste sutil aplicado)
        haloSize = 1.4
        coreSize = 0.55
        flareStrength = 0.42
        crossSharpness = 4.5
        corePower = 1.05
        haloPower = 0.45
        quadMul = 4.0
    elseif starType == 1 then
        haloSize = 1.25
        coreSize = 0.6
        flareStrength = 0.10
        crossSharpness = 10.0
        corePower = 0.9
        haloPower = 0.30
        quadMul = 2.6
    else
        haloSize = 1.3
        coreSize = 0.58
        flareStrength = 0.18
        crossSharpness = 8.0
        corePower = 0.95
        haloPower = 0.35
        quadMul = 3.0
    end

    -- Multiplicadores globales
    local haloMul = StarShader.settings.haloMultiplier or 1.0
    local flareMul = StarShader.settings.flareMultiplier or 1.0
    local coreMul = StarShader.settings.coreMultiplier or 1.0

    -- Enviar uniforms (sin tocar el shader activo)
    shader:send("u_haloSize", haloSize)
    shader:send("u_coreSize", coreSize)
    shader:send("u_flareStrength", flareStrength * flareMul)
    shader:send("u_crossSharpness", crossSharpness)
    shader:send("u_corePower", corePower * coreMul)
    shader:send("u_haloPower", haloPower * haloMul)

    local s = math.max(2, size * quadMul)
    local half = s * 0.5

    local r = (color[1] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local g = (color[2] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local b = (color[3] or 1) * (brightness or 1) * (twinkleIntensity or 1)
    local a = color[4] or 1

    love.graphics.setColor(r, g, b, a)
    love.graphics.draw(whiteImage, x - half, y - half, 0, s, s)
end
return StarShader
