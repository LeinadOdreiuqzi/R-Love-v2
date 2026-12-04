-- src/maps/systems/map_renderer.lua
-- Sistema de renderizado tradicional mejorado

local MapRenderer = {}
local TwinkleManager = require 'src.utils.twinkle_manager'
local BiomeSystem = require 'src.maps.biome_system'
local MapConfig = require 'src.maps.config.map_config'
local StarProfile = require 'src.shaders.star_profile'
local StarCatalogue = require 'src.maps.star_catalogue'
local Parallax = require 'src.maps.star_parallax'
local MapGenerator = require 'src.maps.systems.map_generator'
local StarShader = require 'src.shaders.star_shader'
local ShaderManager = require 'src.shaders.shader_manager'
local NebulaRenderer = require 'src.maps.systems.nebula_renderer'
local StarfieldInstanced = require 'src.shaders.starfield_instanced'
local World = require 'src.core.world'
local HUD = require 'src.ui.hud'
local AsteroidRenderer = require 'src.maps.systems.renderers.asteroid_renderer'
local BackgroundStarRenderer = require 'src.maps.systems.renderers.background_star_renderer'
local defaultStarColor = {1, 1, 1, 1}
local microStarImage

-- Variables de estado para optimización
MapRenderer.sinTable = {}
MapRenderer.cosTable = {}

-- Stride unificado (tamaño del chunk en píxeles + espaciado)
local SIZE_PIXELS = MapConfig.chunk.size * MapConfig.chunk.tileSize
local STRIDE = SIZE_PIXELS + (MapConfig.chunk.spacing or 0)

-- Inicializar tablas de optimización
function MapRenderer.init(worldSeed)
    MapRenderer.worldSeed = tonumber(worldSeed) or 0
    MapRenderer._starEntryPool, MapRenderer._instancedDrawList = {}, {}
    MapRenderer._skyCells = {}
    TwinkleManager.reset()
    MapRenderer.starEffectDetail, MapRenderer._targetStarDetail = 1, 1
    MapRenderer._starPass = (MapRenderer._starPass or 0) + 2
    MapRenderer._budgetElapsed, MapRenderer._budgetSamples, MapRenderer._budgetCost = 0, 0, 0
    for i = 0, 359 do
        local rad = math.rad(i)
        MapRenderer.sinTable[i] = math.sin(rad)
        MapRenderer.cosTable[i] = math.cos(rad)
    end
    -- Inicializar shader de estrellas
    if StarShader and StarShader.init then StarShader.init() end
    -- Inicializar ShaderManager para disponer de shaders e imágenes base
    if ShaderManager and ShaderManager.init then ShaderManager.init() end

    -- Imagen base: círculo del ShaderManager o fallback a 1x1
    local img = ShaderManager and ShaderManager.getBaseImage and ShaderManager.getBaseImage("circle") or nil
    if not img then
        local id = love.image.newImageData(1, 1)
        id:setPixel(0, 0, 1, 1, 1, 1)
        img = love.graphics.newImage(id)
    end
    -- Mantener el filtro del ShaderManager (suele ser linear). Si es fallback 1x1, usar linear para suavizar.
    if img and img.getWidth and img:getWidth() == 1 and img.getHeight and img:getHeight() == 1 then
        if img.setFilter then img:setFilter("linear", "linear") end
    end

    -- Un texel luminoso con un borde transparente reparte su luz entre píxeles al desplazarse.
    if not microStarImage then
        local data = love.image.newImageData(3, 3)
        data:mapPixel(function(x, y) return 1, 1, 1, (x == 1 and y == 1) and 1 or 0 end)
        microStarImage = love.graphics.newImage(data)
        microStarImage:setFilter("linear", "linear")
    end
    local layers = MapConfig.stars
    MapRenderer._microStars = BackgroundStarRenderer.newLayer(layers.microStars, microStarImage, MapRenderer.worldSeed, 1)
    MapRenderer._smallStars1 = BackgroundStarRenderer.newLayer(layers.smallStars.layer1, img, MapRenderer.worldSeed, 2)
    MapRenderer._smallStars2 = BackgroundStarRenderer.newLayer(layers.smallStars.layer2, img, MapRenderer.worldSeed, 3)
end
-- Calcular alpha de fade para objetos cerca del borde de pantalla
function MapRenderer.calculateEdgeFade(screenX, screenY, size, camera)
    local screenWidth, screenHeight = love.graphics.getDimensions()
    local fadeMargin = math.max((size or 0) * (camera and camera.zoom or 1) + 60, 100)
    
    -- Distancia al borde más cercano
    local edgeDistX = math.min(screenX + fadeMargin, screenWidth + fadeMargin - screenX)
    local edgeDistY = math.min(screenY + fadeMargin, screenHeight + fadeMargin - screenY)
    local edgeDist = math.min(edgeDistX, edgeDistY)
    
    -- Fade suave en los últimos píxeles
    if edgeDist < fadeMargin then
        return math.max(0.1, edgeDist / fadeMargin)
    end
    return 1.0
end

-- Verificar si un objeto está visible (frustum culling en world-space con precomputación O(1))
function MapRenderer.isObjectVisible(x, y, size, camera)
    local f = camera and camera._frustum
    if not f then
        if camera and type(camera.updateFrustum) == "function" then
            f = camera:updateFrustum()
        elseif camera and camera.x and camera.y then
            -- Fallback para tablas de cámara simples/mocks sin metatabla
            local z = camera.zoom or 1
            if z <= 0 then z = 1 end
            local w = camera.screenWidth or 800
            local h = camera.screenHeight or 600
            local halfW = (w * 0.5 + 500) / z
            local halfH = (h * 0.5 + 500) / z
            local r = (size and size > 0) and size or 0
            return (x + r >= camera.x - halfW) and (x - r <= camera.x + halfW) and
                   (y + r >= camera.y - halfH) and (y - r <= camera.y + halfH)
        else
            return true
        end
    end

    local r = (size and size > 0) and size or 0
    return (x + r >= f.left) and (x - r <= f.right) and
           (y + r >= f.top)  and (y - r <= f.bottom)
end

