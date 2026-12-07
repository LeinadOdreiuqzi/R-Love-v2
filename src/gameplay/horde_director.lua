local World = require 'src.core.world'
local Naves = require 'src.entities.naves'
local Weapons = require 'src.entities.weapon_system'
local Items = require 'src.item_systems.item_system'
local Biomes = require 'src.maps.biome_system'
local Phase = require 'src.gameplay.phase_system'
local Seed = require 'src.utils.seed_system'

local Schedule = require 'src.gameplay.survivor_encounters'
local Stats = require 'src.gameplay.survivor_stats'
local Tactics = require 'src.gameplay.survivor_tactics'
local Fields = require 'src.gameplay.survivor_fields'
local TacticalArt = require 'src.rendering.ships.tactical_pixel_art'
local InterceptorArt = require 'src.rendering.ships.interceptor_pixel_art'
local Course = require 'src.gameplay.survivor_course'
local Supplies = require 'src.gameplay.survivor_supplies'
local Hordes = {}
Hordes.__index = Hordes
Hordes.duration = Schedule.duration

local hulls = {
    carrier = {ship='GUNSHIP', hp=420, speed=118, damage=16, xp=14},
    hangar = {ship='SENTINEL', hp=74, speed=0, damage=0, xp=3},
    scout = {ship = 'FIGHTER', hp = 28, speed = 112, damage = 12, xp = 2},
    striker = {ship = 'INTERCEPTOR', hp = 38, speed = 158, damage = 9, xp = 3},
    guard = {ship = 'SENTINEL', hp = 80, speed = 103, damage = 20, xp = 5},
    wing = {ship = 'INTERCEPTOR', hp = 25, speed = 245, damage = 13, xp = 1},
    elite = {ship = 'GUNSHIP', hp = 270, speed = 105, damage = 25, xp = 22},
    boss = {ship = 'ECLIPSE', hp = 1850, speed = 135, damage = 32, xp = 0}
}
local BT = Biomes.BiomeType
local regional = {
    [BT.DEEP_SPACE] = 'scout', [BT.NEBULA_FIELD] = 'striker', [BT.ASTEROID_BELT] = 'guard',
    [BT.GRAVITY_ANOMALY] = 'striker', [BT.RADIOACTIVE_ZONE] = 'scout', [BT.ANCIENT_RUINS] = 'guard'
}
local Arsenal=require 'src.gameplay.survivor_arsenal'
local upgrades,evolutions=Arsenal.upgrades,Arsenal.recipes
Hordes.upgrades=upgrades
function Hordes:recipeFor(id)
    for _,recipe in ipairs(evolutions) do
        if id==recipe.base or id==recipe.passive or id==recipe.id then return recipe end
    end
end
local bounty = {id='bounty', name='Prima de servicio', detail='Obtén 25 créditos de vuelo.'}

local function mount(player, id, cycle)
    local weapon = assert(Items:createItem(id))
    if id=='swarm_micro_missiles' or id=='valkyrie_storm_swarm' then
        weapon.survivorSeeker=true
        weapon.homingStrength=weapon.homingStrength*5
    end
    weapon.fireRate = weapon.fireRate * (1 + .15 * cycle)
    return Weapons:new(player, weapon)
end

-- Pick an opening near a belt margin when this seed has one in the initial phase.
function Hordes.startSector()
    local best, sectorX, sectorY = 0, 0, 0
    for cy = -3,3 do
        for cx = -3,3 do
            local blend = Biomes.sampleBiomeBlend(cx+.5,cy+.5)
            local score = math.min(blend.weights[BT.DEEP_SPACE],blend.weights[BT.ASTEROID_BELT])
            if score > best then best,sectorX,sectorY = score,cx,cy end
        end
    end
    return sectorX,sectorY
end

