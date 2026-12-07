local Fields=require 'src.gameplay.survivor_fields'
local Stats=require 'src.gameplay.survivor_stats'
local upgrades = {
    {id='tesla', name='Condensador Tesla', detail='Añade un salto al arco y aumenta su daño.', max=3},
    {id='missiles', name='Batería de micromisiles', detail='Instala un segundo auxiliar de misiles guiados.', max=1},
    {id='guns', name='Batería principal', detail='Mejora los emisores del arma manual en un nivel.', max=3},
    {id='magnet', name='Tractor de fragmentos', detail='Amplía en 45 unidades el radio de recogida.', max=5},
    {id='shield', name='Condensador de escudo', detail='Añade 18 de escudo máximo y lo recarga.', max=5},
    {id='cycle', name='Control de tiro', detail='Aumenta un 15 % la cadencia de los auxiliares.', max=5},
}
for _,card in ipairs(Fields.cards) do upgrades[#upgrades+1] = card end
for _,card in ipairs(Stats.cards) do upgrades[#upgrades+1] = card end

local evolution = {rank=3, passiveRank=1, mounts={'arc_tesla_emitter','swarm_micro_missiles'},result='valkyrie_storm_swarm',id='evolve',base='tesla',passive='missiles',recipe='Tesla IV + Micromisiles', name='Enjambre de Tormenta Voltaica', detail='Fusiona el Tesla y los micromisiles en una salva guiada con arcos.'}
local evolutions = {evolution,
    {rank=3,passiveRank=1,id='cage',base='corona',passive='shield',name='Jaula de Faraday',recipe='Corona III + Condensador de escudo',
        detail='Los tres rotores se unen. Los tres lados cortan e infligen el triple de daño de contacto.'},
    {rank=3,passiveRank=1,id='resonance',base='wake',passive='timing',name='Falla resonante',recipe='Costura III + Resonador temporal',
        detail='Toda la estela pulsa a la vez y golpea también a los enemigos de sus flancos.'}
}

local arsenal={upgrades=upgrades, recipes=evolutions}
local weapon={tesla=true,guns=true,missiles=true,corona=true,wake=true}
function arsenal.equipped(id,ranks)
    return weapon[id] and (id=='guns' or id=='tesla' or ranks[id])
end
function arsenal.ready(recipe,ranks)
    return not ranks[recipe.id] and (ranks[recipe.base] or 0)>=recipe.rank
        and (ranks[recipe.passive] or 0)>=recipe.passiveRank
end
function arsenal.weight(card,ranks)
    if arsenal.equipped(card.id,ranks) then return 9 end
    for _,recipe in ipairs(evolutions) do
        if card.id==recipe.passive and ranks[recipe.base] then return 8 end
    end
    if weapon[card.id] then return 5 end
    return ranks[card.id] and 2 or 1
end
function arsenal.draw(deck,ranks,rng)
    local total=0
    for _,card in ipairs(deck) do total=total+arsenal.weight(card,ranks) end
    local roll=rng:random(total)
    for i,card in ipairs(deck) do
        roll=roll-arsenal.weight(card,ranks)
        if roll<=0 then return table.remove(deck,i) end
    end
end
return arsenal
