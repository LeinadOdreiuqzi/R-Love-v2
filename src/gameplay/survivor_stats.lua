-- Values are run-local. Multipliers start at one, percentages and charges at zero.
local Stats = {}
local function stat(id,name,base,unit,detail)
    return {id=id,name=name,base=base,unit=unit,detail=detail}
end
Stats.definitions = {
    stat('hull','Casco máximo',0,'','Integridad máxima de la nave.'),
    stat('shield','Escudo máximo',0,'','Protección regenerativa antes del casco.'),
    stat('recovery','Reparación',0,'/s','Casco recuperado por segundo.'),
    stat('armor','Blindaje',0,'','Daño absorbido por impacto.'),
    stat('move','Propulsión',1,'%','Velocidad y aceleración de vuelo.'),
    stat('might','Potencia',1,'%','Daño de proyectiles y del campo de combate.'),
    stat('area','Área',1,'%','Radio de impactos, explosiones y campo.'),
    stat('speed','Velocidad de proyectil',1,'%','Velocidad de salida de los disparos.'),
    stat('duration','Duración',1,'%','Vida de proyectiles y duración del campo.'),
    stat('amount','Proyectiles extra',0,'','Disparos adicionales por emisor y salva.'),
    stat('cooldown','Enfriamiento',1,'%','Intervalo entre disparos y entre usos de Q y R.'),
    stat('magnet','Tractor',105,' u','Radio de atracción de fragmentos.'),
    stat('luck','Suerte',1,'%','Aumenta las balizas en vuelo, los pulsos de choque, los créditos y la opción de una cuarta mejora.'),
    stat('growth','Aprendizaje',1,'%','Experiencia recibida por fragmento.'),
    stat('greed','Ganancia',1,'%','Créditos recuperados del botín.'),
    stat('curse','Maldición',1,'%','Aumenta la vida y velocidad enemigas, la cantidad y la frecuencia de llegadas.'),
    stat('revival','Reanimaciones',0,'','Recupera el 50 % del casco tras un golpe mortal.'),
    stat('reroll','Renovaciones',1,'','Cargas para renovar la oferta del nivel.'),
    stat('skip','Saltos',1,'','Omite una mejora y recupera parte de su experiencia.'),
    stat('banish','Exclusiones',1,'','Retira una mejora de las ofertas de esta partida.'),
    stat('charm','Señal de atracción',0,'','Enemigos adicionales que acuden por oleada.'),
    stat('defang','Desarme',0,'%','Probabilidad de que una nave común llegue sin capacidad de dañar.'),
    stat('preserve','Conservación',0,'%','Probabilidad de conservar una carga de selección al usarla.'),
    stat('fever','Fiebre de créditos',1,'%','Duración de la ganancia doble que activa el botín de un élite.'),
    stat('thorns','Represalia',0,'','Daño devuelto al agresor tras un impacto.'),
    stat('immunity','Inmunidad',.24,' s','Tiempo de protección después de recibir daño.'),
    stat('seal','Sellos libres',1,'','Mejoras que puedes sellar antes del despegue.')
}
Stats.cards = {
    {id='plating',name='Placas reactivas',detail='+20 de casco máximo y +2 de blindaje.',max=4,bonus={hull=20,armor=2}},
    {id='nanites',name='Nanorreparadores',detail='+0,6 de casco por segundo y +0,1 s de inmunidad.',max=4,bonus={recovery=.6,immunity=.1}},
    {id='jets',name='Inyectores de maniobra',detail='+8 % de propulsión y +12 % de velocidad de proyectil.',max=4,bonus={move=.08,speed=.12}},
    {id='amplifier',name='Amplificador de plasma',detail='+12 % de potencia y +10 % de radio de impacto.',max=5,bonus={might=.12,area=.1}},
    {id='timing',name='Resonador temporal',detail='+15 % de duración y −7 % de intervalo de disparo y habilidades.',max=4,bonus={duration=.15,cooldown=-.07}},
    {id='splitter',name='Divisor de salva',detail='+1 proyectil por emisor.',max=2,bonus={amount=1}},
    {id='telemetry',name='Telemetría predictiva',detail='+15 % de experiencia y +20 % de suerte.',max=4,bonus={growth=.15,luck=.2}},
    {id='broker',name='Tasador de pecios',detail='+25 % de créditos y +25 % de duración de la fiebre.',max=4,bonus={greed=.25,fever=.25}},
    {id='beacon',name='Baliza maldita',detail='+10 % de maldición y +1 enemigo por oleada.',max=3,bonus={curse=.1,charm=1}},
    {id='emitter',name='Contramedidas',detail='+5 % de desarme y +6 de represalia.',max=3,bonus={defang=.05,thorns=6}},
    {id='lifeline',name='Cápsula de emergencia',detail='+1 reanimación.',max=2,bonus={revival=1}},
    {id='navigation',name='Computadora de ruta',detail='+1 renovación, salto y exclusión. +10 % de conservación.',max=4,bonus={reroll=1,skip=1,banish=1,preserve=.1}}
}
function Stats.new()
    local values={}
    for _,def in ipairs(Stats.definitions) do values[def.id]=def.base end
    return values
end
function Stats.apply(player,bonus)
    for id,value in pairs(bonus) do
        if id=='hull' then
            local hp=player.stats.health
            hp.maxHealth=hp.maxHealth+value
            player.stats:heal(value)
        else
            player.survivorStats[id]=player.survivorStats[id]+value
        end
    end
end
function Stats.display(d,def)
    local value=d.stats[def.id]
    if def.id=='hull' then value=d.player.stats.health.maxHealth
    elseif def.id=='shield' then value=d.player.stats.shield.maxShield end
    if def.unit=='%' then return ('%d%%'):format(math.floor(value*100+.5)) end
    return ('%.2f'):format(value):gsub('0+$',''):gsub('%.$','')..def.unit
end
return Stats
