local Theme = require 'src.ui.combat_theme'
local Icons = require 'src.ui.survivor_icons'
local Skin = require 'src.ui.menu_theme'
local View = {}

local function drawMuzzle(s)
    if (s.muzzleTime or 0)<=0 then return end
    local g=love.graphics
    local angle=s.muzzleHeading
    local x,y=s.x+math.cos(angle)*(s.size+4),s.y+math.sin(angle)*(s.size+4)
    g.setColor(1,.79,.38,s.muzzleTime/.13)
    g.circle('fill',x,y,3+6*s.muzzleTime/.13,4)
end

function View.drawWorld(d,camera)
    local g = love.graphics
    g.push('all')
    local f = camera:getFrustum(160)
    local function visible(x,y)
        return x>=f.left and x<=f.right and y>=f.top and y<=f.bottom
    end
    d.fields:draw(d)
    local amber=Theme.colors.recipe
    for _,b in ipairs(d.supplies.beacons) do
        if visible(b.x,b.y) then
            local x,y=b.x,b.y
            g.setColor(.11,.14,.18)
            g.polygon('fill',x-16,y-7,x-8,y-15,x+8,y-15,x+16,y-7,x+16,y+7,x+8,y+15,x-8,y+15,x-16,y+7)
            g.setColor(amber)
            g.setLineWidth(2)
            g.polygon('line',x-16,y-7,x-8,y-15,x+8,y-15,x+16,y-7,x+16,y+7,x+8,y+15,x-8,y+15,x-16,y+7)
            g.rectangle('fill',x-6,y-2,12,4)
            g.rectangle('fill',x-2,y-6,4,12)
            g.setColor(1,.73,.26,.28)
            g.circle('line',x,y,20+2*math.sin(d.run.time*3))
            if b.hp<18 then
                g.setColor(amber)
                g.rectangle('fill',x-12,y+20,24*b.hp/18,2)
            end
        end
    end
    for _,drop in ipairs(d.supplies.pickups) do
        if visible(drop.x,drop.y) then
            local x,y=drop.x,drop.y+2*math.sin(d.run.time*3)
            local color=d.supplies.types[drop.kind].color
            g.setColor(.025,.06,.085,.96)
            g.circle('fill',x,y,14)
            g.setColor(color)
            g.circle('line',x,y,14)
            Icons.draw(drop.kind,x-10,y-10,20,color)
        end
    end
    for _,core in ipairs(d.cores) do
        if visible(core.x,core.y) then
            g.setColor(.12,.07,.18)
            g.circle('fill',core.x,core.y,15,6)
            g.setColor(1,.76,.28)
            g.circle('line',core.x,core.y,15,6)
            g.circle('fill',core.x,core.y,6,4)
            g.printf('Núcleo',core.x-35,core.y+17,70,'center')
        end
    end
    for _,gem in ipairs(d.gems) do
        if visible(gem.x,gem.y) then
            local x,y = gem.x,gem.y
            local r = gem.value>=15 and 10 or 6
            g.setColor(.06,.23,.25)
            g.polygon('fill',x,y-r-2,x+r+2,y,x,y+r+2,x-r-2,y)
            if gem.fever then g.setColor(1,.77,.24) else g.setColor(.33,1,.82) end
            g.polygon('fill',x,y-r,x+r,y,x,y+r,x-r,y)
        end
    end
    for _,s in ipairs(d.enemies) do
        if visible(s.x,s.y) then
            if s.parent then
                g.setLineWidth(5)
                g.setColor(.46,.36,.29)
                g.line(s.parent.x,s.parent.y,s.x,s.y)
            end
            s:draw()
            if s.parent then
                local hp=s.stats.health
                g.setColor(1,.65,.22)
                g.circle('line',s.x,s.y,s.size+3,6)
                g.rectangle('fill',s.x-13,s.y+s.size+5,26*math.max(0,hp.currentHealth)/hp.maxHealth,2)
            end
            drawMuzzle(s)
            if s.hordeKind=='wing' then
                local nx,ny=math.cos(s.passAngle),math.sin(s.passAngle)
                g.setLineWidth(2)
                g.setColor(.97,.76,.40,.82)
                for _,offset in ipairs({-6,6}) do
                    local x,y=s.x-ny*offset,s.y+nx*offset
                    g.line(x-nx*14,y-ny*14,x-nx*32,y-ny*32)
                end
            end
            if d.supplies.frozen>0 and s.hordeKind~='boss' and s.hordeKind~='elite' then
                g.setColor(.66,.65,1,.65)
                g.circle('line',s.x,s.y,s.size+4,6)
            end
        end
        local strike = s.strike
        if strike then
            g.setColor(1,.24,.18,.18)
            g.circle('fill',strike.x,strike.y,strike.radius)
            g.setColor(1,.48,.32)
            g.setLineWidth(2)
            g.circle('line',strike.x,strike.y,strike.radius)
            g.circle('line',strike.x,strike.y,strike.radius*math.max(.01,strike.remaining/1.4))
        end
    end
    for _,b in ipairs(d.hostileBolts) do
        if visible(b.x,b.y) then
            g.setLineWidth(5)
            g.setColor(1,.32,.12)
            g.line(b.x-13*b.nx,b.y-13*b.ny,b.x,b.y)
            g.setColor(1,.94,.68)
            g.circle('fill',b.x,b.y,4,4)
        end
    end
    g.pop()
end

