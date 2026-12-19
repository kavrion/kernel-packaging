-- backend.lua — detect software-rendering sessions for safe defaults.
--
-- The X Linux / Kavrion desktop runs on Mesa kms_swrast/llvmpipe unless a real
-- GPU stack is present. Some effects (notably Hyprland backdrop blur) are
-- extremely slow on that path, so config defaults can lower them when the
-- backend is software. Hardware sessions keep the upstream look.
--
-- Override with HYPRLAND_SOFTWARE=1 (force software-safe defaults) or
-- HYPRLAND_SOFTWARE=0 (force hardware defaults).

local M = {}

local function read_file(path)
    if type(io) ~= "table" or type(io.open) ~= "function" then
        return nil
    end
    local ok, file = pcall(io.open, path, "r")
    if not ok or file == nil then
        return nil
    end
    local text = file:read("*a")
    file:close()
    return text
end

function M.is_software()
    local forced = os.getenv("HYPRLAND_SOFTWARE")
    if forced == "1" then
        return true
    end
    if forced == "0" then
        return false
    end
    if os.getenv("LIBGL_ALWAYS_SOFTWARE") == "1" then
        return true
    end
    local version = read_file("/proc/version") or ""
    if version:lower():find("kavrion", 1, true) ~= nil then
        return true
    end
    return false
end

return M
