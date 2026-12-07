-- src/core/game_loop.lua
-- Bucle principal del juego extraído de main.lua
-- Encapsula update y draw logrando un main.lua limpio

local GameLoop = {}
local MerchantUI = require 'src.ui.merchant'
local Backdrop = require 'src.ui.inventory.backdrop'

local World = require 'src.core.world'
local GameState = require 'src.core.game_state'
local LoadingScreen = require 'src.ui.loading_screen'
local HUD = require 'src.ui.hud'
local InventoryManager = require 'src.core.inventory_manager'
local InventoryUI = require 'src.ui.inventory_ui'
local EVAInventoryUI = require 'src.ui.eva_inventory_ui'
local Map = require 'src.maps.map'
local ChunkManager = require 'src.maps.chunk_manager'
local FullscreenManager = require 'src.utils.fullscreen_manager'
local DebugRenderer = require 'src.utils.debug_renderer'
local WorldItems = require 'src.item_systems.world_items'
local AudioManager = require 'src.audio.audio_manager'
local HordeHUD = require 'src.ui.horde_hud'
local SalvageSites = require 'src.gameplay.salvage_sites'

local _lastLoggedError = nil
local _lastLoggedErrorTime = 0
local function logProtectedCallError(context, err)
    local now = (love and love.timer and love.timer.getTime) and love.timer.getTime() or os.clock()
    local msg = tostring(err)
    if msg ~= _lastLoggedError or (now - _lastLoggedErrorTime) >= 2.0 then
        _lastLoggedError = msg
        _lastLoggedErrorTime = now
        print(string.format("[GameLoop ERROR] (%s): %s", tostring(context), msg))
    end
end

