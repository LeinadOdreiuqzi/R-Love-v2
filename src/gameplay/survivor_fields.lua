local Sight = require 'src.entities.combat_sight'
local Fields = {}
Fields.__index = Fields

Fields.cards = {
    {id='corona',name='Corona de inducción',max=3,detail='Los rotores orbitales dañan al contacto.',
        levels={'Un rotor barre el espacio alrededor de la nave.','Un segundo rotor cubre el lado opuesto.','Tres rotores dividen la órbita en tercios.'}},
    {id='wake',name='Costura de fase',max=3,detail='Tu recorrido deja una estela cortante.',
        levels={'Al moverte dejas una estela que corta durante 1,6 s.','La estela se ensancha y dura 2,1 s.','El corte gana anchura y permanece 2,6 s.'}}
}
function Fields.new()
    return setmetatable({time=0,angle=0,nodes={},trail={},pulseIn=0,flash=0},Fields)
end

local function nearLine(line,s,radius)
    return Sight.intersects(line.x,line.y,line.tx,line.ty,s.x,s.y,radius+(s.size or 16))
end

function Fields:orbit(d,p,dt,rank)
    self.angle=(self.angle+dt*2.9/d.stats.cooldown)%(2*math.pi)
    local radius=76*d.stats.area
    for i=1,rank do
        local angle=self.angle+2*math.pi*(i-1)/rank
        local node=self.nodes[i] or {}
        node.angle=angle
        node.x,node.y=p.x+math.cos(angle)*radius,p.y+math.sin(angle)*radius
        self.nodes[i]=node
    end
    for i,node in ipairs(self.nodes) do
        local nextNode=self.nodes[i%rank+1]
        node.tx,node.ty=nextNode.x,nextNode.y
    end
end

function Fields:layTrail(d,p,dt,rank)
    local trail=self.trail
    while trail[1] and trail[1].expires<=self.time do table.remove(trail,1) end
    if p~=self.pilot or (p.x-self.lastX)^2+(p.y-self.lastY)^2>(1800*dt)^2 then
        self.pilot,self.anchorX,self.anchorY=p,p.x,p.y
    elseif (p.x-self.anchorX)^2+(p.y-self.anchorY)^2>=24^2 then
        local life=(1.1+.5*rank)*d.stats.duration
        trail[#trail+1]={x=self.anchorX,y=self.anchorY,tx=p.x,ty=p.y,expires=self.time+life}
        self.anchorX,self.anchorY=p.x,p.y
    end
    self.lastX,self.lastY=p.x,p.y
    self.width=(5+3*rank)*d.stats.area
    self.flash=math.max(0,self.flash-dt)
    self.pulseIn=self.pulseIn-dt
    local pulse=d.ranks.resonance and trail[1] and self.pulseIn<=0
    if pulse then self.flash,self.pulseIn=.24,1.45*d.stats.cooldown end
    return pulse
end

-- Rotors and trails use the same contact geometry for hulls and breakable beacons.
function Fields:contactDamage(d,target,pulse)
    local damage=0
    local interval=.46*d.stats.cooldown
    if self.time>=(target.nextCoronaHit or 0) then
        local reach=13*d.stats.area+(target.size or 16)
        for _,node in ipairs(self.nodes) do
            if (node.x-target.x)^2+(node.y-target.y)^2<=reach^2
                or (d.ranks.cage and nearLine(node,target,4*d.stats.area)) then
                damage=d.ranks.cage and 48 or 16
                target.nextCoronaHit=self.time+interval
                node.flashUntil=self.time+.12
                break
            end
        end
    end
    local canCut=self.time>=(target.nextWakeHit or 0)
    for _,line in ipairs(self.trail) do
        if not canCut and not pulse then break end
        if canCut and nearLine(line,target,self.width) then
            damage=damage+12+d.ranks.wake*2
            line.flashUntil=self.time+.12
            target.nextWakeHit=self.time+interval
            canCut=false
        end
        if pulse and nearLine(line,target,self.width+32*d.stats.area) then
            damage=damage+18
            pulse=false
        end
    end
    return damage*d.stats.might
end

function Fields:update(d,p,dt)
    if not d.ranks.corona and not d.ranks.wake then return end
    self.time=self.time+dt
    if d.ranks.corona then self:orbit(d,p,dt,d.ranks.corona) end
    local pulse=d.ranks.wake and self:layTrail(d,p,dt,d.ranks.wake)
    for _,s in ipairs(d.enemies) do
        local damage=self:contactDamage(d,s,pulse)
        if damage>0 then s:takeDamage(damage,d.player,'energy') end
    end
    for i=#d.supplies.beacons,1,-1 do
        local damage=self:contactDamage(d,d.supplies.beacons[i],pulse)
        if damage>0 then d.supplies:damage(i,damage,d.stats.luck) end
    end
end

function Fields:draw(d)
    local g=love.graphics
    for _,line in ipairs(self.trail) do
        local fade=math.min(1,(line.expires-self.time)*4)
        g.setColor(.36,.88,.79,.18*fade)
        g.setLineWidth(2*self.width)
        g.line(line.x,line.y,line.tx,line.ty)
        if self.flash>0 then
            g.setColor(.51,1,.91,.17*self.flash/.24*fade)
            g.setLineWidth(2*(self.width+32*d.stats.area))
            g.line(line.x,line.y,line.tx,line.ty)
        end
        local struck=(line.flashUntil or 0)>self.time
        g.setColor(struck and 1 or .50,1,.86,.88*fade)
        g.setLineWidth(2)
        g.line(line.x,line.y,line.tx,line.ty)
    end
    for _,node in ipairs(self.nodes) do
        if d.ranks.cage then
            g.setLineWidth(3)
            g.setColor(.77,.62,1,.78)
            g.line(node.x,node.y,node.tx,node.ty)
        end
        local r=13*d.stats.area
        local p=d.player:getActiveEntity()
        g.setLineWidth(3)
        g.setColor(.74,.58,1,.52)
        g.arc('line','open',p.x,p.y,76*d.stats.area,node.angle-.44,node.angle,8)
        local struck=(node.flashUntil or 0)>self.time
        g.setColor(struck and .94 or .27,struck and .81 or .16,struck and 1 or .45)
        g.circle('fill',node.x,node.y,r,6)
        g.setLineWidth(2)
        g.setColor(.87,.75,1)
        g.circle('line',node.x,node.y,r,6)
        g.circle('fill',node.x,node.y,r*.35,4)
    end
    g.setLineWidth(1)
end
return Fields
