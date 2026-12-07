-- src/entities/eva_player.lua
-- Entidad para el jugador cuando está fuera de la nave (EVA - Extra-Vehicular Activity)

local EVAPlayer = {}
local PlayerStats = require 'src.entities.player_stats'
local EVAInventorySystem = require 'src.maps.systems.eva_inventory_system'
local World = require 'src.core.world'

function EVAPlayer:new(x, y, shipRef, starterCargo)
    local evaPlayer = {}
    setmetatable(evaPlayer, self)
    self.__index = self
    
    -- Position and movement
    evaPlayer.x = x or 0
    evaPlayer.y = y or 0
    evaPlayer.dx = 0  -- Velocity X
    evaPlayer.dy = 0  -- Velocity Y
    
    -- EVA movement parameters (aumentados para mayor agilidad)
    evaPlayer.maxSpeed = 300           -- Velocidad máxima aumentada para mejor maniobrabilidad
    evaPlayer.acceleration = 800       -- Aceleración aumentada para respuesta más rápida
    evaPlayer.deceleration = 1000      -- Desaceleración para mejor control
    evaPlayer.drag = 0.85              -- Mayor resistencia en EVA
    evaPlayer.rotationSpeed = 8.0      -- Rotación más rápida para maniobras EVA
    
    -- State
    evaPlayer.rotation = 0             -- Current rotation in radians
    evaPlayer.targetRotation = 0       -- Target rotation for smooth turning
    
    -- Estado para interpolación
    evaPlayer.prevX = x or 0
    evaPlayer.prevY = y or 0
    evaPlayer.prevRotation = 0
    
    -- Mouse direction tracking
    evaPlayer.mouseDirection = {x = 1, y = 0}  -- Default direction (right)
    evaPlayer.minMouseDistance = 20    -- Minimum distance to avoid erratic behavior
    
    -- Input state tracking
    evaPlayer.fKeyPressed = false      -- Para evitar activación múltiple del pickup
    
    -- Get world scale from map
    local Map = require 'src.maps.map' 
    evaPlayer.worldScale = Map.tileSize / 64 
    
    -- EVA suit dimensions and sprite
    evaPlayer.size = 6  -- Más pequeño que la nave
    evaPlayer.sprite = nil
    evaPlayer.spriteScale = 0.5  -- Escala más pequeña
    evaPlayer.spriteOffsetX = 0
    evaPlayer.spriteOffsetY = 0
    
    -- Reference to the ship
    evaPlayer.ship = shipRef
    evaPlayer.interactionRange = 45  -- Radio base de interacción con naves
    
    -- Load sprite
    evaPlayer:loadSprite()
    
    -- Stats system (compartido con la nave)
    evaPlayer.stats = PlayerStats:new()
    
    -- Sistema de inventario específico para EVA (3 slots)
    -- Conectar al compartimento 'eva' del InventorySystem de la nave si está disponible
    local shipInventorySystem = shipRef and shipRef.inventory or nil
    evaPlayer.inventory = EVAInventorySystem:new(shipInventorySystem, starterCargo)
    
    return evaPlayer
end

function EVAPlayer:loadSprite()
    -- Try to load the EVA suit sprite
    local spritePath = "assets/images/eva_suit.png"
    
    -- Check if file exists and load it
    local success, result = pcall(function()
        return love.graphics.newImage(spritePath)
    end)
    
    if success and result then
        self.sprite = result
        -- Calculate sprite dimensions and offsets for centering
        local spriteWidth = self.sprite:getWidth()
        local spriteHeight = self.sprite:getHeight()
        self.spriteOffsetX = spriteWidth / 2
        self.spriteOffsetY = spriteHeight / 2
        print("EVA suit sprite loaded successfully: " .. spritePath)
        print("Sprite dimensions: " .. spriteWidth .. "x" .. spriteHeight)
    else
        print("Warning: Could not load EVA suit sprite from " .. spritePath)
        print("Using fallback geometric drawing")
        self.sprite = nil
    end
end

