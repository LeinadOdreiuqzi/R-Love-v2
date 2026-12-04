-- src/maps/systems/renderers/background_star_renderer.lua
-- Submódulo para renderizado de capas de fondo espacial (Micro-estrellas y Estrellas pequeñas/intermedias)
-- Desacoplado de src/maps/systems/map_renderer.lua

local BackgroundStarRenderer = {}
local StarShader = require 'src.shaders.star_shader'
local MapConfig = require 'src.maps.config.map_config'
local TwinkleManager = require 'src.utils.twinkle_manager'
local Parallax = require 'src.maps.star_parallax'

local function fadeAtLimit(distance, width)
    if distance <= 0 then return 0 end
    if width <= 0 or distance >= width then return 1 end
    local t = distance / width
    return t * t * (3 - 2 * t)
end

-- Coordenadas en el plano de parallax. Una celda conserva su semilla al cambiar de ventana.
local cellSize, cacheStep = 256, 32
local uint32 = 4294967296

function BackgroundStarRenderer.newLayer(config, image, seed, kind)
    local capacity = math.max(1, config.maxCount)
    return {
        initialized = true, config = config, img = image, kind = kind,
        seed = math.floor(seed) % uint32, rng = love.math.newRandomGenerator(1),
        batch = love.graphics.newSpriteBatch(image, capacity, "dynamic"),
        batchGlow = kind == 1 and love.graphics.newSpriteBatch(image, capacity, "dynamic") or nil
    }
end

local function rebuild(layer, left, top, w, h, density, cap, animated)
    local cfg = layer.config
    local batch, glow, rng = layer.batch, layer.batchGlow, layer.rng
    batch:clear()
    batch:setColor(1, 1, 1, 1)
    if glow then glow:clear() end
    local pad = math.ceil(math.max(1, cfg.sizeMax) * 2)
    local right, bottom = left + w + cacheStep, top + h + cacheStep
    -- Repartir el tope entre celdas impide que el orden de recorrido favorezca una esquina.
    local cols = math.ceil((w + cacheStep + 2 * pad) / cellSize) + 1
    local rows = math.ceil((h + cacheStep + 2 * pad) / cellSize) + 1
    local quota, extra = math.floor(cap / (cols * rows)), cap % (cols * rows)
    local imageWidth = layer.img:getWidth()
    local seedX = layer.seed * 65599
    local seedY = layer.seed * 48271 + layer.kind * 2654435761
    for cy = math.floor((top - pad) / cellSize), math.floor((bottom + pad) / cellSize) do
        for cx = math.floor((left - pad) / cellSize), math.floor((right + pad) / cellSize) do
            rng:setSeed((seedX + cx) % uint32, (seedY + cy) % uint32)
            local slot = (cy % rows) * cols + (cx % cols)
            local cellCap = quota + (slot < extra and 1 or 0)
            local count = math.min(cellCap, math.floor(density * cellSize * cellSize + rng:random()))
            for i = 1, count do
                local x = cx * cellSize - left + rng:random(0, cellSize - 1)
                local y = cy * cellSize - top + rng:random(0, cellSize - 1)
                local size = cfg.sizeMin + rng:random() * (cfg.sizeMax - cfg.sizeMin)
                local variation = not glow and rng:random(0, 65535)
                if x >= -pad and x <= w + cacheStep + pad and y >= -pad and y <= h + cacheStep + pad then
                    if glow then
                        size = math.max(1, size)
                        batch:add(x + 0.5, y + 0.5, 0, size, size, 1.5, 1.5)
                        glow:add(x + 0.5, y + 0.5, 0, size * 1.2, size * 1.2, 1.5, 1.5)
                    else
                        local scale = size / imageWidth
                        if animated then
                            -- Dos bytes por estrella para la fase y la velocidad en el shader.
                            batch:setColor((variation % 256) / 255, math.floor(variation / 256) / 255, 1, 1)
                        end
                        batch:add(x, y, 0, scale, scale)
                    end
                end
            end
        end
    end
    layer.left, layer.top, layer.lastW, layer.lastH = left, top, w, h
    layer.density, layer.cap = density, cap
    layer.animated = animated
    layer.sizeMin, layer.sizeMax = cfg.sizeMin, cfg.sizeMax
    layer.lastCount = batch:getCount()
end

