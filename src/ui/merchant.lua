local Merchant = require 'src.gameplay.merchant'
local Items = require 'src.item_systems.item_system'
local Grid = require 'src.item_systems.cargo_grid'
local Menu = require 'src.ui.menu_theme'
local Camera = require 'src.ui.menu_camera'
local Glitch = require 'src.ui.text_glitch'
local Glyph = require 'src.ui.inventory.item_glyph'
local CargoPanel = require 'src.ui.inventory.cargo_panel'
local Art = require 'src.rendering.ships.merchant_art'
local UI = {}
UI.__index = UI
local gold = {.98,.75,.40}
local holdDuration = .65
local gutter, gap = CargoPanel.padding, CargoPanel.gap
local tile = {.135,.15,.16}
local selectedTile = {.19,.24,.24}
local smallFont, bodyFont, itemFont, titleFont

function UI.world(run,ship,camera,deferForeground)
    local signal = run and ship and Merchant.signal(run,ship)
    if signal and signal.visible then
        return Art.draw(signal.x,signal.y,1.5,run.time,signal,camera,deferForeground)
    end
end
UI.foreground = Art.foreground

function UI.hud(run,ship,camera)
    local signal = run and ship and Merchant.signal(run,ship)
    if not signal or not camera or ship.isInEVA or run.defeat then return end
    local g = love.graphics
    local w,h = g.getDimensions()
    local x,y = w/2,h*.18
    local label = 'Señal mercante'
    if signal.discovered then
        local distance = math.sqrt((ship.x-signal.x)^2+(ship.y-signal.y)^2)
        local sx,sy = camera:worldToScreen(signal.x,signal.y)
        x,y = math.max(90,math.min(w-90,sx)),math.max(45,math.min(h-70,sy-52))
        label = distance <= 240 and '[E] Comerciar' or ('Mercante · %d u'):format(distance)
    end
    g.push('all')
    g.translate(x,y)
    g.setColor(.05,.08,.09,.91)
    g.rectangle('fill',-79,-12,158,24,3)
    g.setColor(gold)
    g.push()
    g.translate(-66,0)
    g.rotate(signal.bearing)
    g.polygon('fill',6,0,-4,-4,-2,0,-4,4)
    g.pop()
    g.printf(label,-57,-g.getFont():getHeight()/2,130,'center')
    g.pop()
end

local function count(inv,id)
    local qty = 0
    for _,entry in pairs(inv:getCompartment('ship').items) do
        if entry.data.id == id then qty=qty+(entry.quantity or entry.data.quantity or 1) end
    end
    return qty
end