function EVAPlayer:update(dt)
    -- Ensure we have a valid delta time
    dt = math.min(dt or 1/60, 1/30)
    
    -- Update input state and handle rotation
    self:handleInput(dt)
    
    -- ROTACIÓN INERCIAL HACIA EL MOUSE
    local mouseX, mouseY = love.mouse.getPosition()
    local screenX, screenY = love.graphics.getDimensions()
    
    -- Convert mouse position to world coordinates
    local cam = World.get('camera')
    
    local worldMouseX, worldMouseY = self.x, self.y
    if cam then
        worldMouseX, worldMouseY = cam:screenToWorld(mouseX, mouseY)
    end
    
    -- Calculate target angle to mouse
    local dx = worldMouseX - self.x
    local dy = worldMouseY - self.y
    local targetRotation = math.atan2(dy, dx) + (math.pi / 2)
    
    -- Smooth rotation towards target
    local angleDiff = targetRotation - self.rotation
    -- Normalize angle difference to [-π, π]
    while angleDiff > math.pi do angleDiff = angleDiff - 2 * math.pi end
    while angleDiff < -math.pi do angleDiff = angleDiff + 2 * math.pi end
    
    -- Apply gradual rotation
    self.rotation = self.rotation + angleDiff * self.rotationSpeed * dt
    
    -- Update mouse direction for movement
    local distance = math.sqrt(dx * dx + dy * dy)
    if distance > 0 then
        self.mouseDirection.x = dx / distance
        self.mouseDirection.y = dy / distance
    end
    
    -- Apply movement physics
    self:updateMovement(dt)
    
    -- Update position with phase restrictions
    local newX = self.x + self.dx * dt
    local newY = self.y + self.dy * dt
    
    -- Check phase system restrictions
    local PhaseSystem = require 'src.gameplay.phase_system'
    if PhaseSystem and PhaseSystem.config.restrictMovement then
        local success, result = pcall(function()
            return PhaseSystem.update(dt, newX, newY)
        end)
        
        if success and result == "boundary_hit" then
            -- Player hit phase boundary, clamp position
            local clampedX, clampedY = PhaseSystem.clampPlayerToCurrentPhase(newX, newY)
            self.x = clampedX
            self.y = clampedY
            
            -- Apply friction to velocity when hitting boundary
            self.dx = self.dx * 0.3
            self.dy = self.dy * 0.3
        else
            -- Normal movement
            self.x = newX
            self.y = newY
        end
    else
        -- No phase restrictions, normal movement
        self.x = newX
        self.y = newY
    end

    -- Resolver colisiones físicas contra asteroides cercanos
    self:resolveAsteroidCollisions(dt)
end

function EVAPlayer:resolveAsteroidCollisions(dt)
    local okSub, SubLevelManager = pcall(function() return require 'src.maps.systems.sublevel_manager' end)
    if okSub and SubLevelManager and SubLevelManager.getStatus then
        local status = SubLevelManager.getStatus()
        if status and status.active then return end
    end

    local Map = package.loaded['src.maps.map']
    local MapConfig = package.loaded['src.maps.config.map_config']
    if not Map or not Map.getChunkNonBlocking or not MapConfig then return end

    local ws = MapConfig.chunk.worldScale or 1.0
    local tileSizeScaled = MapConfig.chunk.tileSize * ws
    local sizePixels = MapConfig.chunk.size * MapConfig.chunk.tileSize
    local strideScaled = (sizePixels + (MapConfig.chunk.spacing or 0)) * ws
    local baseSizes = (MapConfig.asteroids and MapConfig.asteroids.baseSizes) or {8, 15, 25}
    local sizeScale = (MapConfig.asteroids and MapConfig.asteroids.sizeScale) or 1.0

    local px, py = self.x or 0, self.y or 0
    local evaRadius = (self.size or 6) * 0.9
    local margin = evaRadius + (baseSizes[3] or 25) * sizeScale * ws * 1.4

    local minCX = math.floor((px - margin) / strideScaled)
    local maxCX = math.floor((px + margin) / strideScaled)
    local minCY = math.floor((py - margin) / strideScaled)
    local maxCY = math.floor((py + margin) / strideScaled)

    for cy = minCY, maxCY do
        for cx = minCX, maxCX do
            local chunk = Map.getChunkNonBlocking(cx, cy)
            if chunk and chunk.tiles then
                local chunkBaseX = cx * strideScaled
                local chunkBaseY = cy * strideScaled
                local chunkBaseTileX = cx * MapConfig.chunk.size
                local chunkBaseTileY = cy * MapConfig.chunk.size

                local minTX = math.max(0, math.floor((px - margin - chunkBaseX) / tileSizeScaled))
                local maxTX = math.min(MapConfig.chunk.size - 1, math.ceil((px + margin - chunkBaseX) / tileSizeScaled))
                local minTY = math.max(0, math.floor((py - margin - chunkBaseY) / tileSizeScaled))
                local maxTY = math.min(MapConfig.chunk.size - 1, math.ceil((py + margin - chunkBaseY) / tileSizeScaled))

                for ty = minTY, maxTY do
                    local row = chunk.tiles[ty]
                    if row then
                        local astY = chunkBaseY + ty * tileSizeScaled
                        local globalY = chunkBaseTileY + ty
                        for tx = minTX, maxTX do
                            local tileType = row[tx]
                            if tileType and tileType >= MapConfig.ObjectType.ASTEROID_SMALL and tileType <= MapConfig.ObjectType.ASTEROID_LARGE then
                                local astX = chunkBaseX + tx * tileSizeScaled
                                local globalX = chunkBaseTileX + tx
                                local baseSize = (baseSizes[tileType] or 15) * sizeScale * ws
                                local state = (globalX * 1103515245 + globalY * 12345 + tileType * 2654435761) % 4294967296
                                state = (state * 1664525 + 1013904223) % 4294967296
                                local r1 = state / 4294967296
                                local astRadius = baseSize * (0.8 + r1 * 0.4) * 0.85

                                local dx = self.x - astX
                                local dy = self.y - astY
                                local distSq = dx * dx + dy * dy
                                local minDist = evaRadius + astRadius
                                if distSq < minDist * minDist then
                                    local dist = math.sqrt(distSq)
                                    local nx, ny = 1, 0
                                    if dist > 0.0001 then
                                        nx, ny = dx / dist, dy / dist
                                    end
                                    local overlap = minDist - dist
                                    self.x = self.x + nx * overlap
                                    self.y = self.y + ny * overlap

                                    local vn = self.dx * nx + self.dy * ny
                                    if vn < 0 then
                                        local impactSpeed = -vn
                                        local restitution = 0.5
                                        self.dx = (self.dx - (1 + restitution) * vn * nx) * 0.85
                                        self.dy = (self.dy - (1 + restitution) * vn * ny) * 0.85

                                        local now = love.timer.getTime()
                                        if impactSpeed > 150 and (now - (self._lastImpactTime or 0)) > 0.4 then
                                            self._lastImpactTime = now
                                            local dmg = math.max(1, (impactSpeed - 150) * 0.04)
                                            if self.ship and self.ship.takeDamage then
                                                self.ship:takeDamage(dmg)
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