-- Calcular nivel de detalle básico optimizado (evita llamadas C y sqrt redundantes)
function MapRenderer.calculateLOD(x, y, camera)
    local f = camera and camera._frustum
    if f and f.lodDist0Sq then
        local dx = x - (camera.x or 0)
        local dy = y - (camera.y or 0)
        local distSq = dx * dx + dy * dy
        
        if distSq < f.lodDist0Sq then
            return 0
        elseif distSq < f.lodDist1Sq then
            return 1
        else
            return 2
        end
    end

    -- Fallback si no hay frustum precalculado
    if not camera or type(camera.worldToScreen) ~= "function" then
        return 0
    end
    local screenX, screenY = camera:worldToScreen(x, y)
    local w = (camera.screenWidth or (love.graphics and love.graphics.getWidth and love.graphics.getWidth()) or 800)
    local h = (camera.screenHeight or (love.graphics and love.graphics.getHeight and love.graphics.getHeight()) or 600)
    local centerX = w * 0.5
    local centerY = h * 0.5
    
    local dx = screenX - centerX
    local dy = screenY - centerY
    local distSq = dx * dx + dy * dy
    local maxDistSq = centerX * centerX + centerY * centerY
    
    if distSq < maxDistSq * 0.09 then
        return 0
    elseif distSq < maxDistSq * 0.49 then
        return 1
    else
        return 2
    end
end

-- Dibujar fondo según bioma dominante
function MapRenderer.drawBiomeBackground(chunkInfo, getChunkFunc)
    local r, g, b, a = love.graphics.getColor()

    local samples, loadedFraction = 0, 0
    local red, green, blue, alpha = 0, 0, 0, 0
    local stride = chunkInfo.strideScaled
    local area = (chunkInfo.worldRight - chunkInfo.worldLeft) * (chunkInfo.worldBottom - chunkInfo.worldTop)
    for cy = chunkInfo.startY, chunkInfo.endY do
        for cx = chunkInfo.startX, chunkInfo.endX do
            local chunk = getChunkFunc(cx, cy)
            if chunk and chunk.biome and area > 0 then
                local left = math.max(chunkInfo.worldLeft, cx * stride)
                local right = math.min(chunkInfo.worldRight, (cx + 1) * stride)
                local top = math.max(chunkInfo.worldTop, cy * stride)
                local bottom = math.min(chunkInfo.worldBottom, (cy + 1) * stride)
                local fraction = (right - left) * (bottom - top) / area
                loadedFraction = loadedFraction + fraction
                local blend = chunk.biomeBlend
                if blend and blend.weights then
                    blend = BiomeSystem.sampleBiomeBlend((left + right) / (2 * stride), (top + bottom) / (2 * stride))
                end
                local color = blend and BiomeSystem.getBackgroundColorBlended(blend)
                    or BiomeSystem.getBackgroundColor(chunk.biome.type)
                red, green, blue = red + fraction * color[1], green + fraction * color[2], blue + fraction * color[3]
                alpha = alpha + fraction * (color[4] or 1)
                samples = samples + 1
            end
        end
    end

    -- Dibujar fondo
    love.graphics.push()
    love.graphics.origin()

    -- Si hay biomas no Deep Space visibles, aplicar un tinte atmosférico sutil
    -- El alpha está acotado para garantizar que el espacio conserve su negro profundo y
    -- las nebulosas aditivas mantengan su máximo contraste y colores vivos
    if alpha > 0 then
        local intensity = 0.35 / alpha
        love.graphics.setColor(red * intensity, green * intensity, blue * intensity, math.min(0.06, alpha / loadedFraction * 0.06))
        love.graphics.rectangle("fill", 0, 0, love.graphics.getWidth(), love.graphics.getHeight())
    end

    love.graphics.pop()
    love.graphics.setColor(r, g, b, a)
    return samples
end

local function effectDetail(config)
    return config.enhancedEffects ~= false and (MapRenderer.starEffectDetail or 1) or 0
end

-- Una estrella visible mantiene su plaza cuando la cámara incorpora nuevos candidatos.
local priorityCounts = {}
local function limitStars(list, count, limit)
    for b = 0, 511 do priorityCounts[b] = 0 end
    for i = 1, count do
        local b = list[i].priority
        priorityCounts[b] = priorityCounts[b] + 1
    end
    local remaining, cutoff = limit, 0
    while remaining > priorityCounts[cutoff] do
        remaining = remaining - priorityCounts[cutoff]
        cutoff = cutoff + 1
    end
    local kept = 0
    for i = 1, count do
        local b = list[i].priority
        if b < cutoff or (b == cutoff and remaining > 0) then
            if b == cutoff then remaining = remaining - 1 end
            kept = kept + 1
            list[kept], list[i] = list[i], list[kept]
            if kept == limit then break end
        end
    end
end

-- La cámara recorre su propio catálogo en cada plano. El área consultada depende
-- del viewport, incluso después de saltar miles de chunks en un solo fotograma.
local function visitSkyPlane(camera, halfW, halfH, kind, scale, factor, alpha, fraction, submit)
    local cells, side = MapRenderer._skyCells, MapGenerator.skyCellSize
    local candidates, pad = 0, StarProfile.maxExtent
    local x, y = (camera.x or 0) * factor, (camera.y or 0) * factor
    local rx, ry = (halfW + pad) / scale, (halfH + pad) / scale
    for cy = math.floor((y-ry)/side), math.floor((y+ry)/side) do
        for cx = math.floor((x-rx)/side), math.floor((x+rx)/side) do
            local key = cx .. ':' .. cy
            local cell = cells[key]
            if not cell then
                cell = MapGenerator.generateSkyCell(cx, cy, MapRenderer.worldSeed)
                cells[key] = cell
            end
            cell.lastPass = MapRenderer._starPass
            local stars = cell[kind]
            local rank = (MapRenderer.worldSeed + cx*73856093 + cy*19349663 + kind*83492791) % 2147483647
            local selected = StarCatalogue.selection(stars, rank, fraction)
            candidates = candidates + #stars
            local dx, dy = cx * side - x, cy * side - y
            for i, star in ipairs(stars) do
                if not selected or selected[i] then
                    submit(star, halfW + (dx + star.x * MapConfig.chunk.worldScale) * scale,
                        halfH + (dy + star.y * MapConfig.chunk.worldScale) * scale, scale, alpha, rank, i, factor)
                end
            end
        end
    end
    return candidates
end

