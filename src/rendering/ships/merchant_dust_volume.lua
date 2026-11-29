-- Vent-relative coordinates. Positive Z faces the viewer. The last component is
-- the radius of the stream at each knot, in the same units as the ship artwork.
local Volume = {
    nx=104, ny=58, nz=40, columns=8,
    left=-180, top=-182, back=-146, width=656, height=384, depth=280,
}
local flows = {
    {delay=.19, duration=2.75, ion=.85, strength=.94, knots={
        {0,0,0,5},{-19,-5,22,9},{-45,-21,53,15},{-84,-48,51,23},
        {-104,-81,2,31},{-73,-112,-49,37},{-2,-118,-78,43},{88,-102,-88,42},
        {169,-80,-96,36},{248,-69,-67,36},{321,-70,-41,29},{374,-46,-20,26},
        {395,-2,12,23},{369,28,32,17}}},
    {delay=.43, duration=3.12, ion=.56, strength=1, knots={
        {0,0,0,5},{-19,6,26,10},{-36,30,64,18},{-17,64,86,24},
        {25,93,85,30},{85,112,64,38},{145,109,45,32},{209,85,25,27},
        {261,67,18,19},{307,62,28,18},{354,45,33,26},{383,17,4,25},
        {375,-27,-36,24},{345,-47,-53,19}}},
    {delay=.68, duration=3.75, ion=.18, strength=.78, knots={
        {0,0,0,6},{-34,10,11,14},{-74,26,4,20},{-110,45,-31,30},
        {-98,86,-63,38},{-43,121,-84,40},{38,133,-92,47},{109,121,-61,45},
        {180,127,-33,40},{251,127,-8,34},{312,109,12,32},{360,77,36,28},
        {379,49,59,22},{350,29,67,16}}},
    {delay=.81, duration=2.65, ion=.38, strength=.65, knots={
        {0,0,0,5},{-8,-24,39,12},{17,-56,74,18},{61,-69,71,24},
        {106,-52,42,26},{151,-24,2,27},{196,-10,-40,28},{241,-26,-64,29},
        {289,-38,-54,24},{323,-17,-29,17}}},
}
Volume.flows = flows

local function cubic(a,b,c,d,t)
    return b + .5*t*((c-a) + t*((2*a-5*b+4*c-d) + t*(3*b-3*c+d-a)))
end

function Volume.point(flow, u)
    local knots=flow.knots
    local at=math.min(1,math.max(0,u))*(#knots-1)
    local i=math.min(#knots-1,math.floor(at)+1)
    local t=at-(i-1)
    local a,b,c,d=knots[math.max(1,i-1)],knots[i],knots[i+1],knots[math.min(#knots,i+2)]
    return cubic(a[1],b[1],c[1],d[1],t), cubic(a[2],b[2],c[2],d[2],t),
        cubic(a[3],b[3],c[3],d[3],t), cubic(a[4],b[4],c[4],d[4],t)
end

function Volume.bake()
    local nx,ny,nz=Volume.nx,Volume.ny,Volume.nz
    local sx,sy,sz=Volume.width/(nx-1),Volume.height/(ny-1),Volume.depth/(nz-1)
    local density,arrival,material={},{},{}
    local function deposit(x,y,z,r,age,ion,strength)
        local gx,gy,gz=(x-Volume.left)/sx,(y-Volume.top)/sy,(z-Volume.back)/sz
        local rx,ry,rz=r/sx,r*.84/sy,r*.92/sz
        for k=math.max(0,math.ceil(gz-rz)),math.min(nz-1,math.floor(gz+rz)) do
            local dz=((k-gz)/rz)^2
            for j=math.max(0,math.ceil(gy-ry)),math.min(ny-1,math.floor(gy+ry)) do
                local dyz=dz+((j-gy)/ry)^2
                for i=math.max(0,math.ceil(gx-rx)),math.min(nx-1,math.floor(gx+rx)) do
                    local dist=dyz+((i-gx)/rx)^2
                    local index=1+i+nx*(j+ny*k)
                    local weight=(1-dist)*strength
                    if weight>(density[index] or 0) then
                        density[index],arrival[index],material[index]=weight,age+.34*dist,ion
                    end
                end
            end
        end
    end
    for n,flow in ipairs(flows) do
        local steps=(#flow.knots-1)*9
        for i=0,steps do
            local u=i/steps
            local x,y,z,r=Volume.point(flow,u)
            local x2,y2=Volume.point(flow,math.min(1,u+.003))
            local dx,dy=x2-x,y2-y
            local length=math.max(.01,math.sqrt(dx*dx+dy*dy))
            local twist=u*22+n
            local offset=.86*r*math.cos(twist)
            local age=flow.delay+u*flow.duration
            local billow=.96+.20*math.sin(24*u+2*n)+.11*math.sin(43*u+n)
            deposit(x,y,z,r*billow,age,flow.ion,flow.strength*.79)
            deposit(x-dy/length*offset,y+dx/length*offset,z+.76*r*math.sin(twist),
                .54*r,age+.07,math.min(1,flow.ion+.16),flow.strength)
            deposit(x+dy/length*offset*.8,y-dx/length*offset*.8,z-.61*r*math.sin(twist),
                .74*r,age+.15,flow.ion*.78,flow.strength*.67)
        end
    end

    -- A thin interstitial mantle connects the outflows after they have reached
    -- the far side. It has hollow pockets and a different optical thickness in Z.
    for k=0,nz-1 do for j=0,ny-1 do for i=0,nx-1 do
        local x,y,z=Volume.left+i*sx,Volume.top+j*sy,Volume.back+k*sz
        local radius=math.sqrt(((x-151)/284)^2+((y-17)/144)^2+((z+14)/106)^2)
        local index=1+i+nx*(j+ny*k)
        if radius<1.2 or density[index] then
            local noise=love.math.noise(x*.024+9,y*.026+14,z*.028+28)
            local shell=math.max(0,1-math.abs(radius-.77+.13*(noise-.5))/.36)
            local mist=.27*shell*shell*(.28+noise)
            if mist>(density[index] or 0) then
                density[index]=mist
                arrival[index]=1.43+.005*math.sqrt(x*x+y*y+z*z)+.57*noise
                material[index]=.19+.49*noise
            end
            if density[index] then
                local curl=love.math.noise(x*.039+1.4*noise+6,y*.046-noise+8,z*.044+.8*noise+11)
                local erosion=math.max(0,-.89+1.73*noise+1.42*curl)
                density[index]=math.min(1,density[index]*erosion)
            end
        end
    end end end

    local columns=Volume.columns
    local pixels=love.image.newImageData(nx*columns,ny*math.ceil(nz/columns))
    pixels:mapPixel(function(px,py)
        local k=math.floor(px/nx)+columns*math.floor(py/ny)
        local i=1+px%nx+nx*(py%ny+ny*k)
        local d=density[i]
        if not d or d<.004 then return 0,0,0,0 end
        local key=density[i-2-2*nx+2*nx*ny] or 0
        local behind=density[i+2+2*nx-2*nx*ny] or 0
        local shadow=density[i-4-3*nx+5*nx*ny] or 0
        local light=math.max(.035,math.min(1,.64+1.25*(behind-key)-.67*shadow))
        -- Premultiplying attributes by density keeps interpolation into empty space clean.
        return d,d*math.min(1,arrival[i]/5),d*light,d*material[i]
    end)
    local atlas=love.graphics.newImage(pixels,{linear=true})
    atlas:setFilter('linear','linear')
    pixels:release()
    return atlas
end

return Volume
