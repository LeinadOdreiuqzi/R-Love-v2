local World = require 'src.core.world'
local Sight = require 'src.entities.combat_sight'
local Tactics = {}

local function onScreen(ship)
    local f=World.getCamera():getFrustum(0)
    return ship.x>=f.rawLeft and ship.x<=f.rawRight and ship.y>=f.rawTop and ship.y<=f.rawBottom
end

local function recover(ship,seconds)
    ship.maneuver={phase='recover',left=seconds}
end

local function striker(d,s,p,dt,angle,speed,distance)
    local m=s.maneuver
    if m then
        m.left=m.left-dt
        if m.phase=='warning' then
            if m.left<=0 then m.phase,m.left='dash',.53 end
            return m.angle,0,true
        elseif m.phase=='dash' then
            if m.left>0 then return m.angle,470,true end
            recover(s,.60)
        elseif m.left<=0 then s.maneuver=nil end
        return angle,speed*.26
    end
    if not s.disarmed and distance<=255 and distance>45 and d.run.time>=s.readyAt
        and d.run.time>=d.nextCharge and onScreen(s) and Sight.clear(s,p.x,p.y) then
        angle=math.atan2(p.y-s.y,p.x-s.x)
        s.maneuver={phase='warning',angle=angle,left=.32,duration=.32}
        s.readyAt=d.run.time+4.2
        d.nextCharge=d.run.time+.48
        return angle,0,true
    end
    return angle+.28*math.sin(d.run.time*2+s.waveOffset),speed
end

-- Clip the flight once on launch. Solids stay fixed during the bolt's short life.
local function flightRange(s,nx,ny)
    local lo,hi=0,550
    if Sight.clear(s,s.x+nx*hi,s.y+ny*hi) then return hi end
    for _=1,8 do
        local mid=(lo+hi)/2
        if Sight.clear(s,s.x+nx*mid,s.y+ny*mid) then lo=mid else hi=mid end
    end
    return lo
end

local boltSpeed=250
local function artillery(d,s,p,dt,angle,speed,distance,damage)
    local heading=math.atan2(p.y-s.y,p.x-s.x)
    s.gunHeading=heading
    s.muzzleTime=math.max(0,(s.muzzleTime or 0)-dt)
    if not s.disarmed and distance<460 and distance>150 and d.run.time>=s.readyAt
        and d.run.time>=d.nextVolley and #d.hostileBolts<16 and onScreen(s) and Sight.clear(s,p.x,p.y) then
        local lead=d.course.forward and math.min(95,d.course.speed*distance/boltSpeed*.65) or 0
        local tx,ty=p.x+(d.course.nx or 0)*lead,p.y+(d.course.ny or 0)*lead
        heading=math.atan2(ty-s.y,tx-s.x)
        local nx,ny=math.cos(heading),math.sin(heading)
        local muzzle=s.size+4
        local range=flightRange(s,nx,ny)-muzzle
        if range>0 then
            d.hostileBolts[#d.hostileBolts+1]={x=s.x+muzzle*nx,y=s.y+muzzle*ny,nx=nx,ny=ny,
                remaining=range,damage=damage,source=s}
            s.gunHeading,s.muzzleTime,s.muzzleHeading=heading,.13,heading
        end
        s.readyAt=d.run.time+2.1+s.waveOffset*.16
        d.nextVolley=d.run.time+.42
    end
    if distance>370 then return angle,speed end
    if distance<185 then return angle+math.pi,speed end
    local orbit=s.waveOffset<math.pi and 1 or -1
    return angle+orbit*math.pi/2,speed
end

function Tactics.updateBolts(d,p,dt)
    if d.supplies.frozen>0 then return end
    for i=#d.hostileBolts,1,-1 do
        local b=d.hostileBolts[i]
        local step=math.min(b.remaining,dt*boltSpeed)
        local x,y=b.x+b.nx*step,b.y+b.ny*step
        local hit=Sight.intersects(b.x,b.y,x,y,p.x,p.y,(p.size or 12)+4)
        b.x,b.y,b.remaining=x,y,b.remaining-step
        if hit or b.remaining<=0 then table.remove(d.hostileBolts,i) end
        if hit then
            d.player:takeDamage(b.damage,b.source)
            if d.run.defeat then return end
        end
    end
end

function Tactics.steer(d,s,p,dt,angle,speed,distance,damage)
    if s.hordeKind=='striker' then return striker(d,s,p,dt,angle,speed,distance) end
    if s.hordeKind=='guard' then return artillery(d,s,p,dt,angle,speed,distance,damage) end
    if s.hordeKind=='scout' and distance<480 then
        local phase=d.run.time*2.8+s.waveOffset
        local weave=math.min(1,distance/110)
        return angle+.52*math.sin(phase)*weave,speed*(1.1+.23*math.cos(phase))
    end
    if s.hordeKind=='wing' then
        s.flightTime=s.flightTime+dt
        return s.passAngle,speed,true
    end
    return angle,speed
end

-- A whole flight crosses parallel lanes. Turn the actual entry side inward,
-- including near a phase boundary where the preferred side may not be available.
function Tactics.launchWing(s,side)
    local angles={[0]=0,math.pi,math.pi/2,-math.pi/2}
    s.passAngle=angles[side]
    s.flightTime=0
end

return Tactics