-- NUEVO: Construir buffer instanced con culling en pantalla y cero recolección de basura
function MapRenderer.buildInstancedStarBuffer(chunkInfo, camera, getChunkFunc, starConfig, worldSky)
    if not starConfig or not chunkInfo then
        return false
    end
    
    local time = love.timer.getTime()
    
    -- Limpiar cache automáticamente
    if StarfieldInstanced.cleanupEffectsCache then
        StarfieldInstanced.cleanupEffectsCache(time)
    end
    
    MapRenderer._instancedDrawList = MapRenderer._instancedDrawList or {}
    local drawList = MapRenderer._instancedDrawList
    MapRenderer._starEntryPool = MapRenderer._starEntryPool or {}
    local pool = MapRenderer._starEntryPool

    local worldScale = MapConfig.chunk and (MapConfig.chunk.worldScale or 1.0) or 1.0
    local detail = effectDetail(starConfig)
    local fraction = starConfig.catalogueFraction or 1
    local lastPass = MapRenderer._starPass
    MapRenderer._starPass = lastPass + 1
    local camX, camY = camera.x or 0, camera.y or 0
    local camZoom = camera.zoom or 1.0
    local screenW = camera.screenWidth or love.graphics.getWidth()
    local screenH = camera.screenHeight or love.graphics.getHeight()
    local halfW = screenW * 0.5
    local halfH = screenH * 0.5
    local travelDivisor, travelBlend = Parallax.travel(camera, screenW)
    local globalSizeScale = (starConfig and starConfig.sizeScaleGlobal) or 1.0
    local maxStars = math.max(0, math.floor(math.min(starConfig.maxStarsPerFrame or 6000, starConfig.budgetMax or 20000)))

    local sizePixels = MapConfig.chunk.size * MapConfig.chunk.tileSize
    local stride = sizePixels + (MapConfig.chunk.spacing or 0)
    local strideScaled = chunkInfo.strideScaled or (stride * worldScale)

    local visibleCount = 0
    local totalStars = 0

    local function submit(star, screenX, screenY, projectionZoom, opacity, chunkRank, sIdx, parallax)
        local depth = star.depth or 0.5
        local screenRadius = StarProfile.radius((star.size or 1) * globalSizeScale * worldScale * projectionZoom)
        local halfQuad = StarProfile.diameter(screenRadius, 1) * 0.5
        -- La huella máxima mantiene el mismo catálogo al cambiar el detalle.
        if (screenX + halfQuad >= 0) and (screenX - halfQuad <= screenW) and
           (screenY + halfQuad >= 0) and (screenY - halfQuad <= screenH) then
            visibleCount = visibleCount + 1
            local entry = pool[visibleCount]
            if not entry then
                entry = {}
                pool[visibleCount] = entry
            end
            drawList[visibleCount] = entry
            entry.star = star
            entry.x = screenX
            entry.y = screenY
            entry.s = StarProfile.diameter(screenRadius, detail)
            entry.opacity = opacity
            entry.parallax = parallax
            entry.screenRadius = screenRadius
            entry.depth = depth

            entry.priority = math.floor(StarCatalogue.rank(chunkRank, sIdx) * 128 / 2147483647)
                + (StarCatalogue.prominent(star) and 0 or 128)
                + (star._lastStarPass == lastPass and 0 or 256)
        end
    end

    local function processChunk(chunkX, chunkY)
        if worldSky and travelDivisor ~= 1 then return end
        local chunk, opacity = getChunkFunc(chunkX, chunkY)
        local stars = chunk and ((chunk.objects and chunk.objects.stars) or chunk.stars)
        if not stars then return end
        local chunkRank = ((MapRenderer.worldSeed or 0) + chunkX * 73856093 + chunkY * 19349663) % 2147483647
        if worldSky then
            -- Sólo los grupos pertenecen al mundo físico, incluida su fuente de luz.
            if not stars.groupMembers then
                stars.groupMembers = {}
                for _, star in ipairs(stars) do
                    if star.groupMember then table.insert(stars.groupMembers, star) end
                end
            end
            stars = stars.groupMembers
        end
        totalStars = totalStars + #stars
        if maxStars <= 0 then return end
        local selected = not worldSky and StarCatalogue.selection(stars, chunkRank, fraction)
        for i, star in ipairs(stars) do
            if (star.type or 1) >= 1 and (not selected or selected[i]) then
                local factor, alpha = Parallax.localFactor(star), opacity or 1
                if worldSky and star.groupX then
                    local owner, ownerAlpha = chunk, opacity
                    if star.groupX ~= chunkX or star.groupY ~= chunkY then
                        owner, ownerAlpha = getChunkFunc(star.groupX, star.groupY)
                    end
                    local catalogue = owner and ((owner.objects and owner.objects.stars) or owner.stars)
                    if catalogue then
                        factor = catalogue.lightParallax or factor
                        alpha = math.min(alpha, ownerAlpha or 1)
                    else
                        alpha = 0
                    end
                end
                if alpha > 0 then
                    local x = (chunkX * strideScaled - camX + (star.x or 0) * worldScale) * factor
                    local y = (chunkY * strideScaled - camY + (star.y or 0) * worldScale) * factor
                    if worldSky then alpha = alpha * (1 - travelBlend) end
                    submit(star, halfW + x * camZoom, halfH + y * camZoom, camZoom, alpha, chunkRank, i, factor)
                end
            end
        end
    end

    if worldSky and maxStars > 0 then
        local cells = MapRenderer._skyCells
        for kind, factor in ipairs(Parallax.planes) do
            local scale = Parallax.planeZoom(camZoom, factor)
            totalStars = totalStars + visitSkyPlane(camera, halfW, halfH, kind, scale, factor / travelDivisor,
                1 - travelBlend, fraction, submit)
            if travelBlend > 0 then
                totalStars = totalStars + visitSkyPlane(camera, halfW, halfH, kind, scale,
                    factor / (travelDivisor * Parallax.distanceStep), travelBlend, fraction, submit)
            end
        end
        for key, cell in pairs(cells) do
            if cell.lastPass ~= MapRenderer._starPass then cells[key] = nil end
        end
    end

    -- Recorrer chunks según formato visibleChunks o límites rectangulares startX..endX
    if chunkInfo.visibleChunks and #chunkInfo.visibleChunks > 0 then
        for _, chunkData in ipairs(chunkInfo.visibleChunks) do
            processChunk(chunkData.chunkX, chunkData.chunkY)
        end
    elseif chunkInfo.startX and chunkInfo.endX and chunkInfo.startY and chunkInfo.endY then
        for cy = chunkInfo.startY, chunkInfo.endY do
            for cx = chunkInfo.startX, chunkInfo.endX do
                processChunk(cx, cy)
            end
        end
    else
        return false
    end

    for i = visibleCount + 1, #drawList do
        drawList[i] = nil
        pool[i].star = nil
    end
    if visibleCount > maxStars then
        limitStars(drawList, visibleCount, maxStars)
        visibleCount = maxStars
    end
    if visibleCount == 0 then
        return true, 0, totalStars
    end

    for i = 1, visibleCount do drawList[i].star._lastStarPass = MapRenderer._starPass end
    if not starConfig.useInstancedShader then return false, visibleCount, totalStars end

    -- Inicializar buffer para la cantidad exacta de estrellas visibles
    if not StarfieldInstanced.getShader() or not StarfieldInstanced.beginBuildStarData(visibleCount) then
        return false, visibleCount, totalStars
    end

    -- Escribir datos de las estrellas visibles directamente a ImageData (0 allocations)
    for i = 1, visibleCount do
        local entry = drawList[i]
        local star = entry.star
        local starType = star.type or 1

        local twinkleIntensity, pulseIntensity = TwinkleManager.sample(star, starConfig.twinkleEnabled)

        -- Color y brillo
        local color = star.color or defaultStarColor
        local starIndex = i - 1
        StarfieldInstanced.writeStarDataDirect(
            starIndex,
            entry.x, entry.y, entry.screenRadius, starType,
            entry.depth, star.brightness or 1, twinkleIntensity, pulseIntensity,
            color[1] or 1, color[2] or 1, color[3] or 1, (color[4] or 1) * entry.opacity
        )
    end

    local uploaded = StarfieldInstanced.endBuildStarData()
    return uploaded, visibleCount, totalStars
