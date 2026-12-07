local Map = require 'src.maps.map'
local World = require 'src.core.world'
local Phase = require 'src.gameplay.phase_system'
local Sight = require 'src.entities.combat_sight'
local Seed = require 'src.utils.seed_system'
local VFX = require 'src.physics.projectiles.projectile_vfx'
local Supplies = {}
Supplies.__index = Supplies

Supplies.types = {
    repair = {name='Reparación', detail='+30 de casco', color={.49,1,.63}},
    magnet = {name='Imán tractor', detail='Atrae la experiencia y las utilidades sueltas', color={.47,.81,1}},
    stasis = {name='Estasis', detail='Inmoviliza las naves comunes durante 5 s', color={.66,.65,1}},
    pulse = {name='Pulso de choque', detail='90 de daño en un radio de 360', color={1,.66,.34}}
}
local function squared(a,b)
    return (a.x-b.x)^2+(a.y-b.y)^2
end

local maxNearby=10
local safeRadius=30 -- includes the beacon's animated halo

function Supplies.new(seed)
    return setmetatable({rng=love.math.newRandomGenerator(Seed.toNumeric(seed..'/supplies')),
        sites={}, beacons={}, pickups={}, serial=0, elapsed=0, frozen=0, noticeTime=0},Supplies)
end

-- Stream previously encountered objects; the terrain does not decide their locations.
function Supplies:refresh(p,camera)
    local radius=math.max(1800,1.6*math.max(camera.screenWidth,camera.screenHeight)/camera.zoom)
    local beacons,pickups={},{}
    for _,site in pairs(self.sites) do
        if (site.drop and site.drop.attracted) or squared(p,site.drop or site)<=radius^2 then
            if site.drop then pickups[#pickups+1]=site.drop
            else beacons[#beacons+1]=site end
        end
    end
    self.beacons,self.pickups=beacons,pickups
end

function Supplies:place(p,camera,heading)
    local f=camera:updateFrustum(0)
    -- Circumscribe the padded viewport with an ellipse. The final bounds check
    -- also accounts for the camera lagging behind the pilot in a turn.
    local padding=safeRadius+(36+(camera.shakeIntensity or 0))/camera.zoom
    local rx=(camera.screenWidth/(2*camera.zoom)+padding)*math.sqrt(2)
    local ry=(camera.screenHeight/(2*camera.zoom)+padding)*math.sqrt(2)
    local stride=Phase.config.chunkAlignment.chunkStride
    for _=1,8 do
        local angle=heading+(self.rng:random()-self.rng:random())*1.42
        local nx,ny=math.cos(angle),math.sin(angle)
        local radius=1/math.sqrt((nx/rx)^2+(ny/ry)^2)
        local x,y=p.x+radius*nx,p.y+radius*ny
        local outside=x<f.left-padding or x>f.right+padding or y<f.top-padding or y>f.bottom+padding
        local cx,cy=Phase.clampPlayerToCurrentPhase(x,y)
        if outside and cx==x and cy==y then
            local point={x=x,y=y}
            local clear=not self:target(point,240)
            for _,drop in ipairs(self.pickups) do
                if squared(point,drop)<240^2 then clear=false; break end
            end
            local chunk=clear and Map.getChunkNonBlocking(math.floor(x/stride),math.floor(y/stride))
            if chunk and chunk.status=='complete' and Sight.clear({x=x-46,y=y},x+46,y)
                and Sight.clear({x=x,y=y-46},x,y+46) then
                self.serial=self.serial+1
                local beacon={site=self.serial,x=x,y=y,hp=18,roll=self.rng:random()}
                self.sites[beacon.site]=beacon
                self.beacons[#self.beacons+1]=beacon
                return true
            end
        end
    end
end

function Supplies:advance(p,dt,luck)
    local camera=World.getCamera()
    local jump=self.entity==p and (p.x-self.lastX)^2+(p.y-self.lastY)^2>(1800*dt)^2
    self.lastX,self.lastY=p.x,p.y
    if self.entity~=p or jump then
        self.entity,self.elapsed=p,0
        self.sampleX,self.sampleY=p.x,p.y
        self.originX,self.originY=p.x,p.y
        self:refresh(p,camera)
        return
    end
    self.elapsed=self.elapsed+dt
    if self.elapsed<1-1e-7 then return end
    self.elapsed=0
    local dx,dy=p.x-self.sampleX,p.y-self.sampleY
    self.sampleX,self.sampleY=p.x,p.y
    self:refresh(p,camera)
    if dx*dx+dy*dy<1 or (p.x-self.originX)^2+(p.y-self.originY)^2<180^2 then return end
    if #self.beacons<maxNearby and self.rng:random()<math.min(.5,.10*luck) then
        if self:place(p,camera,math.atan2(dy,dx)) then self.originX,self.originY=p.x,p.y end
    end
end

function Supplies:damage(index,damage,luck)
    local beacon=self.beacons[index]
    beacon.hp=math.max(0,beacon.hp-damage)
    if beacon.hp>0 then return end
    table.remove(self.beacons,index)
    -- The drop roll belongs to this beacon for its entire lifetime.
    local kind='stasis'
    if beacon.roll>=.05 then
        local roll=((beacon.roll-.05)/.95)^(1/math.max(1,luck or 1))
        kind=roll<.45 and 'repair' or roll<.78 and 'magnet' or 'pulse'
    end
    beacon.drop={site=beacon.site,kind=kind,x=beacon.x,y=beacon.y}
    self.pickups[#self.pickups+1]=beacon.drop
end

function Supplies:apply(d,kind)
    local p=d.player:getActiveEntity()
    if kind=='repair' then
        d.player.stats:heal(30)
    elseif kind=='magnet' then
        for _,gem in ipairs(d.gems) do gem.attracted=true end
        for _,core in ipairs(d.cores) do core.attracted=true end
        for _,site in pairs(self.sites) do
            if site.drop then site.drop.attracted=true end
        end
        self.refreshPickups=true
    elseif kind=='stasis' then
        self.frozen=5
    elseif kind=='pulse' then
        for _,s in ipairs(d.enemies) do
            if squared(s,p)<=360^2 then s:takeDamage(90,d.player) end
        end
    end
    VFX.pulse(d.player,kind=='pulse' and 360 or 56,self.types[kind].color,p)
    self.notice,self.noticeTime=kind,2
end

function Supplies:update(d,dt)
    local p=d.player:getActiveEntity()
    self:advance(p,dt,d.stats.luck)
    self.frozen=math.max(0,self.frozen-dt)
    self.noticeTime=math.max(0,self.noticeTime-dt)
    for i=#self.pickups,1,-1 do
        local item=self.pickups[i]
        local dist=squared(item,p)
        if item.attracted and dist>0 then
            local fraction=math.min(1,680*dt/math.sqrt(dist))
            item.x,item.y=item.x+(p.x-item.x)*fraction,item.y+(p.y-item.y)*fraction
            dist=squared(item,p)
        end
        if dist<=((p.size or 12)+16)^2 then
            self:apply(d,item.kind)
            if item.site then self.sites[item.site]=nil end
            table.remove(self.pickups,i)
        end
    end
    if self.refreshPickups then
        self:refresh(p,World.getCamera())
        self.refreshPickups=false
    end
end

function Supplies:target(player,range)
    local target,best=nil,range^2
    for _,b in ipairs(self.beacons) do
        local distance=squared(b,player)
        if distance<best then target,best=b,distance end
    end
    return target
end
return Supplies
