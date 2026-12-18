local pack = require("icewind.core.pack")

local M = {}

--- Discover plugin spec modules relative to Neovim's runtimepath.
local function list_modules()
    local modules = {}
    local seen = {}
    local files = vim.api.nvim_get_runtime_file("lua/icewind/plugins/**/*.lua", true)
    for _, path in ipairs(files) do
        local module = path:match("[/\\]lua[/\\](.+)%.lua$")
        if module then
            module = module:gsub("[/\\]", ".")
            if module ~= "icewind.plugins.init" and not seen[module] then
                seen[module] = true
                modules[#modules + 1] = module
            end
        end
    end
    table.sort(modules)
    return modules
end

--- Discover all plugin specs under `lua/icewind/plugins/` and load them.
function M.load()
    local specs = {}
    for _, module in ipairs(list_modules()) do
        local spec = require(module)
        if type(spec) == "table" then
            if type(spec.src) == "string" or type(spec[1]) == "string" then
                specs[#specs + 1] = spec
            else
                for _, item in ipairs(spec) do
                    specs[#specs + 1] = item
                end
            end
        end
    end

    pack.load(specs)
end

return M