function GameLoop.update(dt)
    local state = GameState.state
    local physics = GameState.physics
    
    -- 1. Pantalla de carga o salto hiperespacial de portal
    if state.isLoading or (LoadingScreen and LoadingScreen.isActive and LoadingScreen.isActive()) then
        LoadingScreen.update(dt)
        if AudioManager and AudioManager.update then
            AudioManager.update(dt)
        end
        return
    end

    -- Actualizar subsistema de audio
    if AudioManager and AudioManager.update then
        AudioManager.update(dt)
    end
    
    if not state.loaded then return end
    local runState = World.get('runState')
    if runState and runState.defeat then return end
    
    local PauseMenu = require 'src.ui.pause_menu'
    if PauseMenu.isOpen() then
        PauseMenu.update(dt)
        return
    end

    if state.paused then return end

    local stateManager = World.get('stateManager')
    
    -- 2. Actualizar StateManager con Tasa Variable (UI y Escenas superpuestas)
    local isBlocked = false
    if stateManager then
        stateManager:update(dt)
        if stateManager:blocksUnderlying() then
            isBlocked = true
            physics.accumulator = 0
            World.set('interpolationAlpha', 1.0)
            -- Como el estado cubre todo, no actualizamos lógica principal
            return 
        end
    end

    local player = World.get('player')
    local gameDirector = World.get('director')
    local hordes = runState and runState.modeId == 'hordes' and gameDirector
    local physMgr = World.get('physics')
    local camera = World.get('camera')

    -- 3. Acumular tiempo (Fixed Timestep)
    physics.accumulator = physics.accumulator + math.min(dt, 0.25)

    -- 4. CICLO DE LÓGICA FIJA (60 Hz)
    while physics.accumulator >= physics.fixed_dt do

        if runState then
            local pSpeed = 0
            if player and player.dx and player.dy then
                pSpeed = math.sqrt(player.dx * player.dx + player.dy * player.dy)
            end
            runState:update(physics.fixed_dt, pSpeed)
        end
        
        local frontier=World.get('frontierEncounter')
        if gameDirector and not frontier then gameDirector:update(physics.fixed_dt) end

        if hordes and (hordes.choices or hordes.victory or runState.defeat) then
            physics.accumulator = 0
            World.set('interpolationAlpha', 1)
            return
        end
        if physMgr then physMgr:update(physics.fixed_dt) end

        if player and type(player.update) == "function" then
            if player.savePreviousState then player:savePreviousState() end
            local ok, err = pcall(function() player:update(physics.fixed_dt) end)
            if not ok then logProtectedCallError("player:update", err) end
            
            if gameDirector and gameDirector.setPlayerBoosting and player.isBoostActive ~= nil then
                gameDirector:setPlayerBoosting(player.isBoostActive)
            end
        end

        if frontier and not (runState and runState.defeat) then frontier:update(physics.fixed_dt) end

        -- El encuentro controla sus escoltas mientras el tráfico ambiental espera.
        local entities = World.getEntities()
        if entities and not frontier then
            for i = 1, #entities do
                local ent = entities[i]
                if ent and ent ~= player and type(ent.update) == "function" then
                    if ent.savePreviousState then ent:savePreviousState() end
                    local ok, err = pcall(function() ent:update(physics.fixed_dt) end)
                    if not ok then logProtectedCallError("entity:update", err) end
                end
            end
        end

        if not hordes and WorldItems and WorldItems.update then
            WorldItems.update(physics.fixed_dt)
        end

        if runState and runState.defeat then
            physics.accumulator = 0
            World.set('interpolationAlpha', 1)
            return
        end
        physics.accumulator = physics.accumulator - physics.fixed_dt
    end

    -- 4. ACTUALIZACIONES VISUALES (Tasa Variable)
    local interpolationAlpha = physics.accumulator / physics.fixed_dt
    World.set('interpolationAlpha', interpolationAlpha)
    if not hordes then SalvageSites.update(runState, player, Map, dt) end

    DebugRenderer.updateAdvancedStats(dt)
    
    if camera and camera.update then camera:update(dt) end
    
    if HUD and HUD.update then HUD.update(dt) end
    
    -- Manejar UI e Inventarios
    InventoryManager.update(dt)
    
    -- Culling y Mapas
    if player and player.x and player.y then
        local px, py = player.x, player.y
        local vx, vy = player.dx or 0, player.dy or 0
        
        Map.update(dt, px, py, vx, vy)
    end
    
    if ChunkManager then
        local isFullscreen = (FullscreenManager and FullscreenManager.isFullscreen and FullscreenManager.isFullscreen()) or false
        if ChunkManager.updateFullscreenState then
            ChunkManager.updateFullscreenState(isFullscreen)
        end
        if ChunkManager.updateFullscreenOptimizations then
            ChunkManager.updateFullscreenOptimizations(camera, dt)
        end
    end

    -- 5. SEGUIMIENTO
    if camera and type(camera.follow) == "function" then
        local success, err = pcall(function()
            local activeEntity = (player and player.getActiveEntity) and player:getActiveEntity() or player
            if activeEntity then camera:follow(activeEntity, dt) end
        end)
        if not success then print("Error updating camera:", err) end
    end
    
    if camera then camera:updateScreenDimensions() end
end

