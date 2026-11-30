-- Fixed oblique pose. Bake the rigid bodies separately so only the tow flexes.
local Art = {}
local bakeTowRock = require 'src.rendering.ships.merchant_tow_rock'
local Dust = require 'src.rendering.ships.merchant_dust'
local towRock, mineral, hull
local mineralColor = {.35,.73,.66}
local pose = {}
local g = love.graphics
local function ink(hex, alpha)
    g.setColor(math.floor(hex/65536)/255,math.floor(hex/256)%256/255,hex%256/255,alpha or 1)
end
local function face(color,...)
    ink(color)
    g.polygon('fill',...)
end
local function oval(color,x,y,w,h)
    ink(color)
    g.ellipse('fill',x,y,w,h,24)
end
local function line(color,...)
    ink(color)
    g.line(...)
end
local function bake(w,h,x,y,paint)
    local canvas=g.newCanvas(w,h,{dpiscale=1})
    g.push('all')
    g.setCanvas(canvas)
    g.origin()
    g.setShader()
    g.setScissor()
    g.clear(0,0,0,0)
    g.translate(x,y)
    g.setLineStyle('rough')
    g.setLineWidth(1)
    paint()
    g.pop()
    -- A display-mode change clears canvases. Keep the finished hull as a reloadable sprite.
    local pixels=canvas:newImageData()
    local sprite=g.newImage(pixels)
    sprite:setFilter('nearest','nearest')
    pixels:release()
    canvas:release()
    return sprite
end

local function paintHull()
    -- A nearer sidewall under the yellow barrel and an exposed lateral truss.
    face(0x181f2a,-47,-12,-35,-19,18,-12,33,0,20,20,-37,12,-48,5)
    face(0x56616a,-45,-12,-35,-19,17,-12,26,-6,-35,-7)
    face(0xb79743,-40,-12,-34,-17,13,-11,18,-5,-37,-8)
    face(0xd6be63,-34,-16,-13,-14,-16,-8,-37,-10)
    face(0xb86d38,-10,-13,11,-10,15,-5,-12,-8)
    face(0x967630,-38,3,16,9,17,16,-34,10)
    for i=0,5 do
        local x=-37+i*8
        local y=-7+i
        line(0x849394,x,y,x+8,y+8,x+8,y+1)
        line(0x434a44,x,y+10,x-2,y+16)
    end
    -- Tow collar, inspection hatch and raised service rail on the far deck.
    face(0x424952,-47,-11,-43,-14,-39,-12,-40,7,-44,9,-48,5)
    line(0x8c9391,-45,-10,-46,4)
    face(0x343b40,-31,-15,-22,-14,-24,-10,-33,-11)
    line(0x91968d,-30,-14,-25,-13)
    line(0xd2d2b7,-36,-18,10,-13)
    line(0x707b80,-35,-19,-32,-22,6,-17,9,-13)
    for x=-28,4,8 do
        local y=-21+(x+28)*.125
        line(0x96a399,x,y,x+3,y+4)
    end
    face(0x8e5531,-32,6,-24,7,-22,11,-34,9)
    line(0xc8b47a,-19,-15,-21,-9)
    line(0x3a414c,-15,13,-13,18,0,20,4,15)
    line(0x77838c,-12,16,-1,18)
    for _,side in ipairs({-1,1}) do
        local function wing(c,...)
            local p={...}
            for i=2,#p,2 do p[i]=p[i]*side end
            face(c,unpack(p))
        end
        wing(0x323b46,18,4,40,4,35,21,19,39,-9,57,-14,57,5,34)
        wing(side<0 and 0xbec3ba or 0x889299,17,5,37,5,32,20,16,39,-13,56,7,33)
        wing(side<0 and 0xe2e1d1 or 0xbac2bd,18,5,24,7,15,28,-10,53,7,32)
        line(0x505962,19,side*24,27,side*26)
        line(0x505962,5,side*40,12,side*42)
        wing(0x333e48,17,9,23,14,2,29,-8,31,-11,25,8,12)
        wing(0x748189,15,10,18,14,-7,29,-10,25)
        for i=0,2 do
            line(0x252e39,-5+i*5,side*(23-i*3),-2+i*5,side*(29-i*3))
        end
        line(0x718087,-6,side*25,4,side*19)
        line(0xd0cec0,10,side*35,14,side*36)
    end
    oval(0x343c47,24,1,19,18)
    oval(0x9da7a6,23,-2,17,16)
    oval(0x59646b,17,0,9,11)
    for i=0,11 do
        local a=i*math.pi/6
        line(0xadb2ab,17+6*math.cos(a),8*math.sin(a),17+8*math.cos(a+.12),10*math.sin(a+.12))
    end
    oval(0x212935,18,0,6,8)
    oval(0x829294,18,-1,3,5)
    oval(0xcdd1c4,37,2,10,14)
    oval(0x313c4a,39,3,9,12)
    oval(0x50657a,40,3,7,10)
    oval(0x202947,41,3,5,8)
    oval(0x555ea0,42,4,3,5)
    oval(0x9cc2ec,43,5,2,2)
end

function Art.preload()
    if hull then return end
    Dust.preload()
    towRock,mineral=bakeTowRock()
    hull=bake(104,124,52,62,paintHull)
end

