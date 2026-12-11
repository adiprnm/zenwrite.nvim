--- zenwrite.nvim - iA Writer style focus mode for Neovim.
---
--- Everything outside the current sentence/paragraph is faded out (the
--- focused range keeps its normal syntax highlighting), and typewriter
--- scrolling keeps the cursor line vertically centered while writing.
local api = vim.api

local config = require("zenwrite.config")
local segment = require("zenwrite.segment")
local highlight = require("zenwrite.highlight")
local typewriter = require("zenwrite.typewriter")
local zen = require("zenwrite.zen")
local wordcount = require("zenwrite.wordcount")
local blame = require("zenwrite.blame")

local M = {}

M.modes = { "sentence", "paragraph", "line" }

--- Per-buffer state.
---@type table<integer, { enabled: boolean, mode: string, focus: integer[]|nil }>
M.state = {}

local ns = api.nvim_create_namespace("zenwrite.dim")

-- Internal handle, exposed for tests.
M._ns = ns

local ui_saved = {}

local UI_OPTS = {
  number = false,
  relativenumber = false,
  signcolumn = "no",
  foldcolumn = "0",
  cursorline = false,
  colorcolumn = "",
  statuscolumn = "",
  list = false,
}

local function valid_buf(buf)
  return type(buf) == "number" and api.nvim_buf_is_valid(buf) and api.nvim_buf_is_loaded(buf)
end

--- Treat nil/0 as "current buffer".
---@param buf? integer
---@return integer
local function resolve_buf(buf)
  if buf == nil or buf == 0 then
    return api.nvim_get_current_buf()
  end
  return buf
end

--- Buffers where writing makes sense. Sidebars and other plugin-managed
--- buffers (neo-tree, explorers, help, quickfix, terminals, …) all use a
--- non-empty 'buftype', so they are refused.
---@param buf integer
---@return boolean
local function editable_buf(buf)
  local buftype = vim.bo[buf].buftype
  return buftype == "" or buftype == "acwrite"
end

local function notify(message, level)
  vim.notify("zenwrite.nvim: " .. message, level or vim.log.levels.INFO)
end

M._notify = notify

---@param mode any
---@return string|nil
local function valid_mode(mode)
  if type(mode) ~= "string" then
    return nil
  end
  mode = mode:lower()
  for _, m in ipairs(M.modes) do
    if m == mode then
      return m
    end
  end
  return nil
end

M.valid_mode = valid_mode

---@param buf integer
---@return table
local function get_state(buf)
  local st = M.state[buf]
  if not st then
    st = { enabled = false, mode = valid_mode(config.options.mode) or "sentence" }
    M.state[buf] = st
  end
  return st
end

---@param buf integer
---@param row integer
---@return string
local function line_at(buf, row)
  local lines = api.nvim_buf_get_lines(buf, row, row + 1, false)
  return lines[1] or ""
end

---@param buf integer
---@param action "enable"|"disable"|"mode"
local function emit(buf, action)
  local st = M.state[buf]
  pcall(api.nvim_exec_autocmds, "User", {
    pattern = "ZenWriteChanged",
    data = {
      buf = buf,
      action = action,
      enabled = st ~= nil and st.enabled or false,
      mode = st and st.mode or nil,
    },
  })
end

