-- All times are seconds of active play. Each row lasts until the following row.
-- Scripted formations enter together. Ambient reinforcements wait if the target is exceeded.
local Schedule = {
    duration=600,
    stages = {
        -- start, population target, reinforcements per tick, tick interval,
        -- maximum guards and strikers, chance to use the local biome's hull.
        {at=0,   target=12, batch=3, interval=3.1,  guards=0, strikers=0, regional=.55},
        {at=20,  target=18, batch=4, interval=2.6,  guards=0, strikers=3, regional=.55},
        {at=32,  target=24, batch=4, interval=2.4,  guards=2, strikers=4, regional=.50},
        {at=60,  target=32, batch=5, interval=2.1,  guards=2, strikers=5, regional=.48},
        {at=120, target=40, batch=6, interval=1.8,  guards=3, strikers=6, regional=.45},
        {at=180, target=48, batch=7, interval=1.6,  guards=3, strikers=7, regional=.40},
        {at=240, target=60, batch=9, interval=1.35, guards=4, strikers=8, regional=.38},
        {at=300, target=48, batch=6, interval=1.9,  guards=3, strikers=6, regional=.50},
        {at=360, target=56, batch=8, interval=1.55, guards=4, strikers=7, regional=.45},
        {at=420, target=64, batch=9, interval=1.35, guards=4, strikers=8, regional=.38},
        {at=480, target=72, batch=11,interval=1.15, guards=5, strikers=9, regional=.35},
        {at=600, target=44, batch=5, interval=2.2,  guards=3, strikers=5, regional=.40},
    },
    events = {
        {at=24, kind='pack', size=6, every=60, untilTime=600},
        {at=38, kind='cross', size=4, every=60, untilTime=600},
        {at=60, kind='front', size=8, every=60, untilTime=599},
        {at=90, hull='elite', every=90, untilTime=599},
        {at=120, hull='carrier'},
        {at=600, hull='boss'},
    }
}

function Schedule.stageAt(time)
    for i=#Schedule.stages,1,-1 do
        if time>=Schedule.stages[i].at then return Schedule.stages[i] end
    end
    return Schedule.stages[1]
end

function Schedule.timeline(seed)
    local Seed=require 'src.utils.seed_system'
    local rng=seed and love.math.newRandomGenerator(Seed.toNumeric(seed..'/formations'))
    local events={}
    for _,spec in ipairs(Schedule.events) do
        for time=spec.at,spec.untilTime or spec.at,spec.every or 1 do
            local kind,size=spec.kind,spec.size
            -- Keep the early front and its later reprise identical across seeds.
            if rng and kind=='pack' and time>60 then
                local variant=rng:random(3)
                if variant==2 then kind,size='cross',4
                elseif variant==3 then kind,size='front',6 end
            end
            events[#events+1]={at=time,kind=kind,hull=spec.hull,size=size}
        end
    end
    table.sort(events,function(a,b)
        if a.at==b.at then return (a.kind or a.hull)<(b.kind or b.hull) end
        return a.at<b.at
    end)
    return events
end

return Schedule