function EVAPlayer:handleInput(dt)
    -- EVA movement controls (WASD)
    local moveX, moveY = 0, 0
    
    if love.keyboard.isDown('w') then
        moveY = moveY - 1
    end
    if love.keyboard.isDown('s') then
        moveY = moveY + 1
    end
    if love.keyboard.isDown('a') then
        moveX = moveX - 1
    end
    if love.keyboard.isDown('d') then
        moveX = moveX + 1
    end
    
    -- Normalize diagonal movement
    if moveX ~= 0 and moveY ~= 0 then
        local length = math.sqrt(moveX * moveX + moveY * moveY)
        moveX = moveX / length
        moveY = moveY / length
    end
    
    -- Apply acceleration
    if moveX ~= 0 or moveY ~= 0 then
        self.dx = self.dx + moveX * self.acceleration * dt
        self.dy = self.dy + moveY * self.acceleration * dt
    end
end

function EVAPlayer:updateMovement(dt)
    -- Apply drag mejorado (escalado exponencialmente con dt para ser independiente de FPS)
    local friction = 0.92
    local frictionFactor = math.pow(friction, (dt or (1 / 60)) * 60)
    self.dx = self.dx * frictionFactor
    self.dy = self.dy * frictionFactor
    
    -- Rotación suave hacia la dirección de movimiento
    if math.abs(self.dx) > 10 or math.abs(self.dy) > 10 then
        local targetAngle = math.atan2(self.dy, self.dx)
        local angleDiff = targetAngle - self.rotation
        
        -- Normalizar diferencia de ángulo
        while angleDiff > math.pi do angleDiff = angleDiff - 2 * math.pi end
        while angleDiff < -math.pi do angleDiff = angleDiff + 2 * math.pi end
        
        -- Aplicar rotación suave hacia movimiento
        self.rotation = self.rotation + angleDiff * (self.rotationSpeed * 0.3) * dt
    end
    
    -- Limit maximum speed
    local speed = math.sqrt(self.dx * self.dx + self.dy * self.dy)
    if speed > self.maxSpeed then
        self.dx = (self.dx / speed) * self.maxSpeed
        self.dy = (self.dy / speed) * self.maxSpeed
    end
end

-- Obtiene la nave abordable más cercana dentro del radio de interacción
function EVAPlayer:getNearbyBoardableShip()
    local Naves = package.loaded['src.entities.naves']
    if not Naves then
        pcall(function() Naves = require 'src.entities.naves' end)
    end

    local bestShip = nil
    local bestDist = math.huge

    if Naves and Naves.getAllShips then
        local allShips = Naves.getAllShips()
        for _, ship in ipairs(allShips) do
            local isBoardable = (ship == self.ship) or ship.isAbandoned or not ship.isAI
            if ship and ship.x and ship.y and isBoardable then
                local dx = self.x - ship.x
                local dy = self.y - ship.y
                local dist = math.sqrt(dx * dx + dy * dy)
                
                -- Radio del casco de la nave + margen de interacción
                local shipRadius = (ship.size or 14) * (ship.worldScale or 1)
                local maxAllowedDist = shipRadius + (self.interactionRange or 45)

                if dist <= maxAllowedDist and dist < bestDist then
                    bestDist = dist
                    bestShip = ship
                end
            end
        end
    end

    -- Fallback si no hay lista global: verificar self.ship
    if not bestShip and self.ship and self.ship.x and self.ship.y then
        local dx = self.x - self.ship.x
        local dy = self.y - self.ship.y
        local dist = math.sqrt(dx * dx + dy * dy)
        local shipRadius = (self.ship.size or 14) * (self.ship.worldScale or 1)
        local maxAllowedDist = shipRadius + (self.interactionRange or 45)
        if dist <= maxAllowedDist then
            bestShip = self.ship
            bestDist = dist
        end
    end

    return bestShip, bestDist