-- Each cell keeps the original offer index for the transaction API.
local function shelves(offers)
    local groups = {
        {name='Suministros'}, {name='Equipo'}, {name='Canjes'}
    }
    for index, offer in ipairs(offers) do
        local group = groups[2]
        if not offer.credits then group = groups[3]
        elseif Items:getItem(offer.item).category == 'consumable' then group = groups[1] end
        group[#group+1] = index
    end
    local rows = {}
    for _,group in ipairs(groups) do
        if #group > 0 then rows[#rows+1] = group end
    end
    return rows
end

function UI.open(manager,run,ship)
    if not manager or not run or not ship then return false end
    local view = Merchant.open(run,ship)
    if not view then return false end
    local scene = setmetatable({name='Merchant', manager=manager, run=run, ship=ship,
        view=view, rows=shelves(view.offers), selected=1, shelfSignal={}},UI)
    scene.lastX,scene.lastY=love.mouse.getPosition()
    Camera.open('merchant')
    manager:push(scene,{suspendUnderlying=true,fadeDuration=0})
    return true
end

function UI:select(index,pinned)
    self.pinned=pinned
    if index==self.selected then return end
    self.previous,self.changedAt=self.selected,love.timer.getTime()
    self.selected,self.message,self.hold=index,nil,nil
end

function UI:act(action)
    if action=='close' then self.manager:pop({fadeDuration=0}); return end
    if type(action)=='number' then self:select(action,true); return end
    self.hold=nil
    local ok,why
    local run,ship,phase = self.run,self.ship,self.view.phase
    if action=='sell' then ok,why=Merchant.sellRecord(run,ship,phase)
    elseif action=='learn' then ok,why=Merchant.learnSchematic(run,ship,phase)
    else ok,why=Merchant.buy(run,ship,phase,self.selected,action) end
    local view=Merchant.open(run,ship)
    if not view or view.phase~=phase then self:act('close'); return end
    self.view=view
    self.success=ok
    local results={sell=('Registro vendido · +%d cr'):format(view.recordPrice),learn='Esquema de reparación registrado'}
    self.message=ok and (results[action] or 'Enviado a bodega · '..Items:getItem(view.offers[self.selected].item).name) or why
end

local function navigate(scene,key)
    local rows = scene.rows
    for r,row in ipairs(rows) do
        for c,index in ipairs(row) do
            if scene.selected == index then
                if key == 'left' or key == 'right' then
                    return row[(c-1+(key=='left' and -1 or 1)) % #row+1]
                end
                local nextRow = rows[(r-1+(key=='up' and -1 or 1)) % #rows+1]
                return nextRow[math.min(c,#nextRow)]
            end
        end
    end
end

-- The same logical rectangles drive drawing, hover and clicks, including the first frame after a resize.
local function layout(scene)
    local sw,sh=love.graphics.getDimensions()
    local cached=scene.layout
    if cached and cached.sw==sw and cached.sh==sh and cached.selected==scene.selected then return cached end
    local headerH, shelfStep, cargoH = 62,116,94
    local catalogH=#scene.rows*shelfStep+12
    local catalogY=headerH+gap
    local cargoY=catalogY+catalogH+gap
    local bottom=cargoY+cargoH
    local height=bottom+30
    local scale=math.max(.01,math.min((sw-24)/724,(sh-24)/height,1.45))
    local width=math.max(724,math.min(896,math.floor((sw-24)/scale)))
    local detailW=math.floor(width*.365)
    local catalogW=width-detailW-gap
    local detailX=catalogW+gap
    local l={sw=sw,sh=sh,selected=scene.selected,scale=scale,ox=(sw-width*scale)/2,oy=(sh-height*scale)/2,
        width=width,headerH=headerH,catalogY=catalogY,catalogW=catalogW,catalogH=catalogH,cargoY=cargoY,
        cargoH=cargoH,detailX=detailX,detailW=detailW,bottom=bottom,buttons={},offers={},labels={}}
    local function hit(action,x,y,w,h)
        local rect={action=action,x=x,y=y,w=w,h=h}
        l.buttons[#l.buttons+1]=rect
        return rect
    end
    l.close=hit('close',width-68,12,56,38)
    local cols=1
    for _,row in ipairs(scene.rows) do cols=math.max(cols,#row) end
    local cellW=math.floor((catalogW-2*gap-(cols-1)*gutter)/cols)
    for r,row in ipairs(scene.rows) do
        local y=catalogY+10+(r-1)*shelfStep
        l.labels[r]=y
        for c,index in ipairs(row) do
            l.offers[index]=hit(index,gap+(c-1)*(cellW+gutter),y+20,cellW,88)
        end
    end
    l.sell=hit('sell',gap,cargoY+23,catalogW-2*gap,29)
    l.learn=hit('learn',gap,cargoY+56,catalogW-2*gap,29)
    local offer=scene.view.offers[scene.selected]
    local x,y,w=detailX+gap,bottom-gap-32,detailW-2*gap
    if offer.materials then
        l.materials=hit('materials',x,y,w,32)
        l.materialIds={}
        for id in pairs(offer.materials) do l.materialIds[#l.materialIds+1]=id end
        table.sort(l.materialIds)
        y=y-32-gutter
    end
    if offer.credits then l.credits=hit('credits',x,y,w,32) end
    scene.layout=l
    return l
end

local function buttonAt(l,x,y)
    x,y=(x-l.ox)/l.scale,(y-l.oy)/l.scale
    for _,b in ipairs(l.buttons) do
        if x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h then return b end
    end
end

function UI:startSale(source)
    if not self.hold and count(self.ship.inventory,'survey_record')>0 then
        self.hold={source=source,time=0}
    end
end

function UI:update(dt)
    local x,y=love.mouse.getPosition()
    local target=buttonAt(layout(self),x,y)
    if x~=self.lastX or y~=self.lastY then
        self.lastX,self.lastY=x,y
        if not self.pinned and target and type(target.action)=='number' then
            self:select(target.action,false)
        end
    end
    local hold=self.hold
    if not hold then return end
    local pressed
    if hold.source=='mouse' then
        pressed=love.mouse.isDown(1) and target and target.action=='sell'
    else
        pressed=love.keyboard.isDown('f')
    end
    if not pressed or not love.window.hasFocus() then self.hold=nil; return end
    hold.time=hold.time+dt
    if hold.time>=holdDuration then self:act('sell') end
end

function UI:keypressed(key)
    if key=='escape' or key=='e' then self:act('close')
    elseif key=='up' or key=='down' or key=='left' or key=='right' then
        self:act(navigate(self,key))
    elseif key=='c' then self:act('credits')
    elseif key=='t' then self:act('materials')
    elseif key=='f' then self:startSale('key')
    elseif key=='r' then self:act('learn')
    elseif key=='p' then self.hold=nil end
    return key~='p' and key~='f11' and key~='return'
end

function UI:mousepressed(x,y,button)
    local target=buttonAt(layout(self),x,y)
    if button==1 and target then
        if target.action=='sell' then self:startSale('mouse')
        else self:act(target.action) end
    end
    return true
end

function UI:mousereleased(x,y,button)
    if button==1 and self.hold and self.hold.source=='mouse' then self.hold=nil end
    return true
end

local function fill(x,y,w,h,color)
    Menu.ink(color)
    love.graphics.rectangle('fill',x,y,w,h)
end

local function text(font,label,x,y,color)
    local g=love.graphics
    g.setFont(font)
    g.setColor(color or Menu.paper)
    g.print(label,x,y)
end

local function rightText(font,label,right,y,color)
    text(font,label,right-font:getWidth(label),y,color)
end

local function wrapped(font,label,x,y,width,color)
    local g=love.graphics
    local _,lines=font:getWrap(label,width)
    g.setFont(font)
    g.setColor(color or Menu.paper)
    g.printf(label,x,y,width,'left')
    return y+#lines*font:getHeight()
end

local function action(rect,key,label,value,available,hovered,progress)
    local g=love.graphics
    local x,y,w,h=rect.x,rect.y,rect.w,rect.h
    fill(x,y,w,h,available and (hovered==rect and selectedTile or Menu.steel) or Menu.plate)
    if progress then
        Menu.ink(Menu.sage,.35)
        g.rectangle('fill',x,y,w*progress,h)
        fill(x,y+h-2,w*progress,2,Menu.sage)
    elseif hovered==rect then
        fill(x,y+4,2,h-8,available and Menu.sage or Menu.muted)
    end
    local inset=9
    text(smallFont,key,x+inset,y+math.floor((h-smallFont:getHeight())/2),available and Menu.sage or Menu.muted)
    local left=x+inset+smallFont:getWidth(key)+10
    text(bodyFont,label,left,y+math.floor((h-bodyFont:getHeight())/2),available and Menu.paper or Menu.muted)
    rightText(smallFont,value,x+w-inset,y+math.floor((h-smallFont:getHeight())/2),available and Menu.paper or Menu.muted)
end

local function drawHeader(scene,l,hovered)
    local g=love.graphics
    Menu.inventoryPanel(0,0,l.width,l.headerH)
    Art.draw(110,41,.25)
    text(smallFont,('FASE %02d'):format(scene.view.phase),142,7,Menu.sage)
    g.setFont(titleFont)
    g.setColor(Menu.paper)
    g.print('MERCANTE ITINERANTE',144,23,0,1,1,0,0,-.12)
    local balanceEnd=l.close.x-16
    rightText(smallFont,'CRÉDITOS',balanceEnd,8,Menu.muted)
    rightText(itemFont,tostring(scene.view.credits),balanceEnd,26,Menu.paper)
    fill(l.close.x-5,15,1,31,Menu.steel)
    text(bodyFont,'Salir',l.close.x+(l.close.w-bodyFont:getWidth('Salir'))/2,22,
        hovered==l.close and Menu.paper or Menu.muted)
    if hovered==l.close then Menu.mark(l.close.x+6,l.close.y,l.close.w-12,l.close.h,Menu.sage,true) end
end

local function drawOffer(scene,b,hovered,echo)
    local index=b.action
    local offer=scene.view.offers[index]
    local item=Items:getItem(offer.item)
    local active=index==scene.selected
    local available=offer.remaining>0
    local color=available and Menu.paper or Menu.muted
    fill(b.x,b.y,b.w,b.h,active and selectedTile or tile)
    Menu.ink(item.rarity.color,available and .95 or .38)
    Glyph(item,b.x+3,b.y-1,32)
    rightText(smallFont,available and '×'..offer.remaining or 'Agotado',b.x+b.w-7,b.y+5,color)
    local _,lines=bodyFont:getWrap(item.name,b.w-14)
    wrapped(#lines>2 and smallFont or bodyFont,item.name,b.x+7,b.y+25,b.w-14,color)
    local price=offer.credits and (offer.credits..' cr') or 'Canje'
    if offer.credits and offer.materials then price=price..' / canje' end
    text(smallFont,price,b.x+7,b.y+b.h-20,available and Menu.sage or Menu.muted)
    if active then
        Menu.mark(b.x,b.y,b.w,b.h,Menu.sage,true)
        fill(b.x,b.y+4,3,15,Menu.sage)
    elseif hovered==b then
        Menu.mark(b.x,b.y,b.w,b.h,Menu.sage)
    elseif index==scene.previous and echo>0 then
        Menu.ink(Menu.sage,echo*.48)
        love.graphics.rectangle('fill',b.x+2,b.y+b.h-3,b.w-4,2)
    end
end

local function drawCatalog(scene,l,hovered)
    Menu.inventoryPanel(0,l.catalogY,l.catalogW,l.catalogH)
    local echo=scene.changedAt and math.max(0,1-(love.timer.getTime()-scene.changedAt)/.095) or 0
    if Camera.reducedEffects() then echo=0 end
    for r,row in ipairs(scene.rows) do
        local y=l.labels[r]
        local label=row.name:upper()
        local selected=false
        for _,index in ipairs(row) do
            drawOffer(scene,l.offers[index],hovered,echo)
            if index==scene.selected then selected=true end
        end
        love.graphics.setFont(smallFont)
        if selected then
            love.graphics.setColor(Menu.sage)
            Glitch.print(scene.shelfSignal,label,gap,y)
        else
            text(smallFont,label,gap,y,Menu.muted)
        end
        local ruleX=gap+smallFont:getWidth(label)+10
        fill(ruleX,y+7,l.catalogW-gap-ruleX,1,Menu.steel)
    end
end

local function drawCargo(scene,l,hovered)
    local inv=scene.ship.inventory
    Menu.inventoryPanel(0,l.cargoY,l.catalogW,l.cargoH)
    text(smallFont,'BODEGA',gap,l.cargoY+5,Menu.sage)
    local records=count(inv,'survey_record')
    local progress=scene.hold and math.min(1,scene.hold.time/holdDuration)
    local value=('%d en bodega  ·  +%d cr/u'):format(records,scene.view.recordPrice)
    action(l.sell,'Mantén F','Vender registro',value,records>0,hovered,progress)
    local learned=scene.view.learned.kit_schematic
    local copies=count(inv,'kit_schematic')
    local status=learned and 'Registrado' or (copies>0 and ('En bodega · '..copies) or 'Sin esquema')
    action(l.learn,'R','Registrar esquema de reparación',status,not learned and copies>0,hovered)
end

local function drawPayment(scene,l,hovered)
    local v=scene.view
    local offer=v.offers[scene.selected]
    local unlocked=not offer.schematic or v.learned[offer.schematic]
    local x,w=l.detailX+gap,l.detailW-2*gap
    local edge=x+w
    local y=(l.credits or l.materials).y-gap
    local complete=true
    if l.materials then
        -- Work back from the payment controls so the cost stays beside the action.
        for i=#l.materialIds,1,-1 do
            local id=l.materialIds[i]
            local held,need=count(scene.ship.inventory,id),offer.materials[id]
            if held<need then complete=false end
            local amount=('%d / %d'):format(held,need)
            local width=w-bodyFont:getWidth(amount)-12
            local name=Items:getItem(id).name
            local _,lines=bodyFont:getWrap(name,width)
            y=y-#lines*bodyFont:getHeight()-3
            wrapped(bodyFont,name,x,y,width)
            rightText(bodyFont,amount,edge,y,held>=need and Menu.sage or gold)
        end
        y=y-20
        text(smallFont,'MATERIALES',x,y,Menu.sage)
        rightText(smallFont,'Bodega / coste',edge,y,Menu.muted)
    end
    if offer.schematic then
        y=y-22
        text(smallFont,unlocked and 'Esquema de reparación registrado' or 'Requiere el esquema de reparación',x,y,unlocked and Menu.sage or gold)
    end
    local inStock=offer.remaining>0
    if l.credits then
        local shortfall=offer.credits-v.credits
        local value=shortfall>0 and ('Faltan %d cr'):format(shortfall) or offer.credits..' cr'
        action(l.credits,'C','Comprar',inStock and value or 'Agotado',inStock and unlocked and shortfall<=0,hovered)
    end
    if l.materials then
        local status=not inStock and 'Agotado' or (not unlocked and 'Falta esquema' or (complete and 'Disponible' or 'Faltan materiales'))
        action(l.materials,'T','Canjear',status,inStock and unlocked and complete,hovered)
    end
    fill(x,y-7,w,1,Menu.steel)
    return y-7
end

local function drawFootprint(item,owned,x,top,w,bottom)
    local columns,rows=Grid.dimensions(item)
    local height=bottom-top
    local pitch=math.min(43,math.floor((height-8)/rows))
    if pitch<12 then
        text(smallFont,'En bodega · '..owned,x,top,Menu.muted)
        rightText(smallFont,('Ocupa %d × %d'):format(columns,rows),x+w,top,Menu.muted)
        return
    end
    local sw,sh=columns*pitch-gutter,rows*pitch-gutter
    local mid=top+math.floor(height/2)
    local sx=x+math.floor((90-sw)/2)
    local sy=mid-math.floor(sh/2)
    for r=0,rows-1 do
        for c=0,columns-1 do fill(sx+c*pitch,sy+r*pitch,pitch-gutter,pitch-gutter,tile) end
    end
    local size=math.min(88,sw*1.45,sh*1.7)
    Menu.ink(item.rarity.color)
    Glyph(item,sx+(sw-size)/2,sy+(sh-size)/2,size)
    Menu.mark(sx,sy,sw,sh,item.rarity.color)
    local shape=columns*rows==1 and '1 celda' or ('%d × %d celdas'):format(columns,rows)
    text(bodyFont,shape,x+100,mid-bodyFont:getHeight(),Menu.paper)
    text(smallFont,'En bodega · '..owned,x+100,mid+2,Menu.muted)
end

local function drawDetail(scene,l,hovered)
    local offer=scene.view.offers[scene.selected]
    local item=Items:getItem(offer.item)
    local x,y,w=l.detailX+gap,l.catalogY+gap,l.detailW-2*gap
    Menu.inventoryPanel(l.detailX,l.catalogY,l.detailW,l.bottom-l.catalogY)
    local paymentTop=drawPayment(scene,l,hovered)
    local kind=item.category=='consumable' and 'Suministro' or (item.category=='passive' and 'Pasiva' or 'Arma')
    fill(x,y+4,5,8,item.rarity.color)
    text(smallFont,kind..'  /  '..item.rarity.name,x+12,y,Menu.muted)
    y=wrapped(itemFont,item.name,x,y+19,w)+8
    y=wrapped(bodyFont,item.description or '',x,y,w,Menu.paper)+6
    drawFootprint(item,count(scene.ship.inventory,item.id),x,y,w,paymentTop)
end

local function drawContent(scene)
    local g=love.graphics
    if not bodyFont then
        smallFont=g.newFont(12,'normal',2)
        bodyFont=g.newFont(14,'normal',2)
        itemFont=g.newFont(21,'normal',2)
        titleFont=g.newFont(27,'normal',2)
        for _,font in ipairs({smallFont,bodyFont,itemFont,titleFont}) do font:setFilter('linear','linear') end
    end
    local l=layout(scene)
    local hovered=buttonAt(l,love.mouse.getPosition())
    g.push('all')
    g.translate(l.ox,l.oy)
    g.scale(l.scale)
    drawHeader(scene,l,hovered)
    drawCatalog(scene,l,hovered)
    drawCargo(scene,l,hovered)
    drawDetail(scene,l,hovered)
    if scene.message then
        local y=l.bottom+gutter
        local color=scene.success and Menu.sage or gold
        fill(0,y,l.width,24,Menu.plate)
        fill(0,y+5,3,14,color)
        text(bodyFont,scene.message,gap,y+3,color)
    end
    g.pop()
end

function UI:draw()
    Camera.draw('merchant',drawContent,self)
end

return UI
