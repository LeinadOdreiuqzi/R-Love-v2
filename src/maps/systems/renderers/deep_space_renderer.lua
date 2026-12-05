local Biomes = require 'src.maps.biome_system'
local Config = require 'src.maps.config.map_config'
local Parallax = require 'src.maps.star_parallax'
local DeepSpace = {}
local Feature = {galaxy=2, globular=3, shells=4, jet=5, lens=6}
DeepSpace.Feature = Feature
local shader, mesh
local stride = (Config.chunk.size*Config.chunk.tileSize + Config.chunk.spacing)*Config.chunk.worldScale
local nodes, footprints = {}, {{},{},{},{}}
local view, frames, dustDrift = {}, {{},{}}, {{},{}}
local scenes, profiles, weights = {}, {}, {}
local morphologies, encounters, passages, galaxyLayouts = {}, {}, {}, {}
local emptyProfile = {0,0,0,0}
local emptyMorphologies = {emptyProfile,emptyProfile}
local emptyScene = {0,0,0,1}
local settings = Config.deepSpace
local cachedRegions = {}

-- Muestrear un toro produce un campo continuo también en los bordes de la textura.
-- Los tres canales independientes se reutilizan en el disco y en la franja.
local function makeCloudField()
    local side = 128
    local cos, sin = {}, {}
    local stars = {}
    local rng = love.math.newRandomGenerator(638157)
    for i = 1, 520 do
        local cx, cy = rng:random()*side, rng:random()*side
        local radius = 0.55 + 0.58*rng:random()
        local intensity = 0.28 + 0.72*rng:random()^2
        for y = math.floor(cy-radius), math.floor(cy+radius) do
            for x = math.floor(cx-radius), math.floor(cx+radius) do
                local d2 = (x+0.5-cx)^2 + (y+0.5-cy)^2
                local sample = intensity*math.max(0,1-d2/(radius*radius))^2
                local at = (y%side)*side + x%side
                stars[at] = math.max(stars[at] or 0, sample)
            end
        end
    end
    for i = 0, side-1 do
        local angle = 2*math.pi*i/side
        cos[i], sin[i] = 2*math.cos(angle), 2*math.sin(angle)
    end
    local data = love.image.newImageData(side, side)
    data:mapPixel(function(x,y)
        local a,b,c,d = cos[x],sin[x],cos[y],sin[y]
        local noise = love.math.noise
        return noise(a+8,b+7,c+4,d+2), noise(a+15,b+19,c+9,d+5), noise(a+32,b+28,c+16,d+7), stars[y*side+x] or 0
    end)
    local field = love.graphics.newImage(data, {linear = true, mipmaps = true})
    data:release()
    field:setWrap('repeat','repeat')
    field:setFilter('linear','linear')
    field:setMipmapFilter('linear')
    return field
end

function DeepSpace.init()
    if shader ~= nil then return end
    local ok, result = pcall(love.graphics.newShader, require('src.shaders.deep_space_landscape'))
    if not ok then
        shader = false
        print('Deep space landscape shader: ' .. tostring(result))
        return
    end
    shader = result
    shader:send('cloudField', makeCloudField())
    mesh = love.graphics.newMesh({{0,0,0,0},{2,1,1,0},{1,3,1,1},{-1,2,0,1}}, 'fan', 'static')
end

local function smoothstep(a,b,value)
    local t = math.max(0,math.min(1,(value-a)/(b-a)))
    return t*t*(3-2*t)
end

-- cos(i) uniforme distribuye los planos del disco sin favorecer la vista frontal.
local function galaxyMorphology(rng)
    local typeRoll, inclination = rng:random(), rng:random()
    if typeRoll < 0.16 then
        local thickness = 0.46+0.32*rng:random()
        return {3, math.sqrt(thickness^2+(1-thickness^2)*inclination^2), 0, 0}
    end
    local kind = typeRoll < 0.46 and 2 or 1
    if inclination < 0.18 then kind = 0 end
    local winding = (1.45+2.75*rng:random())*(rng:random()<0.5 and -1 or 1)
    local arms = kind==2 and 2 or (rng:random()<0.68 and 2 or rng:random(3,4))
    return {kind, math.sqrt(0.11^2+(1-0.11^2)*inclination^2), winding, arms}
end