end

-- La ruta tradicional conserva la atenuación de las estrellas situadas detrás del gas.
local projectedNebulae = {}
local function projectNebulae(chunkInfo, camera, getChunk)
    local count = 0
    local midX = (camera.screenWidth or love.graphics.getWidth()) / 2
    local midY = (camera.screenHeight or love.graphics.getHeight()) / 2
    local scale = MapConfig.chunk.worldScale or 1
    local function project(x, y)
        local chunk = getChunk(x, y)
        local nebulae = chunk and chunk.objects and chunk.objects.nebulae
        for i = 1, nebulae and #nebulae or 0 do
            local n = nebulae[i]
            local parallax = math.max(0, math.min(1, n.parallax or 0.85))
            local wx, wy = (x * STRIDE + n.x) * scale, (y * STRIDE + n.y) * scale
            count = count + 1
            local c = projectedNebulae[count] or {}
            projectedNebulae[count] = c
            c.x = ((wx - camera.x) * parallax) * (camera.zoom or 1) + midX
            c.y = ((wy - camera.y) * parallax) * (camera.zoom or 1) + midY
            c.radius, c.parallax = (n.size or 140) * (camera.zoom or 1) * 1.12, parallax
        end
    end
    if chunkInfo.visibleChunks and #chunkInfo.visibleChunks > 0 then
        for _, c in ipairs(chunkInfo.visibleChunks) do project(c.chunkX, c.chunkY) end
    else
        for y = chunkInfo.startY, chunkInfo.endY do
            for x = chunkInfo.startX, chunkInfo.endX do project(x, y) end
        end
    end
    return count
end

local function transmission(entry, count)
    local depth = entry.parallax
    local dim = 1
    for i = 1, count do
        local n = projectedNebulae[i]
        if depth + 0.01 < n.parallax and n.radius > 0 then
            local dx, dy = entry.x - n.x, entry.y - n.y
            local cover = math.max(0, 1 - math.sqrt(dx * dx + dy * dy) / n.radius)
            dim = math.min(dim, 1 - 0.75 * cover * math.min(1, (n.parallax - depth) * 2))
        end
    end
    return math.max(0.35, dim)
end

local function drawPoint(star, x, y, radius, detail, enabled, opacity, shader)
    local tint = star.color or defaultStarColor
    local coreFlux, haloScale = TwinkleManager.sample(star, enabled)
    local brightness = star.brightness or 1
    local alpha = (tint[4] or 1) * opacity
    if shader then
        love.graphics.setColor(tint[1], tint[2], tint[3], alpha)
        StarShader.drawWorldStar(x, y, radius, star.type or 1, brightness, coreFlux, detail, haloScale)
    else
        -- El texel con filtro lineal mantiene cobertura al pasar entre centros de píxeles.
        local width = math.sqrt(1 + radius * radius * 0.35)
        if brightness > 1.14 then
            local haloWidth = width * (1.6 + 0.65 * detail) * haloScale
            love.graphics.setColor(tint[1], tint[2], tint[3], alpha * 0.21 * haloScale)
            love.graphics.draw(microStarImage, x, y, 0, haloWidth, haloWidth, 1.5, 1.5)
        end
        love.graphics.setColor(tint[1], tint[2], tint[3], alpha * coreFlux * math.min(1, brightness * 0.76))
        love.graphics.draw(microStarImage, x, y, 0, width, width, 1.5, 1.5)
    end
end

function MapRenderer.drawEnhancedStars(chunkInfo, camera, getChunkFunc, starConfig, worldSky)
    local buildStart = love.timer.getTime()
    local uploaded, count, total = MapRenderer.buildInstancedStarBuffer(chunkInfo, camera, getChunkFunc, starConfig, worldSky)
    local started = love.timer.getTime()
    local perf = MapRenderer._perf
    perf.instancedBuildMs, perf.instancedDrawMs, perf.fallbackMs = (started - buildStart) * 1000, 0, 0
    if not count or count == 0 then return 0, total or 0 end

    local detail = effectDetail(starConfig)
    love.graphics.push("all")
    love.graphics.origin()
    if uploaded and StarfieldInstanced.beginBatchDraw(count) then
        StarfieldInstanced.setGlobals({enhancedEffects = true, effectDetail = detail})
        for i = 1, count do
            local entry = MapRenderer._instancedDrawList[i]
            StarfieldInstanced.drawStarQuadRaw(i - 1, entry.x, entry.y, entry.s)
        end
        StarfieldInstanced.endBatchDraw()
        perf.instancedDrawMs = (love.timer.getTime() - started) * 1000
    else
        local nebulaCount = not starConfig.useInstancedShader and projectNebulae(chunkInfo, camera, getChunkFunc) or 0
        local shader = StarShader.getShader()
        love.graphics.setShader(shader or nil)
        love.graphics.setBlendMode("add", "alphamultiply")
        for i = 1, count do
            local entry = MapRenderer._instancedDrawList[i]
            drawPoint(entry.star, entry.x, entry.y, entry.screenRadius, detail, starConfig.twinkleEnabled,
                entry.opacity * transmission(entry, nebulaCount), shader)
        end
        if shader then StarShader.finishWorldStars() end
        perf.fallbackMs = (love.timer.getTime() - started) * 1000
    end
    love.graphics.pop()
    return count, total
end

