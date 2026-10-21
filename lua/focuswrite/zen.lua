--- Zen mode: hide everything except the buffer being written.
---
--- When focus mode starts and the current tab page contains other windows
--- (sidebars such as neo-tree, snacks explorer, aerial, quickfix panes, …),
--- the buffer is moved into a brand new tab page with a single window
--- (`:tab split`). The original tab page -- and therefore the complete layout,
--- including all plugin windows -- is left untouched and comes back
--- automatically when focus mode ends.
---
--- The statusline, tabline, ruler and winbar are hidden for the duration of
--- the session as well.
local M = {}

local api = vim.api
local config = require("focuswrite.config")

---@type boolean
M.active = false

---@type table|nil
local session = nil
---@type table|nil
local saved_options = nil

---@param tab integer
---@return integer[]
local function normal_windows(tab)
  local out = {}
  for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
    if api.nvim_win_get_config(win).relative == "" then
      out[#out + 1] = win
    end
  end
  return out
end

---@return table
local function save_options()
  return {
    laststatus = vim.o.laststatus,
    showtabline = vim.o.showtabline,
    ruler = vim.o.ruler,
    winbar = vim.o.winbar,
  }
end

---@param opts table|nil
local function restore_options(opts)
  if not opts then
    return
  end
  pcall(function()
    vim.o.laststatus = opts.laststatus
    vim.o.showtabline = opts.showtabline
    vim.o.ruler = opts.ruler
    vim.o.winbar = opts.winbar
  end)
end

---@param s table
---@return integer|nil
local function focus_window(s)
  if s.focus_win and api.nvim_win_is_valid(s.focus_win) then
    return s.focus_win
  end
  if s.focus_tab and api.nvim_tabpage_is_valid(s.focus_tab) then
    return api.nvim_tabpage_get_win(s.focus_tab)
  end
  return nil
end

---@param s table
---@return integer|nil
local function origin_window(s)
  if s.origin_win and api.nvim_win_is_valid(s.origin_win) and api.nvim_win_get_buf(s.origin_win) == s.buf then
    return s.origin_win
  end
  if s.origin_tab and api.nvim_tabpage_is_valid(s.origin_tab) then
    for _, win in ipairs(api.nvim_tabpage_list_wins(s.origin_tab)) do
      if api.nvim_win_get_buf(win) == s.buf then
        return win
      end
    end
  end
  return nil
end

--- Start a zen session for `buf` in the current window.
---@param buf integer
function M.enter(buf)
  if M.active or not config.options.ui.zen then
    return
  end

  local win = api.nvim_get_current_win()
  if api.nvim_win_get_config(win).relative ~= "" then
    return -- floating windows have no layout to hide
  end

  local tab = api.nvim_get_current_tabpage()
  local origin_tab, origin_win
  if #normal_windows(tab) > 1 then
    local ok = pcall(vim.cmd, "tab split")
    if not ok then
      return
    end
    origin_tab, origin_win = tab, win
  end

  local focus_win = api.nvim_get_current_win()
  local winbar = api.nvim_get_option_value("winbar", { win = focus_win })

  saved_options = save_options()
  pcall(function()
    vim.o.laststatus = 0
    vim.o.showtabline = 0
    vim.o.ruler = false
    vim.o.winbar = ""
  end)

  session = {
    buf = buf,
    origin_tab = origin_tab,
    origin_win = origin_win,
    focus_tab = api.nvim_get_current_tabpage(),
    focus_win = focus_win,
    winbar = winbar,
  }
  M.active = true
end

--- End the zen session and restore the previous layout.
function M.leave()
  local s = session
  if not s then
    return
  end
  session = nil
  M.active = false

  local fwin = focus_window(s)
  restore_options(saved_options)
  saved_options = nil

  if fwin then
    pcall(api.nvim_set_option_value, "winbar", s.winbar, { win = fwin })
  end

  -- Carry the cursor/view back to the original window when we are still in the
  -- dedicated tab, so the transition is invisible to the writer.
  local owin = origin_window(s)
  if
    owin
    and fwin
    and api.nvim_win_is_valid(fwin)
    and api.nvim_get_current_win() == fwin
    and api.nvim_win_get_buf(fwin) == api.nvim_win_get_buf(owin)
  then
    local pos = api.nvim_win_get_cursor(fwin)
    local view = api.nvim_win_call(fwin, vim.fn.winsaveview)
    pcall(api.nvim_win_call, owin, function()
      pcall(api.nvim_win_set_cursor, owin, pos)
      pcall(vim.fn.winrestview, view)
    end)
  end

  -- Close the dedicated tab page, if one was created.
  if s.origin_tab and api.nvim_tabpage_is_valid(s.origin_tab) and api.nvim_tabpage_is_valid(s.focus_tab) then
    pcall(function()
      api.nvim_set_current_tabpage(s.focus_tab)
      vim.cmd("tabclose")
    end)
  end
end

--- Clean up when the dedicated tab page is closed by the user.
function M.on_tab_closed()
  local s = session
  if not s then
    return
  end
  if s.focus_tab and api.nvim_tabpage_is_valid(s.focus_tab) then
    return
  end

  session = nil
  M.active = false
  if s.focus_win and api.nvim_win_is_valid(s.focus_win) then
    pcall(api.nvim_set_option_value, "winbar", s.winbar, { win = s.focus_win })
  end
  restore_options(saved_options)
  saved_options = nil
end

---@return boolean
function M.is_active()
  return M.active
end

return M
