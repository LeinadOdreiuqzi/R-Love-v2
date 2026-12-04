-- src/shaders/starfield_instanced.lua
-- Shader instanced: procesa UNA sola estrella indicada por aStarIndex
-- Basado en starfield.glsl, mismo layout, sin bucle global.

local StarfieldInstanced = {}
local TwinkleManager = require 'src.utils.twinkle_manager'

local StarProfile = require 'src.shaders.star_profile'
local Parallax = require 'src.maps.star_parallax'
local shader
local whiteImage
local _batchActive = false
local _prevBlend, _prevAlpha

-- OPTIMIZADO: buffer, writer y pooling system
local writerShader
local starDataCanvas
local starDataW, starDataH = 0, 0

-- OPTIMIZADO: Sistema de pooling mejorado para Canvas
local canvasPool = {
    available = {},
    inUse = {},
    maxPoolSize = 8, -- Aumentado para mejor reutilización
    totalCreated = 0,
    hitCount = 0,
    missCount = 0
}

-- NUEVO: Sistema de batching optimizado para 64 estrellas
local batchSystem = {
    batchSize = 64,
    currentBatch = {},
    batchIndex = 0,
    totalBatches = 0,
    processedStars = 0
}

-- OPTIMIZADO: Obtener Canvas del pool con mejor gestión de memoria
local function getPooledCanvas(width, height)
    local key = width .. "x" .. height
    
    if canvasPool.available[key] and #canvasPool.available[key] > 0 then
        local canvas = table.remove(canvasPool.available[key])
        canvasPool.inUse[canvas] = key
        canvasPool.hitCount = canvasPool.hitCount + 1
        return canvas
    end
    
    canvasPool.missCount = canvasPool.missCount + 1
    
    -- Crear nuevo Canvas con mejor gestión de memoria
    if canvasPool.totalCreated < canvasPool.maxPoolSize then
        local ok, canvas = pcall(love.graphics.newCanvas, width, height, {
            format="rgba32f", 
            readable=true,
            msaa=0 -- Desactivar antialiasing para mejor rendimiento
        })
        if ok then
            canvasPool.totalCreated = canvasPool.totalCreated + 1
            canvasPool.inUse[canvas] = key
            return canvas
        end
    end
    
    -- Si el pool está lleno, intentar reutilizar el Canvas más antiguo
    for canvas, canvasKey in pairs(canvasPool.inUse) do
        if canvasKey == key then
            return canvas
        end
    end
    
    return nil
end

-- Devolver Canvas al pool
local function returnCanvasToPool(canvas)
    if not canvas or not canvasPool.inUse[canvas] then return end
    
    local key = canvasPool.inUse[canvas]
    canvasPool.inUse[canvas] = nil
    
    if not canvasPool.available[key] then
        canvasPool.available[key] = {}
    end
    
    table.insert(canvasPool.available[key], canvas)
end

local MapConfig = require 'src.maps.config.map_config'

