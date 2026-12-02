local Merchant = require 'src.gameplay.merchant'
local Items = require 'src.item_systems.item_system'
local Grid = require 'src.item_systems.cargo_grid'
local Menu = require 'src.ui.menu_theme'
local Camera = require 'src.ui.menu_camera'
local Glitch = require 'src.ui.text_glitch'
local Glyph = require 'src.ui.inventory.item_glyph'
local CargoPanel = require 'src.ui.inventory.cargo_panel'
local InventoryUI = require 'src.ui.inventory_ui'
local Art = require 'src.rendering.ships.merchant_art'
local UI = {}
UI.__index = UI
local gold = {.98,.75,.40}
local holdDuration = .65
local receiptDuration = .95
local gutter, gap = CargoPanel.padding, CargoPanel.gap
local shelfNames = {'Suministros', 'Equipo', 'Canjes'}
local tile = {.135,.15,.16}
local selectedTile = {.19,.24,.24}
local barterTile = {.16,.28,.24}
local smallFont, bodyFont, itemFont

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
    local groups = {}
    for i,name in ipairs(shelfNames) do groups[i]={name=name} end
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
    if index==self.selected and not pinned then return end
    self.pinned,self.hold=pinned,nil
    if index==self.selected then return end
    self.previous,self.changedAt=self.selected,love.timer.getTime()
    self.selected,self.message,self.saleReceipt=index,nil,nil
end

function UI:act(action,sale)
    if action=='close' then self.manager:pop({fadeDuration=0}); return end
    if type(action)=='number' then self:select(action,true); return end
    self.hold,self.saleReceipt=nil,nil
    local ok,why
    local run,ship,phase = self.run,self.ship,self.view.phase
    if action=='sell' then ok,why=Merchant.sellCargo(run,ship,phase,sale.anchor,sale.entry)
    elseif action=='learn' then ok,why=Merchant.learnSchematic(run,ship,phase)
    else ok,why=Merchant.buy(run,ship,phase,self.selected,action) end
    local view=Merchant.open(run,ship)
    if not view or view.phase~=phase then self:act('close'); return end
    self.view=view
    self.success=ok
    local results={learn='Esquema de reparación registrado'}
    if action=='sell' and ok then
        self.saleReceipt={anchor=sale.anchor,entry=sale.entry,price=why,expires=love.timer.getTime()+receiptDuration}
        results.sell=('Vendido · %s · +%d cr'):format(sale.entry.data.name,why)
    end
    self.message=ok and (results[action] or 'Enviado a bodega · '..Items:getItem(view.offers[self.selected].item).name) or why
end