end

function EVAPlayer:canEnterShip(targetShip)
    if targetShip and targetShip.x and targetShip.y then
        local dx = self.x - targetShip.x
        local dy = self.y - targetShip.y
        local dist = math.sqrt(dx * dx + dy * dy)
        local shipRadius = (targetShip.size or 14) * (targetShip.worldScale or 1)
        local maxAllowedDist = shipRadius + (self.interactionRange or 45)
        return dist <= maxAllowedDist, targetShip
    end

    local ship, dist = self:getNearbyBoardableShip()
    if ship then
        return true, ship
    end
    return false, nil
end

-- Guardar estado para interpolación (llamado por Naves:savePreviousState)
function EVAPlayer:savePreviousState()
    self.prevX = self.x
    self.prevY = self.y
    self.prevRotation = self.rotation or 0
end

function EVAPlayer:draw()
    local MathUtil = require('src.utils.math_util')
    local alpha = World and World.get('interpolationAlpha') or 1.0
    
    -- Interpolar para renderizado suave
    local renderX = MathUtil.lerp(self.prevX or self.x, self.x, alpha)
    local renderY = MathUtil.lerp(self.prevY or self.y, self.y, alpha)
    local renderRot = MathUtil.lerpAngle(self.prevRotation or self.rotation, self.rotation, alpha)

    love.graphics.push()
    love.graphics.translate(renderX, renderY)
    love.graphics.rotate(renderRot)
    
    if self.sprite then
        -- Draw sprite
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.draw(
            self.sprite,
            -self.spriteOffsetX * self.spriteScale,
            -self.spriteOffsetY * self.spriteScale,
            0,
            self.spriteScale,
            self.spriteScale
        )
    else
        -- Fallback: draw simple EVA suit representation
        love.graphics.setColor(0.8, 0.8, 0.9, 1)  -- Light blue-gray
        love.graphics.circle("fill", 0, 0, self.size)
        
        -- Draw direction indicator
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.line(0, 0, 0, -self.size)
        
        -- Draw helmet
        love.graphics.setColor(0.9, 0.9, 1, 0.7)
        love.graphics.circle("fill", 0, -2, self.size * 0.6)
    end
    
    love.graphics.pop()
    
    -- Draw interaction prompt if near ship
    if self:canEnterShip() then
        love.graphics.setColor(1, 1, 1, 1)
        love.graphics.print("Presiona E para entrar a la nave", self.x - 60, self.y - 30)
    end
    
    -- Draw pickup prompt if near items
    local nearbyItem = self:getNearbyItem()
    if nearbyItem then
        love.graphics.setColor(1, 1, 0, 1)
        love.graphics.print("Presiona F para recoger: " .. nearbyItem.itemData.name, self.x - 80, self.y - 50)
    end
end

-- Intentar recoger items cercanos manualmente
function EVAPlayer:attemptPickup()
    local WorldItems = require 'src.item_systems.world_items'
    if WorldItems and WorldItems.tryManualCollection then
        local success = WorldItems.tryManualCollection()
        if not success then
            print("[EVA PICKUP] No se pudo recoger el item (fuera de rango o inventario lleno)")
        end
        return success
    end
    return false
end

-- Obtener item cercano para recolección manual
function EVAPlayer:getNearbyItem()
    if self.ship and self.ship.hordePilot then return end
    local WorldItems = require 'src.item_systems.world_items'
    local pickupRange = 60 -- Rango de recolección manual
    local items = WorldItems.getNearbyItems(self.x, self.y, pickupRange)
    
    -- WorldItems.getNearbyItems retorna una lista de entradas { item = worldItem, distance = n }
    -- Mantenemos compatibilidad por si cambia la forma y viene directo el item con x/y
    for _, entry in ipairs(items) do
        local worldItem = entry.item or entry
        local distance = entry.distance
        if not distance and worldItem and worldItem.x and worldItem.y then
            local dx = worldItem.x - self.x
            local dy = worldItem.y - self.y
            distance = math.sqrt(dx * dx + dy * dy)
        end
        if worldItem and distance and distance <= pickupRange then
            return worldItem
        end
    end
    
    return nil
end

return EVAPlayer