-- Fragment shader (GLSL es-LÖVE)
local shaderCode = [[
#ifdef PIXEL

// Constantes
const float PI = 3.14159265358979323846;

// Uniforms (mismo layout que starfield.glsl + índice de estrella)
extern Image u_starData;
extern number u_stride;           // filas por estrella (3 tras compresión)
extern vec2   u_dataTexSize;

extern vec2   u_camera;
extern number u_zoom;
extern number u_worldScale;
extern vec2   u_viewportSize;
extern number u_parallaxStrength;
extern number u_planeFactors[6];
extern number u_enhancedEffects;  // 0.0 / 1.0

extern number aStarIndex;         // índice de estrella a procesar

// NUEVO: Modo override (para dibujar una única estrella con datos enviados por uniform)
// u_o_d0: (screenX, screenY, screenRadiusPx, type)    cuando u_o_screenSpace > 0.5
// u_o_d1: (depth, brightness, twinkleIntensity, pulseIntensity)
// u_o_d2: (r, g, b, a)
extern number u_override;         // 1.0 activa override por-uniform
extern number u_o_screenSpace;    // 1.0 indica que u_o_d0.xy son coords de pantalla y u_o_d0.z es radio en px
extern vec4   u_o_d0;
extern vec4   u_o_d1;
extern vec4   u_o_d2;

// Helpers de muestreo del buffer (coords en texel -> coords normalizadas)
vec2 texelCoord(int x, int y, vec2 size) {
    return vec2((float(x) + 0.5) / size.x, (float(y) + 0.5) / size.y);
}

// Lee las filas para el índice de estrella 'idx' (stride comprimido = 3)
void readStar(int idx,
              out vec4 d0, out vec4 d1, out vec4 d2)
{
    int x = idx;
    int y0 = 0;
    int y1 = y0 + 1;
    int y2 = y0 + 2;

    d0 = Texel(u_starData, texelCoord(x, y0, u_dataTexSize));
    d1 = Texel(u_starData, texelCoord(x, y1, u_dataTexSize));
    d2 = Texel(u_starData, texelCoord(x, y2, u_dataTexSize));
}

]] .. StarProfile.glsl .. [[
vec4 effect(vec4 color, Image tex, vec2 texCoord, vec2 screenCoord) {
    vec4 d0, d1, tint;
    if (u_override > 0.5) {
        d0 = u_o_d0;
        d1 = u_o_d1;
        tint = u_o_d2;
        if (u_o_screenSpace < 0.5) {
            float plane = u_planeFactors[int(clamp(d0.w, 1.0, 6.0)) - 1];
            d0.xy = (d0.xy - u_camera) * (u_zoom * plane * u_parallaxStrength) + u_viewportSize * 0.5;
            d0.z *= u_worldScale * u_zoom;
        }
    } else {
        int idx = aStarIndex >= 0.0 ? int(aStarIndex)
                : int(color.r * 255.0 + 0.5) + int(color.g * 255.0 + 0.5) * 256;
        readStar(idx, d0, d1, tint);
    }
    return stellarLight(screenCoord - d0.xy, d0.z, d0.w, d1.y, d1.z, d1.w, tint, u_enhancedEffects);
}
#endif
]]

function StarfieldInstanced.init()
    if shader then return end
    if not love.graphics then return end

    local ok, sh = pcall(love.graphics.newShader, shaderCode)
    if ok then
        shader = sh
        -- Imagen blanca 1x1 para dibujar quads
        local data = love.image.newImageData(1, 1)
        data:setPixel(0, 0, 1, 1, 1, 1)
        whiteImage = love.graphics.newImage(data)
        if whiteImage and whiteImage.setFilter then
            whiteImage:setFilter("linear", "linear")
        end

        -- Defaults seguros
        pcall(function()
            if shader:hasUniform("u_stride") then shader:send("u_stride", 3) end
            shader:send("u_parallaxStrength", 1)
            shader:send("u_planeFactors", unpack(Parallax.planes))
            shader:send("u_enhancedEffects", MapConfig.stars.enhancedEffects ~= false and 1.0 or 0.0)
            local w, h = love.graphics.getDimensions()
            shader:send("u_viewportSize", {w, h})
            shader:send("u_worldScale", MapConfig.chunk and (MapConfig.chunk.worldScale or 1.0) or 1.0)
            shader:send("u_zoom", 1.0)
            shader:send("u_camera", {0.0, 0.0})
            shader:send("aStarIndex", 0)
        end)
    else
        print("✗ StarfieldInstanced: error creando shader: " .. tostring(sh))
    end
end

function StarfieldInstanced.getShader()
    return shader
end

function StarfieldInstanced.getWhiteImage()
    return whiteImage
end