local function drawPlane(layer, camera, alpha, divisor, scale, width, height)
    local cfg = layer.config
    local w, h = width / scale, height / scale
    local x = (camera.x or 0) * (cfg.parallaxScale / divisor) - w / 2
    local y = (camera.y or 0) * (cfg.parallaxScale / divisor) - h / 2
    w, h = math.ceil(w / cacheStep) * cacheStep, math.ceil(h / cacheStep) * cacheStep
    local left = math.floor(x / cacheStep) * cacheStep
    local top = math.floor(y / cacheStep) * cacheStep
    local density, cap = cfg.densityPerPixel, math.floor(cfg.maxCount)
    local useShader = layer.kind > 1 and cfg.useShaders ~= false and StarShader.getShader()
    local amplitude = cfg.twinkleAmplitude or 0
    local animated = useShader and MapConfig.stars.twinkleEnabled ~= false and amplitude > 0
    if layer.left ~= left or layer.top ~= top or layer.lastW ~= w or layer.lastH ~= h
       or layer.density ~= density or layer.cap ~= cap or layer.sizeMin ~= cfg.sizeMin or layer.sizeMax ~= cfg.sizeMax
       or layer.animated ~= animated then
        rebuild(layer, left, top, w, h, density, cap, animated)
    end
    if layer.lastCount == 0 then return 0 end

    love.graphics.push("all")
    love.graphics.origin()
    if useShader then
        StarShader.begin()
        StarShader.setType(layer.kind)
        if animated then StarShader.setFieldAnimation(TwinkleManager.time, amplitude) end
    else
        love.graphics.setShader()
    end
    if layer.batchGlow then
        local blend, alphaMode = love.graphics.getBlendMode()
        love.graphics.setBlendMode("add", "alphamultiply")
        love.graphics.setColor(1, 1, 1, alpha * 0.19)
        love.graphics.draw(layer.batchGlow, (left - x) * scale, (top - y) * scale, 0, scale, scale)
        love.graphics.setBlendMode(blend, alphaMode)
    end
    love.graphics.setColor(1, 1, 1, alpha)
    love.graphics.draw(layer.batch, (left - x) * scale, (top - y) * scale, 0, scale, scale)
    if animated then StarShader.setFieldAnimation(0, 0) end
    love.graphics.pop()
    return layer.lastCount
end

local stationary = {x = 0, y = 0, zoom = 1}
local function drawField(layer, camera, alpha)
    camera = camera or stationary
    local w, h = love.graphics.getDimensions()
    local cfg = layer.config
    local scale = Parallax.zoom(camera.zoom or 1, cfg.zoomResponse or 0)
    local divisor, blend = Parallax.travel(camera, w)
    local count = drawPlane(layer, camera, alpha * (1 - blend), divisor, scale, w, h)
    if blend > 0 then
        layer.travelLayer = layer.travelLayer or BackgroundStarRenderer.newLayer(cfg, layer.img, layer.seed, layer.kind)
        count = count + drawPlane(layer.travelLayer, camera, alpha * blend, divisor * Parallax.distanceStep, scale, w, h)
    end
    return count
end

function BackgroundStarRenderer.drawMicroStars(renderer, camera)
    local layer = renderer._microStars
    if not layer then return 0 end
    local cfg, zoom = layer.config, camera and camera.zoom or 1
    if zoom >= cfg.showBelowZoom then return 0 end
    local t = math.max(0, math.min(1, (zoom - 0.4) / math.max(0.001, cfg.showBelowZoom - 0.4)))
    local alpha = cfg.alphaMax + (cfg.alphaMin - cfg.alphaMax) * t
    return drawField(layer, camera, alpha * fadeAtLimit(cfg.showBelowZoom - zoom, cfg.fadeRange or 0.3))
end

function BackgroundStarRenderer.drawSmallStarsLayer(renderer, layer, camera)
    if not layer then return 0 end
    local cfg, zoom = layer.config, camera and camera.zoom or 1
    local distance = math.min(zoom - cfg.showAboveZoom, cfg.showBelowZoom - zoom)
    if distance <= 0 then return 0 end
    local width = cfg.fadeRange or (cfg.showBelowZoom - cfg.showAboveZoom) * 0.1
    local fade = fadeAtLimit(distance, width)
    return drawField(layer, camera, fade * (cfg.alphaMin + (cfg.alphaMax - cfg.alphaMin) * fade))
end

function BackgroundStarRenderer.drawSmallStars1(mapRenderer, camera)
    return BackgroundStarRenderer.drawSmallStarsLayer(mapRenderer, mapRenderer._smallStars1, camera)
end

function BackgroundStarRenderer.drawSmallStars2(mapRenderer, camera)
    return BackgroundStarRenderer.drawSmallStarsLayer(mapRenderer, mapRenderer._smallStars2, camera)
end

function BackgroundStarRenderer.drawSmallStars(mapRenderer, camera)
    return BackgroundStarRenderer.drawSmallStars1(mapRenderer, camera)
        + BackgroundStarRenderer.drawSmallStars2(mapRenderer, camera)
end

return BackgroundStarRenderer
