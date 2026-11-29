local Volume = require 'src.rendering.ships.merchant_dust_volume'
local Dust = {}
local g = love.graphics
local atlas, detail, march, ignition, layers, rear, front
local layerW, layerH = 328, 192
local grains = {}
local view = {0,0}
local pocket = {0,0,0}
local rock = {0,0,1,0}
local lastTime, lastAge

-- Ray-integrate optical depth on either side of the tow plane. The near rays
-- end at the actual relief of the asteroid, including the bottom of its pocket.
local volumeShader = [[
extern vec4 grid;
extern vec4 bounds;
extern vec2 depthRange;
extern Image detailMap;
extern Image rockDepth;
extern Image hullArt;
extern vec4 rockPose;
extern vec3 vent;
extern vec2 eye;
extern float age;
extern float clock;

vec4 voxel(Image field, vec3 q) {
    if (any(lessThan(q,vec3(0.))) || any(greaterThan(q,vec3(1.)))) return vec4(0.);
    float slice=q.z*(grid.z-1.), a=floor(slice), b=min(a+1.,grid.z-1.);
    vec2 inside=(q.xy*(grid.xy-1.)+.5)/grid.xy;
    vec2 tiles=vec2(grid.w,ceil(grid.z/grid.w));
    vec2 lo=vec2(mod(a,grid.w),floor(a/grid.w));
    vec2 hi=vec2(mod(b,grid.w),floor(b/grid.w));
    return mix(Texel(field,(lo+inside)/tiles),Texel(field,(hi+inside)/tiles),fract(slice));
}

// A rolled sheet leaves the vent before it tears into the larger streams.
// Both the rim and its twisting stem travel through model space.
vec2 vortex(vec3 p, float t) {
    vec3 axis=normalize(vec3(-.76,-.18,.68));
    vec3 side=normalize(vec3(-axis.y,axis.x,0.));
    float s=dot(p,axis);
    vec2 radial=vec2(dot(p,side),dot(p,cross(axis,side)));
    float progress=clamp((t-.16)/1.17,0.,1.);
    float travel=1.-(1.-progress)*(1.-progress);
    float head=3.+83.*travel, radius=4.+23.*progress;
    radial-=vec2(.12,-.14)*max(0.,s);
    float phi=atan(radial.y,radial.x+.00001);
    float rolled=radius*(1.+.19*sin(3.*phi+2.*progress)+.11*cos(5.*phi-progress));
    float band=length(vec2((s-head)*.94+3.7*sin(2.*phi+progress),length(radial)-rolled));
    float tear=.34+.66*smoothstep(-.74,.50,sin(2.*phi+t)+.55*cos(5.*phi-3.*t));
    float rim=(1.-smoothstep(1.3,4.7+5.*progress,band))*tear;
    float wind=s*.105-5.*t, spread=2.2+.18*max(0.,s);
    vec2 twist=vec2(cos(wind),sin(wind))*spread;
    float stems=1.-smoothstep(1.,5.+.06*head,min(length(radial-twist),length(radial+.72*twist)));
    stems*=smoothstep(-4.,4.,s)*(1.-smoothstep(head-9.,head+2.,s));
    float release=smoothstep(.16,.31,t)*(1.-smoothstep(.97,1.91,t));
    return vec2(release*(1.17*rim+.74*stems),.66+.29*cos(phi+.65));
}

vec4 effect(vec4 tint, Image field, vec2 uv, vec2 screen) {
    bool nearSide=uv.x>=.5;
    vec2 plane=bounds.xy+vec2(fract(uv.x*2.),uv.y)*bounds.zw;
    if(age<2.4 && length(plane)>47.+151.*age) return vec4(0.);
    float zMin=depthRange.x, zMax=-vent.z;
    if (nearSide) {
        zMin=zMax;
        zMax=depthRange.x+depthRange.y;
        vec2 local=plane+vent.xy;
        vec2 d=local-rockPose.xy;
        vec2 r=vec2(dot(d,rockPose.zw),dot(d,vec2(-rockPose.w,rockPose.z)));
        vec4 stone=Texel(rockDepth,(r+vec2(128.,112.))/vec2(256.,224.));
        if (stone.a>.5) zMin=max(zMin,stone.r*80.-vent.z);
        vec4 hull=Texel(hullArt,(local+vec2(52.,62.))/vec2(104.,124.));
        if (hull.a>.5) zMin=max(zMin,8.+14.*hull.g-vent.z);
    }
    float dz=(zMax-zMin)/20.;
    vec4 sum=vec4(0.);
    for (int i=0;i<20;i++) {
        float z=zMin+(float(i)+.5)*dz;
        vec3 p=vec3(plane-eye*z,z);
        vec3 q=vec3((p.xy-bounds.xy)/bounds.zw,(z-depthRange.x)/depthRange.y);
        // The vent stays fixed while the sheared edges continue to advect.
        float loose=smoothstep(12.,135.,length(p));
        vec3 eddy=Texel(detailMap,p.xy*vec2(.0028,.0034)+vec2(z*.0027-clock*.006,z*.0018+clock*.004)).rgb-.5;
        q+=loose*(eddy*vec3(.105,.15,.17)+vec3(.008*sin(9.*q.y+8.*q.z+clock*.27),
                      .013*sin(11.*q.x-6.*q.z-clock*.32),.015*sin(9.*q.y+6.*q.x+clock*.24)));
        vec4 cell=voxel(field,q);
        float jetWeight=0.;
        if(age<1.91 && dot(p,p)<15400.) {
            vec3 lifted=p-vec3(0.,0.,14.*smoothstep(0.,25.,-p.x));
            vec2 jet=vortex(lifted,age);
            jetWeight=1.65*jet.x;
            cell+=jetWeight*vec4(1.,max(0.,age-.33)/5.,jet.y,.93);
        }
        if(cell.r<.008) continue;
        vec3 attr=cell.gba/cell.r;
        float behind=age-5.*attr.x;
        if(behind<-.06) continue;
        float grown=smoothstep(-.06,.27,behind);
        float head=(1.-smoothstep(.12,.75,behind))*grown;
        float grain=Texel(detailMap,p.xy*.009+vec2(z*.004,-z*.005)+vec2(-clock*.009,clock*.006)).r;
        vec2 turn=vec2(.74*p.x+.67*p.y,.74*p.y-.67*p.x);
        float fleck=Texel(detailMap,turn*.013+vec2(-z*.003+clock*.004,z*.002)).g;
        float dust=smoothstep(.34,.68,mix(grain,fleck,.36));
        float d=cell.r*grown*(.36+1.32*dust);
        float alpha=1.-exp(-dz*d*(.045+.018*head));
        vec3 shade=mix(vec3(.16,.07,.26),vec3(.045,.15,.24),attr.z);
        vec3 lit=mix(vec3(.79,.57,.95),vec3(.43,.96,.84),attr.z);
        vec3 col=mix(shade,lit,clamp(attr.y*attr.y+.32*(dust-.4),0.,1.));
        col*=.82+.24*q.z;
        col=mix(col,vec3(.61,.97,.86),.54*head*attr.y);
        col=mix(col,vec3(.47,.91,.84),.58*jetWeight/cell.r);
        sum.rgb=mix(sum.rgb,col,alpha);
        sum.a+=alpha*(1.-sum.a);
    }
    return sum;
}
]]