-- NUEVO: pre-filtrado agresivo de estrellas por importancia y presupuesto
function StarfieldInstanced.preFilterStars(allStars, camera, opts)
    if not allStars or #allStars == 0 then return {} end
    opts = opts or {}
    local maxStars = math.max(1, opts.maxStars or 5000)
    local aggressive = opts.aggressiveCulling ~= false
    local threshold = opts.importanceThreshold or 0.0

    -- Calcular importancia y filtrar por umbral
    local scored = {}
    for i = 1, #allStars do
        local s = allStars[i]
        local imp = StarfieldInstanced.calculateStarImportance and StarfieldInstanced.calculateStarImportance(s) or 1.0
        if imp >= threshold then
            scored[#scored + 1] = {star = s, importance = imp}
        end
    end

    if #scored == 0 then return {} end

    -- Ordenar por importancia descendente
    table.sort(scored, function(a, b) return a.importance > b.importance end)

    -- Aplicar presupuesto
    local result = {}
    local count = math.min(maxStars, #scored)
    if aggressive then
        for i = 1, count do result[i] = scored[i].star end
    else
        -- Si no agresivo, tomar una porción centrada
        local start = math.max(1, math.floor((#scored - count) * 0.5))
        local idx = 1
        for i = start, math.min(#scored, start + count - 1) do
            result[idx] = scored[i].star
            idx = idx + 1
        end
    end
    return result
end

-- SpriteBatch reutilizable para colapsar todas las estrellas en 1 draw call
local starBatch = nil
local starBatchCapacity = 0

function StarfieldInstanced.getSpriteBatch(capacity)
    local needed = math.max(2000, capacity or 2000)
    if not starBatch or starBatchCapacity < needed then
        local ok, batch = pcall(love.graphics.newSpriteBatch, whiteImage, needed, "stream")
        if not ok then return nil end
        starBatch = batch
        starBatchCapacity = needed
    end
    return starBatch
end

-- NUEVO: batching de draw calls para instanced (1 solo Draw Call GPU)
function StarfieldInstanced.beginBatchDraw(capacity)
    if not shader or not whiteImage then return end
    if _batchActive then return end
    local batch = StarfieldInstanced.getSpriteBatch(capacity)
    if not batch then return false end
    _prevBlend, _prevAlpha = love.graphics.getBlendMode()
    love.graphics.setBlendMode("add", "alphamultiply")
    love.graphics.setShader(shader)
    pcall(function() shader:send("aStarIndex", -1.0) end)
    batch:clear()
    _batchActive = true
    return true
end

function StarfieldInstanced.addStarToBatch(index, x, y, s)
    if not _batchActive or not starBatch then return end
    s = math.max(4, s or 64)
    local half = s * 0.5
    local r = (index % 256) / 255.0
    local g = math.floor(index / 256) / 255.0
    starBatch:setColor(r, g, 0.0, 1.0)
    starBatch:add((x or 0) - half, (y or 0) - half, 0, s, s)
end

function StarfieldInstanced.endBatchDraw()
    if not _batchActive then return end
    if starBatch and starBatch:getCount() > 0 then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(starBatch)
    end
    love.graphics.setShader()
    love.graphics.setBlendMode(_prevBlend or "alpha", _prevAlpha)
    _batchActive = false
end

-- NUEVO: dibujar quad sin cambiar estado (usar dentro de begin/endBatchDraw o standalone)
function StarfieldInstanced.drawStarQuadRaw(index, x, y, s)
    if not shader or not whiteImage then return end
    if _batchActive then
        StarfieldInstanced.addStarToBatch(index, x, y, s)
    else
        s = math.max(4, s or 64)
        local half = s * 0.5
        pcall(function() shader:send("aStarIndex", index) end)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(whiteImage, (x or 0) - half, (y or 0) - half, 0, s, s)
    end
end

-- Enviar el buffer de datos de estrellas (u_starData) y su tamaño (ancho, alto) y stride (normalmente 4)
function StarfieldInstanced.setStarData(image, stride)
    if not shader or not image then return end
    local w, h = image:getDimensions()
    return pcall(function()
        shader:send("u_starData", image)
        shader:send("u_dataTexSize", {w, h})
        if shader:hasUniform("u_stride") then shader:send("u_stride", stride or 4) end
    end)
end

-- Uniforms globales (llamar por frame o cuando cambien)
function StarfieldInstanced.setGlobals(opts)
    if not shader then return end
    opts = opts or {}
    pcall(function()
        if opts.camera then shader:send("u_camera", {opts.camera.x or opts.camera[1] or 0, opts.camera.y or opts.camera[2] or 0}) end
        if opts.zoom then shader:send("u_zoom", opts.zoom) end
        if opts.worldScale then shader:send("u_worldScale", opts.worldScale) end
        if opts.viewportSize then shader:send("u_viewportSize", {opts.viewportSize[1], opts.viewportSize[2]}) end
        if opts.parallaxStrength then shader:send("u_parallaxStrength", opts.parallaxStrength) end
        if opts.enhancedEffects ~= nil then shader:send("u_enhancedEffects", opts.enhancedEffects and (opts.effectDetail or 1) or 0) end
    end)
end

-- Dibujar una estrella por índice, renderizando sobre un quad de pantalla completa (para test)
-- Nota: Esto es costoso. Para uso real, dibuja un quad centrado y del tamaño del star en pantalla.
function StarfieldInstanced.drawStarFullScreen(index)
    if not shader or not whiteImage then return end
    local w, h = love.graphics.getDimensions()
    -- Blending aditivo
    local oldBlend, oldAlpha = love.graphics.getBlendMode()
    love.graphics.setBlendMode("add", "alphamultiply")
    love.graphics.setShader(shader)
    pcall(function() shader:send("aStarIndex", index) end)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(whiteImage, 0, 0, 0, w, h)
    love.graphics.setShader()
    love.graphics.setBlendMode(oldBlend or "alpha", oldAlpha)
end

-- Dibujar una estrella por índice usando un quad (x,y centrado) y tamaño s (en píxeles)
-- Recomendado: s ~ 4 * radio_en_pantalla de la estrella
function StarfieldInstanced.drawStarQuad(index, x, y, s)
    if not shader or not whiteImage then return end
    s = math.max(4, s or 64)
    local half = s * 0.5
    if _batchActive then
        StarfieldInstanced.addStarToBatch(index, x, y, s)
    else
        -- Blending y shader por llamada (fallback)
        local oldBlend, oldAlpha = love.graphics.getBlendMode()
        love.graphics.setBlendMode("add", "alphamultiply")
        love.graphics.setShader(shader)
        pcall(function() shader:send("aStarIndex", index) end)
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(whiteImage, x - half, y - half, 0, s, s)
        love.graphics.setShader()
        love.graphics.setBlendMode(oldBlend or "alpha", oldAlpha)
    end
end

-- NUEVO: dibujar una estrella con uniforms (modo override en espacio de pantalla)
function StarfieldInstanced.drawStarWithUniforms(screenX, screenY, screenRadius, star, starConfig)
    if not shader or not whiteImage or not star then return end
    screenRadius = StarProfile.radius(screenRadius or 0)
    local color = star.color or {1,1,1,1}
    local brightness = (star.brightness or 1.0)
    local starType = star.type or 1
    local cfg = starConfig or MapConfig.stars
    local twinkle, pulse = TwinkleManager.sample(star, cfg.twinkleEnabled)
    local detail = cfg.enhancedEffects ~= false and (cfg.effectDetail or 1) or 0
    local depth = star.depth or 0.5
    local s = StarProfile.diameter(screenRadius or 0, detail)
    local half = s * 0.5

    -- Guardar y usar blending aditivo mientras dibujamos la estrella
    local oldBlend, oldAlpha = love.graphics.getBlendMode()
    love.graphics.setBlendMode("add", "alphamultiply")

    love.graphics.setShader(shader)
    pcall(function()
        shader:send("u_enhancedEffects", detail)
        shader:send("u_override", 1.0)
        shader:send("u_o_screenSpace", 1.0)
        shader:send("u_o_d0", {screenX or 0.0, screenY or 0.0, screenRadius or 0.0, starType})
        shader:send("u_o_d1", {depth, brightness, twinkle, pulse})
        shader:send("u_o_d2", {color[1] or 1, color[2] or 1, color[3] or 1, color[4] or 1})
    end)
    love.graphics.setColor(1, 1, 1, 1)
    love.graphics.draw(whiteImage, (screenX or 0) - half, (screenY or 0) - half, 0, s, s)
    -- Desactivar override para no “ensuciar” el siguiente draw
    pcall(function() shader:send("u_override", 0.0) end)
    love.graphics.setShader()

    -- Restaurar blending previo
    love.graphics.setBlendMode(oldBlend or "alpha", oldAlpha)
end

-- NUEVO: writer shader para construir el buffer u_starData (rgba32f Canvas)
local function ensureWriterShader()
    if writerShader then return end
    local code = [[
#ifdef PIXEL
extern vec4 u_value;
vec4 effect(vec4 color, Image tex, vec2 tc, vec2 sc) {
    // Escribe el valor tal cual (se usará sobre Canvas rgba32f con blending replace)
    return u_value;
}
#endif
]]
    local ok, sh = pcall(love.graphics.newShader, code)
    if ok then writerShader = sh else print("✗ StarfieldInstanced: error creando writerShader: "..tostring(sh)) end
end

-- Buffer de datos rápido en CPU (0 Draw Calls)
local starDataImageData = nil
local starDataImage = nil
local starDataImageW = 0
local maxTextureWidth

-- OPTIMIZADO: iniciar la construcción del buffer usando ImageData directo
function StarfieldInstanced.beginBuildStarData(count)
    if not love.graphics then return end
    local w = math.max(1, count or 1)
    maxTextureWidth = maxTextureWidth or love.graphics.getSystemLimits().texturesize
    if w > maxTextureWidth then return false end
    starDataW, starDataH = w, 3
    
    if love.image and love.image.newImageData then
        if not starDataImageData or starDataImageW < w then
            local allocW = math.min(maxTextureWidth, math.max(512, math.floor(w * 1.5)))
            local okData, imgData = pcall(love.image.newImageData, allocW, 3, "rgba32f")
            if okData and imgData then
                local okImg, img = pcall(love.graphics.newImage, imgData)
                if okImg and img then
                    if img.setFilter then img:setFilter("nearest", "nearest") end
                    starDataImageData = imgData
                    starDataImage = img
                    starDataImageW = allocW
                end
            end
        end
    end

    if starDataImage then return starDataImageW >= w end
    -- Fallback a Canvas si la GPU no soporta ImageData rgba32f.
    ensureWriterShader()
    if not writerShader then return false end
    if starDataCanvas and starDataCanvas:getWidth() < w then
        returnCanvasToPool(starDataCanvas)
        starDataCanvas = nil
    end
    if not starDataCanvas then starDataCanvas = getPooledCanvas(starDataW, starDataH) end
    if not starDataCanvas then
        local ok, cvs = pcall(love.graphics.newCanvas, starDataW, starDataH, {format="rgba32f", readable=true})
        if not ok then return false end
        starDataCanvas = cvs
    end
    love.graphics.push("all")
    love.graphics.setCanvas(starDataCanvas)
    love.graphics.origin()
    love.graphics.setScissor()
    love.graphics.clear(0,0,0,0)
    love.graphics.setBlendMode("replace", "premultiplied")
    love.graphics.setShader(writerShader)
    return true
end

-- OPTIMIZADO: escribir datos de estrella directamente sin crear tablas temporales (0 allocs)
-- Almacena sx, sy y sRadius en espacio de pantalla en d0 para máxima estabilidad numérica
function StarfieldInstanced.writeStarDataDirect(idx, sx, sy, sRadius, stype, depth, bright, tw, pulse, r, g, b, a)
    if starDataImageData then
        starDataImageData:setPixel(idx, 0, sx or 0, sy or 0, sRadius or 0, stype or 1)
        starDataImageData:setPixel(idx, 1, depth or 0, bright or 1, tw or 1, pulse or 1)
        starDataImageData:setPixel(idx, 2, r or 1, g or 1, b or 1, a or 1)
        return
    end
    StarfieldInstanced.writeStarDataAt(idx, {sx, sy, sRadius, stype}, {depth, bright, tw, pulse}, {r, g, b, a})
end

-- OPTIMIZADO: escribir 3 filas para una estrella en índice 'idx' (0-based)
function StarfieldInstanced.writeStarDataAt(idx, d0, d1, d2)
    if starDataImageData then
        starDataImageData:setPixel(idx, 0, d0[1] or 0, d0[2] or 0, d0[3] or 0, d0[4] or 0)
        starDataImageData:setPixel(idx, 1, d1[1] or 0, d1[2] or 0, d1[3] or 0, d1[4] or 0)
        starDataImageData:setPixel(idx, 2, d2[1] or 0, d2[2] or 0, d2[3] or 0, d2[4] or 0)
        return
    end

    if not starDataCanvas or not writerShader then return end
    pcall(function() writerShader:send("u_value", {d0[1] or 0, d0[2] or 0, d0[3] or 0, d0[4] or 0}) end)
    love.graphics.rectangle("fill", idx, 0, 1, 1)

    pcall(function() writerShader:send("u_value", {d1[1] or 0, d1[2] or 0, d1[3] or 0, d1[4] or 0}) end)
    love.graphics.rectangle("fill", idx, 1, 1, 1)

    pcall(function() writerShader:send("u_value", {d2[1] or 0, d2[2] or 0, d2[3] or 0, d2[4] or 0}) end)
    love.graphics.rectangle("fill", idx, 2, 1, 1)
end

-- OPTIMIZADO: finalizar construcción y enviar al shader principal
function StarfieldInstanced.endBuildStarData()
    if starDataImage and starDataImageData then
        local uploaded = pcall(starDataImage.replacePixels, starDataImage, starDataImageData)
        return uploaded and StarfieldInstanced.setStarData(starDataImage, 3)
    end

    if starDataCanvas then
        love.graphics.setShader()
        love.graphics.setCanvas()
        love.graphics.pop()
        return StarfieldInstanced.setStarData(starDataCanvas, 3)
    end
end

-- NUEVO: consultar si hay buffer cargado
function StarfieldInstanced.hasStarData()
    return (starDataImage ~= nil) or (starDataCanvas ~= nil)
end

-- OPTIMIZADO: limpiar y devolver Canvas al pool
function StarfieldInstanced.releaseStarData()
    if starDataCanvas then
        returnCanvasToPool(starDataCanvas)
        starDataCanvas = nil
        starDataW, starDataH = 0, 0
    end
end
-- OPTIMIZADO: Calcular importancia de estrella (compatible con OptimizedRenderer)
function StarfieldInstanced.calculateStarImportance(star)
    if not star then return 1.0 end
    
    local importance = 1.0
    
    -- Factor de tamaño
    local size = star.size or 10
    local sizeNormalized = math.min(size / 20, 2.0)
    importance = importance + (sizeNormalized * 2.0)
    
    -- Factor de tipo
    local starType = star.type or 1
    local typeMultipliers = {[1] = 1.0, [2] = 1.2, [3] = 1.4, [4] = 2.0, [5] = 1.6}
    importance = importance * (typeMultipliers[starType] or 1.0)
    
    -- Factor de brillo
    local brightness = star.brightness or 1.0
    importance = importance + (brightness * 1.5)
    
    return math.max(importance, 0.1)
end

-- OPTIMIZADO: Sistema de cache avanzado para efectos visuales con batching
local effectsCache = {
    twinkle = {},
    pulse = {},
    flare = {},
    lastCleanup = 0,
    cleanupInterval = 3.0, -- Reducido para mejor gestión de memoria
    maxCacheSize = 1500, -- Aumentado para batching de 64 estrellas
    batchCache = {}, -- NUEVO: Cache específico para batches
    hitRate = 0,
    totalRequests = 0
}

-- OPTIMIZADO: Cache inteligente de twinkle con batching y interpolación temporal
function StarfieldInstanced.getCachedTwinkle(star, time, forceUpdate)
    if not star then return 1 end
    local twinkle = TwinkleManager.sample(star)
    return twinkle
end

function StarfieldInstanced.getCachedPulse(star, time, starType)
    if not star or (starType or star.type or 1) < 4 then return 1 end
    local _, pulse = TwinkleManager.sample(star)
    return pulse
end

-- OPTIMIZADO: Cache de efectos de flare con batching mejorado
function StarfieldInstanced.getCachedFlare(star, time, size)
    if not star or not star.id or size < 15 then return {1.0, 1.0, 1.0} end
    
    local starId = star.id
    local cache = effectsCache.flare[starId]
    
    if not cache or (time - cache.lastUpdate) > 0.06 then -- Optimizado para batching
        local flareSpeed = star.flareSpeed or 0.3
        local flarePhase = time * flareSpeed
        
        -- Diferentes tipos de flare según el tipo de estrella (optimizado)
        local starType = star.type or 1
        local crossIntensity, sixPointIntensity, diamondIntensity = 1.0, 1.0, 1.0
        
        if starType == 4 then
            crossIntensity = 0.7 + 0.3 * math.sin(flarePhase)
            sixPointIntensity = 0.8 + 0.2 * math.sin(flarePhase * 1.3)
        elseif starType == 5 then
            diamondIntensity = 0.6 + 0.4 * math.sin(flarePhase * 0.8)
            crossIntensity = 0.9 + 0.1 * math.sin(flarePhase * 2.1)
        elseif starType == 3 then
            diamondIntensity = 0.8 + 0.2 * math.sin(flarePhase * 1.1)
        end
        
        effectsCache.flare[starId] = {
            cross = crossIntensity,
            sixPoint = sixPointIntensity,
            diamond = diamondIntensity,
            lastUpdate = time,
            size = size -- Cache del tamaño para optimización
        }
        
        return {crossIntensity, sixPointIntensity, diamondIntensity}
    end
    
    return {cache.cross, cache.sixPoint, cache.diamond}
end

-- Mantener la API del lote antiguo sin cuantizar la posición de la cámara.
function StarfieldInstanced.getCachedParallax(star, camera, strength)
    if not star then return 0, 0 end
    local factor = Parallax.localFactor(star) * (strength or 1)
    return camera.x + ((star.x or 0) - camera.x) * factor,
           camera.y + ((star.y or 0) - camera.y) * factor
end

-- NUEVO: Sistema de batching optimizado para procesamiento de 64 estrellas
function StarfieldInstanced.initBatch()
    batchSystem.currentBatch = {}
    batchSystem.batchIndex = 0
    batchSystem.processedStars = 0
end

function StarfieldInstanced.addToBatch(star)
    if not star then return false end
    
    batchSystem.batchIndex = batchSystem.batchIndex + 1
    batchSystem.currentBatch[batchSystem.batchIndex] = star
    
    -- Procesar batch cuando alcance el tamaño óptimo
    if batchSystem.batchIndex >= batchSystem.batchSize then
        return true -- Indica que el batch está listo
    end
    
    return false
end

function StarfieldInstanced.processBatch(camera, zoom, time, parallaxStrength)
    if batchSystem.batchIndex == 0 then return {} end
    
    local processedBatch = {}
    local batchKey = "batch_" .. batchSystem.totalBatches
    
    -- Verificar cache de batch
    local batchCache = effectsCache.batchCache[batchKey]
    if batchCache and (time - batchCache.lastUpdate) < 0.05 then
        return batchCache.data
    end
    
    -- Procesar estrellas en lotes para mejor rendimiento
    for i = 1, batchSystem.batchIndex do
        local star = batchSystem.currentBatch[i]
        if star then
            -- Aplicar optimizaciones de cache
            local worldX, worldY = StarfieldInstanced.getCachedParallax(star, camera, parallaxStrength, time)
            local twinkle = StarfieldInstanced.getCachedTwinkle(star, time)
            local pulse = StarfieldInstanced.getCachedPulse(star, time, star.type or 1)
            
            processedBatch[i] = {
                star = star,
                worldX = worldX,
                worldY = worldY,
                twinkle = twinkle,
                pulse = pulse,
                screenX = (worldX - camera.x) * zoom,
                screenY = (worldY - camera.y) * zoom
            }
        end
    end
    
    -- Cache del batch procesado
    effectsCache.batchCache[batchKey] = {
        data = processedBatch,
        lastUpdate = time
    }
    
    batchSystem.totalBatches = batchSystem.totalBatches + 1
    batchSystem.processedStars = batchSystem.processedStars + batchSystem.batchIndex
    
    -- Reiniciar batch
    batchSystem.currentBatch = {}
    batchSystem.batchIndex = 0
    
    return processedBatch
end

function StarfieldInstanced.getBatchStats()
    return {
        batchSize = batchSystem.batchSize,
        totalBatches = batchSystem.totalBatches,
        processedStars = batchSystem.processedStars,
        currentBatchSize = batchSystem.batchIndex,
        poolHitRate = canvasPool.hitCount / math.max(1, canvasPool.hitCount + canvasPool.missCount),
        cacheHitRate = effectsCache.hitRate / math.max(1, effectsCache.totalRequests)
    }
end

-- OPTIMIZADO: Limpieza automática del cache con batching
function StarfieldInstanced.cleanupEffectsCache(time)
    if time - effectsCache.lastCleanup < effectsCache.cleanupInterval then
        return
    end
    
    local cleaned = 0
    local maxAge = 8.0 -- Reducido para mejor gestión de memoria
    
    -- Función helper para limpiar un tipo de cache
    local function cleanCacheType(cacheTable, maxAge)
        local localCleaned = 0
        for starId, cache in pairs(cacheTable) do
            if time - cache.lastUpdate > maxAge then
                cacheTable[starId] = nil
                localCleaned = localCleaned + 1
            end
        end
        return localCleaned
    end
    
    -- Limpiar todos los tipos de cache
    cleaned = cleaned + cleanCacheType(effectsCache.twinkle, maxAge)
    cleaned = cleaned + cleanCacheType(effectsCache.pulse, maxAge)
    cleaned = cleaned + cleanCacheType(effectsCache.flare, maxAge)
    
    -- Limpiar cache de batches (más agresivo)
    for batchKey, cache in pairs(effectsCache.batchCache) do
        if time - cache.lastUpdate > 2.0 then -- Batches se invalidan más rápido
            effectsCache.batchCache[batchKey] = nil
            cleaned = cleaned + 1
        end
    end
    
    -- Limitar tamaño total del cache
    local totalCacheSize = 0
    for _ in pairs(effectsCache.twinkle) do totalCacheSize = totalCacheSize + 1 end
    for _ in pairs(effectsCache.pulse) do totalCacheSize = totalCacheSize + 1 end
    for _ in pairs(effectsCache.flare) do totalCacheSize = totalCacheSize + 1 end
    for _ in pairs(effectsCache.batchCache) do totalCacheSize = totalCacheSize + 1 end
    
    if totalCacheSize > effectsCache.maxCacheSize then
        -- Limpiar cache más agresivamente
        local aggressiveAge = 3.0
        cleaned = cleaned + cleanCacheType(effectsCache.twinkle, aggressiveAge)
        cleaned = cleaned + cleanCacheType(effectsCache.pulse, aggressiveAge)
        cleaned = cleaned + cleanCacheType(effectsCache.flare, aggressiveAge)
    end
    
    effectsCache.lastCleanup = time
    
    if cleaned > 0 then
        print("✓ StarfieldInstanced: Cleaned " .. cleaned .. " cache entries (Total: " .. totalCacheSize .. ")")
    end
end

-- OPTIMIZADO: Función de limpieza mejorada para liberar recursos
function StarfieldInstanced.cleanup()
    StarfieldInstanced.releaseStarData()
    
    -- Limpiar todos los tipos de cache
    effectsCache.twinkle = {}
    effectsCache.pulse = {}
    effectsCache.flare = {}
    effectsCache.batchCache = {} -- NUEVO
    effectsCache.lastCleanup = 0
    effectsCache.hitRate = 0
    effectsCache.totalRequests = 0
    
    -- Limpiar sistema de batching
    batchSystem.currentBatch = {}
    batchSystem.batchIndex = 0
    batchSystem.totalBatches = 0
    batchSystem.processedStars = 0
    
    -- Limpiar pool de canvas de manera segura
    for key, canvases in pairs(canvasPool.available) do
        for i, canvas in ipairs(canvases) do
            if canvas and canvas.release then
                pcall(function() canvas:release() end)
            end
        end
    end
    
    -- Limpiar canvas en uso
    for canvas, key in pairs(canvasPool.inUse) do
        if canvas and canvas.release then
            pcall(function() canvas:release() end)
        end
    end
    
    canvasPool.available = {}
    canvasPool.inUse = {}
    canvasPool.totalCreated = 0
    canvasPool.hitCount = 0
    canvasPool.missCount = 0
    
    print("✓ StarfieldInstanced: Cleanup completed")
end

-- NUEVO: Función para obtener estadísticas de rendimiento
function StarfieldInstanced.getPerformanceStats()
    local batchStats = StarfieldInstanced.getBatchStats()
    
    return {
        batching = batchStats,
        twinkleManager = (require 'src.utils.twinkle_manager').stats,
        cache = {
            twinkleEntries = 0,
            pulseEntries = 0,
            flareEntries = 0,
            parallaxEntries = 0,
            batchEntries = 0,
            hitRate = effectsCache.hitRate / math.max(1, effectsCache.totalRequests),
            totalRequests = effectsCache.totalRequests
        },
        pool = {
            totalCreated = canvasPool.totalCreated,
            maxPoolSize = canvasPool.maxPoolSize,
            hitRate = canvasPool.hitCount / math.max(1, canvasPool.hitCount + canvasPool.missCount),
            available = 0,
            inUse = 0
        }
    }
end

-- Contar entradas en cache para estadísticas
local function updateCacheStats(stats)
    for _ in pairs(effectsCache.twinkle) do stats.cache.twinkleEntries = stats.cache.twinkleEntries + 1 end
    for _ in pairs(effectsCache.pulse) do stats.cache.pulseEntries = stats.cache.pulseEntries + 1 end
    for _ in pairs(effectsCache.flare) do stats.cache.flareEntries = stats.cache.flareEntries + 1 end
    for _ in pairs(effectsCache.batchCache) do stats.cache.batchEntries = stats.cache.batchEntries + 1 end
    
    for key, canvases in pairs(canvasPool.available) do
        stats.pool.available = stats.pool.available + #canvases
    end
    for _ in pairs(canvasPool.inUse) do
        stats.pool.inUse = stats.pool.inUse + 1
    end
end

-- NUEVO: Función para obtener estadísticas actualizadas
function StarfieldInstanced.getDetailedStats()
    local stats = StarfieldInstanced.getPerformanceStats()
    updateCacheStats(stats)
    return stats
end

-- OPTIMIZADO: Función helper para configurar batching óptimo
function StarfieldInstanced.configureBatching(newBatchSize)
    if newBatchSize and newBatchSize > 0 and newBatchSize <= 128 then
        batchSystem.batchSize = newBatchSize
        print("✓ StarfieldInstanced: Batch size configured to " .. newBatchSize)
        return true
    end
    return false
end

-- OPTIMIZADO: Función para forzar limpieza de cache cuando sea necesario
function StarfieldInstanced.forceCacheCleanup()
    local time = love.timer.getTime()
    effectsCache.lastCleanup = 0 -- Forzar limpieza
    StarfieldInstanced.cleanupEffectsCache(time)
end

return StarfieldInstanced