-- Ajuste dinámico de presupuesto de estrellas según tiempo total de fase
MapRenderer._perf = MapRenderer._perf or {}
function MapRenderer.adjustStarBudget(starMs, frameDt)
    frameDt = frameDt or love.timer.getDelta()
    if frameDt <= 0 then return end
    local cfg = MapConfig.stars
    local step = math.min(0.05, frameDt) * 0.8
    local difference = MapRenderer._targetStarDetail - MapRenderer.starEffectDetail
    MapRenderer.starEffectDetail = MapRenderer.starEffectDetail + math.max(-step, math.min(step, difference))
    local target = cfg.targetFrameTime * 1000
    -- Una pausa o una carga aislada no debe reducir la calidad durante varios segundos.
    local frameMs = math.min(frameDt * 1000, target * 3)
    MapRenderer._budgetElapsed = MapRenderer._budgetElapsed + frameMs / 1000
    MapRenderer._budgetCost = MapRenderer._budgetCost + math.min(math.max(frameMs, starMs), target * 3)
    MapRenderer._budgetSamples = MapRenderer._budgetSamples + 1
    if MapRenderer._budgetElapsed < 0.5 then return end

    local average = MapRenderer._budgetCost / MapRenderer._budgetSamples
    local scale = MapRenderer._targetStarDetail
    if average > target * 1.10 then
        scale = math.max(0, scale - (1 - cfg.budgetDecreaseFactor))
    elseif average <= target * 1.03 then
        scale = math.min(1, scale + (cfg.budgetIncreaseFactor - 1))
    end
    MapRenderer._targetStarDetail = scale
    MapRenderer._budgetElapsed, MapRenderer._budgetSamples, MapRenderer._budgetCost = 0, 0, 0
end

-- Entrada individual utilizada por el renderer de objetos.
function MapRenderer.drawAdvancedStar(star, x, y, time, config, camera, inScreenSpace, sizeScaleExtra, uniformsPreset, nebulaDim)
    config = config or MapConfig.stars
    local radius = (star.size or 1) * (sizeScaleExtra or 1) * (camera and camera.zoom or 1) * (config.sizeScaleGlobal or 1)
    local shader = StarShader.getShader()
    love.graphics.push("all")
    if not inScreenSpace then love.graphics.origin() end
    love.graphics.setShader(shader or nil)
    love.graphics.setBlendMode("add", "alphamultiply")
    drawPoint(star, x, y, StarProfile.radius(radius), effectDetail(config), config.twinkleEnabled, nebulaDim or 1, shader)
    if shader then StarShader.finishWorldStars() end
    love.graphics.pop()
end

-- Dibujar nebulosas
function MapRenderer.drawNebulae(chunkInfo, camera, getChunkFunc)
    -- Nueva ruta: delega al sistema de nebulosas GPU (NebulaRenderer)
    if NebulaRenderer then
        -- Avanzar el tiempo del shader una vez por frame
        if type(NebulaRenderer.update) == "function" then
            pcall(NebulaRenderer.update, love.timer.getDelta())
        end
        if type(NebulaRenderer.drawNebulae) == "function" then
            local ok, count = pcall(NebulaRenderer.drawNebulae, chunkInfo, camera, getChunkFunc)
            if ok and type(count) == "number" then
                return count
            end
        end
    end

    -- Fallback: si por alguna razón no está disponible, evita romper la ejecución
    return 0
end

-- Dibujar nebulosa individual
function MapRenderer.drawNebula(nebula, worldX, worldY, time, camera)
    local r, g, b, a = love.graphics.getColor()
    
    local timeIndex = math.floor((time * 0.8 * 57.3) % 360)
    -- Pulso más sutil en el fallback
    local pulse = 1.0 + 0.03 * MapRenderer.sinTable[timeIndex]
    local currentSize = nebula.size * pulse
    
    -- Convertir a coordenadas de pantalla sin fade
    local screenX, screenY = camera:worldToScreen(worldX, worldY)
    -- REMOVIDO: fade para nebulosas - mantener visibilidad completa
    love.graphics.setColor(nebula.color[1], nebula.color[2], nebula.color[3], (nebula.color[4] or 1) * (nebula.intensity or 1))
    
    love.graphics.push()
    love.graphics.origin()
    
    local radiusPx = currentSize * (camera.zoom or 1)
    local shader = ShaderManager and ShaderManager.getShader and ShaderManager.getShader("nebula") or nil
    local img = ShaderManager and ShaderManager.getBaseImage and ShaderManager.getBaseImage("circle") or nil
    if shader and img then
        ShaderManager.setShader(shader)
        local iw, ih = img:getWidth(), img:getHeight()
        local scale = (radiusPx * 2) / math.max(1, iw)
        love.graphics.draw(img, screenX, screenY, 0, scale, scale, iw * 0.5, ih * 0.5)
        love.graphics.setShader()
    else
        if radiusPx > 80 then
            love.graphics.circle("fill", screenX, screenY, radiusPx, 16)
        else
            love.graphics.circle("fill", screenX, screenY, radiusPx, 12)
        end
    end
    
    love.graphics.pop()
    love.graphics.setColor(r, g, b, a)
end

-- Dibujar asteroides
function MapRenderer.drawAsteroids(chunkInfo, camera, getChunkFunc)
    return AsteroidRenderer.drawAsteroids(MapRenderer, chunkInfo, camera, getChunkFunc)
end

-- Dibujar asteroide con LOD
function MapRenderer.drawAsteroidLOD(asteroidType, worldX, worldY, globalX, globalY, lod, camera)
    return AsteroidRenderer.drawAsteroidLOD(MapRenderer, asteroidType, worldX, worldY, globalX, globalY, lod, camera)
end

