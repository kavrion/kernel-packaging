-- Software-backend defaults test: lib/backend.lua + settings.lua + layers.lua.
-- Run from anywhere with lua5.5; uses stubs for hl/colors.

local script = (arg and arg[0]) or "tests/hypr-software-defaults-test.lua"
local dir = script:match("^(.*)[/\\][^/\\]+$") or "."
local pkg = dir .. "/.."
local hypr = pkg .. "/scripts/config/equisdots/hyprland"

package.path = hypr .. "/config/hypr/?.lua;" .. hypr .. "/config/hypr/?/init.lua;" .. package.path
package.loaded["colors"] = {
    active_border = "rgba(ffffffff)",
    inactive_border = "rgba(888888ff)",
}

local config_calls = {}
local layer_rules = {}
hl = {
    version = function() return "0.57.0" end,
    config = function(t) config_calls[#config_calls + 1] = t end,
    layer_rule = function(t) layer_rules[#layer_rules + 1] = t end,
    gesture = function(t) config_calls[#config_calls + 1] = { gesture = t } end,
}

local real_getenv = os.getenv
local function set_software(value)
    os.getenv = function(key)
        if key == "HYPRLAND_SOFTWARE" then return value end
        return real_getenv(key)
    end
end

local function load(software)
    set_software(software)
    config_calls = {}
    layer_rules = {}
    dofile(hypr .. "/config/hypr/settings.lua")
    dofile(hypr .. "/config/hypr/layers.lua")
end

local function find(path, expected)
    for _, call in ipairs(config_calls) do
        local cur = call
        for part in path:gmatch("[^.]+") do
            if type(cur) ~= "table" then cur = nil; break end
            cur = cur[part]
        end
        if cur ~= nil and (expected == nil or cur == expected) then
            return true
        end
    end
    return false
end

local fail = 0
local function check(ok, label)
    if ok then
        print(" ok   " .. label)
    else
        print(" FAIL " .. label)
        fail = 1
    end
end

load("1")
check(find("decoration.blur.enabled", false), "software disables decoration blur")
check(find("debug.disable_logs", true), "software disables debug logs")
check(#layer_rules > 0, "software keeps layer rules registered")
local sw_blur = false
for _, r in ipairs(layer_rules) do if r.blur == true then sw_blur = true end end
check(not sw_blur, "software layer rules use blur = false")

load("0")
check(find("decoration.blur.enabled", true), "hardware keeps decoration blur")
check(#layer_rules > 0, "hardware keeps layer blur rules")
local hw_blur = false
for _, r in ipairs(layer_rules) do if r.blur == true then hw_blur = true end end
check(hw_blur, "hardware layer rules keep blur = true")

os.getenv = real_getenv
if fail == 0 then
    print("HYPR SOFTWARE DEFAULTS: OK")
end
os.exit(fail)
