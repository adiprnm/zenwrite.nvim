--- Typewriter scrolling: keep the cursor line vertically centered while typing.
local M = {}

local api = vim.api
local config = require("focuswrite.config")

local ns = api.nvim_create_namespace("focuswrite.typewriter")

---@type boolean
M.enabled = false

-- Saved window-local 'scrolloff' values, per window id.
local saved_scrolloff = {}
-- Buffers that currently carry padding marks: buf -> { h = height, n = lines }
local padded = {}

local function blank_lines(n)
  local lines = {}
  for i = 1, n do
    lines[i] = { { " " } }
  end
  return lines
end

---@param win integer
---@return integer
local function scrolloff_for(win)
  local height = api.nvim_win_get_height(win)
  local offset = config.options.typewriter.offset or 0.5
  offset = math.max(0, math.min(1, offset))
  return math.max(1, math.floor(height * offset + 0.5))
end

--- Add invisible lines below the buffer so the last line can be scrolled to
--- the middle of the window as well.
---
--- (Neovim never renders `virt_lines_above` attached to the first buffer line,
--- and 'topline' cannot scroll past the start of the buffer, so the top edge
--- is anchored to the top of the window; centering kicks in as soon as the
--- cursor is half a screen into the buffer. The same is true for every
--- scrolloff-based typewriter implementation.)
---@param win integer
---@param buf integer
local NON_PADDED = { terminal = true, prompt = true, quickfix = true }

local function pad(win, buf)
  if not api.nvim_buf_is_valid(buf) or NON_PADDED[vim.bo[buf].buftype] then
    return
  end
  if not config.options.typewriter.padding then
    if padded[buf] ~= nil then
      api.nvim_buf_clear_namespace(buf, ns, 0, -1)
      padded[buf] = nil
    end
    return
  end

  local height = api.nvim_win_get_height(win)
  local count = api.nvim_buf_line_count(buf)
  local cache = padded[buf]
  if cache and cache.h == height and cache.n == count then
    return
  end

  api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  padded[buf] = { h = height, n = count }

  local offset = math.max(0, math.min(1, config.options.typewriter.offset or 0.5))
  local below = math.max(0, math.ceil((height - 1) * (1 - offset)))

  if below > 0 then
    api.nvim_buf_set_extmark(buf, ns, count - 1, 0, {
      virt_lines = blank_lines(below),
    })
  end
end

---@param win integer
---@return boolean
local function is_normal_window(win)
  if not api.nvim_win_is_valid(win) then
    return false
  end
  return api.nvim_win_get_config(win).relative == ""
end

---@param win integer
local function apply_win(win)
  if not is_normal_window(win) then
    return
  end
  -- Never touch zen's blank padding windows.
  local ok, zen = pcall(require, "focuswrite.zen")
  if ok and type(zen) == "table" and type(zen.is_filler) == "function" and zen.is_filler(win) then
    return
  end
  if saved_scrolloff[win] == nil then
    local ok, current = pcall(api.nvim_get_option_value, "scrolloff", { win = win })
    saved_scrolloff[win] = ok and current or 0
  end
  pcall(api.nvim_set_option_value, "scrolloff", scrolloff_for(win), { win = win })
  pad(win, api.nvim_win_get_buf(win))
end

function M.enable()
  M.enabled = true
  for _, win in ipairs(api.nvim_list_wins()) do
    if is_normal_window(win) then
      apply_win(win)
    end
  end
  -- Start centered.
  pcall(function()
    vim.cmd("normal! zz")
  end)
end

function M.disable()
  M.enabled = false
  for win, value in pairs(saved_scrolloff) do
    if api.nvim_win_is_valid(win) then
      pcall(api.nvim_set_option_value, "scrolloff", value, { win = win })
    end
  end
  saved_scrolloff = {}
  for buf in pairs(padded) do
    if api.nvim_buf_is_valid(buf) then
      api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    end
  end
  padded = {}
end

function M.toggle()
  if M.enabled then
    M.disable()
  else
    M.enable()
  end
  return M.enabled
end

---@return boolean
function M.is_enabled()
  return M.enabled
end

--- Keep the current window up to date (cursor moves, text changes, entering
--- windows or buffers).
function M.refresh()
  if not M.enabled then
    return
  end
  apply_win(api.nvim_get_current_win())
end

--- Window sizes changed (resize, split, close).
function M.on_resize()
  if not M.enabled then
    return
  end
  for _, win in ipairs(api.nvim_list_wins()) do
    if is_normal_window(win) then
      apply_win(win)
    end
  end
end

---@param win integer
function M.on_win_closed(win)
  saved_scrolloff[win] = nil
end

---@param buf integer
function M.cleanup_buffer(buf)
  if api.nvim_buf_is_valid(buf) then
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  end
  padded[buf] = nil
end

--- Current typewriter settings, useful for statuslines.
---@return string
function M.status()
  return M.enabled and "typewriter" or ""
end

return M