--- Compute the focused range for `mode`, as { start_row, start_col,
--- end_row, end_col } (0-based, end exclusive).
---@param buf integer
---@param mode string
---@return integer[]
local function compute_focus(buf, mode)
  local cursor = api.nvim_win_get_cursor(api.nvim_get_current_win())
  local row, col = cursor[1] - 1, cursor[2]
  local line = line_at(buf, row)
  col = math.max(0, math.min(col, #line))

  if mode == "line" then
    return { row, 0, row, #line }
  end

  local top, bot = segment.block(buf, row)

  if mode == "paragraph" then
    return { top, 0, bot, #line_at(buf, bot) }
  end

  -- sentence
  local text, offsets, lines = segment.text(buf, top, bot)
  local rel = row - top + 1
  local pos = (offsets[rel] or 1) + col
  local start, finish = segment.sentence_range(text, pos, config.abbreviations(), {
    require_capital = config.options.sentence.require_capital,
  })

  if start > finish then
    -- Nothing to focus (empty paragraph): keep the current line as is.
    return { row, 0, row, #line }
  end

  local start_row, start_col = segment.pos_to_row(offsets, lines, start)
  local end_row, end_col = segment.pos_to_row(offsets, lines, finish)
  end_col = end_col + segment.char_len(text, finish)

  return { top + start_row, start_col, top + end_row, end_col }
end

---@param buf integer
local function clear_marks(buf)
  if valid_buf(buf) then
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  end
end

--- Fade out everything before/after the focus range with two extmarks.
---@param buf integer
---@param focus integer[]
local function apply_marks(buf, focus)
  clear_marks(buf)
  local start_row, start_col, end_row, end_col = focus[1], focus[2], focus[3], focus[4]
  local group = highlight.group
  local priority = config.options.dim.priority or 101

  if start_row > 0 or start_col > 0 then
    api.nvim_buf_set_extmark(buf, ns, 0, 0, {
      end_row = start_row,
      end_col = start_col,
      hl_group = group,
      priority = priority,
      spell = false,
      strict = false,
    })
  end

  local last = api.nvim_buf_line_count(buf) - 1
  local last_len = #line_at(buf, last)
  if end_row < last or end_col < last_len then
    api.nvim_buf_set_extmark(buf, ns, end_row, end_col, {
      end_row = last,
      end_col = -1, -- end of line
      hl_group = group,
      priority = priority,
      spell = false,
      strict = false,
    })
  end

  -- Keep spelling enabled in the focused range only: the faded ranges above
  -- set `spell = false`, so squiggles do not pull the eye back.
  if end_row > start_row or end_col > start_col then
    api.nvim_buf_set_extmark(buf, ns, start_row, start_col, {
      end_row = end_row,
      end_col = end_col,
      spell = true,
    })
  end
end

--- Recompute and apply the focus range for a buffer. Only the current buffer
--- can be refreshed, since the focus position comes from the cursor.
---@param buf? integer
function M.refresh(buf)
  buf = resolve_buf(buf)
  local st = M.state[buf]
  if not st or not st.enabled or not valid_buf(buf) or not editable_buf(buf) then
    return
  end
  if buf ~= api.nvim_get_current_buf() then
    return
  end
  local ok, focus = pcall(compute_focus, buf, st.mode)
  if not ok then
    return
  end
  st.focus = focus
  apply_marks(buf, focus)
end

-- ---------------------------------------------------------------------------
-- Window decorations (optional "zen" look)
-- ---------------------------------------------------------------------------

---@param win integer
---@param hide boolean
local function set_window_ui(win, hide)
  if not api.nvim_win_is_valid(win) then
    return
  end
  if hide then
    if ui_saved[win] then
      return
    end
    local saved = {}
    for opt, value in pairs(UI_OPTS) do
      local ok, current = pcall(api.nvim_get_option_value, opt, { win = win })
      if ok then
        saved[opt] = current
        pcall(api.nvim_set_option_value, opt, value, { win = win })
      end
    end
    ui_saved[win] = saved
  else
    local saved = ui_saved[win]
    if not saved then
      return
    end
    for opt, value in pairs(saved) do
      pcall(api.nvim_set_option_value, opt, value, { win = win })
    end
    ui_saved[win] = nil
  end
end

---@param buf integer
function M._sync_ui(buf)
  if not config.options.ui.hide then
    return
  end
  local st = M.state[buf]
  local want = st ~= nil and st.enabled
  for _, win in ipairs(api.nvim_list_wins()) do
    if api.nvim_win_get_buf(win) == buf then
      set_window_ui(win, want)
    end
  end
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

--- Enable focus mode for the current buffer.
---@param mode? string "sentence", "paragraph" or "line"
---@return boolean
function M.enable(mode)
  local buf = api.nvim_get_current_buf()
  if not editable_buf(buf) then
    notify("focus mode is not available in this buffer", vim.log.levels.WARN)
    return false
  end

  local requested = mode ~= nil
  if requested and not valid_mode(mode) then
    notify(("unknown mode %q (expected sentence, paragraph or line)"):format(tostring(mode)), vim.log.levels.ERROR)
    return false
  end

  local st = get_state(buf)
  local was_enabled = st.enabled
  st.mode = valid_mode(mode) or st.mode or valid_mode(config.options.mode) or "sentence"
  st.enabled = true

  if not was_enabled and config.options.ui.hide_blame then
    blame.acquire()
  end

  -- Apply the window decorations first so the zen layout measures the text
  -- area without numbers/signs, then hide the rest of the layout (sidebars,
  -- statusline, tabline, …), which may move the buffer to a dedicated tab.
  M._sync_ui(buf)
  zen.enter(buf)
  M._sync_ui(buf)
  if zen.is_active() then
    wordcount.enable(buf, api.nvim_get_current_win())
  end
  M.refresh(buf)
  typewriter.refresh()
  vim.b[buf].zenwrite_enabled = true
  vim.b[buf].zenwrite_mode = st.mode

  if config.options.notify then
    notify(("focus: %s"):format(st.mode))
  end
  if not was_enabled or requested then
    emit(buf, "enable")
  end
  return true
end

--- Disable focus mode.
---@param buf? integer defaults to the current buffer
function M.disable(buf)
  buf = resolve_buf(buf)
  local st = M.state[buf]
  local was_enabled = st ~= nil and st.enabled
  if st then
    st.enabled = false
    st.focus = nil
  end
  if was_enabled then
    blame.release()
  end
  clear_marks(buf)
  wordcount.disable()
  zen.leave()
  if valid_buf(buf) then
    vim.b[buf].zenwrite_enabled = false
    vim.b[buf].zenwrite_mode = nil
  end
  M._sync_ui(buf)
  if config.options.notify then
    notify("focus mode off")
  end
  emit(buf, "disable")
end

--- Toggle focus mode.
---@param mode? string optionally switch mode while toggling
---@return boolean
function M.toggle(mode)
  local buf = api.nvim_get_current_buf()
  local st = M.state[buf]
  if st and st.enabled then
    M.disable(buf)
    return false
  end
  return M.enable(mode)
end

--- Switch the focus mode, enabling focus mode if needed.
---@param mode string
---@return boolean
function M.set_mode(mode)
  if not valid_mode(mode) then
    notify(("unknown mode %q (expected sentence, paragraph or line)"):format(tostring(mode)), vim.log.levels.ERROR)
    return false
  end
  local buf = api.nvim_get_current_buf()
  local st = get_state(buf)
  if not st.enabled then
    return M.enable(mode)
  end
  st.mode = valid_mode(mode)
  vim.b[buf].zenwrite_mode = st.mode
  M.refresh(buf)
  if config.options.notify then
    notify(("focus: %s"):format(st.mode))
  end
  emit(buf, "mode")
  return true
end

--- Cycle sentence -> paragraph -> line (enables focus mode if needed).
---@return boolean
function M.next_mode()
  local buf = api.nvim_get_current_buf()
  local st = get_state(buf)
  local index = 1
  for i, m in ipairs(M.modes) do
    if m == st.mode then
      index = i
      break
    end
  end
  local next_mode = M.modes[(index % #M.modes) + 1]
  if not st.enabled then
    return M.enable(next_mode)
  end
  return M.set_mode(next_mode)
end

---@param buf? integer
---@return boolean
function M.is_enabled(buf)
  buf = resolve_buf(buf)
  local st = M.state[buf]
  return st ~= nil and st.enabled
end

---@param buf? integer
---@return string|nil
function M.get_mode(buf)
  buf = resolve_buf(buf)
  local st = M.state[buf]
  return st and st.mode or nil
end

---@param buf? integer
---@return integer[]|nil { start_row, start_col, end_row, end_col }
function M.focus_range(buf)
  buf = resolve_buf(buf)
  local st = M.state[buf]
  return st and st.focus or nil
end

--- Statusline component, e.g. for lualine:
---   { require("zenwrite").status }
---@return string
function M.status()
  local st = M.state[api.nvim_get_current_buf()]
  if not st or not st.enabled then
    return ""
  end
  local icons = { sentence = "»", paragraph = "¶", line = "≡" }
  return ("✍ %s %s"):format(icons[st.mode] or "", st.mode)
end

--- Print the current state (handy while configuring keymaps).
function M.notify_status()
  local buf = api.nvim_get_current_buf()
  local st = M.state[buf]
  if not st or not st.enabled then
    notify("off")
  else
    local range = st.focus
    local location = range and (" lines %d-%d"):format(range[1] + 1, range[3] + 1) or ""
    notify(("on, mode=%s%s"):format(st.mode, location))
  end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

---@param opts? table
function M.setup(opts)
  config.setup(opts)
  highlight.setup(config.options)

  local group = api.nvim_create_augroup("ZenWrite", { clear = true })

  local function refresh_all()
    M.refresh()
    typewriter.refresh()
    wordcount.refresh()
  end

  api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI", "TextChanged", "TextChangedI" }, {
    group = group,
    callback = refresh_all,
  })

  api.nvim_create_autocmd({ "BufEnter", "WinEnter", "BufWinEnter" }, {
    group = group,
    callback = function()
      zen.on_win_enter(api.nvim_get_current_win())
      zen.reassert()
      local buf = api.nvim_get_current_buf()
      M._sync_ui(buf)
      M.refresh(buf)
      typewriter.refresh()
      wordcount.refresh()
    end,
  })

  api.nvim_create_autocmd({ "VimResized", "WinResized" }, {
    group = group,
    callback = function()
      zen.on_resize()
      zen.reassert()
      typewriter.on_resize()
      wordcount.on_resize()
    end,
  })

  api.nvim_create_autocmd("ColorScheme", {
    group = group,
    callback = function()
      highlight.setup(config.options)
      zen.reassert()
      M.refresh()
    end,
  })

  api.nvim_create_autocmd({ "BufWipeout", "BufDelete" }, {
    group = group,
    callback = function(ev)
      local st = M.state[ev.buf]
      if st and st.enabled then
        blame.release()
      end
      typewriter.cleanup_buffer(ev.buf)
      clear_marks(ev.buf)
      local deleted_state = M.state[ev.buf]
      if wordcount.is_visible() and deleted_state and deleted_state.enabled then
        wordcount.disable()
      end
      M.state[ev.buf] = nil
    end,
  })

  api.nvim_create_autocmd("WinClosed", {
    group = group,
    callback = function(ev)
      local win = tonumber(ev.match)
      if win then
        ui_saved[win] = nil
        typewriter.on_win_closed(win)
        wordcount.on_win_closed(win)
        zen.on_win_closed(win)
      end
    end,
  })

  api.nvim_create_autocmd("TabClosed", {
    group = group,
    callback = function()
      vim.schedule(function()
        wordcount.on_tab_closed()
        zen.on_tab_closed()
      end)
    end,
  })

  local function maybe_autostart(target)
    local autostart = config.options.autostart
    if not autostart then
      return
    end
    local buf = target or api.nvim_get_current_buf()
    if buf ~= api.nvim_get_current_buf() then
      return
    end
    local st = M.state[buf]
    if (st and st.enabled) or not editable_buf(buf) then
      return
    end
    local ok
    if autostart == true then
      ok = true
    elseif type(autostart) == "table" then
      ok = vim.tbl_contains(autostart, vim.bo[buf].filetype)
    end
    if ok then
      M.enable()
    end
  end

  api.nvim_create_autocmd("FileType", {
    group = group,
    callback = function(ev)
      maybe_autostart(ev.buf)
    end,
  })

  local keys = config.options.keys or {}
  local function map(lhs, fn, desc)
    if type(lhs) == "string" and lhs ~= "" then
      vim.keymap.set("n", lhs, fn, { desc = "ZenWrite: " .. desc, silent = true })
    end
  end

  map(keys.toggle, function()
    M.toggle()
  end, "toggle focus mode")
  map(keys.mode, function()
    M.next_mode()
  end, "cycle focus mode")
  map(keys.typewriter, function()
    typewriter.toggle()
  end, "toggle typewriter scrolling")

  if config.options.typewriter.enabled then
    typewriter.enable()
  end

  vim.schedule(function()
    maybe_autostart()
  end)
end

M.typewriter = typewriter
M.zen = zen
M.wordcount = wordcount

return M
