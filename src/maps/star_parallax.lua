local Parallax = {}

-- Respuesta de cámara y zoom de los seis planos, de lejanos a cercanos.
Parallax.planes = {0.20, 0.26, 0.36, 0.49, 0.61, 0.70}
Parallax.referenceZoom = 0.7
Parallax.distanceStep = 16

function Parallax.zoom(zoom, response)
    return (zoom / Parallax.referenceZoom) ^ response
end

function Parallax.planeZoom(zoom, factor)
    return Parallax.referenceZoom * Parallax.zoom(zoom, 0.28 + 0.70 * factor)
end

-- Una exposición que recorre muchas pantallas por segundo pierde continuidad.
-- Mezclar con un catálogo más lejano permite seguir puntos en hiperviaje.
-- Ambos se anclan a la posición absoluta, incluso al invertir el rumbo.
local function targetLevel(camera, width)
    -- Un único cambio para todo el cielo conserva el orden de profundidad.
    local near = Parallax.planes[#Parallax.planes]
    local rate = (camera.travelSpeed or 0) * near * Parallax.planeZoom(camera.zoom or 1, near) / math.max(960, width)
    local level = 0
    local start, finish = 11, 24 -- Por encima del crucero incluso en el interceptor.
    while rate >= finish do
        level = level + 1
        rate = rate / Parallax.distanceStep
        start, finish = 3, 8
    end
    local t = math.max(0, (rate - start) / (finish - start))
    return level + t * t * (3 - 2 * t)
end

function Parallax.updateTravel(camera, dt)
    local target = targetLevel(camera, camera.screenWidth)
    local current = camera.starTravelLevel or 0
    local step = math.min(4 * dt, math.abs(target - current) * (1 - math.exp(-12 * dt)))
    if math.abs(target - current) < 0.001 then
        camera.starTravelLevel = target
    else
        camera.starTravelLevel = current + (current < target and step or -step)
    end
end

function Parallax.travel(camera, width)
    local level = camera.starTravelLevel or targetLevel(camera, width)
    local tier = math.floor(level)
    return Parallax.distanceStep ^ tier, level - tier
end

function Parallax.localFactor(star)
    return star.groupParallax or Parallax.planes[star.type or 1] or 0.36
end

return Parallax
