-- Fixed oblique view of the merchant's tow, sampled once on its native pixel grid.
local width, height = 256, 224
local pocketX, pocketY = -52, 4
local stone  = {0x111625, 0x192437, 0x21324b, 0x304567, 0x455d80, 0x73849a}
local violet = {0x191626, 0x292237, 0x40304c, 0x654467, 0x906688, 0xc69bbc}
local jade   = {0x102735, 0x153d48, 0x1a545d, 0x277879, 0x50a79b, 0xa1dbbd}
local abs, min, max, noise = math.abs, math.min, math.max, love.math.noise

-- Outward screen normal, distance to the edge and rise from the edge to the crown.
local facets = {
    {-.55, -.84,  95, 1.00}, {-.14, -.99,  95, 1.38}, { .43, -.90,  91, 1.10},
    { .77, -.64, 100, 1.55}, { .98, -.18, 110, 1.19}, { .94,  .34, 108,  .86},
    { .64,  .77,  95, 1.35}, { .16,  .99,  91, 1.58}, {-.34,  .94,  95, 1.10},
    {-.80,  .60, 105,  .95}, {-.98,  .21, 113, 1.44}, {-.94, -.34, 113, 1.16},
}

local function cleft(along, across, length, depth)
    return max(0, min(depth, (length - abs(along)) * .36) - abs(across) * 1.45)
end

local function impact(x, y, radius, depth)
    return max(0, min(depth, radius - abs(x + .35*y)*.65 - abs(y)*1.21,
        radius - abs(x - .18*y)*.97 - abs(y)*.34))
end

local function surface(x, y)
    local block = noise(x * .019 + 12, y * .023 + 29) - .5
    local chip = noise(x * .065 + y * .012 + 17, y * .077 + 8) - .5
    local u = x + 9 * block + 1.8 * chip
    local v = y + 9 * (noise(x * .021 + 41, y * .016 + 13) - .5) + 1.6 * chip
    local z = min(50 + .23*u + .34*v, 56 - .32*u + .12*v, 54 - .03*u - .32*v)
    for _, f in ipairs(facets) do
        z = min(z, (f[3] - f[1]*u - f[2]*v) * f[4])
    end
    -- Two fractures reach the outline and take bites out of opposite shoulders.
    z = z - cleft(u+90, v-43 + .63*(u+90), 38, 8)
        - cleft(u-88, v+51 + .44*(u-88), 25, 11)
    if z < 0 then return end

    local fault = cleft(u-11, v+47 + .30*u - .59*max(0,u-17), 44, 6)
        + cleft(v-21, u-54 + .36*v - .65*max(0,v-19), 37, 7)
    local shelf = max(0, min(7, (-v - 32 - .20*u)*.88, (u + 74 + .32*v)*.63))
    local scars = impact(u-14, v+13, 9, 5) + impact(u+13, v-57, 13, 6)
    local broken = max(0, min(1, block*3 + .28))
    z = z + shelf - fault - scars + 4*block + (.65 + 1.3*broken)*chip
    local ramp = stone
    if .42*u - .83*v + 45*block + 13*chip > 51 or v + .23*u + 31*block > 73 then
        ramp = violet
    end
    local exposure = (.43 + .44*broken)*chip + .28*block

    -- Cut an oblique pocket into the left shoulder. Its fractured lip, inward
    -- slopes and blind floor all participate in the same relief and shadow pass.
    local cy = v - pocketY
    local cx = u - pocketX + .42*cy
    local tooth = max(0, 7 - abs(cx-3)*.46)
    local nearLip = max(0, min(5, (cx+13)*.62, (8-cx)*.43))
    local lip = max(-.95*cx - .31*cy - 42, -.42*cx - .91*cy - 27,
        .25*cx - .97*cy - 25 + tooth, .87*cx - .49*cy - 34, .98*cx + .18*cy - 41,
        .40*cx + .92*cy - 25 + nearLip, -.52*cx + .85*cy - 28) + 2.5*chip
    if lip < 0 then
        local ledge = max(0, min(4, (cx+21)*.44, (5-cx)*.68,
            (cy+6+.24*cx)*.95, (4-cy-.16*cx)*.80))
        local floor = 15 + .08*cx + .12*cy + ledge + .75*chip
            - cleft(cx-7, cy-6+.31*cx, 10, 2.8)
        local wall = z + lip*1.66 - cleft(cx-9, cy-14+.24*cx, 15, 3.5)
        z = min(z, max(floor, wall))
        if lip < -2.2 - 2*block then ramp = jade end
        exposure = wall <= floor and -.74 + .35*chip or exposure - .38
    elseif cy < 0 and lip < 4 then
        z = z + max(0, 2.4 - abs(lip-1)*.8)
    end
    return z, ramp, exposure
end

local function bakeTowRock()
    local relief, material, exposure = {}, {}, {}
    for y = 0, height-1 do
        for x = 0, width-1 do
            local i = 1 + y*width + x
            relief[i], material[i], exposure[i] = surface(x - width/2, y - height/2)
        end
    end
    local pixels = love.image.newImageData(width, height)
    local exposed = love.image.newImageData(width, height)
    local depthPixels = love.image.newImageData(width, height)
    pixels:mapPixel(function(x, y)
        local i = 1 + y*width + x
        local z = relief[i]
        if not z then return 0, 0, 0, 0 end
        depthPixels:setPixel(x, y, max(0,min(1,z/80)), 0, 0, 1)
        local dx = ((relief[i+1] or z) - (relief[i-1] or z)) * .5
        local dy = ((relief[i+width] or z) - (relief[i-width] or z)) * .5
        local light = (.56 + .52*dx + .65*dy) / math.sqrt(1 + dx*dx + dy*dy)
        -- The upper-left lip casts onto the wall and floor just as a broken ridge does.
        local cover = max(0, (relief[i-3-4*width] or z) - z - 4,
            (relief[i-7-9*width] or z) - z - 9, (relief[i-12-15*width] or z) - z - 15)
        local level = math.floor(2.72 + 3.35*light + exposure[i] - min(1.5, cover*.19))
        level = max(1, min(6, level))
        local hex = material[i][level]
        if material[i] == jade and level > 1 then
            local lit = jade[min(6, level+2)]
            exposed:setPixel(x, y, math.floor(lit/65536)/255, math.floor(lit/256)%256/255,
                lit%256/255, min(1, (level-1)*.38))
        end
        return math.floor(hex/65536)/255, math.floor(hex/256)%256/255, hex%256/255, 1
    end)
    local image = love.graphics.newImage(pixels)
    image:setFilter('nearest', 'nearest')
    pixels:release()
    local glint = love.graphics.newImage(exposed)
    glint:setFilter('nearest', 'nearest')
    exposed:release()
    local depth = love.graphics.newImage(depthPixels,{linear=true})
    depth:setFilter('nearest','nearest')
    depthPixels:release()
    return image, {mask=glint, depth=depth, x=pocketX, y=pocketY,
        z=relief[1+(height/2+pocketY)*width+width/2+pocketX], relief=relief}
end

return bakeTowRock
