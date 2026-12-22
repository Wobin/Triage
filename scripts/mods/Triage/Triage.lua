--[[
Title: Triage
Author: Wobin
Date: 22/12/2026
Repository: https://github.com/Wobin/Triage
--]]
local mod = get_mod("Triage")
mod.version = mod.get_metadata and mod:get_metadata("version") or "unknown"

local Managers = Managers
local ScriptUnit = ScriptUnit
local has_extension = ScriptUnit.has_extension
local pairs = pairs
local next = next
local tonumber = tonumber
local table_clear = table.clear

local HEALTH_SYRINGE = "content/items/pocketable/syringe_corruption_pocketable"
local SYRINGE_SLOT = "slot_pocketable_small"
local OUTLINE_WOUND = "triage"
local OUTLINE_HEALTH = "triage_health"
local SCAN_INTERVAL = 1

local applied = {}
local wanted = {}
local active = mod:is_enabled()
local threshold = 1
local scan_timer = SCAN_INTERVAL

mod.applied = applied

local function read_threshold()
    local value = tonumber(mod:get("health_threshold")) or 100
    if value < 0 then
        value = 0
    elseif value > 100 then
        value = 100
    end
    threshold = value / 100
end

local function get_outline_system()
    local state = Managers.state
    local extension_manager = state and state.extension
    return extension_manager and extension_manager:system("outline_system")
end

local function drain(outline_system, unit, outline_name)
    while outline_system:has_outline(unit, outline_name) do
        outline_system:remove_outline(unit, outline_name)
    end
end

local function detach(outline_system, unit)
    if outline_system and has_extension(unit, "outline_system") then
        drain(outline_system, unit, OUTLINE_WOUND)
        drain(outline_system, unit, OUTLINE_HEALTH)
    end
end

local function clear_all()
    if next(applied) then
        local outline_system = get_outline_system()
        for unit in pairs(applied) do
            detach(outline_system, unit)
        end
        table_clear(applied)
    end
    scan_timer = SCAN_INTERVAL
end

local function wielding_med_stimm()
    local player_manager = Managers.player
    local player = player_manager and player_manager:local_player_safe(1)
    local unit = player and player.player_unit
    if not unit then
        return false
    end
    local unit_data = has_extension(unit, "unit_data_system")
    if not unit_data then
        return false
    end
    local inventory = unit_data:read_component("inventory")
    if inventory.wielded_slot ~= SYRINGE_SLOT then
        return false
    end
    return inventory[SYRINGE_SLOT] == HEALTH_SYRINGE, unit
end

local function outline_for(unit)
    local health = has_extension(unit, "health_system")
    if not health then
        return nil
    end
    local corrupted = health:permanent_damage_taken_percent()
    local max_wounds = health:max_wounds()
    if corrupted > 0 and corrupted >= (1 - 1 / max_wounds) then
        return OUTLINE_WOUND
    end
    if health:current_health_percent() < threshold then
        return OUTLINE_HEALTH
    end
    return nil
end

local function scan(local_unit)
    local outline_system = get_outline_system()
    if not outline_system then
        table_clear(applied)
        return
    end

    table_clear(wanted)
    for _, player in pairs(Managers.player:players()) do
        local unit = player.player_unit
        if unit and unit ~= local_unit and has_extension(unit, "outline_system") then
            wanted[unit] = outline_for(unit)
        end
    end

    for unit, outline_name in pairs(applied) do
        if wanted[unit] ~= outline_name then
            detach(outline_system, unit)
            applied[unit] = nil
        end
    end

    for unit, outline_name in pairs(wanted) do
        if applied[unit] ~= outline_name then
            detach(outline_system, unit)
            applied[unit] = outline_name
            outline_system:add_outline(unit, outline_name)
        end
    end
end

mod:hook_require("scripts/settings/outline/outline_settings", function(settings)
    local player_outlines = settings.PlayerUnitOutlineExtension
    player_outlines[OUTLINE_WOUND] = {
        priority = 1,
        material_layers = {
            "player_outline_knocked_down",
            "player_outline_knocked_down_reversed_depth"
        },
        visibility_check = function(unit) return applied[unit] == OUTLINE_WOUND end
    }
    player_outlines[OUTLINE_HEALTH] = {
        priority = 1,
        material_layers = {
            "player_outline_target",
            ""
        },
        visibility_check = function(unit) return applied[unit] == OUTLINE_HEALTH end
    }
end)

mod.update = function(dt)
    if not active then
        return
    end
    local wielding, local_unit = wielding_med_stimm()
    if not wielding then
        if next(applied) then
            clear_all()
        end
        scan_timer = SCAN_INTERVAL
        return
    end
    scan_timer = scan_timer + dt
    if scan_timer < SCAN_INTERVAL then
        return
    end
    scan_timer = 0
    scan(local_unit)
end

mod.on_setting_changed = function(setting_id)
    if setting_id == "health_threshold" then
        read_threshold()
    end
end

mod.on_enabled = function()
    active = true
end

mod.on_disabled = function()
    active = false
    clear_all()
end

mod.on_game_state_changed = function()
    clear_all()
end

mod.on_unload = function()
    clear_all()
end

mod.on_all_mods_loaded = function()
    mod:info(mod.version)
    read_threshold()
end

read_threshold()