function GameLoop.draw()
    local state = GameState.state
    
    if state.isLoading or not state.loaded then
        LoadingScreen.draw()
        return
    end

    local stateManager = World.get('stateManager')
    local top = stateManager and stateManager:top()
    local merchantOpen = top and top.name == "Merchant"
    if stateManager and stateManager:blocksUnderlying() and not merchantOpen then
        love.graphics.clear(0, 0, 0, 1)
        stateManager:draw()
        local PauseMenu = require 'src.ui.pause_menu'
        if PauseMenu.isOpen() then
            PauseMenu.draw()
        end
        if LoadingScreen and LoadingScreen.isActive and LoadingScreen.isActive() then
            LoadingScreen.draw()
        end
        return
    end

    local camera = World.get('camera')
    
    local inventoryOpen = InventoryManager.isAnyInventoryOpen()
    local inspection = SalvageSites.getInspection()
    local activePlayer = World.get('player')
    local encounter = World.get('frontierEncounter')
    local lootOpen = inspection and inspection.inspecting and activePlayer and inspection.player == activePlayer
        and not activePlayer.isInEVA and (not encounter or encounter.victory)
    local blurInventory = inventoryOpen or lootOpen or merchantOpen
    if blurInventory then Backdrop.begin() end
    if camera then camera:apply() end
    
    Map.draw(camera)
    
    if GameState.biomeDebug.enabled and GameState.biomeDebug.showRegions then
        DebugRenderer.drawBiomeRegionDebug()
    end
    
    -- 1. Dibujar entidades en el mundo que no sean el jugador principal (naves abandonadas, derelicts)
    local entities = World.getEntities()
    local player = World.get('player')
    if entities then
        for i = 1, #entities do
            local ent = entities[i]
            if ent and ent ~= player and type(ent.draw) == "function" then
                local ok, err = pcall(function() ent:draw() end)
                if not ok then logProtectedCallError("entity:draw", err) end
            end
        end
    end

    local run = World.get('runState')
    local hordes = run and run.modeId == 'hordes' and World.getDirector()
    local mineralLight, dust
    if hordes then HordeHUD.drawWorld(hordes,camera)
    else mineralLight,dust = MerchantUI.world(run,player,camera,true) end
    -- 2. Dibujar entidad del jugador principal
    if player then player:draw(inspection, nil, mineralLight) end
    if dust then MerchantUI.foreground(dust) end
    
    local playerX, playerY = 0, 0
    if player then
        local activeEntity = player:getActiveEntity()
        if activeEntity then
            playerX, playerY = activeEntity.x or 0, activeEntity.y or 0
        end
    end
    
    if not hordes and WorldItems and WorldItems.draw then
        WorldItems.draw(camera, playerX, playerY)
    end
    if not hordes then SalvageSites.draw() end
    local frontier=World.get('frontierEncounter')
    if frontier then frontier:draw() end
    
    local physMgr = World.get('physics')
    if physMgr then physMgr:drawDebug() end
    
    if camera then camera:unapply() end
    
    if merchantOpen then
        Backdrop.finish()
        stateManager:draw()
        local pause = require 'src.ui.pause_menu'
        if pause.isOpen() then pause.draw() end
        return
    end
    if hordes and state.showHUD then
        HUD.drawPlayerHUD()
        require('src.ui.weapon_hud'):draw(player,false)
        HordeHUD.draw(hordes)
    elseif state.showHUD then HUD.draw(inventoryOpen) end
    if blurInventory then Backdrop.finish() end
    if not hordes and state.showHUD and not inventoryOpen and not lootOpen and not encounter then
        MerchantUI.hud(run, player, camera)
    end
    if not hordes and not inventoryOpen then SalvageSites.drawHUD(player, camera) end
    local director = World.get('director')
    if state.showHUD and not inventoryOpen and director and director.convoy and player and camera then
        if not frontier then director.convoy:drawHUD(player, camera) end
    end
    if frontier and not inventoryOpen then frontier:drawHUD() end
    
    if InventoryUI and InventoryUI.draw and InventoryUI.isOpen and InventoryUI:isOpen() then
        InventoryUI:draw(player)
    end
    
    if EVAInventoryUI and EVAInventoryUI.draw and player and player.isInEVA and player.evaPlayer then
        if EVAInventoryUI.isOpen and EVAInventoryUI:isOpen() then
            EVAInventoryUI:draw(player.evaPlayer)
        end
    end
    
    if GameState.biomeDebug.enabled then
        DebugRenderer.drawBiomeDebugOverlay()
    end
    
    if GameState.biomeDebug.showPerformanceOverlay or GameState.advancedStats.enabled then
        DebugRenderer.drawPerformanceOverlay()
    end

    if stateManager then stateManager:draw() end

    local PauseMenu = require 'src.ui.pause_menu'
    if PauseMenu.isOpen() then
        PauseMenu.draw()
    end

    -- Renderizar salto hiperespacial en primer plano sobre el mapa espacial
    if LoadingScreen and LoadingScreen.isActive and LoadingScreen.isActive() then
        LoadingScreen.draw()
    end
end

return GameLoop