local function tidalEncounter(rng, angle)
    local stage = rng:random()
    local bend = (0.55+0.45*stage)*(rng:random()<0.5 and -1 or 1)
    -- Una instantánea por semilla: tras el paso, primer contacto o núcleos en fusión.
    local passage = stage<0.32 and 2 or (stage<0.78 and 1 or 3)
    local separation = passage==3 and (0.81-0.40*(stage-0.78)/0.22) or (2.30-1.28*stage)
    return {math.cos(angle),math.sin(angle),separation,bend}, passage
end

-- Radios y vector entre núcleos en el plano del sistema. El shader y el
-- encuadre usan la misma geometría, también cuando las galaxias se solapan.
local function galaxyLayout(phase, companion, encounter)
    local radius = 54+38*(phase%1)
    if not companion then return {radius,0,0,0} end
    local sizeRoll = (2.19*phase)%1
    if encounter[3]>0 then
        local separation = radius*encounter[3]
        return {radius,radius*(0.48+0.38*sizeRoll),separation*encounter[1],separation*encounter[2]}
    end
    local smallRadius = 23+15*sizeRoll
    local separation = 2.4*(radius+smallRadius)+145+80*((3.71*phase)%1)
    return {radius,smallRadius,separation*math.cos(phase),separation*math.sin(phase)}
end

local function isolatedFeature(rng,shape)
    local odds = settings.isolated
    local roll = rng:random()
    if roll<odds.globular then return Feature.globular end
    if roll<odds.globular+odds.jet then return Feature.jet end
    if roll<odds.globular+odds.jet+odds.lens then return Feature.lens end
    if shape[1]==3 and rng:random()<odds.shellsAmongEllipticals then return Feature.shells end
    return Feature.galaxy
end

-- cx y cy están en chunks. Toda la vista y el pase de lentes consultan el mismo cielo.
function DeepSpace.landscapeAt(cx,cy,layer)
    layer = layer or settings.cruise
    local u,v = Biomes.regionCoordinates(cx,cy)
    local seed = Biomes.numericSeed
    local span = layer.span
    local cruise = layer == settings.cruise
    local offsetU,offsetV,bend = 0,0,0
    if cruise then
        offsetU,offsetV,bend = (seed%997)/997,(math.floor(seed/997)%991)/991,0.28
    end
    u = u/span+offsetU
    -- Las filas escalonadas y ligeramente curvadas evitan pasillos rectos de cielo vacío.
    v = v/span+offsetV+bend*math.sin(1.6*u)
    local j = math.floor(v+0.5)
    local stagger = cruise and (j%2)*0.5 or 0
    local i = math.floor(u-stagger+0.5)
    local lastRegion = cachedRegions[layer]
    if not lastRegion or lastRegion.i ~= i or lastRegion.j ~= j or lastRegion.seed ~= Biomes.numericSeed then
        local rng = love.math.newRandomGenerator(Biomes.hashChunk(i,j))
        local roll = rng:random()
        -- La envolvente ya deja cielo abierto entre motivos. Los claros adicionales
        -- del crucero sólo ocupan posiciones no contiguas.
        local quiet = roll < 0.32
        local bandLimit = 0.76
        if cruise then
            quiet = i%2 == 0 and j%2 == 0 and roll < 0.26
            bandLimit = 0.65
        end
        local family = quiet and 0 or (roll < bandLimit and 1 or 2)
        local phase,offsetX,offsetY = rng:random()*91,rng:random(-235,235),rng:random(-135,135)
        local profiles = {emptyProfile,emptyProfile}
        local companion = family == 2 and rng:random() < settings.companionChance
        local count = companion and 2 or 1
        for member = 1, count do
            profiles[member] = {rng:random(),rng:random(),2*rng:random()-1,rng:random()}
        end
        local centerU = i+stagger+(2*rng:random()-1)*layer.jitter
        local centerV = j+(2*rng:random()-1)*layer.jitter
        local x,y = Biomes.regionPosition((centerU-offsetU)*span,
            (centerV-offsetV-bend*math.sin(1.6*centerU))*span)
        local angle = rng:random()*2*math.pi
        -- Proyección a distancia aparente fija. Las bandas y los discos siguen
        -- detrás de las microestrellas incluso en los encuentros más cercanos.
        local proximity = rng:random()^1.4
        local scale = family == 1 and (0.80+0.54*proximity) or (0.68+0.96*proximity)
        -- Primero se fija la región y su distancia. Los detalles del objeto tienen
        -- su propia secuencia a partir de aquí, incluso para una pareja en colisión.
        local shapes, encounter, passage = emptyMorphologies, emptyProfile, 0
        local feature = family
        if family == 2 then
            shapes = {galaxyMorphology(rng),emptyProfile}
            if companion then
                shapes[2] = galaxyMorphology(rng)
                if rng:random() < settings.interactingPairFraction then
                    encounter,passage = tidalEncounter(rng,phase)
                end
            else
                feature = isolatedFeature(rng,shapes[1])
                if feature==Feature.lens then shapes[1]={3,0.68+0.28*rng:random(),0,0} end
            end
        elseif family==1 and rng:random()<settings.interactingBandFraction then
            local approach = (0.28+0.75*rng:random())*(rng:random()<0.5 and -1 or 1)
            if rng:random()<0.5 then approach=approach+math.pi end
            encounter,passage = tidalEncounter(rng,approach)
            shapes = {emptyProfile,galaxyMorphology(rng)}
            profiles[2] = {rng:random(),rng:random(),2*rng:random()-1,rng:random()}
            -- 4 reserva la segunda franja resuelta para una minoría de estos pares.
            if rng:random()<0.32 then shapes[2] = {4,0.12,0,0} end
            offsetX,offsetY = 0.78*offsetX,0.78*offsetY
        end
        lastRegion = {i=i, j=j, seed=Biomes.numericSeed,
            x=x, y=y, u=centerU, v=centerV,
            family=family, angularScale=scale, material={feature,phase,companion and 1 or 0,1/scale}, profiles=profiles,
            parallax=layer.parallax*(feature==Feature.globular and 2.7 or 1),
            morphologies=shapes, encounter=encounter, passage=passage,
            galaxyLayout=family==2 and galaxyLayout(phase,companion,encounter) or emptyProfile,
            offsetX=offsetX, offsetY=offsetY, cos=math.cos(angle), sin=math.sin(angle)}
        cachedRegions[layer] = lastRegion
    end
    local du,dv = u-lastRegion.u,v-lastRegion.v
    local u2,v2 = du*du,dv*dv
    -- En crucero se prolongan los cruces oblicuos dentro de la misma celda.
    -- En vuelo rápido una huella circular evita destellos de regiones vecinas.
    local radius = cruise and (math.abs(du)*u2+math.abs(dv)*v2)^(1/3) or math.sqrt(u2+v2)
    return lastRegion, 1-smoothstep(layer.fullRadius,layer.fadeRadius,radius)