-- Dibujar objetos especiales
function MapRenderer.drawSpecialObjects(chunkInfo, camera, getChunkFunc)
    local rendered = 0
    local maxSpecialPerFrame = (MapConfig.performance and MapConfig.performance.maxSpecialPerFrame) or 800

    local startX = chunkInfo.startX - 1
    local endX   = chunkInfo.endX + 1
    local startY = chunkInfo.startY - 1
    local endY   = chunkInfo.endY + 1

    for chunkY = startY, endY do
        for chunkX = startX, endX do
            if rendered >= maxSpecialPerFrame then return rendered end
            local chunk = getChunkFunc(chunkX, chunkY)
            if chunk and chunk.specialObjects then
                local chunkBaseX = chunkX * STRIDE * MapConfig.chunk.worldScale
                local chunkBaseY = chunkY * STRIDE * MapConfig.chunk.worldScale
                for _, obj in ipairs(chunk.specialObjects) do
                    if rendered >= maxSpecialPerFrame then return rendered end
                    if obj.type == MapConfig.ObjectType.STATION or obj.type == MapConfig.ObjectType.WORMHOLE or obj.type == MapConfig.ObjectType.SUBLEVEL_ENTRANCE then
                        local worldX = chunkBaseX + obj.x * MapConfig.chunk.worldScale
                        local worldY = chunkBaseY + obj.y * MapConfig.chunk.worldScale
                        if MapRenderer.isObjectVisible(worldX, worldY, obj.size * 2, camera) then
                            if obj.type == MapConfig.ObjectType.STATION then
                                MapRenderer.drawStation(obj, worldX, worldY, camera)
                            elseif obj.type == MapConfig.ObjectType.WORMHOLE then
                                -- FIX: pasar el objeto correcto
                                MapRenderer.drawWormhole(obj, worldX, worldY, camera)
                            elseif obj.type == MapConfig.ObjectType.SUBLEVEL_ENTRANCE then
                                MapRenderer.drawSublevelEntrance(obj, worldX, worldY, camera)
                            end
                            rendered = rendered + 1
                        end
                    end
                end
            end
        end
    end
    return rendered
end

-- Dibujar estación (en coordenadas de pantalla con fade)
function MapRenderer.drawStation(station, worldX, worldY, camera)
    if not station then return end  -- Guardia defensiva como en wormhole

    local r, g, b, a = love.graphics.getColor()
    local screenX, screenY = camera:worldToScreen(worldX, worldY)
    local renderSize = station.size * camera.zoom
    if renderSize < 6 then renderSize = 6 end
    local alpha = MapRenderer.calculateEdgeFade(screenX, screenY, station.size, camera)
    
    love.graphics.push()
    love.graphics.origin()
    love.graphics.translate(screenX, screenY)
    
    local rotation = station.rotation or 0
    love.graphics.rotate(rotation)
    
    -- Forzar el estilo anterior (vectorial) y NO usar shader ni imagen base
    local segments = station.size < 20 and 8 or (station.size > 40 and 16 or 12)
    love.graphics.setColor(0.1, 0.1, 0.1, 0.3 * alpha)
    love.graphics.circle("fill", 2, 2, renderSize * 1.1, segments)
    love.graphics.setColor(0.6, 0.6, 0.8, 1 * alpha)
    love.graphics.circle("fill", 0, 0, renderSize, segments)
    if renderSize > 15 then
        love.graphics.setColor(0.3, 0.5, 0.8, 1 * alpha)
        love.graphics.circle("line", 0, 0, renderSize * 0.8, segments)
        love.graphics.circle("line", 0, 0, renderSize * 0.6, segments)
    end
    love.graphics.setColor(0.2, 0.3, 0.7, 0.8 * alpha)
    love.graphics.rectangle("fill", -renderSize * 1.5, -renderSize * 0.2, renderSize * 0.4, renderSize * 0.4)
    love.graphics.rectangle("fill",  renderSize * 1.1, -renderSize * 0.2, renderSize * 0.4, renderSize * 0.4)
    if math.floor(love.timer.getTime()) % 2 == 0 then
        love.graphics.setColor(0, 1, 0, 1 * alpha)
        love.graphics.circle("fill", renderSize * 0.7, 0, 2, 4)
        love.graphics.circle("fill", -renderSize * 0.7, 0, 2, 4)
    end
    
    love.graphics.pop()
    love.graphics.setColor(r, g, b, a)
end

-- Dibujar wormhole (en coordenadas de pantalla con fade)
function MapRenderer.drawWormhole(wormhole, worldX, worldY, camera)
    if not wormhole then return end
    
    local r, g, b, a = love.graphics.getColor()
    local time = love.timer.getTime()
    local timeIndex = math.floor((time * 2 + wormhole.pulsePhase) * 57.29) % 360
    local pulse = 0.8 + 0.2 * MapRenderer.sinTable[timeIndex]
    local sizePx = wormhole.size * pulse * camera.zoom
    if sizePx < 6 then sizePx = 6 end

    local screenX, screenY = camera:worldToScreen(worldX, worldY)
    local alpha = MapRenderer.calculateEdgeFade(screenX, screenY, wormhole.size * pulse, camera)
    local segments = sizePx < 20 and 8 or (sizePx > 40 and 16 or 12)

    love.graphics.push()
    love.graphics.origin()

    -- Intentar usar shader dedicado de wormhole
    local wormholeShader = ShaderManager and ShaderManager.getShader and ShaderManager.getShader("wormhole") or nil
    if (not wormholeShader) and ShaderManager and ShaderManager.init then
        -- Asegurar inicialización (idempotente)
        if not ShaderManager.state or not ShaderManager.state.initialized then
            ShaderManager.init()
        end
        wormholeShader = ShaderManager.getShader and ShaderManager.getShader("wormhole") or nil
        if not wormholeShader then
            print("⚠ Wormhole shader no disponible tras init; usando fallback")
        end
    end

    if wormholeShader then
        ShaderManager.setShader(wormholeShader)

        wormholeShader:send("u_time", time)
        wormholeShader:send("u_intensity", 1.8)

        wormholeShader:send("u_color", {0.2, 0.6, 1.0})
        wormholeShader:send("u_pulsePhase", wormhole.pulsePhase or 0)
        
        -- Parallax
        wormholeShader:send("u_playerPos", {camera.x or 0, camera.y or 0})
        wormholeShader:send("u_wormholePos", {worldX, worldY})
        wormholeShader:send("u_parallaxStrength", 0.15)
        wormholeShader:send("u_cameraZoom", camera and camera.zoom or 1.0)

        local img = ShaderManager.getBaseImage("circle")
        if img then
            love.graphics.setColor(1, 1, 1, 0.95 * alpha)
            local scale = (sizePx * 2) / img:getWidth()
            love.graphics.draw(img, screenX, screenY, 0, scale, scale, img:getWidth()/2, img:getHeight()/2)
        end

        love.graphics.setShader()
    else
        -- Fallback sin shaders (círculos simples)
        love.graphics.setColor(0.1, 0.1, 0.4, 0.8 * alpha)
        love.graphics.circle("fill", screenX, screenY, sizePx * 1.5, segments)

        love.graphics.setColor(0.3, 0.1, 0.8, 0.9 * alpha)
        love.graphics.circle("fill", screenX, screenY, sizePx, segments)

        love.graphics.setColor(0.6, 0.3, 1.0, 0.7 * alpha)
        love.graphics.circle("fill", screenX, screenY, sizePx * 0.6, segments)

        love.graphics.setColor(1, 1, 1, 0.9 * alpha)
        love.graphics.circle("fill", screenX, screenY, sizePx * 0.2, 8)
    end

    love.graphics.pop()
    love.graphics.setColor(r, g, b, a)