function Hordes.new(run, player, sealed)
    player.hordePilot = true
    player.survivorStats = Stats.new()
    player.survivorStats.seal = sealed and 0 or 1
    player.weaponSystem.simTime, player.weaponSystem.lastShotTime = 0, -math.huge
    return setmetatable({
        fields=Fields.new(), hostileBolts={}, course=Course.new(), supplies=Supplies.new(run.seed), waveIndex=0, events=Schedule.timeline(run.seed), cores={}, nextEvent=1, nextCharge=0, nextVolley=0,
        run = run, player = player, enemies = {}, gems = {}, ranks = {}, kills = 0,
        mounts = {mount(player, 'arc_tesla_emitter', 0)}, level = 1, xp = 0, threshold = 6,
        stats = player.survivorStats, excluded = sealed and {[sealed]=true} or {}, sealed = sealed, feverLeft = 0, nextWave = 0, contactDelay = 0,
        rng = run:getRNG(), draftRng = love.math.newRandomGenerator(Seed.toNumeric(run.seed .. '/upgrades'))
    }, Hordes)
end

function Hordes:offer()
    if self.choices or self.run.defeat or self.victory or self.xp < self.threshold then return end
    self.xp = self.xp - self.threshold
    self.level = self.level + 1
    local gained = self.level - 1
    -- Earlier specialization, with the original curve restored from level 13 onward.
    local discount=math.min(gained,math.max(0,12-gained))*(2+.55*gained)
    self.threshold=math.ceil(6+gained*4+gained*gained-discount)
    self:deal()
end