local function towPose(braking,age,time)
    local coast, swing, angle = 0,0,0
    if braking>0 then
        local p = 1-braking
        coast = -18*braking+8*p*p
        swing = -14*braking-9*math.sin(math.pi*p)+5*p*p
        angle = -.09*braking+.07*math.sin(math.pi*p)+.045*p*p
    elseif age and age<3 then
        local decay = math.exp(-2.35*age)
        coast = decay*(8*math.cos(2.7*age)+22*math.sin(2.7*age))
        swing = decay*(5*math.cos(2.4*age)+4*math.sin(2.4*age))
        angle = decay*(.045*math.cos(2.7*age)+.06*math.sin(2.7*age))
    end
    pose.x,pose.y=-257+coast,-53+swing+math.sin(time*.42)*1.3
    pose.angle,pose.cos,pose.sin=angle,math.cos(angle),math.sin(angle)
    pose.pocketX=pose.x+mineral.x*pose.cos-mineral.y*pose.sin
    pose.pocketY=pose.y+mineral.x*pose.sin+mineral.y*pose.cos
    return math.max(0,coast)*.63
end

local function brakeJets(braking)
    if braking<=0 then return end
    local burn=math.sin(math.pi*braking)
    for side=-1,1,2 do
        local power=burn*(1+side*(braking-.45)*.65)
        local x,y=32,side*13
        local tipX,tipY=x+23*power,y+side*13*power
        g.setColor(.32,.57,.85,.42*power)
        g.polygon('fill',x-3,y-3,tipX-3,tipY-1,tipX,tipY,tipX-6,tipY+2,x-3,y+3)
        g.setColor(.68,.86,.95,.83*power)
        g.polygon('fill',x-2,y-1,x+12*power,y+side*6*power,x-2,y+2)
    end
end

local function cableWave(along,age)
    if not age then return 0 end
    local t=(age+.14-(1-along)*.44)/.28
    if t<=0 or t>=1 then return 0 end
    return 7*math.sin(math.pi*t)^2
end

function Art.draw(x,y,scale,time,signal,camera,deferForeground)
    if camera then
        local view=camera:getFrustum()
        if x+220*scale < view.rawLeft or x-530*scale > view.rawRight
            or y+220*scale < view.rawTop or y-265*scale > view.rawBottom then return end
    end
    Art.preload()
    time=time or 0
    local braking=signal and signal.braking or 0
    local age=signal and signal.stoppedFor
    local opacity=math.min(1,(1-braking)*12)
    local slack=towPose(braking,age,time)
    local firstSag=.40*slack+cableWave(.18,age)
    local midSag=slack+cableWave(.43,age)
    local lastSag=.67*slack+cableWave(.73,age)
    local bank=.26*braking*braking-.12*math.sin(math.pi*braking)
    local hc,hs=math.cos(bank),math.sin(bank)
    local glint=signal and Dust.charge(age) or 0
    local active=false
    if glint>0 then
        local eyeX=camera and math.max(-.12,math.min(.12,(camera.x-x+145*scale)/(scale*1600))) or 0
        local eyeY=camera and math.max(-.09,math.min(.09,(camera.y-y+32*scale)/(scale*1600))) or 0
        active=Dust.prepare(pose,mineral,hull,age,time,eyeX,eyeY)
    end
    g.push('all')
    g.translate(x,y)
    g.scale(scale)
    if active then Dust.layer(false,pose) end
    g.setLineStyle('rough')
    g.setLineWidth(1)
    -- Fan the lines from individual hardpoints. Both cable ends inherit
    -- the pose of their own body; only the middle span sags.
    for i=0,8 do
        local t=i/8
        local rx,ry=91-23*math.abs(2*t-1),-40+89*t
        local ax=pose.x+rx*pose.cos-ry*pose.sin
        local ay=pose.y+rx*pose.sin+ry*pose.cos
        local socket=-12+t*20
        local bx,by=-43*hc-socket*hs,-43*hs+socket*hc
        local dx,dy=bx-ax,by-ay
        local bend=math.sin(i*2.3)*(1-.55*braking)
        ink(i%3==0 and 0x81909c or 0x48546a, opacity)
        g.line(ax,ay,ax+.18*dx,ay+.16*dy+5*bend+firstSag,
            ax+.43*dx,ay+.43*dy+6*bend+midSag,ax+.73*dx,ay+.75*dy+4*bend+lastSag,bx,by)
    end
    g.setColor(1,1,1,opacity)
    g.draw(towRock,pose.x,pose.y,pose.angle,1,1,128,112)
    if glint>0 then
        Dust.drawSeam(pose,mineral,age,glint)
    end
    g.push()
    g.rotate(bank)
    brakeJets(braking)
    g.setColor(1,1,1,opacity)
    g.draw(hull,0,0,0,1,1,52,62)
    g.pop()
    if active and not deferForeground then Dust.layer(true,pose) end
    g.pop()
    if glint>0 then
        local light={x=x+pose.pocketX*scale,y=y+pose.pocketY*scale,color=mineralColor,power=.61*glint,range=120*scale}
        if active and deferForeground then
            return light,{x=x,y=y,scale=scale,pocketX=pose.pocketX,pocketY=pose.pocketY}
        end
        return light
    end
end

-- Draw this half after a player crossing the cloud and before the HUD.
function Art.foreground(layer)
    g.push('all')
    g.translate(layer.x,layer.y)
    g.scale(layer.scale)
    Dust.layer(true,layer)
    g.pop()
end
return Art
