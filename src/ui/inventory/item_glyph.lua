-- Cargo, equipment and loot share the same item art.
local masks = {
    kinetic = {"        ###", "   ###     ", " ##########", "###########", "## ###     ", "    ##     "},
    plasma = {"    ##  ## ", "   ########", " ###  ##  #", "###########", "##  ##  ## ", "    ##     "},
    energy = {"       ####", "   ######  ", "###########", " #######   ", "  ###      ", "  ##       "},
    explosive = {"    ####   ", " ######### ", "##  #######", " ######### ", "    ####   ", "   ##      "},
    consumable = {"   #####   ", "    # #    ", "   #####   ", "  ##   ##  ", "  #######  ", "   #####   "},
    material = {"    ###    ", "  ### ##   ", " ###   ##  ", " ######### ", "  #######  ", "    ###    "},
    passive = {"   # # #   ", "  #######  ", "###     ###", "  # ### #  ", "###     ###", "  #######  ", "   # # #   "},
    key = {"  ###      ", " ## ##     ", " ## #######", "  ###  # # ", "       #   "},
    equipable = {"    ###    ", "  #######  ", "  ##   ##  ", "  #######  ", "   #####   ", "    ###    "},
    valuable = {"    ###    ", "   ## ##   ", "  ##   ##  ", "  # ### #  ", "   ## ##   ", "    ###    "},
    schematic = {"  ######   ", "  #  # ##  ", "  #  ####  ", "  # ##  #  ", "  #   # #  ", "  #######  "},
    currency = {"    ###    ", "   #####   ", "  ## # ##  ", "  ## # ##  ", "   #####   ", "    ###    "},
    generic = {"   #####   ", "  ##   ##  ", "  # ### #  ", "  # ### #  ", "  ##   ##  ", "   #####   "}
}

-- Coordinates stay fixed when new item families extend the shared atlas.
local spriteCells = {
    repair_kit = {0,0}, hull_kit_enhanced = {1,0}, hull_kit_superior = {2,0},
    salvaged_fuel = {0,1}, enhanced_fuel = {1,1}, eva_repair_kit = {2,1}
}
local spriteSize = 128
local atlas, quads

local function loadSprites()
    atlas = love.graphics.newImage('assets/images/consumables.png', {mipmaps=true})
    atlas:setFilter('nearest', 'nearest')
    atlas:setMipmapFilter('nearest')
    local width, height = atlas:getDimensions()
    quads = {}
    for id, cell in pairs(spriteCells) do
        quads[id] = love.graphics.newQuad(cell[1]*spriteSize, cell[2]*spriteSize,
            spriteSize, spriteSize, width, height)
    end
end

local function draw(data, x, y, size, tintSprite)
    if spriteCells[data.id] then
        if not atlas then loadSprites() end
        local g = love.graphics
        local r, green, b, alpha = g.getColor()
        if not tintSprite then g.setColor(1, 1, 1, alpha) end
        g.draw(atlas, quads[data.id], x, y, 0, size/spriteSize, size/spriteSize)
        g.setColor(r, green, b, alpha)
        return
    end
    local kind = data.damageType or data.category
    if data.id == 'salvage_room_key' then kind = 'key' end
    local mask = masks[kind] or masks.generic
    local pixel = math.max(0.1, size/16)
    if pixel >= 1 then pixel = math.floor(pixel) end
    local left = math.floor(x+(size-11*pixel)/2)
    local top = math.floor(y+(size-#mask*pixel)/2)
    for row,line in ipairs(mask) do
        for start,run in line:gmatch('()(#+)') do
            love.graphics.rectangle('fill',left+(start-1)*pixel,top+(row-1)*pixel,#run*pixel,pixel)
        end
    end
end

return draw