function Hordes:deal(previous)
    local pool, choices, repeats = {}, {}, {}
    local count = 3
    if self.stats.luck > 1 and self.draftRng:random() < math.min(.7,self.stats.luck-1) then count = 4 end
    for _, card in ipairs(upgrades) do
        if not self.excluded[card.id] and (self.ranks[card.id] or 0) < card.max then
            local deck = previous and previous[card.id] and repeats or pool
            deck[#deck+1] = card
        end
    end
    if self.level==2 and not previous and #choices==0 then
        local fields={}
        for i,card in ipairs(pool) do
            if card.levels then fields[#fields+1]=i end
        end
        if #fields>0 then choices[1]=table.remove(pool,fields[self.draftRng:random(#fields)]) end
    end
    for _,deck in ipairs({pool,repeats}) do
        while #choices < count and #deck > 0 do
            choices[#choices+1] = Arsenal.draw(deck,self.ranks,self.draftRng)
        end
    end
    if #choices==0 then choices[1]=bounty end
    self.choices = choices
end

function Hordes:openCore()
    local choices={}
    for _,recipe in ipairs(evolutions) do
        if Arsenal.ready(recipe,self.ranks) and not self.excluded[recipe.id] then choices[#choices+1]=recipe end
    end
    if #choices==0 then
        for _,card in ipairs(upgrades) do
            if Arsenal.equipped(card.id,self.ranks) and not self.excluded[card.id]
                and (self.ranks[card.id] or 0)<card.max then choices[#choices+1]=card end
        end
    end
    if #choices==0 then choices[1]=bounty end
    self.coreDraft,self.choices=true,choices
end

function Hordes:draftAction(action,index)
    if not self.choices or self.coreDraft then return false end
    local sv,card = self.stats,self.choices[index]
    if action=='banish' and (not card or not (card.max or card.base)) then return false end
    if action~='reroll' and action~='skip' and action~='banish' then return false end
    if sv[action] > 0 then
        if self.draftRng:random() >= sv.preserve then sv[action] = sv[action]-1 end
    elseif action=='reroll' and self.run.resources.credits >= 25 then
        self.run:spendCredits(25)
    else return false end
    if action=='skip' then
        self.xp = self.xp + math.floor(self.threshold*.25)
        self.choices = nil
        self:offer()
    else
        local previous={}
        if action=='banish' then self.excluded[card.id]=true end
        for _,item in ipairs(self.choices) do previous[item.id]=true end
        self:deal(previous)
    end
    return true
end

function Hordes:choose(index)
    local card = self.choices and self.choices[index]
    if not card then return end
    local id, p = card.id, self.player
    if card.max or card.base then self.ranks[id]=(self.ranks[id] or 0)+1 end
    if card.bonus then
        Stats.apply(p,card.bonus)
    elseif id == 'tesla' then
        local w = self.mounts[1].currentWeapon
        w.chainArc = w.chainArc + 1
        w.damage.min, w.damage.max = w.damage.min + 5, w.damage.max + 5
    elseif id == 'missiles' then
        self.mounts[2] = mount(p, 'swarm_micro_missiles', self.ranks.cycle or 0)
    elseif card.result then
        for i=#self.mounts,1,-1 do
            for _,ingredient in ipairs(card.mounts) do
                if self.mounts[i].currentWeapon.id==ingredient then table.remove(self.mounts,i); break end
            end
        end
        self.mounts[#self.mounts+1]=mount(p,card.result,self.ranks.cycle or 0)
    elseif id == 'guns' then
        p.weaponSystem:upgradeWeaponHardpointLevel(p.weaponSystem.currentSlot, 1)
    elseif id == 'cycle' then
        for _, system in ipairs(self.mounts) do
            local w = system.currentWeapon
            w.fireRate = Items:getItem(w.id).fireRate * (1 + .15*self.ranks.cycle)
        end
    elseif id == 'magnet' then
        self.stats.magnet = self.stats.magnet + 45
    elseif id == 'shield' then
        local shield = p.stats.shield
        shield.maxShield = shield.maxShield + 18
        shield.currentShield = shield.maxShield
    elseif id == 'bounty' then
        self.run:addCredits(25)
    end
    self.coreDraft,self.choices=nil,nil
    self:offer()
end

-- Choose a point just beyond a camera edge, keeping the spawn inside navigable space.
function Hordes:entry(preferredSide, fraction)
    local camera = World.getCamera()
    local w,h = love.graphics.getDimensions()
    local left,top = camera:screenToWorld(-40,-40)
    local right,bottom = camera:screenToWorld(w+40,h+40)
    local offset = preferredSide or self.rng:random(4)
    for i = 0,3 do
        local side = (offset+i)%4
        local t = fraction or self.rng:random()
        local x = side == 0 and left or side == 1 and right or left+(right-left)*t
        local y = side == 2 and top or side == 3 and bottom or top+(bottom-top)*t
        local cx,cy = Phase.clampPlayerToCurrentPhase(x,y)
        if cx == x and cy == y then return x,y,side end
    end
end

function Hordes:spawn(kind, side, fraction, origin)
    local x,y,entrySide
    if origin then x,y=origin.x,origin.y else x,y,entrySide=self:entry(side,fraction) end
    if not x then return end
    local spec = hulls[kind]
    local s = Naves:new(x,y,spec.ship,{starterCargo=false})
    s.isAbandoned, s.isAI = false,true
    s.aiController = {active=true, role='RAIDER', combatTarget=self.player, config={beaconColor={1,.39,.29}}}
    s.combatContext = self.player.combatContext
    s.entrySide=entrySide
    s.hordeKind, s.waveOffset = kind, self.rng:random()*2*math.pi
    s.readyAt=self.run.time+1+s.waveOffset*.35
    if kind=='wing' then Tactics.launchWing(s,entrySide) end
    s.stats.shield.maxShield, s.stats.shield.currentShield = 0,0
    local common=kind=='scout' or kind=='striker' or kind=='wing' or kind=='guard'
    s.disarmed = common and self.stats.defang > 0 and self.rng:random() < self.stats.defang
    if s.disarmed then s.aiController.config.beaconColor = {.4,.8,.66} end
    local t=math.min(self.run.time,self.duration)
    local endurance=1+.0016*t+.0007*math.max(0,t-150)
    s.stats.health.maxHealth = math.floor(spec.hp*self.stats.curse*endurance)
    s.stats.health.currentHealth = s.stats.health.maxHealth
    s:resolveAsteroidCollisions(0)
    s:savePreviousState()
    self.enemies[#self.enemies+1] = s
    if kind=='carrier' then
        self.carrier=s
        s.size=30
        s.shipName='Portadrones'
        for _,offset in ipairs({-1,1}) do
            local bay=self:spawn('hangar',nil,nil,s)
            bay.parent,bay.offset,bay.launchIn=s,offset,3+offset
            bay.x=bay.x+offset*54
            bay:savePreviousState()
        end
    end
    if kind == 'boss' then
        s.shipName = 'Nodriza Eclipse'
        self.boss = s
    end
    return s
end

-- Require both endpoints on the same legal edge so a phase boundary cannot
-- split one formation across two sides of the screen.
function Hordes:formationSide(preferred,first,last)
    for offset=0,3 do
        local side=(preferred+offset)%4
        local _,_,a=self:entry(side,first)
        local _,_,b=self:entry(side,last)
        if a==side and b==side then return side end
    end
end

function Hordes:flyby(pilot,count)
    local side=self.rng:random(0,3)
    local camera=World.getCamera()
    local width,height=love.graphics.getDimensions()
    local tx,ty=pilot.x,pilot.y
    if self.course.forward then
        -- Cross a sustained course, leaving an opening beside the centre lane.
        side=math.abs(self.course.nx)>math.abs(self.course.ny) and 2+side%2 or side%2
        tx,ty=self.course:intercept(pilot)
    end
    side=self:formationSide(side,.08,.92)
    if not side then return end
    local sx,sy=camera:worldToScreen(tx,ty)
    local span=side<2 and height or width
    local centre=side<2 and (sy+40)/(height+80) or (sx+40)/(width+80)
    local spacing=math.min(.12,72*camera.zoom/(span+80))
    local lanes={0,-1,2,-2,3}
    local sign=self.rng:random(0,1)==0 and -1 or 1
    count=math.min(count,#lanes)
    local minLane,maxLane=0,0
    for i=1,count do
        minLane=math.min(minLane,sign*lanes[i])
        maxLane=math.max(maxLane,sign*lanes[i])
    end
    -- Shift the whole group near a corner so its lanes cannot collapse onto one another.
    centre=math.max(.08-minLane*spacing,math.min(.92-maxLane*spacing,centre))
    for i=1,count do
        self:spawn('wing',side,centre+sign*lanes[i]*spacing)
    end
end

local inward={[0]=0,math.pi,math.pi/2,-math.pi/2}

function Hordes:formation(event,pilot)
    if event.kind=='cross' then
        self:flyby(pilot,event.size)
        return
    end
    local side=self.course:approach(1,1,self.waveIndex) or self.rng:random(0,3)
    side=self:formationSide(side,.06,.94)
    if not side then return end
    local camera=World.getCamera()
    local sx,sy=camera:worldToScreen(pilot.x,pilot.y)
    local width,height=love.graphics.getDimensions()
    local span=side<2 and height or width
    local centre=((side<2 and sy or sx)+40)/(span+80)
    local offset=event.kind=='front' and .23 or .10
    centre=math.max(.27,math.min(.73,centre+(self.rng:random(0,1)*2-1)*offset))
    for i=1,event.size do
        local fraction
        if event.kind=='front' then
            -- Leave a continuous gap on one side of the pilot's projected course.
            local half=math.floor(event.size/2)
            if i<=half then fraction=.06+(centre-.16-.06)*(i-1)/math.max(1,half-1)
            else fraction=centre+.16+(.94-centre-.16)*(i-half-1)/math.max(1,event.size-half-1) end
        else
            fraction=centre+.32*((i-.5)/event.size-.5)
        end
        local s=self:spawn('scout',side,fraction)
        if s and event.kind=='front' then
            -- Hold parallel lanes until the line reaches the original pilot position.
            s.frontAngle=inward[s.entrySide]
            local travel=s.entrySide<2 and math.abs(s.x-pilot.x) or math.abs(s.y-pilot.y)
            s.frontLeft=travel/(hulls.scout.speed*self.stats.curse)
        end
    end
end

function Hordes:eventsDue()
    local time=self.run.time
    while self.events[self.nextEvent] and self.events[self.nextEvent].at<=time do
        local event=self.events[self.nextEvent]
        if event.hull then
            if not self:spawn(event.hull) then return end
        else
            self:formation(event,self.player:getActiveEntity())
        end
        self.nextEvent=self.nextEvent+1
    end
end

function Hordes:wave()
    self.waveIndex=self.waveIndex+1
    local time=self.run.time
    local stage=Schedule.stageAt(time)
    local pilot=self.player:getActiveEntity()
    local info=Biomes.getBiomeAtWorld(pilot.x,pilot.y)
    self.biomeName=info.name
    local count=math.min(stage.target-#self.enemies,math.floor(stage.batch*self.stats.curse)+self.stats.charm)
    local guards,strikers=0,0
    for _,enemy in ipairs(self.enemies) do
        if enemy.hordeKind=='guard' then guards=guards+1 end
        if enemy.hordeKind=='striker' then strikers=strikers+1 end
    end
    for i=1,count do
        local roll=self.rng:random()
        local kind='scout'
        if roll<stage.regional then
            local weight=self.rng:random()
            for biome,fraction in ipairs(info.blend.weights) do
                weight=weight-fraction
                if weight<=0 then kind=regional[biome]; break end
            end
        elseif roll>.85 then kind='guard'
        elseif roll>.65 then kind='striker' end
        if i==1 and guards==0 and stage.guards>0 then kind='guard' end
        if kind=='guard' then
            if guards>=stage.guards then kind='scout' else guards=guards+1 end
        elseif kind=='striker' then
            if strikers>=stage.strikers then kind='scout' else strikers=strikers+1 end
        end
        local side,fraction,intercept=self.course:approach(i,count,self.waveIndex)
        local s=self:spawn(kind,side,fraction)
        if s and intercept then
            s.interceptX,s.interceptY=self.course:intercept(pilot)
            s.interceptUntil=time+2
        end
    end
    self.nextWave = time + stage.interval / self.stats.curse
end

function Hordes:drop(s)
    if s.hordeKind=='carrier' or (s.hordeKind=='elite' and self.carrierDefeated) then
        self.cores[#self.cores+1]={x=s.x,y=s.y}
    end
    if s.hordeKind=='carrier' then
        self.carrier,self.carrierDefeated=nil,true
        for _,bay in ipairs(self.enemies) do
            if bay.parent==s then bay.stats.health.currentHealth=0 end
        end
    end
    local gems = self.gems
    local value = hulls[s.hordeKind].xp
    if value == 0 then return end
    local credits = self.rng:random() < math.min(.85,.18*self.stats.luck) and 1 or 0
    local fever = s.hordeKind=='elite'
    if fever then credits = credits+8 end
    -- Consolidate old drops so new kills still leave XP along the pilot's route.
    if #gems >= 160 then
        local old = table.remove(gems,1)
        local nearest, best = gems[1], math.huge
        for _,gem in ipairs(gems) do
            local distance = (gem.x-old.x)^2+(gem.y-old.y)^2
            if distance < best then nearest,best = gem,distance end
        end
        nearest.value = nearest.value + old.value
        nearest.credits = (nearest.credits or 0)+(old.credits or 0)
        nearest.fever = nearest.fever or old.fever
    end
    gems[#gems+1] = {x=s.x,y=s.y,value=value,credits=credits,fever=fever}
end

function Hordes:collect(dt)
    local p = self.player:getActiveEntity()
    for i = #self.gems,1,-1 do
        local gem = self.gems[i]
        local dx,dy = p.x-gem.x,p.y-gem.y
        local dist = math.sqrt(dx*dx+dy*dy)
        if dist < self.stats.magnet then gem.attracted = true end
        if gem.attracted then
            local step = 560*dt
            if dist <= step + (p.size or 12) then
                self.xp = self.xp + gem.value*self.stats.growth
                if gem.fever then self.feverLeft = 10*self.stats.fever end
                local credits = (gem.credits or 0)*self.stats.greed*(self.feverLeft>0 and 2 or 1)
                self.run:addCredits(credits)
                table.remove(self.gems,i)
            else
                gem.x,gem.y = gem.x+step*dx/dist,gem.y+step*dy/dist
            end
        end
    end
    for i,core in ipairs(self.cores) do
        local dx,dy=p.x-core.x,p.y-core.y
        local distance=math.sqrt(dx*dx+dy*dy)
        if distance<(p.size or 12)+18 then
            table.remove(self.cores,i)
            self:openCore()
            return
        elseif core.attracted or distance<self.stats.magnet+45 then
            core.attracted=true
            local step=math.min(1,560*dt/distance)
            core.x,core.y=core.x+dx*step,core.y+dy*step
        end
    end
    self:offer()
end

function Hordes:pursue(s,dt)
    local p, spec = self.player:getActiveEntity(),hulls[s.hordeKind]
    local dx,dy = p.x-s.x,p.y-s.y
    local distance = math.sqrt(dx*dx+dy*dy)
    if self.supplies.frozen>0 and s.hordeKind~='boss' and s.hordeKind~='elite' then
        s.dx,s.dy,s.engineGlow,s.visualBank,s.muzzleTime=0,0,0,0,0
        if s.maneuver then s.maneuver=nil; s.readyAt=self.run.time+1 end
        return distance
    end
    if s.parent then
        local parent=s.parent
        local theta=parent.rotation
        s.x,s.y=parent.x+s.offset*54*math.cos(theta),parent.y+s.offset*54*math.sin(theta)
        s.rotation=theta
        if distance<620 and parent.stats.health.currentHealth>0 then
            s.launchIn=s.launchIn-dt
            if s.launchIn<=0 then
                s.launchIn=5
                local alive=0
                for _,ship in ipairs(self.enemies) do
                    if ship.launchBay==s then alive=alive+1 end
                end
                if alive<3 then
                    local drone=self:spawn('scout',nil,nil,s)
                    drone.launchBay=s
                end
            end
        end
        return distance
    end
    local angle = math.atan2(dy,dx)
    if s.interceptUntil and self.run.time<s.interceptUntil and distance>100 then
        angle=math.atan2(s.interceptY-s.y,s.interceptX-s.x)
    end
    local speed = spec.speed*self.stats.curse
    local committed
    if s.frontLeft and s.frontLeft>0 then
        s.frontLeft=s.frontLeft-dt
        angle,committed=s.frontAngle,true
    else
        angle,speed,committed=Tactics.steer(self,s,p,dt,angle,speed,distance,spec.damage)
    end
    -- A heavy hull telegraphs an area strike at a fixed point before it lands.
    if s.hordeKind == 'boss' or s.hordeKind == 'elite' then
        if s.strike then
            s.strike.remaining = s.strike.remaining-dt
            if s.strike.remaining <= 0 then
                local mark = s.strike
                if (p.x-mark.x)^2+(p.y-mark.y)^2 <= mark.radius^2 then self.player:takeDamage(spec.damage,s) end
                s.strike = nil
                s.nextStrike = self.run.time+4
            end
        elseif distance < 700 and self.run.time >= (s.nextStrike or 0) then
            s.strike = {x=p.x,y=p.y,radius=s.hordeKind=='boss' and 120 or 78,remaining=1.4}
        end
    end
    local ease = math.min(1,dt*4)
    local vx,vy = math.cos(angle)*speed,math.sin(angle)*speed
    if s.hordeKind=='carrier' and distance<340 then
        vx,vy=math.cos(angle+.95)*speed*.42,math.sin(angle+.95)*speed*.42
    end
    if committed then
        ease=1
    else
        for _,other in ipairs(self.enemies) do
            if other ~= s then
                local ox,oy = s.x-other.x,s.y-other.y
                local gap = s.size+other.size+8
                local squared = ox*ox+oy*oy
                if squared < gap*gap and squared > .001 then
                    local force = (gap/math.sqrt(squared)-1)*5
                    vx,vy = vx+ox*force,vy+oy*force
                end
            end
        end
    end
    s.dx = s.dx + (vx/60-s.dx)*ease
    s.dy = s.dy + (vy/60-s.dy)*ease
    s.x,s.y = Phase.clampPlayerToCurrentPhase(s.x+s.dx*60*dt,s.y+s.dy*60*dt)
    local previousRotation=s.rotation
    local facing=s.gunHeading or angle
    s.rotation=facing+math.pi/2
    local thrust=math.min(1,math.sqrt(s.dx*s.dx+s.dy*s.dy)/3.4)
    s.engineGlow=s.maneuver and s.maneuver.phase=='warning' and .4+.5*(1-s.maneuver.left/s.maneuver.duration) or thrust
    InterceptorArt.update(s,dt,previousRotation)
    TacticalArt.update(s,dt,previousRotation)
    s:resolveAsteroidCollisions(dt)
    if not s.disarmed and (not s.maneuver or s.maneuver.phase=='dash') and distance <= (p.size or 12)+s.size+5 and self.contactDelay <= 0 then
        self.player:takeDamage(spec.damage,s)
        self.contactDelay = .55
        s.dx,s.dy = -math.cos(angle)*4,-math.sin(angle)*4
    end
    return distance
end

function Hordes:update(dt)
    if self.choices or self.victory or self.run.defeat then return end
    self.feverLeft = math.max(0,self.feverLeft-dt)
    self.stats.immunityLeft = math.max(0,(self.stats.immunityLeft or 0)-dt)
    if self.stats.recovery > 0 then self.player.stats:heal(self.stats.recovery*dt) end
    self.contactDelay = self.contactDelay-dt
    self.course:update(self.player:getActiveEntity(),dt)
    self.supplies:update(self,dt)
    self:eventsDue()
    if self.run.time >= self.nextWave then self:wave() end
    local target, nearest = nil, 560
    local camera = World.getCamera()
    local frustum=camera:getFrustum(0)
    local pilot=self.player:getActiveEntity()
    local recycle = math.max(2400, (camera.screenWidth+camera.screenHeight)/camera.zoom)
    for i = #self.enemies,1,-1 do
        local s = self.enemies[i]
        if s.stats.health.currentHealth <= 0 then
            self.kills = self.kills+1
            self:drop(s)
            s.isDestroyed = true
            Naves.removeShip(s.shipId)
            table.remove(self.enemies,i)
            if s == self.boss then
                self.victory = true
                self.run:setPhase('ended')
                return
            end
        else
            s:savePreviousState()
            s:updateBurn(dt)
            local dist = self:pursue(s,dt)
            if self.run.defeat then return end
            -- Only turn a distant trailing common ship into a reinforcement once it is out of sight.
            local trailing=self.course.forward and s.hordeKind~='boss' and s.hordeKind~='elite'
                and ((s.x-pilot.x)*self.course.nx+(s.y-pilot.y)*self.course.ny < -400)
                and (s.x<frustum.left-140 or s.x>frustum.right+140 or s.y<frustum.top-140 or s.y>frustum.bottom+140)
            s.trailingTime=trailing and (s.trailingTime or 0)+dt or 0
            local reinforce=s.trailingTime>2 and self.run.time>=(self.nextReinforcement or 0)
            local outside=s.x<frustum.left-70 or s.x>frustum.right+70 or s.y<frustum.top-70 or s.y>frustum.bottom+70
            if s.hordeKind=='wing' then
                -- A passing ship leaves the encounter without awarding a kill or a gem.
                if outside and s.flightTime>1 and ((s.x-camera.x)*math.cos(s.passAngle)+(s.y-camera.y)*math.sin(s.passAngle)>0 or s.flightTime>12) then
                    Naves.removeShip(s.shipId)
                    table.remove(self.enemies,i)
                    s.isDestroyed=true
                elseif s.flightTime>12 and not outside then
                    -- A wing caught in terrain breaks formation and rejoins the pursuit.
                    s.hordeKind='striker'
                end
                if not s.isDestroyed and dist<nearest then target,nearest=s,dist end
            elseif not s.parent and (dist > recycle or reinforce) then
                local side,fraction
                if reinforce then side,fraction=self.course:approach(2,4,self.waveIndex) end
                local x,y = self:entry(side,fraction)
                if x then
                    s.x,s.y,s.strike,s.interceptUntil = x,y,nil,nil
                    s.maneuver,s.readyAt=nil,self.run.time+1.5
                    s.trailingTime,s.frontLeft=0,nil
                    if reinforce then self.nextReinforcement=self.run.time+1.5 end
                    s:savePreviousState()
                end
            elseif dist < nearest then target,nearest = s,dist end
            s:updateProjectiles(dt)
        end
    end
    Tactics.updateBolts(self,pilot,dt)
    if self.run.defeat then return end
    self.fields:update(self,pilot,dt)
    target=target or self.supplies:target(pilot,560)
    for _, system in ipairs(self.mounts) do
        system:update(dt)
        if target then system:shoot(target.x,target.y,true,target) end
    end
    self:collect(dt)
end

return Hordes
