local Theme = require 'src.ui.combat_theme'
local Panel = require 'src.ui.survivor_panel'
local Draft = require 'src.ui.survivor_draft'
local World = require 'src.core.world'
local Menu = {selector=false, focus=1}
local modes = {
    {id='exploration', name='Exploración', detail='Pilota entre sectores, recupera cargamento y abre la frontera.'},
    {id='hordes', name='Survivors-like', detail='Sobrevive diez minutos, evoluciona tus armas y derriba la nodriza Eclipse.'}
}
local results = {
    {name='Reintentar', detail='Vuelve a empezar con la misma semilla.'},
    {name='Selector de modos', detail='Elige una nueva partida.'}
}

function Menu.openEquipment()
    Panel.open(false)
end

function Menu.openSelector(canReturn)
    Panel.active = false
    Menu.selector,Menu.canReturn,Menu.focus = true,canReturn,1
end

local function screen()
    if Menu.selector then return 'Selecciona el modo', modes end
    local world = require 'src.core.world'
    local run = world.getRunState()
    if not run or run.modeId ~= 'hordes' then return end
    local d = world.getDirector()
    if d.victory or run.defeat then
        local title = d.victory and 'Nodriza destruida' or 'Nave destruida'
        local seconds = math.floor(run.time)
        return title, results, string.format('%d:%02d   ·   Nivel %d   ·   %d bajas', math.floor(seconds/60),seconds%60,d.level,d.kills)
    end
    if d.choices then return 'Elige una mejora',d.choices end
end

function Menu.active()
    return Panel.active or screen() ~= nil
end

local function layout(n)
    local sw,sh = love.graphics.getDimensions()
    local scale = math.min(1,sw/570,sh/(162+n*72))
    local w = math.min(610,sw/scale-58)
    local h = 144+n*72
    return (sw/scale-w)/2,(sh/scale-h)/2,w,scale
end

function Menu.draw()
    if Panel.active then Panel.draw(); return end
    local title,rows,subtitle = screen()
    if not title then return end
    if not Menu.selector and rows~=results then Draft.draw(World.getDirector(),Menu.focus); return end
    local g = love.graphics
    local sw,sh = g.getDimensions()
    local x,y,w,scale = layout(#rows)
    Theme.init()
    Menu.titleFont = Menu.titleFont or g.newFont(30)
    g.push('all')
    g.origin()
    if Menu.selector then
        g.clear(.018,.034,.052)
        g.setColor(.42,.65,.76,.45)
        for i=1,115 do
            local sx,sy = (i*997%677)/677*sw,(i*i*13%631)/631*sh
            g.circle('fill',sx,sy,i%6==0 and 1.4 or .7)
        end
    else
        g.setColor(.01,.02,.035,.84)
        g.rectangle('fill',0,0,sw,sh)
    end
    g.scale(scale)
    g.setColor(Theme.colors.text)
    g.setFont(Menu.titleFont)
    g.print(title,x,y)
    g.setFont(Theme.font)
    g.setColor(Theme.colors.muted)
    if subtitle then g.print(subtitle,x,y+43) end
    for i,row in ipairs(rows) do
        local top = y+72+(i-1)*72
        Theme.panel(x,top,w,62,Theme.colors.active,Menu.focus==i)
        g.setFont(Theme.title)
        g.setColor(Theme.colors.active)
        g.print(row.name,x+16,top+9)
        g.setFont(Theme.font)
        g.setColor(Theme.colors.text)
        g.printf(row.detail,x+16,top+32,w-32,'left')
    end
    g.setColor(Theme.colors.muted)
    local hint = '↑ ↓   Seleccionar       Enter   Confirmar'
    if Menu.selector and Menu.canReturn then hint = hint..'       Esc   Volver' end
    g.print(hint,x,y+76+#rows*72)
    local footerY=y+99+#rows*72
    if Menu.selector and Menu.focus==2 then
        Theme.panel(x,footerY,w,28,Theme.colors.active)
        g.setColor(Theme.colors.text)
        g.printf('Tab    Configurar sello',x,footerY+7,w,'center')

    end
    g.pop()
end

local function activate(index)
    local _,rows = screen()
    if not rows or not rows[index] then return end
    Menu.focus = 1
    if Menu.selector then
        Menu.selector = false
        require('src.core.game_loader').startMode(rows[index].id,Panel.sealed)
    elseif rows == results then
        if index == 2 then Menu.openSelector(false)
        else
            local run = require('src.core.world').getRunState()
            require('src.core.game_loader').changeSeedWithLoading(run.seed)
        end
    else
        require('src.core.world').getDirector():choose(index)
    end
end

local function draftAction(action)
    if World.getDirector():draftAction(action,Menu.focus) then Menu.focus=1 end
end

function Menu.keypressed(key)
    if Panel.active then Panel.keypressed(key); return true end
    local _,rows = screen()
    if not rows then return false end
    if Menu.selector and Menu.focus==2 and key=='tab' then Panel.open(true); return true end
    if not Menu.selector and rows~=results then
        if key=='left' or key=='right' or key=='a' or key=='d' then
            local delta=(key=='left' or key=='a') and -1 or 1
            Menu.focus=(Menu.focus-1+delta)%#rows+1
            return true
        elseif key=='up' or key=='down' then
            local columns=Draft.layout(#rows).columns
            local delta=columns==#rows and 1 or columns
            if key=='up' then delta=-delta end
            Menu.focus=(Menu.focus-1+delta)%#rows+1
            return true
        end
        if key=='tab' then Menu.openEquipment(); return true end
        if key=='r' then draftAction('reroll'); return true end
        if key=='s' then draftAction('skip'); return true end
        if key=='b' then draftAction('banish'); return true end
    end
    if key == 'up' or key == 'w' then Menu.focus = (Menu.focus-2)%#rows+1
    elseif key == 'down' or key == 's' then Menu.focus = Menu.focus%#rows+1
    elseif key == 'return' or key == 'kpenter' then activate(Menu.focus)
    elseif key == 'escape' and Menu.selector and Menu.canReturn then Menu.selector = false
    elseif tonumber(key) then activate(tonumber(key)) end
    return true
end

local function hit(mx,my)
    local _,rows = screen()
    if not rows then return end
    if not Menu.selector and rows~=results then return Draft.hit(#rows,mx,my) end
    local x,y,w,scale = layout(#rows)
    mx,my = mx/scale,my/scale-y-72
    if mx<x or mx>x+w or my<0 or my%72>62 then return end
    local index = math.floor(my/72)+1
    if rows[index] then return index end
end

function Menu.mousemoved(x,y)
    if Panel.active then Panel.mousemoved(x,y) else Menu.focus=hit(x,y) or Menu.focus end
end

function Menu.mousepressed(x,y,button)
    if Panel.active then Panel.mousepressed(x,y,button); return end
    local _,rows=screen()
    if not rows then return end
    if not Menu.selector and rows~=results then
        if button==1 then
            local index,action=Draft.hit(#rows,x,y)
            if index then activate(index) elseif action then draftAction(action) end
        end
        return
    end
    local left,top,w,scale=layout(#rows)
    local dx,dy=x/scale-left,y/scale-(top+99+#rows*72)
    if button==1 and dx>=0 and dx<w and dy>=0 and dy<=28 then
        if Menu.selector and Menu.focus==2 then Panel.open(true) end
        return
    end
    local index = hit(x,y)
    if button == 1 and index then activate(index) end
end

return Menu