end

local function placeAxis(sample, size, margin, separation, companionMargin)
    local padding = math.min(margin,size*0.18)
    local reach = size/2-padding
    local room = size-math.abs(separation)
    if companionMargin>0 and room>0 then
        local partnerPadding = math.min(companionMargin,size*0.18)
        local fit = math.min(1,0.9*room/(padding+partnerPadding))
        reach = size/2-padding*fit
        local partnerReach = size/2-partnerPadding*fit
        local low = math.max(-reach,-separation-partnerReach)
        local high = math.min(reach,-separation+partnerReach)
        return low+(sample+1)*0.5*(high-low)
    end
    return sample*reach
end

function DeepSpace.sceneOffset(region,width,height)
    if region.family~=2 then return region.offsetX,region.offsetY end
    local layout, scale = region.galaxyLayout,region.angularScale
    local rim = region.material[1]>Feature.galaxy and 1.15 or 0.55
    local margin = 12+rim*scale*layout[1]
    local companionMargin = layout[2]>0 and 12+0.55*scale*layout[2] or 0
    local dx = scale*(region.cos*layout[3]-region.sin*layout[4])
    local dy = scale*(region.sin*layout[3]+region.cos*layout[4])
    return placeAxis(region.offsetX/235,width,margin,dx,companionMargin),
           placeAxis(region.offsetY/135,height,margin,dy,companionMargin)
end

