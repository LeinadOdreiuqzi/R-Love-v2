local config = require 'src.maps.config.map_config'
local settings = config.stars.twinkle
local tau = 2 * math.pi
local TwinkleManager = {time = 0}
local lastTime = 0

TwinkleManager.stats = {updates = 0, phaseBins = settings.phaseBins, pulseBins = settings.pulseBins}

function TwinkleManager.reset()
    TwinkleManager.time = 0
    lastTime = 0
    TwinkleManager.stats.updates = 0
end

-- Sólo la actualización de la simulación avanza la fase. Todas las pasadas de dibujo la leen.
function TwinkleManager.advance(dt, zoom)
    if dt <= 0 then return end
    lastTime = lastTime + dt
    if config.stars.twinkleEnabled == false then return end
    local rate = math.sqrt(1.2 / math.max(zoom or 1, 1.2))
    TwinkleManager.time = TwinkleManager.time + dt * math.max(0.2, rate)
    TwinkleManager.stats.updates = TwinkleManager.stats.updates + 1
end

-- Entrada compatible para quien proporciona un reloj absoluto.
function TwinkleManager.update(time, zoom)
    if time < lastTime then TwinkleManager.reset() end
    TwinkleManager.advance(time - lastTime, zoom)
end

local function variablePulse(t)
    t = t % 1
    t = t < 0.23 and t / 0.23 or (1 - t) / 0.77
    return t * t * (3 - 2 * t)
end

function TwinkleManager.sample(star, enabled)
    if enabled == false or (enabled == nil and config.stars.twinkleEnabled == false) then
        return 1, 1
    end
    local kind = star.type or 1
    local speed = star.twinkleSpeed or settings.typeTwinkleSpeed[kind] or 1
    local time = TwinkleManager.time
    local phase = time * speed + (star.twinkle or 0)
    local brightness = star.brightness or 1
    if kind == 4 and brightness >= 1.30 then
        -- Ascenso rápido y caída larga. El halo responde después que el núcleo.
        local cycle = (phase * 0.64 + (star.pulsePhase or 0)) / tau
        return 0.79 + 0.31 * variablePulse(cycle), 0.77 + 0.53 * variablePulse(cycle - 0.11)
    end
    local core = 0.98 + 0.02 * math.sin(phase)
    if kind < 3 then return core, 1 end
    local strength = math.min(1, math.max(0, (brightness - 0.8) / 0.75))
    return core, 1 + (0.055 + 0.20 * strength) * math.sin(phase * 0.74 + (star.pulsePhase or 0))
end

function TwinkleManager.phaseBin(offset)
    return math.floor(((offset or 0) % tau) * settings.phaseBins / tau)
end

function TwinkleManager.getTwinkle(kind, bin)
    if config.stars.twinkleEnabled == false then return 1 end
    local phase = (bin or 0) * tau / settings.phaseBins
    return 0.95 + 0.05 * math.sin(TwinkleManager.time * (settings.typeTwinkleSpeed[kind] or 1) + phase)
end

function TwinkleManager.getPulse(kind, bin)
    if config.stars.twinkleEnabled == false or kind ~= 4 then return 1 end
    local phase = (bin or 0) * tau / settings.pulseBins
    return 0.97 + 0.03 * math.sin(TwinkleManager.time * (settings.typePulseSpeed[kind] or 5) + phase)
end

return TwinkleManager
