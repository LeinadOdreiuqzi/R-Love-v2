-- Measure actual travel in world space, independently of the pilot's aim.
local Course = {}
Course.__index = Course

function Course.new()
    return setmetatable({samples={}, nextSlot=1, forward=false},Course)
end

function Course:update(entity,dt)
    local dx,dy = entity.x-(self.x or entity.x),entity.y-(self.y or entity.y)
    self.x,self.y = entity.x,entity.y
    local distance = math.sqrt(dx*dx+dy*dy)
    if entity~=self.entity or distance>1800*dt then
        self.entity,self.samples,self.nextSlot = entity,{},1
        self.elapsed,self.dx,self.dy,self.path,self.forward = 0,0,0,0,false
        return
    end
    self.elapsed,self.dx,self.dy,self.path = self.elapsed+dt,self.dx+dx,self.dy+dy,self.path+distance
    if self.elapsed < .2 then return end
    self.samples[self.nextSlot] = {x=self.dx,y=self.dy,path=self.path,time=self.elapsed}
    self.nextSlot=self.nextSlot%8+1
    self.elapsed,self.dx,self.dy,self.path=0,0,0,0
    local x,y,path,time=0,0,0,0
    for _,s in ipairs(self.samples) do
        x,y,path,time=x+s.x,y+s.y,path+s.path,time+s.time
    end
    local net=math.sqrt(x*x+y*y)
    self.speed,self.straightness=net/time,net/math.max(.001,path)
    -- A new turn cancels the lead before the earlier samples have aged out.
    local aligned=(x*dx+y*dy)>net*distance*.85
    self.forward=#self.samples>=7 and self.speed>65 and self.straightness>.95 and aligned
    self.nx,self.ny=x/math.max(1,net),y/math.max(1,net)
end

function Course:approach(index, count, wave)
    if not self.forward then return end
    local horizontal=math.abs(self.nx)>=math.abs(self.ny)
    local front=horizontal and (self.nx>0 and 1 or 0) or (self.ny>0 and 3 or 2)
    if index>math.ceil(count/2) then
        local rear=front%2==0 and front+1 or front-1
        return rear
    end
    local flank=horizontal and (2+wave%2) or wave%2
    local side=index%2==1 and front or flank
    local along=side<2 and self.ny or self.nx
    return side, .5+.22*along+.16*math.sin(wave+index), true
end

function Course:intercept(entity)
    local lead=math.min(215,self.speed*.85)
    return entity.x+self.nx*lead,entity.y+self.ny*lead
end

return Course
