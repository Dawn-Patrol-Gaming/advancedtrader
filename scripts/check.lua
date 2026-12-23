-- Offline checks for the addons, run with LuaJIT (Lua 5.1 syntax, like the
-- game's own Lua):
--   luajit scripts/check.lua        (from the repo root)
--
-- For each of AdvancedTrader (repo root), AdvancedTraderSearches/ and LibHistoireStub/:
-- 1. Every file in the manifest exists, and every .lua file is in the manifest.
-- 2. Every .lua file compiles (the same syntax errors the game would stop at).
-- 3. No accidental globals: only the addon's own global may be assigned (a missing `local`
--    leaks into every other addon).
--
-- It doesn't run the code, so it can't catch wrong game API calls or logic errors.
-- Adapted from WritCrafter's scripts/check.lua.

local ADDONS = {
    { dir = ".", manifest = "AdvancedTrader.addon", globals = { AdvancedTrader = true, AdvancedTraderSearchesVars = true },
      skip = { [".git"] = true, docs = true, scripts = true, tests = true, [".claude"] = true, client = true, LibHistoireStub = true,
               AdvancedTraderSearches = true } },
    { dir = "AdvancedTraderSearches", manifest = "AdvancedTraderSearches.addon",
      globals = { AdvancedTraderSearches = true }, skip = {} },
    { dir = "LibHistoireStub", manifest = "LibHistoire.addon", globals = { LibHistoire = true }, skip = {} },
}

local luajit = arg[-1] or "luajit"
local problems = 0
local checkedFiles = 0

local function Problem(fmt, ...)
    problems = problems + 1
    print(string.format(fmt, ...))
end

local function Exists(path)
    local file = io.open(path, "rb")
    if file then
        file:close()
        return true
    end
    return false
end

local function Join(dir, path)
    if dir == "." then return path end
    return dir .. "/" .. path
end

local function CheckAddon(addon)
    -- Manifest entries, in load order (paths relative to the addon folder).
    local listed = {}
    for line in io.lines(Join(addon.dir, addon.manifest)) do
        line = line:gsub("%s+$", "")
        if line ~= "" and not line:match("^##") and not line:match("^;") then
            local path = line:gsub("\\", "/")
            listed[path:lower()] = true
            if not Exists(Join(addon.dir, path)) then
                Problem("%s manifest: %s doesn't exist", addon.manifest, path)
            end
        end
    end

    -- Every .lua file under the addon folder (outside the skipped folders).
    local files = {}
    local root = io.popen('cd "' .. addon.dir .. '" && cd'):read("*l"):gsub("\\", "/")
    local pipe = io.popen('dir /s /b "' .. addon.dir:gsub("/", "\\") .. '\\*.lua" 2>nul')
    for full in pipe:lines() do
        local path = full:gsub("\\", "/"):sub(#root + 2)
        local top = path:match("^([^/]+)/")
        if not (top and addon.skip[top]) then
            files[#files + 1] = path
            if not listed[path:lower()] then
                Problem("%s manifest: %s isn't listed, so the game never loads it", addon.manifest, path)
            end
        end
    end
    pipe:close()
    table.sort(files)

    -- Compile, then look for global assignments in the bytecode listing.
    for _, path in ipairs(files) do
        local fullPath = Join(addon.dir, path)
        checkedFiles = checkedFiles + 1
        local ok, err = loadfile(fullPath)
        if not ok then
            Problem("syntax: %s", err)
        else
            local listing = io.popen('""' .. luajit .. '" -bl "' .. fullPath .. '""')
            local func = "?"
            for line in listing:lines() do
                local header = line:match("^%-%- BYTECODE %-%- (%S+)")
                if header then
                    func = header
                end
                local name = line:match("GSET%s+%d+%s+%d+%s+; \"([^\"]+)\"")
                if name and not addon.globals[name] then
                    Problem("global: %s assigns global '%s' (function at %s); missing `local`?", fullPath, name, func)
                end
            end
            listing:close()
        end
    end
end

for _, addon in ipairs(ADDONS) do
    CheckAddon(addon)
end

print(string.format("%d files checked, %d problem(s)", checkedFiles, problems))
os.exit(problems == 0 and 0 or 1)
