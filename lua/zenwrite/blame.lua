--- Hide inline git blame annotations while focus mode is active.
---
--- Supports gitsigns.nvim (`current_line_blame`) and blamer.nvim. The state is
--- reference counted, so enabling focus mode in several buffers keeps the
--- annotations hidden until the last one is disabled.
local M = {}

---@type integer
local refs = 0
---@type table|nil
local saved = nil

---@return table|nil
local function gitsigns_config()
  if not package.loaded["gitsigns"] then
    return nil
  end
  local ok, mod = pcall(require, "gitsigns.config")
  if ok and type(mod) == "table" and mod.config then
    return mod.config
  end
  return nil
end

---@param enabled boolean
local function gitsigns_blame(enabled)
  local cfg = gitsigns_config()
  if not cfg then
    return
  end
  local ok, gs = pcall(require, "gitsigns")
  if ok and type(gs.toggle_current_line_blame) == "function" then
    pcall(gs.toggle_current_line_blame, enabled)
  else
    pcall(function()
      cfg.current_line_blame = enabled
    end)
  end
  local ok2, clb = pcall(require, "gitsigns.current_line_blame")
  if ok2 and type(clb) == "table" and type(clb.refresh) == "function" then
    pcall(clb.refresh)
  end
end

--- Vim variables may be booleans (Lua) or numbers (VimScript).
---@param value any
---@return boolean
local function truthy(value)
  return value == true or (type(value) == "number" and value ~= 0)
end

local function blamer_available()
  return truthy(vim.g.blamer_loaded) and vim.fn.exists(":BlamerHide") == 2
end

local function hide()
  if saved then
    return
  end
  saved = {}

  local cfg = gitsigns_config()
  if cfg and cfg.current_line_blame then
    saved.gitsigns = true
    gitsigns_blame(false)
  end

  if blamer_available() and truthy(vim.g.blamer_enabled) then
    saved.blamer = true
    pcall(vim.cmd, "silent BlamerHide")
  end
end

local function show()
  if not saved then
    return
  end
  local state = saved
  saved = nil

  if state.gitsigns then
    gitsigns_blame(true)
  end
  if state.blamer then
    pcall(vim.cmd, "silent BlamerShow")
  end
end

--- Hide blame annotations (call once per focused buffer).
function M.acquire()
  refs = refs + 1
  if refs == 1 then
    hide()
  end
end

--- Restore blame annotations when the last focused buffer is disabled.
function M.release()
  refs = math.max(0, refs - 1)
  if refs == 0 then
    show()
  end
end

return M