local function drawSupplyLabel(d)
    local camera=require('src.core.world').getCamera()
    local mx,my=love.mouse.getPosition()
    local p=d.player:getActiveEntity()
    local nearest,best=nil,math.huge
    local function inspect(obj)
        local x,y=camera:worldToScreen(obj.x,obj.y)
        local cursor=(x-mx)^2+(y-my)^2
        local distance=(p.x-obj.x)^2+(p.y-obj.y)^2
        local score=cursor<22^2 and cursor or distance<85^2 and distance+22^2
        if score and score<best then nearest,best=obj,score end
    end
    for _,b in ipairs(d.supplies.beacons) do inspect(b) end
    for _,item in ipairs(d.supplies.pickups) do inspect(item) end
    if not nearest then return end
    local g=love.graphics
    local info=d.supplies.types[nearest.kind]
    local label=info and (info.name..'  ·  '..info.detail) or 'Baliza de suministros'
    local width=Theme.font:getWidth(label)+16
    local x,y=camera:worldToScreen(nearest.x,nearest.y)
    x=math.max(4,math.min(g.getWidth()-width-4,x-width/2))
    y=math.max(4,math.min(g.getHeight()-28,y-20*camera.zoom-26))
    Theme.panel(x,y,width,23,info and info.color or Theme.colors.recipe)
    g.setFont(Theme.font)
    g.setColor(Theme.colors.text)
    g.printf(label,x,y+4,width,'center')
end

function View.draw(d)
    local g = love.graphics
    Theme.init()
    g.push('all')
    drawSupplyLabel(d)
    local sw,sh=g.getDimensions()
    local seconds=math.max(0,math.ceil(d.duration-d.run.time))
    View.clockFont=View.clockFont or g.newFont(22)
    local clock=('%02d:%02d'):format(math.floor(seconds/60),seconds%60)
    g.setFont(View.clockFont)
    Theme.panel((sw-88)/2,10,88,34,Theme.colors.active)
    g.setColor(Theme.colors.text)
    g.printf(clock,0,14,sw,'center')

    -- Keep the build above the native hull instruments; the centre stays clear.
    local w=math.min(248,sw-24)
    local x,y=16,sh-(sw<640 and 205 or 146)
    Theme.panel(x,y,w,77,Theme.colors.active)
    g.setFont(Theme.title)
    g.setColor(Theme.colors.text)
    g.print('Nivel '..d.level,x+10,y+5)
    g.setFont(Theme.small)
    g.setColor(Theme.colors.muted)
    g.printf('Equipo   [Tab]',x,y+8,w-10,'right')
    g.setColor(.12,.24,.29)
    g.rectangle('fill',x+10,y+24,w-20,3)
    g.setColor(.33,1,.82)
    g.rectangle('fill',x+10,y+24,(w-20)*math.min(1,d.xp/d.threshold),3)
    g.setFont(Theme.font)
    local cursor=x+9
    local limit=math.max(1,math.floor((w-18)/31))
    local count=0
    local function slot(id,data)
        count=count+1
        if count>=limit then return end
        local _,color=Icons.category(id)
        Skin.itemSurface(cursor,y+36,26,26,color)
        Icons.draw(id,cursor+3,y+39,20,color,data)
        cursor=cursor+31
    end
    slot('guns',d.player.weaponSystem.currentWeapon)
    for _,mount in ipairs(d.mounts) do
        slot(d.ranks.evolve and 'evolve' or mount.currentWeapon.id=='arc_tesla_emitter' and 'tesla' or 'missiles',mount.currentWeapon)
    end
    for _,card in ipairs(d.upgrades) do
        if d.ranks[card.id] and card.id~='guns' and card.id~='tesla' and card.id~='missiles' then
            local recipe=d:recipeFor(card.id)
            slot(recipe and recipe.base==card.id and d.ranks[recipe.id] and recipe.id or card.id)
        end
    end
    if count>=limit then
        g.setColor(Theme.colors.muted)
        g.print('+'..(count-limit+1),cursor+3,y+43)
    end
    if d.supplies.noticeTime>0 or d.supplies.frozen>0 then
        local kind=d.supplies.noticeTime>0 and d.supplies.notice or 'stasis'
        local utility=d.supplies.types[kind]
        local label=utility.name..(kind=='stasis' and ('   %d s'):format(math.ceil(d.supplies.frozen)) or '')
        g.setColor(utility.color)
        g.print(label,x+6,y-((d.boss or d.carrier) and 58 or d.feverLeft>0 and 38 or 20))
    end
    local leader=d.boss or d.carrier
    if leader then
        local hp,p=leader.stats.health,d.player:getActiveEntity()
        Theme.panel(x,y-39,w,35,Theme.colors.danger)
        g.setColor(Theme.colors.text)
        g.print(leader.shipName,x+10,y-35)
        g.setColor(Theme.colors.danger)
        g.rectangle('fill',x+10,y-13,(w-20)*hp.currentHealth/hp.maxHealth,3)
        g.translate(x+w-18,y-26)
        g.rotate(math.atan2(leader.y-p.y,leader.x-p.x))
        g.polygon('fill',6,0,-4,-4,-4,4)
    elseif d.feverLeft>0 then
        g.setColor(Theme.colors.recipe)
        g.print(('Fiebre de créditos   %d s'):format(math.ceil(d.feverLeft)),x+10,y-20)
    end
    g.pop()
end
return View