end

-- Dibujar entrada de subnivel (placeholder visible)
function MapRenderer.drawSublevelEntrance(entrance, worldX, worldY, camera)
    if not entrance then return end

    local r, g, b, a = love.graphics.getColor()
    local screenX, screenY = camera:worldToScreen(worldX, worldY)
    local baseSize = entrance.size or (18 * MapConfig.chunk.worldScale)
    local renderSize = baseSize * (camera.zoom or 1)
    if renderSize < 6 then renderSize = 6 end
    local alpha = MapRenderer.calculateEdgeFade(screenX, screenY, baseSize, camera)

    -- Feedback visual por proximidad al jugador
    local px, py = 0, 0
    local p = World.get('player')
    if p and p.x and p.y then px, py = p.x, p.y end
    local dx, dy = worldX - px, worldY - py
    local dist = math.sqrt(dx * dx + dy * dy)
    local enterFactor = (HUD and HUD.getEnterRadiusFactor and HUD.getEnterRadiusFactor()) or 1.0
    local allowedRadius = (HUD and HUD.computeEnterRadius and HUD.computeEnterRadius(entrance, enterFactor)) or (48 * (MapConfig.chunk.worldScale or 1))
    local proximity = 0
    if allowedRadius > 0 then proximity = math.max(0, 1 - dist / allowedRadius) end
    local t = love.timer.getTime()

    love.graphics.push()
    love.graphics.origin()
    love.graphics.translate(screenX, screenY)

    local s = renderSize
    local glow = 0.35 + 0.65 * proximity
    local pulse = 0.5 + 0.5 * math.sin(t * 2.0 + (entrance.cx or 0) * 0.3 + (entrance.cy or 0) * 0.3)

    -- Nueva forma: anillos concéntricos de portal con arco animado
    love.graphics.setColor(0.6, 0.8, 1.0, (0.35 + 0.45 * pulse) * alpha)
    love.graphics.circle("line", 0, 0, s, 40)
    love.graphics.setColor(0.8, 0.95, 1.0, (0.5 + 0.4 * glow) * alpha)
    love.graphics.circle("line", 0, 0, s * 0.75, 36)
    love.graphics.setColor(0.9, 1.0, 1.0, (0.4 + 0.5 * glow) * alpha)
    love.graphics.circle("line", 0, 0, s * 0.5, 24)

    -- Relleno suave del portal
    love.graphics.setColor(0.15, 0.25, 0.4, (0.25 + 0.45 * proximity) * alpha)
    love.graphics.circle("fill", 0, 0, s * 0.45, 24)

    -- Arco rotatorio como indicador de actividad
    local arcStart = t * 1.5 % (2 * math.pi)
    local arcEnd = arcStart + math.pi * 0.6
    love.graphics.setColor(0.9, 0.95, 1.0, (0.6 + 0.35 * glow) * alpha)
    love.graphics.arc("line", "open", 0, 0, s * 0.9, arcStart, arcEnd, 48)

    -- Efecto de brillo interno dependiente de proximidad
    love.graphics.setColor(0.7, 0.9, 1.0, (0.2 + 0.6 * proximity) * alpha)
    love.graphics.circle("fill", 0, 0, s * (0.25 + 0.1 * pulse), 24)

    love.graphics.pop()

    -- Etiqueta y prompt de entrada cerca del icono
    local zoom = camera and camera.zoom or 1.0
    if zoom > 0.55 then
        love.graphics.push()
        love.graphics.origin()
        local textAlpha = 0.7 * alpha + 0.3 * proximity
        love.graphics.setColor(1, 1, 1, textAlpha)
        local label = (proximity > 0.65) and "Presiona E para entrar" or "Portal Subnivel"
        love.graphics.print(label, screenX + renderSize + 6, screenY - 12)
        love.graphics.pop()
    end

    love.graphics.setColor(r, g, b, a)
end
-- Función para aplicar efectos de anomalía gravitatoria
function MapRenderer.applyGravityAnomalyEffect(chunk, camera)
    -- Pipeline en blanco: no aplicar efecto ni activar shader
    return false
end

-- NUEVO: Función para aplicar efectos de anomalía gravitacional a múltiples chunks
function MapRenderer.applyGravityAnomalyEffectMultiple(chunkInfo, camera, getChunkFunc)
    local BiomeSystem = require 'src.maps.biome_system'
    local anomalyChunks = {}
    
    -- Encontrar todos los chunks con anomalía gravitacional
    for chunkY = chunkInfo.startY, chunkInfo.endY do
        for chunkX = chunkInfo.startX, chunkInfo.endX do
            local chunk = getChunkFunc(chunkX, chunkY)
            if chunk and chunk.biome and chunk.biome.type == BiomeSystem.BiomeType.GRAVITY_ANOMALY then
                table.insert(anomalyChunks, chunk)
            end
        end
    end
    
    -- Pipeline en blanco: no inicializar ni aplicar shader aunque existan anomalías
    return false
end

-- Dibujar características de biomas
function MapRenderer.drawBiomeFeatures(chunkInfo, camera, getChunkFunc)
    local rendered = 0
    
    for chunkY = chunkInfo.startY, chunkInfo.endY do
        for chunkX = chunkInfo.startX, chunkInfo.endX do
            local chunk = getChunkFunc(chunkX, chunkY)
            if chunk and chunk.specialObjects then
                local chunkBaseX = chunkX * STRIDE * MapConfig.chunk.worldScale
                local chunkBaseY = chunkY * STRIDE * MapConfig.chunk.worldScale
                
                for _, feature in ipairs(chunk.specialObjects) do
                    if feature.type and type(feature.type) == "string" then
                        local worldX = chunkBaseX + feature.x * MapConfig.chunk.worldScale
                        local worldY = chunkBaseY + feature.y * MapConfig.chunk.worldScale
                        
                        if MapRenderer.isObjectVisible(worldX, worldY, feature.size * 2, camera) then
                            MapRenderer.drawBiomeFeature(feature, worldX, worldY, camera)
                            rendered = rendered + 1
                        end
                    end
                end
            end
        end
    end
    
    return rendered
end

