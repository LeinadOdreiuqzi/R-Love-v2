-- Mercante de la run. Interfaz pública para navegación y presentación:
-- signal(run, ship) -> rumbo (radianes), fase y, al descubrirlo, coordenadas.
-- open(run, ship) -> copia de visita y ofertas al alcance de comercio.
-- buy(run, ship, fase, índice, "credits"|"materials"), sellRecord y learnSchematic
-- devuelven éxito o false y el motivo. Cada operación mueve una unidad.
local Seed = require 'src.utils.seed_system'
local Items = require 'src.item_systems.item_system'

local Merchant = {}
local brakingTime, travelX, travelY = 1.8, 156, 22
local chances = {0, 1, .45, .45, .55, .55, .55, .65, .65, .65, 1}
local equipment = {
    {'kinetic_assault_rifle', 'enhanced_thrusters'},
    {'energy_shotgun', 'rapid_fire_system'},
    {'gauss_railgun', 'reactive_armor_plating'},
    {'gravitic_wave_projector', 'afterburner_injector'},
    {'void_needle_dart', 'cataclysm_core'}
}

local function copy(t)
    if type(t) ~= 'table' then return t end
    local result = {}
    for k, v in pairs(t) do result[k] = copy(v) end
    return result
end

local function stock(phase, rng)
    local offers = {}
    local function add(id, units, credits, materials, schematic)
        offers[#offers + 1] = {item = id, remaining = units, credits = credits,
            materials = materials, schematic = schematic}
    end
    local function price(id)
        return assert(Items:getItem(id), id).value
    end
    local function gear(tier, materials)
        local pool = equipment[tier]
        local id = pool[rng:randomInt(#pool)]
        add(id, 1, price(id), materials)
    end
    add('repair_kit', 3, price('repair_kit'))
    add('salvaged_fuel', 3, price('salvaged_fuel'))
    if phase == 2 then
        add('hull_kit_enhanced', 1, price('hull_kit_enhanced'), {repair_kit = 1, titanium_ingot = 1})
        add('hull_kit_superior', 1, nil, {frontier_seal = 1})
        return offers
    end
    local reserve = rng:random() < .5 and 'enhanced_fuel' or 'hull_kit_enhanced'
    add(reserve, 2, price(reserve))
    if phase < 5 then
        gear(rng:randomInt(2))
    else
        local deluxeChance = phase >= 8 and .75 or .4
        if phase == 11 and rng:random() < .25 then
            gear(5, {confinement_coil = 2})
        else
            gear(rng:random() < deluxeChance and 3 or 2, {servo_actuator = 1, basic_circuit = 2})
        end
        -- El esquema abre un canje especializado en las visitas avanzadas.
        add('hull_kit_enhanced', 1, nil, {advanced_polymer = 1, cable_harness = 2}, 'kit_schematic')
        if phase == 11 then
            gear(4)
        elseif phase >= 8 then
            if rng:random() < .5 then gear(4)
            else add('hull_kit_superior', 1, price('hull_kit_superior')) end
        end
    end
    return offers
end

-- Proyección sobre el borde anterior más cercano; evita recorrer una franja entera.
local function position(x, y, previous, bounds, rng)
    local dx = math.min(math.abs(previous.minX-x), math.abs(previous.maxX-x))
    local dy = math.min(math.abs(previous.minY-y), math.abs(previous.maxY-y))
    local offset = rng:randomInt(500, 1200)
    local lateral = rng:randomInt(-650, 650)
    if dx <= dy then
        x = x < (previous.minX+previous.maxX)/2 and previous.minX-offset or previous.maxX+offset
        y = y + lateral
    else
        y = y < (previous.minY+previous.maxY)/2 and previous.minY-offset or previous.maxY+offset
        x = x + lateral
    end
    return math.min(bounds.maxX-1, math.max(bounds.minX+1, x)),
        math.min(bounds.maxY-1, math.max(bounds.minY+1, y))
end

function Merchant.advance(run, phase, x, y, previous, bounds)
    local state = run.merchant or {phase = 1, misses = 0}
    run.merchant = state
    if phase <= state.phase then return end
    for n = state.phase + 1, phase do
        local rng = Seed.makeRNG(('%s:merchant:%d:arrival'):format(run.seed, n))
        local arrived = rng:random() < chances[n] or state.misses >= 2
        state.phase, state.visit = n, nil
        if arrived then
            state.misses = 0
            if n == phase then
                local mx, my = position(x, y, previous, bounds, rng)
                state.visit = {phase = n, x = mx, y = my, discovered = false, offers = stock(n, rng)}
            end
        else
            state.misses = state.misses + 1
        end
    end
end

-- The saved visit coordinates are the berth. The signal, hull and trade radius
-- follow the same moving point until the ship reaches it.
local function visitPose(visit, time)
    local stoppedFor = visit.stopsAt and (time or 0) - visit.stopsAt
    local braking = stoppedFor and math.max(0, math.min(1, -stoppedFor / brakingTime)) or 0
    local offset = braking * braking
    local turn = 134*offset*(1-braking)
    return visit.x - travelX*offset, visit.y - travelY*offset + turn, braking, stoppedFor
end

local function arrivalInView(visit, camera)
    if not camera then return true end
    local view = camera:getFrustum()
    -- Leave room on the approach side so the last part of the run-in is visible.
    local left = view.rawLeft + math.min(travelX*.45, (view.rawRight-view.rawLeft)*.20)
    local top = view.rawTop + math.min(travelY*.45, (view.rawBottom-view.rawTop)*.20)
    return visit.x >= left and visit.x <= view.rawRight and visit.y >= top and visit.y <= view.rawBottom
end

function Merchant.update(run, ship, camera)
    local visit = run.merchant and run.merchant.visit
    if not visit then return end
    if not visit.discovered then
        if (ship.x-visit.x)^2 + (ship.y-visit.y)^2 > 900^2 then return end
        visit.discovered, visit.awaitingSight = true, true
    end
    if visit.awaitingSight and arrivalInView(visit, camera) then
        visit.awaitingSight = nil
        visit.stopsAt = (run.time or 0) + brakingTime
    end
end

function Merchant.signal(run, ship)
    local v = run.merchant and run.merchant.visit
    if not v then return nil end
    local x, y, braking, stoppedFor = visitPose(v, run.time)
    return {phase = v.phase, bearing = math.atan2(y-ship.y, x-ship.x), discovered = v.discovered,
        x = v.discovered and x or nil, y = v.discovered and y or nil,
        visible = v.discovered and not v.awaitingSight, braking = braking, stoppedFor = stoppedFor}
end

local function contact(run, ship, phase)
    local v = run.merchant and run.merchant.visit
    if not v or (phase and phase ~= v.phase) then return nil, 'El mercante ha partido.' end
    local x, y = visitPose(v, run.time)
    if run.defeat or not ship or ship.isInEVA or not ship.inventory or
        (ship.x-x)^2 + (ship.y-y)^2 > 240^2 then return nil, 'Acércate con la nave.' end
    if not v.discovered then v.discovered, v.awaitingSight = true, true end
    return v
end

function Merchant.open(run, ship)
    local v, reason = contact(run, ship)
    if not v then return nil, reason end
    local view = copy(v)
    view.x, view.y = visitPose(v, run.time)
    view.credits = run.resources.credits
    view.recordPrice = Items:getItem('survey_record').value
    view.learned = copy(run.schematics)
    return view
end

function Merchant.buy(run, ship, phase, index, payment)
    local v, reason = contact(run, ship, phase)
    if not v then return false, reason end
    local offer = v.offers[index]
    if not phase or not offer or offer.remaining < 1 then return false, 'Oferta agotada o caducada.' end
    if offer.schematic and not run.schematics[offer.schematic] then return false, 'Falta el esquema.' end
    local cost, materials = 0, {}
    if payment == 'credits' and offer.credits then
        cost = offer.credits
        if run.resources.credits < cost then return false, 'Créditos insuficientes.' end
    elseif payment == 'materials' and offer.materials then
        materials = offer.materials
    else return false, 'Forma de pago no disponible.' end
    local ok, failure = ship.inventory:exchangeCargo(materials, Items:getItem(offer.item))
    if not ok then return false, failure end
    run:spendCredits(cost)
    offer.remaining = offer.remaining - 1
    return true
end

function Merchant.salePrice(data)
    local item = Items:getItem(data.id) or data
    if item.pricePending or type(item.value) ~= 'number' or item.value <= 0 then
        return nil, 'Sin precio de venta'
    end
    return item.value
end

-- expected es la pila sobre la que empezó la pulsación, no solo su ID.
function Merchant.sellCargo(run, ship, phase, anchor, expected)
    local v, reason = contact(run, ship, phase)
    if not v or phase ~= v.phase then return false, reason or 'Visita caducada.' end
    local inv = ship.inventory
    local entry = inv:getCompartment('ship').items[anchor]
    if not entry or entry ~= expected then return false, 'La carga ha cambiado.' end
    local price, why = Merchant.salePrice(entry.data)
    if not price then return false, why end
    local quantity = entry.quantity or entry.data.quantity or 1
    if quantity > 1 then
        entry.quantity, entry.data.quantity = quantity-1, quantity-1
    elseif not inv:removeItemFromCompartment('ship', anchor) then
        return false, 'La carga ha cambiado.'
    end
    run:addCredits(price)
    return true, price
end

function Merchant.sellRecord(run, ship, phase)
    if ship and ship.inventory then
        for slot, entry in pairs(ship.inventory:getCompartment('ship').items) do
            if entry.data.id == 'survey_record' then
                return Merchant.sellCargo(run, ship, phase, slot, entry)
            end
        end
    end
    return false, 'Falta el registro cartográfico.'
end

function Merchant.learnSchematic(run, ship, phase)
    local v, reason = contact(run, ship, phase)
    if not v or phase ~= v.phase then return false, reason or 'Visita caducada.' end
    if run.schematics.kit_schematic then return false, 'Esquema ya registrado.' end
    local ok, failure = ship.inventory:exchangeCargo({kit_schematic = 1})
    if not ok then return false, failure end
    run.schematics.kit_schematic = true
    return true
end

Merchant.copyState = copy
return Merchant