local seamShader = [[
extern float seconds;
vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    vec4 mineral=Texel(tex,uv);
    float route=clamp((.45-uv.x)*2.6+(uv.y-.48)*.65,0.,1.);
    float ignition=smoothstep(route*.30,route*.30+.12,seconds);
    float crest=1.-smoothstep(.035,.21,abs(seconds-.22-route*.60));
    return vec4(mix(mineral.rgb,vec3(.76,1.,.91),crest*.48),mineral.a*ignition)*color;
}
]]

function Dust.preload()
    if atlas then return end
    atlas=Volume.bake()
    local pixels=love.image.newImageData(96,96)
    pixels:mapPixel(function(x,y)
        local u,v=x*math.pi/48,y*math.pi/48
        local a,b,c,d=math.cos(u),math.sin(u),math.cos(v),math.sin(v)
        local grain=.73*love.math.noise(2*a+8,2*b,2*c+3,2*d)+.27*love.math.noise(5*a,5*b+19,5*c,5*d)
        return grain,love.math.noise(2*b+13,2*d,2*a,2*c+7),love.math.noise(2*c,2*a+29,2*d,2*b+17),1
    end)
    detail=g.newImage(pixels,{linear=true})
    detail:setWrap('repeat','repeat')
    detail:setFilter('linear','linear')
    pixels:release()
    march=g.newShader(volumeShader)
    march:send('grid',{Volume.nx,Volume.ny,Volume.nz,Volume.columns})
    march:send('bounds',{Volume.left,Volume.top,Volume.width,Volume.height})
    march:send('depthRange',{Volume.back,Volume.depth})
    march:send('detailMap',detail)
    ignition=g.newShader(seamShader)
    layers=g.newCanvas(2*layerW,layerH,{dpiscale=1})
    layers:setFilter('linear','linear')
    rear=g.newQuad(0,0,layerW,layerH,layers:getDimensions())
    front=g.newQuad(layerW,0,layerW,layerH,layers:getDimensions())
    for i=1,96 do
        grains[i]={flow=Volume.flows[(i-1)%#Volume.flows+1],phase=(i*.618034)%1,
            angle=i*2.39996, drift=.27+.58*((i*.41421)%1), size=i%8==0 and 2 or 1}
    end
end

function Dust.charge(age)
    if age==nil then return .18 end
    if age<=0 then return 0 end
    local tail=math.max(0,1-age/1.75)
    return math.min(1,age/.24)*(.18+.87*tail*tail)
end

local function clearsRock(pose,mineral,x,y,altitude)
    local dx,dy=x-pose.x,y-pose.y
    local rx=math.floor(dx*pose.cos+dy*pose.sin+128)
    local ry=math.floor(-dx*pose.sin+dy*pose.cos+112)
    local cover=rx>=0 and rx<256 and ry>=0 and ry<224 and mineral.relief[1+rx+256*ry]
    return not cover or altitude>=cover
end

function Dust.prepare(pose,mineral,hull,age,time,eyeX,eyeY)
    if age and age<.17 then return false end
    if time==lastTime and age==lastAge and view[1]==eyeX and view[2]==-.24+eyeY
        and rock[1]==pose.x and rock[2]==pose.y and rock[3]==pose.cos and rock[4]==pose.sin then
        return true
    end
    view[1],view[2]=eyeX,-.24+eyeY
    pocket[1],pocket[2],pocket[3]=pose.pocketX,pose.pocketY,mineral.z
    rock[1],rock[2],rock[3],rock[4]=pose.x,pose.y,pose.cos,pose.sin
    local stage=math.min(6,age or 6)
    march:send('vent',pocket)
    march:send('rockPose',rock)
    march:send('eye',view)
    march:send('rockDepth',mineral.depth)
    march:send('hullArt',hull)
    march:send('age',stage)
    march:send('clock',time)
    g.push('all')
    g.setCanvas(layers)
    g.origin()
    g.setScissor()
    g.setStencilTest()
    g.setColorMask(true,true,true,true)
    g.setBlendMode('replace','premultiplied')
    g.setShader(march)
    g.draw(atlas,0,0,0,2*layerW/atlas:getWidth(),layerH/atlas:getHeight())
    g.pop()

    -- Grains ride the same paths as the visible gas. Partition by depth and
    -- test the foreground grains against the rock relief before drawing them.
    local elapsed=age or time+6
    for _,grain in ipairs(grains) do
        local f=grain.flow
        local period=f.duration+1.7
        local released=elapsed-f.delay
        local cycle=released-grain.phase*period
        local u=(released-.82*grain.phase^1.6)/f.duration
        if cycle>=period then u=(cycle%period)/f.duration end
        grain.alpha=0
        if u>=0 and u<1 then
            local x,y,z,r=Volume.point(f,u)
            local prevX,prevY,prevZ=Volume.point(f,math.max(0,u-.006))
            grain.dx=x-prevX+(z-prevZ)*view[1]
            grain.dy=y-prevY+(z-prevZ)*view[2]
            local spin=grain.angle+5*u
            x=x+.38*r*math.sin(spin)
            y=y+grain.drift*r*math.cos(spin)
            z=z+grain.drift*r*math.sin(spin)
            local px,py=pose.pocketX+x+z*view[1],pose.pocketY+y+z*view[2]
            local altitude=z+mineral.z
            grain.near=altitude>0
            if not grain.near or clearsRock(pose,mineral,px,py,altitude) then
                grain.x,grain.y=px,py
                grain.alpha=math.min(1,9*u,8*(1-u))*(.36+.36*grain.drift)
            end
        end
    end
    lastTime,lastAge=time,age
    return true
end

function Dust.layer(nearSide,pose)
    local blend,alpha=g.getBlendMode()
    g.setColor(1,1,1,1)
    g.setBlendMode('alpha','premultiplied')
    g.draw(layers,nearSide and front or rear,pose.pocketX+Volume.left,pose.pocketY+Volume.top,
        0,Volume.width/layerW,Volume.height/layerH)
    g.setBlendMode(blend,alpha)
    g.setLineStyle('rough')
    g.setLineWidth(1)
    for _,grain in ipairs(grains) do
        if grain.near==nearSide and grain.alpha>0 then
            local ion=grain.flow.ion
            if grain.size==2 then
                g.setColor(.46,.70,.82,.62*grain.alpha)
                g.line(grain.x-grain.dx,grain.y-grain.dy,grain.x,grain.y)
            end
            g.setColor(.72-.20*ion,.58+.33*ion,.91,grain.alpha)
            g.rectangle('fill',math.floor(grain.x),math.floor(grain.y),grain.size,1)
        end
    end
end

function Dust.drawSeam(pose,mineral,age,charge)
    local previous=g.getShader()
    ignition:send('seconds',math.min(4,age or 4))
    g.setShader(ignition)
    g.setColor(1,1,1,math.min(1,charge))
    g.draw(mineral.mask,pose.x,pose.y,pose.angle,1,1,128,112)
    g.setShader(previous)
    if not age or age<.17 or age>1.81 then return end
    -- The ionised filaments lift out of the blind pocket, curl around the roll
    -- and break into streaks as the valve empties. Each segment tests the lip.
    g.setLineStyle('rough')
    for strand=1,3 do
        local t=age-.12-.065*strand
        local head=math.max(0,math.min(1,t/.82))
        local tail=math.max(0,math.min(1,(t-.47)/.95))
        local prevX,prevY
        for i=0,22 do
            local u=tail+(head-tail)*i/22
            local spin=u*8.7-t*5.1+strand*2.1
            local radius=1.4+11*u
            local z=42*(1-math.exp(-4*u))+27*u+radius*math.cos(spin)
            local x=pose.pocketX-12*u-59*u*u+.47*radius*math.cos(spin)+view[1]*z
            local y=pose.pocketY+(strand==3 and 19 or -18)*u*u+radius*math.sin(spin)+view[2]*z
            if head>tail and clearsRock(pose,mineral,x,y,z+mineral.z) then
                local fade=math.min(1,5*(u-tail),8*(head-u),3*(1-tail))
                if prevX and math.sin(22*u-6*t+strand)>-.74 then
                    g.setLineWidth(1+.7*fade)
                    g.setColor(.45+.14*fade,.94,.84,.77*fade)
                    g.line(prevX,prevY,x,y)
                end
                prevX,prevY=x,y
            else
                prevX=nil
            end
        end
    end
end

return Dust