local function prepareLayer(slot,layer,cx,cy,weight,width,height)
    local frame, drift = frames[slot], dustDrift[slot]
    drift[1],drift[2] = 0,0
    local region, strength
    if weight > 0 then region,strength = DeepSpace.landscapeAt(cx,cy,layer) end
    if region and region.family ~= 0 and strength > 0 then
        frame[1],frame[2] = region.cos,region.sin
        local dx = (cx-region.x)*stride*region.parallax
        local dy = (cy-region.y)*stride*region.parallax
        local offsetX,offsetY = DeepSpace.sceneOffset(region,width,height)
        frame[3] = dx-offsetX/region.angularScale
        frame[4] = dy-offsetY/region.angularScale
        if region.family == 1 then
            -- El polvo delantero corre sobre la luz de fondo sólo unos píxeles.
            local slip = 0.15/(1+math.sqrt(dx*dx+dy*dy)/45)
            drift[1] = (dx*region.cos+dy*region.sin)*slip
            drift[2] = (dy*region.cos-dx*region.sin)*slip
        end
        scenes[slot], weights[slot] = region.material, weight*strength
        profiles[2*slot-1], profiles[2*slot] = unpack(region.profiles)
        morphologies[2*slot-1], morphologies[2*slot] = unpack(region.morphologies)
        encounters[slot], passages[slot] = region.encounter,region.passage
        galaxyLayouts[slot] = region.galaxyLayout
    else
        scenes[slot], weights[slot] = emptyScene, 0
        frame[1],frame[2],frame[3],frame[4] = 1,0,0,0
        profiles[2*slot-1], profiles[2*slot] = emptyProfile,emptyProfile
        morphologies[2*slot-1], morphologies[2*slot] = emptyProfile,emptyProfile
        encounters[slot], passages[slot] = emptyProfile,0
        galaxyLayouts[slot] = emptyProfile
    end
end

function DeepSpace.draw(camera, alpha)
    if not shader or alpha <= 0 then return end
    local g = love.graphics
    local w, h = g.getDimensions()
    -- El pase de una lente puede usar otro canvas, pero observa el mismo cielo.
    local screenW,screenH = camera.screenWidth or w,camera.screenHeight or h
    local target = g.getCanvas()
    if target then w, h = target:getDimensions() end
    local dpi = target and target:getDPIScale() or g.getDPIScale()
    local cx, cy, zoom = camera.x/stride, camera.y/stride, camera.zoom or 1
    local ox, oy = camera.offsetX or w/2, camera.offsetY or h/2
    local size = stride*zoom
    local u, v = Biomes.regionCoordinates(cx+(w/2-ox)/size, cy+(h/2-oy)/size)
    local ru, rv = (2*w+h)/(10*size), (w+2*h)/(10*size)
    view[1], view[2], view[3] = ox*dpi, oy*dpi, 1/(dpi*Parallax.zoom(zoom,0.15))
    local speed = camera.travelSpeed or 0
    local fast = smoothstep(settings.fastFadeStart, settings.fastFadeEnd, speed)
    local warp = smoothstep(settings.warpFadeStart, settings.warpFadeEnd, speed)
    prepareLayer(1,settings.cruise,cx,cy,1-fast,screenW,screenH)
    prepareLayer(2,settings.fast,cx,cy,fast*(1-warp),screenW,screenH)

    g.push('all')
    g.origin()
    g.setShader(shader)
    g.setBlendMode('alpha','alphamultiply')
    g.setColor(1,1,1,alpha)
    shader:send('coreRadius',Config.biomeFootprint.coreRadius)
    shader:send('view',view)
    shader:send('sceneFrame',unpack(frames))
    shader:send('dustDrift',unpack(dustDrift))
    shader:send('scene',unpack(scenes))
    shader:send('profiles',unpack(profiles))
    shader:send('morphologies',unpack(morphologies))
    shader:send('encounters',unpack(encounters))
    shader:send('passages',passages)
    shader:send('galaxyLayouts',unpack(galaxyLayouts))
    shader:send('visibility',weights)
    for j=math.floor(v-rv),math.floor(v+rv) do
        for i=math.floor(u-ru),math.floor(u+ru) do
            Biomes.getRegionCell(i,j,nodes)
            for k,node in ipairs(nodes) do
                local radius, width = Biomes.regionFootprint(node.type)
                local f = footprints[k]
                f[1], f[2] = node.cos, node.sin
                f[3], f[4] = node.type == Biomes.BiomeType.DEEP_SPACE and 0 or radius, width
            end
            local origin = nodes[1]
            shader:send('footprints',unpack(footprints))
            g.draw(mesh,ox-(cx-origin.x)*size,oy-(cy-origin.y)*size,0,size,size)
        end
    end
    g.pop()
end

return DeepSpace
