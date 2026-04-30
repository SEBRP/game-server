-- Checks if the .dll exists for the current arch before calling require()
local function Require(name)
    local expected = "gmsv_" .. name .. "_" .. (jit.arch == "x64" and "linux64" or "linux") .. ".dll"
    local files, _ = file.Find("lua/bin/*" .. name .. "*", "GAME")

    if not files or #files == 0 then
        MsgC(Color(255, 180, 0), " Skipped " .. name .. ": not found in lua/bin/\n")
        return false
    end

    if not table.HasValue(files, expected) then
        MsgC(Color(255, 180, 0), " Skipped " .. name .. ": found " .. table.concat(files, ", ") .. " but need " .. expected .. "\n")
        return false
    end

    local ok, err = pcall(require, name)
    if not ok then
        MsgC(Color(255, 100, 100), " Failed to load " .. expected .. ": " .. tostring(err) .. "\n")
        return false
    end

    MsgC(Color(100, 200, 100), " Loaded " .. expected .. "\n")
end

MsgC(Color(100, 200, 100), " Loading Binary Modules\n")
Require("serverstat")