-- The same logical rectangles drive drawing, hover and clicks, including the first frame after a resize.
local function layout(scene)
    local sw,sh=love.graphics.getDimensions()
    local inv=scene.ship.inventory
    local cached=scene.layout
    if cached and cached.sw==sw and cached.sh==sh and cached.selected==scene.selected
        and cached.capacity==inv.maxSlots and cached.columns==inv.columns then return cached end
    local compact=sw<900
    local headerH, shelfStep, cargoH = compact and 50 or 62,116,57
    local listStep=42
    local catalogH=compact and (gap+#scene.rows*20+#scene.view.offers*listStep+4) or (#scene.rows*shelfStep+12)
    local catalogY=headerH+gap
    local cargoY=catalogY+catalogH+gap
    local pitch=compact and 36 or 42
    local gridY=57
    local bayW=inv.columns*pitch-gutter+2*gap
    local nameY=gridY+math.ceil(inv.maxSlots/inv.columns)*pitch-gutter+gap
    local bottom=math.max(cargoY+cargoH,nameY+104,catalogY+342)
    local height=bottom+30
    local fullHeight=math.max(height,catalogY+#shelfNames*shelfStep+12+gap+cargoH+30)
    local minWidth=compact and 502 or 724
    local margin=compact and 16 or 24
    local scale=math.max(.01,math.min((sw-margin)/(minWidth+bayW+gap),(sh-margin)/fullHeight,1.45))
    local width=math.max(minWidth,math.min(compact and 658 or 896,math.floor((sw-margin)/scale)-bayW-gap))
    local detailW=math.floor(width*(compact and .50 or .365))
    local catalogW=width-detailW-gap
    local detailX=catalogW+gap
    local l={sw=sw,sh=sh,selected=scene.selected,scale=scale,ox=(sw-(width+bayW+gap)*scale)/2,oy=(sh-height*scale)/2,
        compact=compact,bayX=width+gap,bayW=bayW,gridX=width+2*gap,gridY=gridY,pitch=pitch,nameY=nameY,
        capacity=inv.maxSlots,columns=inv.columns,
        width=width,headerH=headerH,catalogY=catalogY,catalogW=catalogW,catalogH=catalogH,cargoY=cargoY,
        cargoH=cargoH,detailX=detailX,detailW=detailW,bottom=bottom,buttons={},offers={},labels={}}
    local function hit(action,x,y,w,h)
        local rect={action=action,x=x,y=y,w=w,h=h}
        l.buttons[#l.buttons+1]=rect
        return rect
    end
    l.close=hit('close',width-68,(headerH-38)/2,56,38)
    local cols=1
    for _,row in ipairs(scene.rows) do cols=math.max(cols,#row) end
    local cellW=math.floor((catalogW-2*gap-(cols-1)*gutter)/cols)
    local y=catalogY+10
    l.order={}
    for r,row in ipairs(scene.rows) do
        l.labels[r]=y
        for c,index in ipairs(row) do
            l.order[#l.order+1]=index
            if compact then
                l.offers[index]=hit(index,gap,y+20+(c-1)*listStep,catalogW-2*gap,listStep-gutter)
            else
                l.offers[index]=hit(index,gap+(c-1)*(cellW+gutter),y+20,cellW,88)
            end
        end
        y=y+(compact and (20+#row*listStep) or shelfStep)
    end
    l.learn=hit('learn',gap,cargoY+21,catalogW-2*gap,28)
    l.sell=hit('sell',l.gridX,bottom-45,bayW-2*gap,37)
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

local function navigate(scene,key)
    local l=layout(scene)
    local step=(key=='up' or key=='left') and -1 or 1
    if l.compact and (key=='up' or key=='down') then
        for i,index in ipairs(l.order) do
            if index==scene.selected then return l.order[(i-1+step)%#l.order+1] end
        end
    end
    for r,row in ipairs(scene.rows) do
        for c,index in ipairs(row) do
            if scene.selected==index then
                if key=='left' or key=='right' then return row[(c-1+step)%#row+1] end
                local nextRow=scene.rows[(r-1+step)%#scene.rows+1]
                return nextRow[math.min(c,#nextRow)]
            end
        end
    end
end

local function buttonAt(l,x,y)
    x,y=(x-l.ox)/l.scale,(y-l.oy)/l.scale
    for _,b in ipairs(l.buttons) do
        if x>=b.x and x<b.x+b.w and y>=b.y and y<b.y+b.h then return b end
    end
end

local function bayRect(l,anchor,entry)
    return CargoPanel.rect(l.gridX,l.gridY,l.pitch,l.columns,anchor,Grid.dimensions(entry))
end

local function cargoAt(scene,l,mx,my)
    local inv=scene.ship.inventory
    mx,my=(mx-l.ox)/l.scale,(my-l.oy)/l.scale
    local cell=CargoPanel.hit(l.gridX,l.gridY,l.pitch,l.columns,l.capacity,mx,my)
    local anchor=cell and inv:cargoAnchor(cell)
    local entry=anchor and inv.items[anchor]
    if entry then
        local x,y,w,h=bayRect(l,anchor,entry)
        if mx>=x and mx<x+w and my>=y and my<y+h then return anchor,entry end
    end
end

local function focusedCargo(scene,l,x,y)
    local anchor,entry=cargoAt(scene,l,x,y)
    if entry then return anchor,entry end
    local saved=scene.cargoFocus
    if saved and scene.ship.inventory.items[saved.anchor]==saved.entry then return saved.anchor,saved.entry end
    saved=scene.lastCargo
    if saved and scene.ship.inventory.items[saved.anchor]==saved.entry then return saved.anchor,saved.entry end
end

local function beginHold(scene,operation,key,anchor,entry,over)
    if scene.hold or (operation=='sell' and (not entry or not Merchant.salePrice(entry.data))) then return end
    scene.saleReceipt=nil
    scene.hold={operation=operation,key=key,anchor=anchor,entry=entry,over=over,time=0}
end

local function landing(scene,l,x,y)
    local drag=scene.drag
    local cell=CargoPanel.hit(l.gridX,l.gridY,l.pitch,l.columns,l.capacity,(x-l.ox)/l.scale,(y-l.oy)/l.scale)
    if cell and scene.ship.inventory.items[drag.anchor]==drag.entry then
        local w,h=Grid.dimensions(drag.entry)
        return scene.ship.inventory:previewCargoMove(drag.anchor,cell,nil,(w-1)/2,(h-1)/2),cell
    end
end

function UI:update(dt)
    local x,y=love.mouse.getPosition()
    local l=layout(self)
    local target=buttonAt(l,x,y)
    if not love.window.hasFocus() then self.hold,self.drag,self.keys=nil,nil,nil; return end
    local drag=self.drag
    if drag then
        if not love.mouse.isDown(1) then self.drag,self.hold=nil,nil; return end
        if (x-drag.x)^2+(y-drag.y)^2>25*l.scale^2 then drag.active=true; self.hold=nil end
    end
    if x~=self.lastX or y~=self.lastY then
        self.lastX,self.lastY=x,y
        local slot,entry=cargoAt(self,l,x,y)
        if entry and not drag then self.lastCargo={anchor=slot,entry=entry} end
        if not drag and not self.pinned and target and type(target.action)=='number' then self:select(target.action,false) end
    end
    local hold=self.hold
    if not hold then return end
    local pressed=hold.key=='mouse' and love.mouse.isDown(1) or (hold.key~='mouse' and love.keyboard.isDown(hold.key))
    local valid=pressed
    if hold.operation=='sell' then
        valid=valid and self.ship.inventory.items[hold.anchor]==hold.entry
        if hold.over=='pile' then valid=valid and cargoAt(self,l,x,y)==hold.anchor end
        if not hold.over then valid=valid and focusedCargo(self,l,x,y)==hold.anchor end
    end
    if hold.over=='button' then valid=valid and target and target.action==hold.operation end
    if not valid then self.hold=nil; return end
    hold.time=hold.time+dt
    if hold.time>=holdDuration then self.drag=nil; self:act(hold.operation,hold) end
end

function UI:keypressed(key)
    if key=='escape' or key=='e' then self:act('close')
    elseif key=='up' or key=='down' or key=='left' or key=='right' then
        self:act(navigate(self,key))
    elseif key=='c' or key=='t' or key=='f' then
        self.keys=self.keys or {}
        if not self.keys[key] and not self.drag then
            self.keys[key]=true
            local l=layout(self)
            if key=='f' then
                local x,y=love.mouse.getPosition()
                local slot,entry=focusedCargo(self,l,x,y)
                beginHold(self,'sell',key,slot,entry,cargoAt(self,l,x,y) and 'pile')
            else
                local op=key=='c' and 'credits' or 'materials'
                if l[op] then beginHold(self,op,key) end
            end
        end
    elseif key=='r' then self:act('learn')
    elseif key=='p' then self.hold,self.drag=nil,nil end
    return key~='p' and key~='f11' and key~='return'
end

function UI:keyreleased(key)
    if self.keys then self.keys[key]=nil end
    if self.hold and self.hold.key==key then self.hold=nil end
end

function UI:mousepressed(x,y,button)
    if button~=1 then return true end
    local l=layout(self)
    local slot,entry=cargoAt(self,l,x,y)
    local target=buttonAt(l,x,y)
    self.hold=nil
    if entry then
        self.cargoFocus={anchor=slot,entry=entry}
        self.drag={anchor=slot,entry=entry,x=x,y=y}
        beginHold(self,'sell','mouse',slot,entry,'pile')
    elseif target then
        local op=target.action
        if op=='sell' then
            slot,entry=focusedCargo(self,l,x,y)
            beginHold(self,op,'mouse',slot,entry,'button')
        elseif op=='credits' or op=='materials' then beginHold(self,op,'mouse',nil,nil,'button')
        else self:act(op) end
    end
    return true
end

function UI:mousereleased(x,y,button)
    if button~=1 then return true end
    local drag=self.drag
    if drag and (drag.active or (drag.x-x)^2+(drag.y-y)^2>25*layout(self).scale^2) then
        local move,cell=landing(self,layout(self),x,y)
        if move then
            local w,h=Grid.dimensions(drag.entry)
            if self.ship.inventory:moveItemWithinCompartment('ship',drag.anchor,cell,nil,(w-1)/2,(h-1)/2) then
                self.cargoFocus={anchor=move.target,entry=drag.entry}
            end
        end
    end
    self.drag=nil
    if self.hold and self.hold.key=='mouse' then self.hold=nil end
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

local function action(rect,key,label,value,available,hovered)
    local x,y,w,h=rect.x,rect.y,rect.w,rect.h
    fill(x,y,w,h,available and (hovered==rect and selectedTile or Menu.steel) or Menu.plate)
    if hovered==rect then
        fill(x,y+4,2,h-8,available and Menu.sage or Menu.muted)
    end
    local inset=9
    text(smallFont,key,x+inset,y+math.floor((h-smallFont:getHeight())/2),available and Menu.sage or Menu.muted)
    local left=x+inset+smallFont:getWidth(key)+10
    text(bodyFont,label,left,y+math.floor((h-bodyFont:getHeight())/2),available and Menu.paper or Menu.muted)
    rightText(smallFont,value,x+w-inset,y+math.floor((h-smallFont:getHeight())/2),available and Menu.paper or Menu.muted)
end

local function drawHeader(scene,l,hovered)
    Menu.inventoryPanel(0,0,l.width,l.headerH)
    local titleX=l.compact and 88 or 142
    Art.draw(titleX-32,l.headerH-21,l.compact and .145 or .25)
    text(itemFont,'Mercante itinerante',titleX,l.headerH/2-22,Menu.paper)
    text(smallFont,('Comercio  /  Fase %02d'):format(scene.view.phase),titleX,l.headerH/2+5,Menu.sage)
    local balanceEnd=l.close.x-16
    rightText(smallFont,'CRÉDITOS',balanceEnd,l.headerH/2-22,Menu.muted)
    rightText(itemFont,tostring(scene.view.credits),balanceEnd,l.headerH/2-5,Menu.paper)
    fill(l.close.x-5,l.headerH/2-15,1,31,Menu.steel)
    text(bodyFont,'Salir',l.close.x+(l.close.w-bodyFont:getWidth('Salir'))/2,l.headerH/2-9,
        hovered==l.close and Menu.paper or Menu.muted)
    if hovered==l.close then Menu.mark(l.close.x+6,l.close.y,l.close.w-12,l.close.h,Menu.sage,true) end
end

local function drawOffer(scene,b,hovered,echo,compact)
    local index=b.action
    local offer=scene.view.offers[index]
    local item=Items:getItem(offer.item)
    local active=index==scene.selected
    local available=offer.remaining>0
    local color=available and Menu.paper or Menu.muted
    fill(b.x,b.y,b.w,b.h,active and selectedTile or tile)
    Menu.ink(item.rarity.color,available and .95 or .38)
    if item.category=='consumable' then
        love.graphics.rectangle('fill',b.x+b.w-12,b.y+2,8,2)
    end
    local stock=available and '×'..offer.remaining or 'Agotado'
    local price=offer.credits and (offer.credits..' cr') or 'Canje'
    if compact then
        if available and offer.credits and offer.materials then stock='Canje · '..stock end
        Glyph(item,b.x+2,b.y+(b.h-28)/2,28)
        local edge=b.x+b.w-6
        local width=edge-math.max(smallFont:getWidth(price),smallFont:getWidth(stock))-8-(b.x+31)
        local _,lines=bodyFont:getWrap(item.name,width)
        local font=#lines>2 and smallFont or bodyFont
        local _,fitted=font:getWrap(item.name,width)
        wrapped(font,item.name,b.x+31,b.y+math.floor((b.h-#fitted*font:getHeight())/2),width,color)
        rightText(smallFont,price,edge,b.y+2,Menu.sage)
        rightText(smallFont,stock,edge,b.y+b.h-17,Menu.muted)
    else
        Glyph(item,b.x+3,b.y-1,32)
        rightText(smallFont,stock,b.x+b.w-7,b.y+5,color)
        local _,lines=bodyFont:getWrap(item.name,b.w-14)
        wrapped(#lines>2 and smallFont or bodyFont,item.name,b.x+7,b.y+25,b.w-14,color)
        if offer.credits and offer.materials then price=price..' / canje' end
        text(smallFont,price,b.x+7,b.y+b.h-20,available and Menu.sage or Menu.muted)
    end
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
            drawOffer(scene,l.offers[index],hovered,echo,l.compact)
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

local function drawSaleLabel(l,anchor,entry,label,color,progress)
    local x,y,w,h=bayRect(l,anchor,entry)
    local badgeW=smallFont:getWidth(label)+10
    local badgeH=smallFont:getHeight()+4
    local left=math.max(l.gridX,math.min(x+math.floor((w-badgeW)/2),l.bayX+l.bayW-gap-badgeW))
    local fitsInside=w>=badgeW+4 and h>=2*badgeH+8
    local top=fitsInside and y+2 or y-badgeH+2
    fill(left,top,badgeW,badgeH,Menu.plate)
    text(smallFont,label,left+5,top+1,color)
    fill(x,y+2,2,math.min(10,h/3),color)
    if progress then
        fill(x,y+h-6,w,6,Menu.plate)
        fill(x,y+h-5,w*progress,4,color)
    end
end

local function drawBayStack(stack,x,y,w,h,pitch,debit,focused)
    fill(x,y,w,h,debit and barterTile or selectedTile)
    local qty=stack.quantity or stack.data.quantity or 1
    local size=math.min(w,h,66)-4
    local iconX=x+(w-size)/2
    local iconY=y+(h-size)/2
    if qty>1 and h<pitch then iconY=y end
    if debit and w<pitch then
        -- The debit occupies the upper left and the stack count the lower right.
        size=16
        iconX,iconY=x+w-size,y+1
    end
    local rarity=InventoryUI:drawRarityIcon(iconX,iconY,size,stack)
    if debit then
        local take='−'..debit.taken
        fill(x,y,smallFont:getWidth(take)+5,smallFont:getHeight()+1,Menu.sage)
        text(smallFont,take,x+2,y,Menu.plate)
    end
    if qty>1 then rightText(smallFont,'×'..qty,x+w-3,y+h-smallFont:getHeight()-3,Menu.paper) end
    Menu.mark(x,y,w,h,rarity,focused)
end

local function drawCargo(scene,l,hovered,debits)
    local inv=scene.ship.inventory
    Menu.inventoryPanel(0,l.cargoY,l.catalogW,l.cargoH)
    text(smallFont,'ESQUEMAS',gap,l.cargoY+4,Menu.sage)
    local learned=scene.view.learned.kit_schematic
    local copies=count(inv,'kit_schematic')
    local label=learned and 'Esquema registrado' or (l.compact and 'Registrar esquema' or 'Registrar esquema de reparación')
    action(l.learn,'R',label,learned and '' or '×'..copies,not learned and copies>0,hovered)

    Menu.inventoryPanel(l.bayX,0,l.bayW,l.bottom)
    text(smallFont,'BODEGA',l.gridX,8,Menu.sage)
    text(smallFont,'Arrastra para organizar',l.gridX,24,Menu.muted)
    for cell=1,l.capacity do
        local x,y,w,h=CargoPanel.rect(l.gridX,l.gridY,l.pitch,l.columns,cell)
        fill(x,y,w,h,tile)
    end

    local mx,my=love.mouse.getPosition()
    local anchor,entry=focusedCargo(scene,l,mx,my)
    local drag=scene.drag
    if drag and drag.active then anchor,entry=drag.anchor,drag.entry end
    local used=0
    for slot,stack in pairs(inv.items) do
        local columns,rows=Grid.dimensions(stack)
        used=used+columns*rows
        local x,y,w,h=CargoPanel.rect(l.gridX,l.gridY,l.pitch,l.columns,slot,columns,rows)
        drawBayStack(stack,x,y,w,h,l.pitch,debits and debits[slot],stack==entry)
        if stack==entry then
            fill(x,y,2,h-4,gold)
        end
    end
    rightText(smallFont,('%d/%d'):format(used,l.capacity),l.bayX+l.bayW-gap,8,Menu.muted)

    local saleEntry=entry
    local receipt=scene.saleReceipt
    if receipt and love.timer.getTime()<receipt.expires and (not entry or entry==receipt.entry) then
        drawSaleLabel(l,receipt.anchor,receipt.entry,('Vendido · +%d cr'):format(receipt.price),gold,1)
        entry=receipt.entry
    elseif entry then
        local price=Merchant.salePrice(entry.data)
        local hold=scene.hold
        local progress=hold and hold.anchor==anchor and hold.entry==entry and math.min(1,hold.time/holdDuration)
        drawSaleLabel(l,anchor,entry,price and ('+%d cr'):format(price) or 'Sin tasar',price and gold or Menu.muted,progress)
    end
    if entry then
        local y=wrapped(bodyFont,entry.data.name,l.gridX,l.nameY,l.bayW-2*gap)
        local debit=debits and debits[anchor]
        if debit then text(smallFont,('Aporta %d al canje'):format(debit.taken),l.gridX,y+2,Menu.sage) end
    end
    local price=saleEntry and Merchant.salePrice(saleEntry.data)
    local sell=l.sell
    fill(sell.x,sell.y,sell.w,sell.h,price and Menu.steel or Menu.plate)
    if hovered==sell and price then fill(sell.x,sell.y+3,2,sell.h-6,gold) end
    text(smallFont,price and 'Mantén F o clic' or (saleEntry and 'Sin tasar' or 'Selecciona una pila'),sell.x+5,sell.y+2,Menu.muted)
    if price then text(smallFont,('Vender 1 · +%d cr'):format(price),sell.x+5,sell.y+17,Menu.paper) end
    if scene.hold and scene.hold.operation=='sell' then
        fill(sell.x,sell.y+sell.h-2,sell.w*scene.hold.time/holdDuration,2,gold)
    end
    if drag and drag.active then
        local move=landing(scene,l,mx,my)
        if move then
            local w,h=Grid.dimensions(drag.entry,move.rotated)
            local x,y,sw,sh=CargoPanel.rect(l.gridX,l.gridY,l.pitch,l.columns,move.target,w,h)
            Menu.mark(x,y,sw,sh,Menu.sage,true)
        end
        local x,y=(mx-l.ox)/l.scale,(my-l.oy)/l.scale
        InventoryUI:drawRarityIcon(x-21,y-21,42,drag.entry)
    end
end

local function drawPayment(scene,l,hovered,complete)
    local v=scene.view
    local offer=v.offers[scene.selected]
    local unlocked=not offer.schematic or v.learned[offer.schematic]
    local x,w=l.detailX+gap,l.detailW-2*gap
    local edge=x+w
    local y=(l.credits or l.materials).y-gap
    if l.materials then
        -- Work back from the payment controls so the cost stays beside the action.
        for i=#l.materialIds,1,-1 do
            local id=l.materialIds[i]
            local held,need=count(scene.ship.inventory,id),offer.materials[id]
            local amount=('%d / %d'):format(held,need)
            local width=w-bodyFont:getWidth(amount)-12
            local name=Items:getItem(id).name
            local _,lines=bodyFont:getWrap(name,width)
            y=y-#lines*bodyFont:getHeight()-3
            wrapped(bodyFont,name,x,y,width)
            rightText(bodyFont,amount,edge,y,held>=need and Menu.sage or gold)
        end
        y=y-20
        fill(x,y+3,3,smallFont:getHeight()-5,Menu.sage)
        text(smallFont,'PARA EL CANJE',x+7,y,Menu.sage)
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
        action(l.credits,'Mantén C','Comprar',inStock and value or 'Agotado',inStock and unlocked and shortfall<=0,hovered)
    end
    if l.materials then
        local status=not inStock and 'Agotado' or (not unlocked and 'Falta esquema' or (complete and 'Disponible' or 'Faltan materiales'))
        action(l.materials,'Mantén T','Canjear',status,inStock and unlocked and complete,hovered)
    end
    local hold=scene.hold
    local pending=hold and l[hold.operation]
    if pending and hold.operation~='sell' then
        fill(pending.x,pending.y+pending.h-3,pending.w*hold.time/holdDuration,3,Menu.sage)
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
    if item.category=='consumable' then size=math.min(sw,sh) end
    Menu.ink(item.rarity.color)
    Glyph(item,sx+(sw-size)/2,sy+(sh-size)/2,size)
    Menu.mark(sx,sy,sw,sh,item.rarity.color)
    local shape=columns*rows==1 and '1 celda' or ('%d × %d celdas'):format(columns,rows)
    text(bodyFont,shape,x+100,mid-bodyFont:getHeight(),Menu.paper)
    text(smallFont,'En bodega · '..owned,x+100,mid+2,Menu.muted)
end

local function drawDetail(scene,l,hovered,complete)
    local offer=scene.view.offers[scene.selected]
    local item=Items:getItem(offer.item)
    local x,y,w=l.detailX+gap,l.catalogY+gap,l.detailW-2*gap
    Menu.inventoryPanel(l.detailX,l.catalogY,l.detailW,l.bottom-l.catalogY)
    local paymentTop=drawPayment(scene,l,hovered,complete)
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
        for _,font in ipairs({smallFont,bodyFont,itemFont}) do font:setFilter('linear','linear') end
    end
    local l=layout(scene)
    local hovered=buttonAt(l,love.mouse.getPosition())
    local offer=scene.view.offers[scene.selected]
    local debits,complete
    if offer.materials and offer.remaining>0 then debits,complete=scene.ship.inventory:previewCargoCost(offer.materials) end
    g.push('all')
    g.translate(l.ox,l.oy)
    g.scale(l.scale)
    drawHeader(scene,l,hovered)
    drawCatalog(scene,l,hovered)
    drawCargo(scene,l,hovered,debits)
    drawDetail(scene,l,hovered,complete)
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
