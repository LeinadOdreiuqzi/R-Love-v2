local Theme = require 'src.ui.combat_theme'
local Stats = require 'src.gameplay.survivor_stats'
local World = require 'src.core.world'
local Icons = require 'src.ui.survivor_icons'
local Skin = require 'src.ui.menu_theme'
local Panel = {active=false, sealed=nil}
local perPage = 6
local function tab(section)
    Panel.section, Panel.page, Panel.cursor = section,1,1
    Panel.keyboard=false
    Panel.mx,Panel.my=love.mouse.getPosition()
end
function Panel.open(preflight)
    Panel.active,Panel.preflight = true,preflight
    tab(preflight and 'Sellos' or 'Equipo')
end

local function rows()
    local list = {}
    local function add(name, value, detail, id, data)
        list[#list+1]={name=name,value=value,detail=detail,id=id,data=data}
    end
    if Panel.preflight then
        for _,card in ipairs(Stats.cards) do
            add(card.name,Panel.sealed==card.id and 'Sellada' or '',card.detail,card.id)
        end
        return list
    end
    local d = World.getDirector()
    if Panel.section=='Estadísticas' then
        for _,def in ipairs(Stats.definitions) do
            add(def.name,Stats.display(d,def),def.detail)
        end
    else
        local function weapon(system,role)
            local info = system:getCurrentWeaponInfo()
            if not info then return end
            local id='guns'
            local level=info.hardpointLevel
            if system.isAuxiliary then
                id=d.ranks.evolve and 'evolve' or system.currentWeapon.id=='arc_tesla_emitter' and 'tesla' or 'missiles'
                level=id=='tesla' and 1+(d.ranks.tesla or 0) or 1
            end
            add(info.name,role..'  ·  Nv. '..level,
                ('Daño %.0f–%.0f   ·   %.2f disparos/s   ·   Cargador %d/%d'):format(
                info.damageMin,info.damageMax,info.fireRate,info.ammo or 0,info.maxAmmo or 0),id,system.currentWeapon)
        end
        weapon(d.player.weaponSystem,'Principal')
        for _,system in ipairs(d.mounts) do weapon(system,'Auxiliar') end
        for _,card in ipairs(d.upgrades) do
            if d.ranks[card.id] and card.id~='missiles' and card.id~='tesla' and card.id~='guns' then
                local rank=d.ranks[card.id]
                local recipe=d:recipeFor(card.id)
                if card.levels and recipe and d.ranks[recipe.id] then
                    add(recipe.name,'Arma de campo evolucionada',recipe.detail,recipe.id)
                elseif card.levels then
                    add(card.name,'Arma de campo  ·  Nv. '..rank..'/'..card.max,
                        card.detail..' '..card.levels[rank]..' Evolución: '..recipe.recipe..'.',card.id)
                else
                    add(card.name,'Pasiva  ·  Nv. '..rank..'/'..card.max,card.detail,card.id)
                end
            end
        end
    end
    return list
end

local slot,pitch,columns=54,64,8
local function layout(count)
    local w,h=love.graphics.getDimensions()
    local equipment=Panel.section=='Equipo'
    count=count or (equipment and #rows() or 0)
    local width=equipment and math.max(380,44+math.min(columns,count)*pitch) or 720
    local height=equipment and (141+math.ceil(count/columns)*pitch) or 510
    local scale=math.min(1,(w-12)/width,(h-12)/height)
    return (w-width*scale)/2,(h-height*scale)/2,width,scale,height
end
local function position(i)
    return 24+(i-1)%columns*pitch,119+math.floor((i-1)/columns)*pitch
end
local function hovered(list,ox,oy,k)
    if Panel.keyboard then return Panel.cursor end
    local x,y=(Panel.mx-ox)/k,(Panel.my-oy)/k
    for i=1,#list do
        local left,top=position(i)
        if x>=left and x<left+slot and y>=top and y<top+slot then return i end
    end
end
function Panel.mousemoved(mx,my)
    Panel.mx,Panel.my,Panel.keyboard=mx,my,false
end

local function equipment(list,x,y,k)
    local g=love.graphics
    local focus=hovered(list,x,y,k)
    for i,row in ipairs(list) do
        local left,top=position(i)
        local _,color=Icons.category(row.id)
        Skin.itemSurface(left,top,slot,slot,color,i==focus)
        Skin.mark(left,top,slot,slot,color,i==focus)
        Icons.draw(row.id,left+10,top+10,slot-20,color,row.data)
    end
    local row=list[focus]
    if not row then return end
    local _,color=Icons.category(row.id)
    local width=math.min(300,love.graphics.getWidth()/k-12)
    local _,lines=Theme.font:getWrap(row.detail,width-24)
    local height=71+#lines*Theme.font:getHeight()
    local left,top=position(focus)
    local mx,my=Panel.mx,Panel.my
    if Panel.keyboard then mx,my=x+(left+slot)*k,y+(top+slot*.5)*k end
    local tx=Skin.popupPosition(mx,my,width*k,height*k,10)
    local ty=y+(top+slot)*k+6
    if ty+height*k>g.getHeight()-6 then ty=math.max(4,y+top*k-height*k-6) end
    tx,ty=(tx-x)/k,(ty-y)/k
    g.setColor(.035,.06,.075,1)
    g.rectangle('fill',tx,ty,width,height)
    Skin.mark(tx,ty,width,height,color,true)
    g.setFont(Theme.title)
    g.setColor(Theme.colors.text)
    g.print(row.name,tx+12,ty+8)
    g.setFont(Theme.font)
    g.setColor(color)
    g.print(row.value,tx+12,ty+29)
    g.setColor(Theme.colors.text)
    g.printf(row.detail,tx+12,ty+51,width-24,'left')
end
local function turn(delta)
    if Panel.section=='Equipo' then return end
    local pages=math.ceil(#rows()/perPage)
    Panel.page=math.max(1,math.min(pages,Panel.page+delta))
    Panel.cursor=1
end
local function seal()
    local row=rows()[(Panel.page-1)*perPage+Panel.cursor]
    if row then Panel.sealed = Panel.sealed~=row.id and row.id or nil end
end

function Panel.keypressed(key)
    if key=='tab' or key=='escape' then Panel.active=false
    elseif key=='pageup' then turn(-1)
    elseif key=='pagedown' then turn(1)
    elseif key=='left' or key=='right' then
        if Panel.preflight then turn(key=='left' and -1 or 1)
        else tab(Panel.section=='Equipo' and 'Estadísticas' or 'Equipo') end
    elseif key=='up' or key=='down' then
        local count=#rows()
        if Panel.section=='Equipo' then
            Panel.cursor=Panel.keyboard and (Panel.cursor-1+(key=='up' and -1 or 1))%count+1 or 1
            Panel.keyboard=true
            return
        end
        local nextIndex=math.max(1,math.min(count,(Panel.page-1)*perPage+Panel.cursor+(key=='up' and -1 or 1)))
        Panel.page,Panel.cursor=math.ceil(nextIndex/perPage),(nextIndex-1)%perPage+1
    elseif Panel.preflight and (key=='return' or key=='kpenter') then seal() end
end
function Panel.wheelmoved(_,dy)
    if dy~=0 then turn(dy>0 and -1 or 1) end
end
function Panel.mousepressed(mx,my,button)
    if button~=1 then return end
    local ox,oy,w,k,height=layout()
    local x,y=(mx-ox)/k,(my-oy)/k
    if x<0 or x>w or y<0 or y>height then return end
    if y<45 and x>w-74 then Panel.active=false
    elseif y>=70 and y<100 and not Panel.preflight and x<285 then tab(x<138 and 'Equipo' or 'Estadísticas')
    elseif Panel.section=='Equipo' then Panel.mousemoved(mx,my)
    elseif y>=465 and x>=w-144 then turn(x<w-80 and -1 or 1)
    elseif y>=108 and y<108+perPage*58 then
        local i=1+math.floor((y-108)/58)
        if rows()[(Panel.page-1)*perPage+i] then
            Panel.cursor=i
            if Panel.preflight then seal() end
        end
    end
end
function Panel.draw()
    local g=love.graphics
    local list=rows()
    local x,y,w,k,height=layout(#list)
    local d=World.getDirector()
    Theme.init()
    Panel.titleFont=Panel.titleFont or g.newFont(24)
    g.push('all')
    g.origin()
    g.setColor(.012,.022,.035,.9)
    g.rectangle('fill',0,0,g.getDimensions())
    g.translate(x,y)
    g.scale(k)
    Skin.inventoryPanel(0,0,w,height)
    g.setFont(Panel.titleFont)
    g.setColor(Theme.colors.text)
    g.print(Panel.preflight and 'Sellos de partida' or 'Sistemas de la nave',16,11)
    g.setFont(Theme.font)
    g.setColor(Theme.colors.muted)
    g.printf('Cerrar',w-72,17,56,'right')
    if Panel.preflight then
        g.print('Selecciona una mejora para retirarla de las ofertas. Vuelve a seleccionarla para liberarla.',16,47)
        g.setColor(Theme.colors.recipe)
        g.print(Panel.sealed and '1 / 1 sello asignado' or '1 sello disponible',16,78)
    else
        g.print(('Nivel %d     ·     %d / %d XP     ·     %d bajas     ·     %d créditos'):format(
            d.level,math.floor(d.xp),d.threshold,d.kills,math.floor(d.run.resources.credits)),16,47)
        for i,name in ipairs({'Equipo','Estadísticas'}) do
            local left=16+(i-1)*126
            Theme.panel(left,69,120,30,Theme.colors.active,name==Panel.section)
            g.setColor(name==Panel.section and Theme.colors.active or Theme.colors.text)
            g.printf(name,left,77,120,'center')
        end
    end
    if Panel.section=='Equipo' then
        equipment(list,x,y,k)
        g.pop()
        return
    end
    for i=1,perPage do
        local row=list[(Panel.page-1)*perPage+i]
        if row then
            local top=108+(i-1)*58
            Theme.panel(14,top,w-28,53,Theme.colors.active,i==Panel.cursor)
            g.setFont(Theme.title)
            g.setColor(Theme.colors.text)
            g.print(row.name,26,top+6)
            g.setFont(Theme.font)
            g.setColor(Theme.colors.active)
            g.printf(row.value,20,top+8,w-46,'right')
            g.setColor(Theme.colors.muted)
            g.printf(row.detail,26,top+29,w-52,'left')
        end
    end
    g.setColor(Theme.colors.muted)
    g.print(('Página %d de %d'):format(Panel.page,math.ceil(#list/perPage)),18,479)
    g.printf('Anterior       Siguiente',w-150,479,134,'right')
    g.pop()
end
return Panel
