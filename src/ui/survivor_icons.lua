local glyph = require 'src.ui.inventory.item_glyph'
local Theme = require 'src.ui.combat_theme'
local Icons = {}
local equipment = {
    guns={damageType='kinetic'}, tesla={damageType='energy'}, missiles={damageType='explosive'},
    evolve={damageType='plasma'}, bounty={category='currency'}, repair={id='repair_kit'}
}

-- Circuit symbols on a 16-unit instrument grid, shared by cards, slots and pickups.
local paths = {
    corona={{2,7,5,3,11,3,14,7,11,12,5,12,2,7},{6,8,8,5,10,8,8,10,6,8}},
    cage={{8,2,14,13,2,13,8,2},{5,9,11,9,8,13,5,9}},
    wake={{1,13,6,8,9,9,15,3},{1,9,5,5,9,6,13,2}},
    resonance={{1,12,5,7,10,8,15,2},{2,15,6,11,11,12,15,8},{2,5,5,2}},
    tesla={{10,1,4,9,8,9,6,15,13,6,9,6,10,1}},
    missiles={{3,11,6,5,8,3,9,6,6,12,3,11},{8,13,11,7,13,5,14,8,11,14,8,13}},
    evolve={{2,7,6,3,10,3,14,7},{14,9,10,13,6,13,2,9},{9,3,6,8,9,8,7,13}},
    magnet={{3,3,3,9,5,12,8,13,11,12,13,9,13,3},{3,5,5,5},{11,5,13,5}},
    shield={{2,3,8,2,14,3,12,10,8,14,4,10,2,3}},
    cycle={{3,6,5,3,10,3,13,6,10,6},{13,10,11,13,6,13,3,10,6,10}},
    plating={{2,5,8,2,14,5,8,8,2,5},{2,8,8,11,14,8},{2,11,8,14,14,11}},
    nanites={{2,6,6,6,6,2,10,2,10,6,14,6,14,10,10,10,10,14,6,14,6,10,2,10,2,6}},
    jets={{2,10,8,3,14,10},{3,14,8,8,13,14}},
    amplifier={{1,9,4,9,6,3,9,13,11,7,15,7}},
    timing={{3,2,13,2,4,14,12,14,3,2}},
    splitter={{2,8,7,8,12,3,14,3},{7,8,14,8},{7,8,12,13,14,13}},
    telemetry={{3,13,3,10},{7,13,7,7},{11,13,11,4},{2,6,11,1}},
    broker={{2,5,8,2,14,5,14,11,8,14,2,11,2,5},{9,5,6,7,10,9,7,11}},
    beacon={{1,4,4,8,1,12},{15,4,12,8,15,12},{6,13,8,5,10,13}},
    emitter={{2,13,6,8,3,7,8,3},{8,13,13,8,10,7,14,3}},
    lifeline={{2,6,4,3,7,3,8,5,10,3,13,3,15,6,8,14,2,6}},
    navigation={{2,12,6,3,14,7,2,12},{6,3,8,8}},
    stasis={{8,1,8,15},{2,4,14,12},{2,12,14,4},{5,2,8,5,11,2}},
    pulse={{2,8,6,8,8,2,10,13,12,8,15,8}}
}

function Icons.draw(id,x,y,size,color,data)
    local g=love.graphics
    g.setColor(color)
    local lines=paths[id]
    if not lines then glyph(data or equipment[id] or {category='passive'},x,y,size); return end
    g.push('all')
    g.translate(x,y)
    g.scale(size/16)
    g.setLineWidth(1.45)
    g.setLineJoin('bevel')
    for _,points in ipairs(lines) do g.line(points) end
    g.pop()
end

function Icons.category(id)
    if id=='evolve' or id=='cage' or id=='resonance' then return 'Evolución',Theme.colors.evolved end
    if id=='wake' or id=='corona' then return 'Arma de campo',Theme.colors.active end
    if id=='guns' then return 'Arma principal',Theme.colors.active end
    if id=='tesla' or id=='missiles' then return 'Arma auxiliar',Theme.colors.active end
    if id=='bounty' then return 'Recompensa',Theme.colors.recipe end
    return 'Pasiva',{.55,.86,.65}
end
return Icons
