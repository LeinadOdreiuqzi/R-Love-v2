local Config = require 'src.maps.config.map_config'
local Seeds = require 'src.utils.seed_system'
local Catalogue = {}

local modulus = 2147483647
function Catalogue.rank(chunkRank, index)
    return (chunkRank + index * 2654435761) % modulus
end

function Catalogue.prominent(star)
    return star.groupMember ~= nil or ((star.size or 1) >= 4 and (star.brightness or 1) >= 1.32)
end

-- Se conserva el cupo original. Las destacadas recuperadas sustituyen estrellas
-- comunes repartidas por todo el catálogo, que viene ordenado por sectores.
local masks = setmetatable({}, {__mode = 'k'})
function Catalogue.selection(stars, chunkRank, fraction)
    if fraction >= 1 then return nil end
    local mask = masks[stars]
    if mask and mask.chunkRank == chunkRank and mask.fraction == fraction and mask.count == #stars then return mask end
    mask = {chunkRank = chunkRank, fraction = fraction, count = #stars}
    local threshold = fraction * modulus
    local quota, featured, ordinary = 0, 0, 0
    for i, star in ipairs(stars) do
        local original = Catalogue.rank(chunkRank, i) < threshold
        if original then quota = quota + 1 end
        if Catalogue.prominent(star) then
            featured = featured + 1
            mask[i] = 2
        elseif original then
            ordinary = ordinary + 1
            mask[i] = 1
        end
    end
    local take = math.min(quota, featured)
    local featureRemainder, ordinaryRemainder = 0, 0
    for i = 1, #stars do
        if mask[i] == 2 then
            featureRemainder = featureRemainder + take
            mask[i] = featureRemainder >= featured
            if mask[i] then featureRemainder = featureRemainder - featured end
        elseif mask[i] == 1 then
            ordinaryRemainder = ordinaryRemainder + quota - take
            mask[i] = ordinaryRemainder >= ordinary
            if mask[i] then ordinaryRemainder = ordinaryRemainder - ordinary end
        end
    end
    masks[stars] = mask
    return mask
end

-- Cerca del borde iluminable del gas, asignar a una sola nube una fuente en
-- sus coordenadas locales. El parche iluminado seguirá al polvo al mover la cámara.
local function lightDust(star, clouds)
    local best, bestU, bestV, bestDistance = nil, nil, nil, 0.27
    for _, cloud in ipairs(clouds) do
        local angle, aspect = cloud.rotation or 0, cloud.aspectRatio or 1
        local scale = Config.chunk.worldScale * (cloud.parallax or 0.85) / cloud.size
        local x, y = (star.x - cloud.x) * scale, (star.y - cloud.y) * scale
        local c, s = math.cos(angle), math.sin(angle)
        local u, v = (c*x + s*y) / aspect, (c*y - s*x) * aspect
        local distance = math.abs(math.sqrt(u*u + v*v) - 0.61)
        if distance < bestDistance then
            best, bestU, bestV, bestDistance = cloud, u, v, distance
        end
    end
    if best then
        best.stellarLight = {u = bestU, v = bestV, color = star.color}
        return best.parallax or 0.85
    end
end

-- Una región comparte objetivos y paleta entre sus cuatro chunks. Cada objetivo
-- escoge una estrella ya existente en el chunk que lo contiene.
function Catalogue.compose(stars, clouds, x, y, seed)
    stars.groupMembers = {}
    if #stars == 0 then return end
    local regionX, regionY = math.floor(x / 2), math.floor(y / 2)
    local key = string.format("group:%d:%d:%d", seed, regionX, regionY)
    local rng = love.math.newRandomGenerator(Seeds.toNumber(key))
    if rng:random() >= Config.stars.groupChance then return end
    local cx, cy = 0.24 + 1.52*rng:random(), 0.24 + 1.52*rng:random()
    local localX, localY = x - 2*regionX, y - 2*regionY
    local width = Config.chunk.size * Config.chunk.tileSize
    local stride = width + (Config.chunk.spacing or 0)
    local spread = 0.052 + 0.085*rng:random()
    local angle, depth = rng:random()*2*math.pi, 0.24 + 0.40*rng:random()
    local colors = Config.colors.stars
    local primaryColor = rng:random(1, #colors)
    local secondColor = (primaryColor - 1 + rng:random(1, #colors-1)) % #colors + 1
    local count = rng:random(2, 4)
    for member = 1, count do
        angle = angle + 1.20 + 2.20*rng:random()
        local r = member == 1 and 0 or spread*(0.60 + 0.40*rng:random())
        local tx, ty = cx + r*math.cos(angle), cy + r*math.sin(angle)
        -- Consumir las mismas muestras en ambos lados de una frontera.
        local weight, tintRoll = rng:random(), rng:random()
        if math.floor(tx) == localX and math.floor(ty) == localY then
            local px, py = (tx-localX)*stride, (ty-localY)*stride
            local best, bestDistance = nil, (width * (member == 1 and 0.085 or 0.049))^2
            for _, star in ipairs(stars) do
                local dx, dy = star.x - px, star.y - py
                local distance = dx*dx + dy*dy
                if not star.groupMember and distance < bestDistance then best, bestDistance = star, distance end
            end
            if best then
                best.groupMember, best.depth = member, depth
                best.groupX, best.groupY = 2*regionX + math.floor(cx), 2*regionY + math.floor(cy)
                best.groupParallax = 0.55 + 0.18*(1-depth)
                table.insert(stars.groupMembers, best)
                best.color = colors[(member == 1 or tintRoll < 0.4) and primaryColor or secondColor]
                best.size = member == 1 and (5.6 + 1.4*weight) or (3.0 + 1.4*weight)
                best.brightness = member == 1 and (1.58 + 0.28*weight) or (1.08 + 0.30*weight)
                if member == 1 then
                    best.type = weight < 0.32 and 4 or 5
                    if clouds then stars.lightParallax = lightDust(best, clouds) end
                end
            end
        end
    end
end

return Catalogue
