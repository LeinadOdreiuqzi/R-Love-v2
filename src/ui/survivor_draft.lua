local Theme = require 'src.ui.combat_theme'
local Skin = require 'src.ui.menu_theme'
local Icons = require 'src.ui.survivor_icons'
local Draft = {}
local cw,ch,gap = 214,231,10
local actions={'reroll','skip','banish'}
local function inside(x,y,r)
    return x>=r.x and y>=r.y and x<r.x+r.w and y<r.y+r.h
end

function Draft.layout(count)
    local sw,sh=love.graphics.getDimensions()
    local columns=count
    if sw/sh<1.18 or (count==4 and sw/sh<1.58) then columns=math.min(2,count) end
    local rows=math.ceil(count/columns)
    local width=math.max(416,columns*(cw+gap)-gap)
    local height=84+rows*(ch+gap)-gap+58
    local scale=math.min(1,(sw-20)/width,(sh-20)/height)
    local box={x=(sw-width*scale)/2,y=(sh-height*scale)/2,w=width,h=height,k=scale,columns=columns,cards={},buttons={}}
    for i=1,count do
        local row=math.floor((i-1)/columns)
        local inRow=math.min(columns,count-row*columns)
        local left=(width-(inRow*(cw+gap)-gap))/2
        box.cards[i]={x=left+(i-1)%columns*(cw+gap),y=84+row*(ch+gap),w=cw,h=ch}
    end
    local bw=(width-2*gap)/3
    for i=1,3 do box.buttons[i]={x=(i-1)*(bw+gap),y=height-38,w=bw,h=38} end
    return box
end

function Draft.hit(count,mx,my)
    local box=Draft.layout(count)
    local x,y=(mx-box.x)/box.k,(my-box.y)/box.k
    for i,r in ipairs(box.cards) do if inside(x,y,r) then return i end end
    for i,r in ipairs(box.buttons) do if inside(x,y,r) then return nil,actions[i] end end
end

local function card(d,c,r,focused,i)
    local g=love.graphics
    local rank=d.ranks[c.id] or 0
    local typeName,color=Icons.category(c.id)
    local x,y=r.x,r.y
    g.setColor(.035,.061,.073,.97)
    g.rectangle('fill',x,y,cw,ch,3)
    Skin.mark(x,y,cw,ch,color,focused)
    if focused then
        Skin.ink(color,.9)
        g.rectangle('line',x+.5,y+.5,cw-1,ch-1,3)
    end
    g.setFont(Theme.font)
    Skin.ink(color)
    g.print(typeName,x+14,y+12)
    g.setColor(Theme.colors.muted)
    g.printf(tostring(i),x+cw-36,y+12,20,'right')
    Skin.itemSurface(x+14,y+41,50,50,color,focused)
    Icons.draw(c.id,x+22,y+49,34,color)
    local existing=(c.id=='tesla' or c.id=='guns') and 1 or 0
    local status=c.base and 'Evolución' or c.id=='bounty' and 'Créditos' or rank+existing==0 and 'Nueva' or 'Mejora'
    Skin.ink(color)
    g.setFont(Theme.font)
    g.print(status,x+76,y+49)
    if c.max then
        g.setColor(Theme.colors.muted)
        g.print(('Nivel %d / %d'):format(rank+existing+1,c.max+existing),x+76,y+68)
    end
    g.setFont(Draft.nameFont)
    g.setColor(Theme.colors.text)
    g.printf(c.name,x+14,y+103,cw-28,'left')
    g.setColor(Theme.colors.muted)
    g.setFont(Draft.bodyFont)
    g.printf(c.levels and c.levels[rank+1] or c.detail,x+14,y+157,cw-28,'left')
    if c.max then
        local total=c.max+existing
        local width=(cw-28-(total-1)*4)/total
        for n=1,total do
            Skin.ink(color,n<=rank+existing and .95 or n==rank+existing+1 and .6 or .14)
            g.rectangle('fill',x+14+(n-1)*(width+4),y+ch-12,width,3)
        end
    end
end

function Draft.draw(d,focus)
    local g=love.graphics
    Theme.init()
    Draft.header=Draft.header or g.newFont(28)
    Draft.nameFont=Draft.nameFont or g.newFont(18)
    Draft.bodyFont=Draft.bodyFont or g.newFont(13)
    local box=Draft.layout(#d.choices)
    g.push('all')
    g.origin()
    g.setColor(.009,.023,.037,.88)
    g.rectangle('fill',0,0,g.getDimensions())
    g.translate(box.x,box.y)
    g.scale(box.k)
    g.setColor(Theme.colors.active)
    g.setFont(Theme.title)
    g.print(d.coreDraft and 'NÚCLEO RECUPERADO' or 'NIVEL '..d.level,0,0)
    g.setColor(Theme.colors.text)
    g.setFont(Draft.header)
    g.print('Elige una mejora',0,22)
    g.setColor(Theme.colors.muted)
    g.setFont(Theme.font)
    local focused=d.choices[focus or 1]
    local recipe=focused and d:recipeFor(focused.id)
    if recipe and not d.ranks[recipe.id] then
        g.printf(recipe.name..'\n'..recipe.recipe,box.w-196,9,196,'right')
    end
    for i,c in ipairs(d.choices) do card(d,c,box.cards[i],i==focus,i) end
    if d.coreDraft then g.pop(); return end
    local stats=d.stats
    local titles={'Renovar [R]','Saltar [S]','Excluir [B]'}
    local values={stats.reroll>0 and stats.reroll or '25 cr',stats.skip,stats.banish}
    for i,r in ipairs(box.buttons) do
        local enabled=stats[actions[i]]>0 or i==1 and d.run.resources.credits>=25
        if i==3 and d.choices[focus] and d.choices[focus].id=='bounty' then enabled=false end
        local color=enabled and Skin.focus or Skin.muted
        Skin.itemSurface(r.x,r.y,r.w,r.h,color,false)
        Skin.ink(color,enabled and 1 or .55)
        g.setFont(Theme.font)
        g.printf(titles[i]..'   '..values[i],r.x+3,r.y+11,r.w-6,'center')
    end
    g.pop()
end
return Draft
