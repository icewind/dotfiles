-- Declarative plugin loader built on Neovim's native `vim.pack`.
--
-- Plugin files under `lua/icewind/plugins/` return specs in this shape:
--
--   return {
--       src = "owner/repo", -- shorthand for https://github.com/owner/repo
--       dependencies = { "owner/repo" },
--       opts = {},
--       config = function(plugin, opts) ... end,
--       keys = { ... },
--   }
--
-- `src` is the only required field. `owner/repo` is expanded to a GitHub URL,
-- while full URLs are passed through to `vim.pack.add()` unchanged.

local M = {}

local function normalize_src(src)
    if src:match("^[%w+.-]+://") or src:match("^git@") or src:match("^[^/]+@[^:]+:") then
        return src
    end
    return "https://github.com/" .. src
end

local function name_from_src(src)
    local path = src:gsub("%.git$", ""):gsub("/+$", "")
    return path:match("[^/]+$")
end

local function normalize_spec(raw)
    if type(raw) == "string" then
        raw = { src = raw }
    end
    assert(type(raw) == "table", "plugin spec must be a table or string")

    local spec = vim.tbl_extend("force", {}, raw)
    -- Also accept `{ "owner/repo", ... }` shorthand.
    if spec[1] and type(spec[1]) == "string" then
        spec.src = spec.src or spec[1]
    end
    assert(type(spec.src) == "string" and spec.src ~= "", "plugin spec is missing `src` in " .. vim.inspect(raw))

    spec.src = normalize_src(spec.src)
    spec.name = spec.name or name_from_src(spec.src)
    assert(spec.name and spec.name ~= "", "could not infer plugin name from " .. spec.src)

    -- Keep `branch`/`tag`/`commit` compatible with vim.pack's `version`.
    spec.version = spec.version or spec.branch or spec.tag or spec.commit
    if spec.version == "*" then
        spec.version = vim.version.range("*")
    elseif spec.version == false then
        spec.version = nil
    end

    return spec
end

local function topo_sort(specs, by_name)
    local visiting, visited, result = {}, {}, {}
    local function visit(spec)
        if visited[spec.name] then
            return
        end
        if visiting[spec.name] then
            error("cyclic plugin dependency involving " .. spec.name)
        end
        visiting[spec.name] = true
        for _, dep_name in ipairs(spec._dependencies) do
            local dep = by_name[dep_name]
            if dep then
                visit(dep)
            end
        end
        visiting[spec.name] = nil
        visited[spec.name] = true
        result[#result + 1] = spec
    end
    for _, spec in ipairs(specs) do
        visit(spec)
    end
    return result
end

local function plugin_path(spec)
    return vim.fs.joinpath(vim.fn.stdpath("data"), "site", "pack", "core", "opt", spec.name)
end

local function resolve_opts(spec, plugin)
    local opts = spec.opts
    if type(opts) == "function" then
        opts = opts(plugin, opts)
    end
    plugin.opts = opts
    return opts
end

local function setup_plugin(spec, plugin)
    local opts = plugin.opts
    local has_config = spec.config ~= nil and spec.config ~= false
    local wants_setup = has_config or opts ~= nil

    if not wants_setup then
        return
    end

    if type(spec.config) == "function" then
        spec.config(plugin, opts)
        return
    end

    if spec.config == false then
        return
    end

    -- `config = true`, or `opts = {...}` without a custom config function:
    -- call `require(main).setup(opts)` automatically.
    local module_name = spec.main or spec.name:gsub("%.nvim$", "")
    local ok, plugin_module = pcall(require, module_name)
    if not ok then
        error(("could not load plugin module '%s' for %s: %s"):format(module_name, spec.name, plugin_module))
    end
    if type(plugin_module) ~= "table" or type(plugin_module.setup) ~= "function" then
        error(("plugin module '%s' for %s has no setup() function"):format(module_name, spec.name))
    end
    plugin_module.setup(opts or {})
end

local function map_keys(spec)
    for _, key in ipairs(spec.keys or {}) do
        if type(key) == "table" then
            local lhs = key[1] or key.lhs
            local rhs = key[2] or key.rhs
            if lhs and rhs ~= nil then
                local opts = vim.tbl_extend("force", { noremap = true, silent = true }, key.opts or {})
                opts.desc = opts.desc or key.desc
                opts.expr = opts.expr or key.expr
                opts.nowait = opts.nowait or key.nowait
                opts.buffer = opts.buffer or key.buffer
                if opts.remap ~= nil then
                    opts.noremap = not opts.remap
                    opts.remap = nil
                end
                vim.keymap.set(key.mode or "n", lhs, rhs, opts)
            end
        end
    end
end

--- Load declarative plugin specs with `vim.pack.add()` and apply their config.
--- @param raw_specs table[]
function M.load(raw_specs)
    local specs = {}
    local by_name = {}

    local function register(raw, explicit)
        local spec = normalize_spec(raw)
        local existing = by_name[spec.name]
        if existing then
            if existing.src ~= spec.src then
                error(("conflicting src for plugin '%s': %s vs %s"):format(spec.name, existing.src, spec.src))
            end
            if existing.version == nil and spec.version ~= nil then
                existing.version = spec.version
            end
            if explicit and not existing._explicit then
                existing._explicit = true
                for field, value in pairs(spec) do
                    if existing[field] == nil then
                        existing[field] = value
                    end
                end
            end
            return existing
        end
        spec._dependencies = {}
        spec._explicit = explicit
        by_name[spec.name] = spec
        specs[#specs + 1] = spec
        return spec
    end

    for _, raw in ipairs(raw_specs) do
        register(raw, true)
    end

    local index = 1
    while index <= #specs do
        local spec = specs[index]
        for _, dep in ipairs(spec.dependencies or {}) do
            local dep_spec
            if type(dep) == "string" and not dep:match("/") and not dep:match("://") and not dep:match("^git@") then
                dep_spec = assert(by_name[dep], ("unknown plugin dependency '%s' of %s"):format(dep, spec.name))
            elseif type(dep) == "table" and dep.name and not dep.src and not dep[1] then
                dep_spec = assert(by_name[dep.name], ("unknown plugin dependency '%s' of %s"):format(dep.name, spec.name))
            else
                dep_spec = register(dep, false)
            end
            spec._dependencies[#spec._dependencies + 1] = dep_spec.name
        end
        index = index + 1
    end

    local ordered = topo_sort(specs, by_name)

    local pack_specs = {}
    for i, spec in ipairs(ordered) do
        pack_specs[i] = {
            src = spec.src,
            name = spec.name,
            version = spec.version,
        }
    end
    vim.pack.add(pack_specs, { confirm = false })

    for _, spec in ipairs(ordered) do
        if type(spec.init) == "function" then
            spec.init({ name = spec.name, dir = plugin_path(spec), spec = spec })
        end
    end

    for _, spec in ipairs(ordered) do
        local plugin = {
            name = spec.name,
            dir = plugin_path(spec),
            spec = spec,
        }
        resolve_opts(spec, plugin)
        setup_plugin(spec, plugin)
        map_keys(spec)
    end
end

return M
