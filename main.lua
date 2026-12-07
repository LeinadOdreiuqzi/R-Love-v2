-- main.lua (SISTEMA COMPLETO DESACOPLADO)
local bootStarted = love.timer.getTime()

local CombatDebug = require 'src.ui.combat_debug_menu'
local World = require 'src.core.world'
local InputManager = require 'src.core.input_manager'
local GameLoader = require 'src.core.game_loader'
local GameLoop = require 'src.core.game_loop'
local LoadingScreen = require 'src.ui.loading_screen'
local FullscreenManager = require 'src.utils.fullscreen_manager'
local StateManager = require 'src.states.state_manager'
local RunMenu = require 'src.ui.run_menu'
local HUD = require 'src.ui.hud'

-- State manager se instancia aquí y se inyecta
local stateManager = StateManager:new()
World.set('stateManager', stateManager)

-- Variables globales de interfaz (REMOVIDAS - usar módulos directamente)
print("[MAIN] Globals purged. Using World and specific modules.")

function love.load(args)
    if args and args[1] == '--combat-vfx-test' then
        require('tests.combat_vfx.runner').install(args[2])
    end
    love.graphics.setDefaultFilter("nearest", "nearest")
    
    if FullscreenManager and FullscreenManager.init then
        FullscreenManager.init()
    end
    
    LoadingScreen.init()
    
    if args and args[1] == '--combat-vfx-test' then
        GameLoader.startLoading()
        LoadingScreen.state.startTime = bootStarted
    else
        RunMenu.openSelector(false)
        if args and args[1] == '--hordes-test' then require('tests.hordes.runner').install(args[2]) end
    end
end

function love.update(dt)
    if RunMenu.active() or CombatDebug.opened then return end
    GameLoop.update(dt)
end

function love.draw()
    if RunMenu.selector then RunMenu.draw(); return end
    GameLoop.draw()
    if RunMenu.active() then RunMenu.draw(); return end
    local run = World.get('runState')
    if run and run.defeat then
        HUD.drawDefeat(run.defeat)
        return
    end
    CombatDebug.draw()
end

function love.keypressed(key, scancode, isrepeat)
    if RunMenu.active() then
        if not isrepeat then RunMenu.keypressed(key) end
        return
    end
    if LoadingScreen.state.failure and (key == 'return' or key == 'kpenter') then
        love.event.quit('restart')
        return
    end
    local run = World.get('runState')
    if run and run.defeat then
        if key == 'escape' then RunMenu.openSelector(false); return end
        if key == 'return' or key == 'kpenter' then
            if CombatDebug.opened then CombatDebug.close() end
            GameLoader.changeSeedWithLoading(run.seed)
        end
        return
    end
    if CombatDebug.opened then CombatDebug.keypressed(key); return end
    InputManager.keypressed(key)
end

function love.keyreleased(key)
    if RunMenu.active() then return end
    local manager = World.get('stateManager')
    local scene = manager and manager:top()
    if scene and scene.keyreleased then scene:keyreleased(key) end
end

local function runDefeated()
    local run = World.get('runState')
    return RunMenu.active() or (run and run.defeat ~= nil)
end

function love.textinput(text)
    if runDefeated() then return end
    if CombatDebug.opened then CombatDebug.textinput(text); return end
    InputManager.textinput(text)
end

function love.wheelmoved(x, y)
    local panel = require 'src.ui.survivor_panel'
    if panel.active then panel.wheelmoved(x,y); return end
    if runDefeated() then return end
    if CombatDebug.opened then CombatDebug.wheelmoved(x, y); return end
    InputManager.wheelmoved(x, y)
end

function love.mousepressed(x, y, button)
    if RunMenu.active() then RunMenu.mousepressed(x,y,button); return end
    if runDefeated() then return end
    if CombatDebug.opened then CombatDebug.mousepressed(x, y, button); return end
    InputManager.mousepressed(x, y, button)
end

function love.mousereleased(x, y, button)
    if runDefeated() then return end
    if CombatDebug.opened then
        CombatDebug.mousereleased(x, y, button)
        return
    end
    InputManager.mousereleased(x, y, button)
end

function love.mousemoved(x, y)
    if RunMenu.active() then RunMenu.mousemoved(x,y); return end
    if runDefeated() then return end
    if CombatDebug.opened then CombatDebug.mousemoved(x, y) end
end

function love.resize(w, h)
    if stateManager then stateManager:resize(w, h) end

    if FullscreenManager and FullscreenManager.handleResize then
        FullscreenManager.handleResize(w, h)
    end
    
    local camera = World.get('camera')
    if camera then camera:updateScreenDimensions() end

    local Map = require 'src.maps.map'
    if Map and Map.updateScreenDimensions then Map.updateScreenDimensions() end

    if LoadingScreen and LoadingScreen.resize then LoadingScreen.resize(w, h) end
end
