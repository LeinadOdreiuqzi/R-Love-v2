-- Shared menu surfaces. Gameplay HUD colors and world rendering are independent.
local Menu = {
    plate = {16/255, 23/255, 28/255, .97},
    steel = {52/255, 70/255, 80/255, 1},
    paper = {228/255, 234/255, 229/255, 1},
    focus = {114/255, 214/255, 173/255, 1},
    sage = {164/255, 190/255, 178/255, 1},
    muted = {.62, .69, .69, 1}
}

-- Place overlays on the roomier side of the pointer and keep them in view.
function Menu.popupPosition(x,y,w,h,gap)
    local sw,sh = love.graphics.getDimensions()
    local function axis(cursor,size,extent)
        local start = cursor < extent/2 and cursor+gap or cursor-gap-size
        return math.max(0,math.min(math.max(8,start),extent-size-8))
    end
    return axis(x,w,sw),axis(y,h,sh)
end

function Menu.ink(color, alpha)
    love.graphics.setColor(color[1], color[2], color[3], (alpha or 1) * (color[4] or 1))
end

-- Local-space coordinates keep the phosphor pattern attached to each projection.
local projection = [[
extern vec2 extent;
extern number phase;
extern number globe;
extern number neutral;
extern vec3 inventoryAccent;
float trace(float distanceToLine, float width) {
    return 1.0 - smoothstep(width, width + 0.012, abs(distanceToLine));
}
vec4 effect(vec4 tint, Image texture, vec2 uv, vec2 screen) {
    vec2 q = uv;
    vec2 p = uv * extent;
    vec3 mint = vec3(.447,.839,.678);
    if (globe < .5) {
        float cut = min(10.0,min(extent.x,extent.y)*.15);
        if (extent.x-p.x+p.y < cut) discard;
        // Two short registration strokes keep the rest of the perimeter open.
        bool top = p.y < 1.5 && p.x < min(30.0,extent.x*.25);
        bool foot = extent.x-p.x < 1.5 && extent.y-p.y < min(12.0,extent.y*.2);
        float plume = exp(-3.0*q.x)*(.82+.18*cos(phase*6.283+q.x*2.2));
        vec3 ink = vec3(.019,.045,.048)+mint*(.032+.11*plume);
        ink = mix(ink,vec3(.085,.095,.105),neutral);
        return vec4(top || foot ? mix(mint,inventoryAccent,neutral)*.59 : ink,tint.a*.90);
    }
    vec2 v = (q-.5)*2.8;
    v.x *= extent.x/extent.y;
    float radius = length(v);
    float z = sqrt(max(0.0,1.0-dot(v,v)));
    vec2 tilted = mat2(.94,.342,-.342,.94)*v;
    float lat = tilted.y*.90 + z*.436;
    float depth = z*.90 - tilted.y*.436;
    float lon = atan(tilted.x,depth+.00001);
    float meridian = trace(sin(lon*9.0+phase*6.283),.055);
    float parallel = trace(sin(asin(clamp(lat,-1.0,1.0))*12.0),.07);
    float grid = max(meridian,parallel)*step(radius,.996)*(.32+.60*z);
    vec2 orbit = mat2(.927,.375,-.375,.927)*v;
    float ring = length(vec2(orbit.x, orbit.y*3.2));
    float visible = max(step(1.0,radius),step(orbit.y,0.0));
    float rings = visible*(trace(ring-1.42,.008)+.4*trace(ring-1.48,.004));
    float rim = exp(-abs(radius-1.0)*65.0);
    float strength = (.09*z+grid+rim+rings)*.88;
    vec3 color = mix(mint,vec3(.88,.99,.89),min(1.0,rim+rings*.55));
    return vec4(color, tint.a*min(1.0,strength));
}
]]

local shader, surface
function Menu.project(x,y,w,h,phase,globe,alpha,neutral)
    if w <= 0 or h <= 0 then return end
    local g = love.graphics
    shader = shader or g.newShader(projection)
    -- UVs stay local even when a menu translates and scales its whole layout.
    surface = surface or g.newMesh({
        {0,0, 0,0}, {1,0, 1,0}, {1,1, 1,1}, {0,1, 0,1}
    }, 'fan', 'static')
    local previous = g.getShader()
    g.setShader(shader)
    shader:send('extent',{w,h})
    shader:send('phase',phase)
    shader:send('globe',globe and 1 or 0)
    shader:send('neutral',neutral and 1 or 0)
    shader:send('inventoryAccent',{Menu.sage[1],Menu.sage[2],Menu.sage[3]})
    g.setColor(1,1,1,alpha or 1)
    g.draw(surface,x,y,0,w,h)
    g.setShader(previous)
end

function Menu.inventoryPanel(x,y,w,h)
    Menu.project(x,y,w,h,0,false,1,true)
end

local markWidth, markOpacity = 1, .66

-- Both layers use the item's occupied rectangle, including internal cell gaps.
function Menu.itemSurface(x,y,w,h,color,focused,base)
    local g = love.graphics
    base = base or Menu.plate
    local tint = .26
    g.setColor(base[1]*(1-tint)+color[1]*tint,base[2]*(1-tint)+color[2]*tint,
        base[3]*(1-tint)+color[3]*tint,1)
    g.rectangle('fill',x,y,w,h)
    if focused then
        Menu.ink(color,markOpacity)
        g.rectangle('fill',x,y,w,markWidth)
        g.rectangle('fill',x,y+h-markWidth,w,markWidth)
        -- Keep the translucent corners at the same intensity as the sides.
        g.rectangle('fill',x,y+markWidth,markWidth,h-2*markWidth)
        g.rectangle('fill',x+w-markWidth,y+markWidth,markWidth,h-2*markWidth)
    end
end

function Menu.panel(x,y,w,h,alpha)
    local loading = package.loaded['src.ui.loading_screen']
    local reduced = loading and loading.config and loading.config.reducedEffects
    Menu.project(x,y,w,h,reduced and 0 or love.timer.getTime()*.09,false,alpha)
end

-- An open registration mark describes an item footprint or interactive target.
function Menu.mark(x,y,w,h,color,active)
    local g = love.graphics
    Menu.ink(color,active and .98 or markOpacity)
    g.rectangle('fill',x+2,y+h-3,math.max(2,w-4),active and 2 or markWidth)
    g.rectangle('fill',x+2,y+h-6,2,3)
end

return Menu