-- Dibujar característica de bioma individual
function MapRenderer.drawBiomeFeature(feature, worldX, worldY, camera)
    local r, g, b, a = love.graphics.getColor()
    
    local screenX, screenY = camera:worldToScreen(worldX, worldY)
    local renderSize = feature.size * camera.zoom
    local alpha = MapRenderer.calculateEdgeFade(screenX, screenY, feature.size, camera)
    
    local time = love.timer.getTime()
    local timeIndex2 = math.floor((time * 2 * 57.3) % 360) + 1
    local timeIndex3 = math.floor((time * 3 * 57.3) % 360) + 1
    
    love.graphics.push()
    love.graphics.origin()
    
    if feature.type == "dense_nebula" then
        local shader = ShaderManager and ShaderManager.getShader and ShaderManager.getShader("nebula") or nil
        local img = ShaderManager and ShaderManager.getBaseImage and ShaderManager.getBaseImage("circle") or nil
        if shader and img then
            love.graphics.setShader(shader)
            local iw, ih = img:getWidth(), img:getHeight()
            -- Capa base
            love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * alpha)
            local baseScale = (renderSize * 2) / math.max(1, iw)
            love.graphics.draw(img, screenX, screenY, 0, baseScale, baseScale, iw * 0.5, ih * 0.5)
            -- Halo pulsante
            local pulse = 0.8 + 0.2 * MapRenderer.sinTable[timeIndex2 % 360]
            love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * 0.35 * pulse * alpha)
            local haloScale = (renderSize * 1.3 * 2) / iw
            love.graphics.draw(img, screenX, screenY, 0, haloScale, haloScale, iw * 0.5, ih * 0.5)
            love.graphics.setShader()
        else
            -- Fallback previo
            love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * alpha)
            love.graphics.circle("fill", screenX, screenY, renderSize, 24)
            local pulse = 0.8 + 0.2 * MapRenderer.sinTable[timeIndex2]
            love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * 0.3 * pulse * alpha)
            love.graphics.circle("fill", screenX, screenY, renderSize * 1.3, 16)
        end

    elseif feature.type == "mega_asteroid" then
        AsteroidRenderer.drawMega(MapRenderer.worldSeed, feature, screenX, screenY, worldX, worldY, camera.zoom, alpha)

    elseif feature.type == "gravity_well" then
        -- Mantener primitivas (efecto de anillos)
        if renderSize > 5 then
            for i = 1, 3 do
                local radius = renderSize * i * 0.8
                local alphaAdjusted = (feature.color[4] or 1) / i * alpha
                love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], alphaAdjusted)
                love.graphics.circle("line", screenX, screenY, radius, 16)
            end
        else
            love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * alpha)
            love.graphics.circle("fill", screenX, screenY, renderSize, 12)
        end

    elseif feature.type == "dead_star" then
        -- Mantener implementación previa con primitivas
        love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * alpha)
        love.graphics.circle("fill", screenX, screenY, renderSize, 12)
        local pulse = 0.5 + 0.5 * MapRenderer.sinTable[timeIndex3]
        love.graphics.setColor(1, 0.5, 0, 0.3 * pulse * alpha)
        love.graphics.circle("fill", screenX, screenY, renderSize * 3, 16)

    elseif feature.type == "ancient_station" then
        local StationShaders = require 'src.shaders.station_shaders'
        local shader = StationShaders.getShader()
        local img = ShaderManager and ShaderManager.getBaseImage and ShaderManager.getBaseImage("white") or nil
        if shader and img then
            love.graphics.push()
            love.graphics.translate(screenX, screenY)
            love.graphics.rotate(time * 0.2)
            love.graphics.setShader(shader)
            
            -- Enviar uniforms base para coherencia visual
            StationShaders.sendUniforms({
                time = time,
                lod = 3, -- LOD medio para map_renderer
                rotation = time * 0.2,
                damage = (feature.properties and feature.properties.damage) or 0.3,
                lightDir = {1, 0},
                shapeType = (feature.properties and feature.properties.shapeType) or 1,
                seed = (feature.properties and feature.properties.seed) or 0,
                size = renderSize
            })
            
            love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * alpha)
            local iw, ih = img:getWidth(), img:getHeight()
            local scale = (renderSize * 2) / math.max(1, iw)
            love.graphics.draw(img, 0, 0, 0, scale, scale, iw * 0.5, ih * 0.5)
            love.graphics.setShader()
            love.graphics.pop()

            -- Indicador opcional (intacto)
            if renderSize > 10 and feature.properties and feature.properties.intact and MapRenderer.sinTable[timeIndex3 % 360] > 0 then
                love.graphics.setColor(0, 1, 0, 1 * alpha)
                love.graphics.circle("fill", screenX, screenY, 3)
            end
        else
            -- Fallback previo
            love.graphics.setColor(feature.color[1], feature.color[2], feature.color[3], (feature.color[4] or 1) * alpha)
            love.graphics.push()
            love.graphics.translate(screenX, screenY)
            love.graphics.rotate(time * 0.2)
            love.graphics.rectangle("fill", -renderSize/2, -renderSize/2, renderSize, renderSize)
            if renderSize > 10 then
                love.graphics.setColor(0.5, 1, 0.8, 0.8 * alpha)
                love.graphics.rectangle("line", -renderSize/3, -renderSize/3, renderSize/1.5, renderSize/1.5)
                if feature.properties and feature.properties.intact and MapRenderer.sinTable[timeIndex3 % 360] > 0 then
                    love.graphics.setColor(0, 1, 0, 1 * alpha)
                    love.graphics.circle("fill", 0, 0, 3)
                end
            end
            love.graphics.pop()
        end
    end
    
    love.graphics.pop()
    love.graphics.setColor(r, g, b, a)
end

-- Dibujo de microestrellas (delegado a submódulo)
function MapRenderer.drawMicroStars(camera)
    return BackgroundStarRenderer.drawMicroStars(MapRenderer, camera)
end

-- Dibujo de estrellas intermedias capa 1 (delegado a submódulo)
function MapRenderer.drawSmallStars1(camera)
    return BackgroundStarRenderer.drawSmallStars1(MapRenderer, camera)
end

-- Dibujo de estrellas intermedias capa 2 (delegado a submódulo)
function MapRenderer.drawSmallStars2(camera)
    return BackgroundStarRenderer.drawSmallStars2(MapRenderer, camera)
end

-- Función auxiliar para renderizar una capa de estrellas (delegado a submódulo)
function MapRenderer.drawSmallStarsLayer(ss, camera)
    return BackgroundStarRenderer.drawSmallStarsLayer(MapRenderer, ss, camera)
end

-- Función combinada para dibujar ambas capas intermedias (delegado a submódulo)
function MapRenderer.drawSmallStars(camera)
    return BackgroundStarRenderer.drawSmallStars(MapRenderer, camera)
end

return MapRenderer
