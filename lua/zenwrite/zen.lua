--- Zen mode: hide everything except the buffer being written, and keep the
--- text at a comfortable measure.
---
--- When focus mode starts, the buffer is moved into its own tab page (if the
--- current tab page has other windows, e.g. a sidebar) and the statusline,
--- tabline, ruler and winbar are hidden. The original layout is left untouched
--- and comes back when focus mode ends.
---
--- When `ui.max_width` is set, the text is centered on screen by opening two
--- empty "padding" windows on the left and right. The padding windows are
--- created with `winfixwidth`/`winfixbuf`, so nothing can resize them or
--- replace their buffer.
local M = {}

local api = vim.api
local config = require("zenwrite.config")

---@type boolean
M.active = false

---@type table|nil
local session = nil
---@type table|nil
local saved_options = nil

---@type table<integer, boolean>
local fillers = {}
---@type integer|nil
local pad_left = nil
---@type integer|nil
local pad_right = nil
---@type integer|nil
local pad_bottom = nil

---@type integer|nil
local editor_win = nil
---@type table<integer, table>
local editor_saved = {}
---@type integer|nil
local filler_buf = nil

local laying_out = false
local redirecting = false
local lualine_hidden = false

-- ---------------------------------------------------------------------------
-- Statusline plugins
-- ---------------------------------------------------------------------------

--- Ask lualine (if installed) to hide its statusline/winbar. Setting
--- 'laststatus' is not enough: with `globalstatus` lualine keeps a bar drawn at
--- the bottom of the screen and refreshes it after our own hooks.
local function hide_lualine()
  if lualine_hidden then
    return
  end
  local ok, lualine = pcall(require, "lualine")
  if not ok or type(lualine) ~= "table" or type(lualine.hide) ~= "function" then
    return
  end
  pcall(lualine.hide, { place = { "statusline", "winbar" }, unhide = false })
  lualine_hidden = true
end

local function show_lualine()
  if not lualine_hidden then
    return
  end
  lualine_hidden = false
  local ok, lualine = pcall(require, "lualine")
  if not ok or type(lualine) ~= "table" then
    return
  end
  if type(lualine.show) == "function" then
    pcall(lualine.show)
  end
end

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

-- ---------------------------------------------------------------------------
-- Options
-- ---------------------------------------------------------------------------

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

-- ---------------------------------------------------------------------------
-- Measuring
-- ---------------------------------------------------------------------------

--- Resolve `ui.max_width` to a number of text columns.
---@return integer|nil
local function max_text_width()
  local value = config.options.ui.max_width
  local columns = vim.o.columns
  if type(value) == "string" then
    local pct = tonumber(value:match("^(%d+)%%$"))
    if not pct then
      return nil
    end
    return math.max(1, math.floor(columns * pct / 100))
  end
  if type(value) ~= "number" or value <= 0 then
    return nil
  end
  return math.floor(value)
end

---@param win integer
---@return integer
local function text_offset(win)
  local info = vim.fn.getwininfo(win)[1]
  return info and info.textoff or 0
end

--- Compute { window_width, left, right } for the editor window.
---@param win integer
---@return integer|nil width window width including the gutter
---@return integer left
---@return integer right
local function measure(win)
  local text_width = max_text_width()
  if not text_width then
    return nil
  end
  local columns = vim.o.columns
  local offset = text_offset(win)
  -- The window is a bit wider than the text area when numbers/signs are on.
  local width = math.min(text_width + offset, columns)
  -- Two vertical separators are needed (one per padding window).
  local margin = columns - width - 2
  -- The gutter is inside the editor window; subtract it from the left side so
  -- the *text* ends up centered, not the window.
  local available = margin - offset
  if available < 4 then
    return nil
  end
  local left = math.floor(available / 2)
  return width, left, margin - left
end

-- ---------------------------------------------------------------------------
-- Padding windows
-- ---------------------------------------------------------------------------

--- Remove 'eob'/'vert' markers (so the padding is really blank and no
--- separator lines are drawn around the text).
---@param value string
---@return string
local function blank_fillchars(value)
  local parts = {}
  for part in value:gmatch("[^,]+") do
    local key = part:match("^(.-):")
    if key ~= "eob" and key ~= "vert" then
      parts[#parts + 1] = part
    end
  end
  parts[#parts + 1] = "eob: "
  parts[#parts + 1] = "vert: "
  return table.concat(parts, ",")
end

---@return integer
local function get_filler_buf()
  if filler_buf and api.nvim_buf_is_valid(filler_buf) then
    return filler_buf
  end
  filler_buf = api.nvim_create_buf(false, true)
  vim.bo[filler_buf].buftype = "nofile"
  vim.bo[filler_buf].bufhidden = "hide"
  vim.bo[filler_buf].swapfile = false
  vim.bo[filler_buf].modifiable = false
  vim.bo[filler_buf].readonly = true
  return filler_buf
end

---@param win integer
---@param horizontal? boolean bottom row instead of a side column
local function configure_filler(win, horizontal)
  vim.wo[win].winfixwidth = not horizontal
  vim.wo[win].winfixheight = horizontal == true
  pcall(function()
    vim.wo[win].winfixbuf = true
  end)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].foldcolumn = "0"
  vim.wo[win].statuscolumn = ""
  vim.wo[win].cursorline = false
  vim.wo[win].colorcolumn = ""
  vim.wo[win].fillchars = blank_fillchars(vim.wo[win].fillchars)
  fillers[win] = true
end

---@param win integer
local function close_filler(win)
  fillers[win] = nil
  if win == pad_left then
    pad_left = nil
  elseif win == pad_right then
    pad_right = nil
  elseif win == pad_bottom then
    pad_bottom = nil
  end
  if api.nvim_win_is_valid(win) then
    pcall(api.nvim_win_close, win, true)
  end
end

local function close_fillers()
  for win in pairs(fillers) do
    if api.nvim_win_is_valid(win) then
      pcall(api.nvim_win_close, win, true)
    end
  end
  fillers = {}
  pad_left, pad_right, pad_bottom = nil, nil, nil
  editor_saved = {}
end

--- The row between the text and the counter is a split separator. Blank it on
--- every window involved so it reads as an empty gap and never as a status bar
--- (even when a statusline plugin forces 'laststatus' back on).
local function blank_window(win)
  if not api.nvim_win_is_valid(win) or editor_saved[win] then
    return
  end
  local saved = {
    statusline = api.nvim_get_option_value("statusline", { win = win }),
    winhighlight = api.nvim_get_option_value("winhighlight", { win = win }),
    fillchars = api.nvim_get_option_value("fillchars", { win = win }),
  }
  editor_saved[win] = saved
  pcall(api.nvim_set_option_value, "statusline", " ", { win = win })
  local hl = saved.winhighlight ~= "" and (saved.winhighlight .. ",") or ""
  pcall(
    api.nvim_set_option_value,
    "winhighlight",
    hl .. "StatusLine:ZenWriteGap,StatusLineNC:ZenWriteGap,StatusLineTerm:ZenWriteGap,StatusLineTermNC:ZenWriteGap",
    { win = win }
  )
  pcall(api.nvim_set_option_value, "fillchars", blank_fillchars(saved.fillchars) .. ",horiz: ,horizup: ,horizdown: ,verthoriz: ", {
    win = win,
  })
end

local function restore_window(win)
  local saved = editor_saved[win]
  if not saved then
    return
  end
  editor_saved[win] = nil
  if api.nvim_win_is_valid(win) then
    pcall(api.nvim_set_option_value, "statusline", saved.statusline, { win = win })
    pcall(api.nvim_set_option_value, "winhighlight", saved.winhighlight, { win = win })
    pcall(api.nvim_set_option_value, "fillchars", saved.fillchars, { win = win })
  end
end

local function blank_separator()
  if not (editor_win and api.nvim_win_is_valid(editor_win)) then
    return
  end
  -- 'laststatus' 0 hides the separator row's contents; keep it pinned because
  -- statusline plugins may set it back while zen mode is on.
  if vim.o.laststatus ~= 0 then
    pcall(function()
      vim.o.laststatus = 0
    end)
  end
  for _, win in ipairs({ editor_win, pad_bottom, pad_left, pad_right }) do
    if win then
      blank_window(win)
    end
  end
end

local function restore_separator()
  for win in pairs(editor_saved) do
    restore_window(win)
  end
end

--- Create/resize the padding windows around `editor_win`.
local function apply_layout()
  if laying_out or not editor_win or not api.nvim_win_is_valid(editor_win) then
    return
  end
  if not config.options.ui.zen or not M.active then
    return
  end

  laying_out = true
  local ok, err = pcall(function()
    local buf = get_filler_buf()
    local width, left, right = measure(editor_win)

    if not width then
      if pad_left then
        close_filler(pad_left)
      end
      if pad_right then
        close_filler(pad_right)
      end
    else
      if left > 0 then
        if not (pad_left and api.nvim_win_is_valid(pad_left)) then
          pad_left = api.nvim_open_win(buf, false, { split = "left", win = editor_win })
          configure_filler(pad_left)
        end
      elseif pad_left then
        close_filler(pad_left)
      end

      if right > 0 then
        if not (pad_right and api.nvim_win_is_valid(pad_right)) then
          pad_right = api.nvim_open_win(buf, false, { split = "right", win = editor_win })
          configure_filler(pad_right)
        end
      elseif pad_right then
        close_filler(pad_right)
      end
    end

    if config.options.ui.word_count then
      if not (pad_bottom and api.nvim_win_is_valid(pad_bottom)) then
        pad_bottom = api.nvim_open_win(buf, false, { split = "below", win = editor_win })
        configure_filler(pad_bottom, true)
        vim.wo[pad_bottom].statuscolumn = ""
      end
      pcall(api.nvim_win_set_height, pad_bottom, 1)
      blank_separator()
    elseif pad_bottom then
      close_filler(pad_bottom)
      restore_window(editor_win)
    end

    if not width then
      return
    end

    -- Resizing a split redistributes space between its neighbours. Two passes
    -- are enough to land on the exact widths.
    for _ = 1, 3 do
      if pad_left then
        pcall(api.nvim_win_set_width, pad_left, left)
      end
      if pad_right then
        pcall(api.nvim_win_set_width, pad_right, right)
      end
      pcall(api.nvim_win_set_width, editor_win, width)
      local done = api.nvim_win_get_width(editor_win) == width
        and (not pad_left or api.nvim_win_get_width(pad_left) == left)
        and (not pad_right or api.nvim_win_get_width(pad_right) == right)
      if done then
        break
      end
    end

  end)
  laying_out = false
  if not ok then
    M._last_error = err
  end
end

-- ---------------------------------------------------------------------------
-- Enter / leave
-- ---------------------------------------------------------------------------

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
  -- A dedicated tab page is needed to hide sidebars, and also to keep a window
  -- for the buffer around when padding windows will be created (so `:q` can
  -- always return to a sensible window).
  -- The row reserved for the counter needs the same dedicated tab as the side
  -- padding: the original layout must come back untouched.
  local needs_padding = measure(win) ~= nil or config.options.ui.word_count
  local origin_tab, origin_win
  if #normal_windows(tab) > 1 or needs_padding then
    local ok = pcall(vim.cmd, "tab split")
    if not ok then
      return
    end
    origin_tab, origin_win = tab, win
  end

  editor_win = api.nvim_get_current_win()
  local winbar = api.nvim_get_option_value("winbar", { win = editor_win })
  local fillchars = api.nvim_get_option_value("fillchars", { win = editor_win })

  saved_options = save_options()
  pcall(function()
    vim.o.laststatus = 0
    vim.o.showtabline = 0
    vim.o.ruler = false
    vim.o.winbar = ""
  end)
  pcall(api.nvim_set_option_value, "fillchars", blank_fillchars(fillchars), { win = editor_win })

  hide_lualine()

  session = {
    buf = buf,
    origin_tab = origin_tab,
    origin_win = origin_win,
    focus_tab = api.nvim_get_current_tabpage(),
    focus_win = editor_win,
    winbar = winbar,
    fillchars = fillchars,
  }
  M.active = true

  apply_layout()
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
  local owin = origin_window(s)

  -- When the editing window is gone (for example the writer pressed `:q`), the
  -- current window can be a padding window. Leave the padding area before
  -- closing it, otherwise the scratch filler buffer can become the current
  -- buffer.
  local in_editor = fwin ~= nil
    and api.nvim_win_is_valid(fwin)
    and fwin == api.nvim_get_current_win()
    and api.nvim_win_get_buf(fwin) == s.buf
  if not in_editor and s.origin_tab and api.nvim_tabpage_is_valid(s.origin_tab) and owin then
    pcall(api.nvim_set_current_tabpage, s.origin_tab)
    pcall(api.nvim_set_current_win, owin)
  end

  close_fillers()
  restore_separator()
  show_lualine()
  editor_win = nil

  restore_options(saved_options)
  saved_options = nil

  if fwin and api.nvim_win_is_valid(fwin) then
    pcall(api.nvim_set_option_value, "winbar", s.winbar, { win = fwin })
    if s.fillchars then
      pcall(api.nvim_set_option_value, "fillchars", s.fillchars, { win = fwin })
    end
  end

  -- Carry the cursor position back to the original window when we are still
  -- in the dedicated tab, so the transition is invisible to the writer. Only
  -- the cursor position is portable: the two windows can have different
  -- widths/heights (and a scrolloff-driven typewriter), so restoring the whole
  -- view could push the cursor to a different line.
  if
    owin
    and fwin
    and api.nvim_win_is_valid(fwin)
    and api.nvim_get_current_win() == fwin
    and api.nvim_win_get_buf(fwin) == api.nvim_win_get_buf(owin)
  then
    local pos = api.nvim_win_get_cursor(fwin)
    pcall(api.nvim_win_call, owin, function()
      local view = vim.fn.winsaveview()
      view.lnum = pos[1]
      view.col = pos[2]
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

-- ---------------------------------------------------------------------------
-- Keep things in place
-- ---------------------------------------------------------------------------

--- Resize the padding after a terminal/window resize.
function M.on_resize()
  if not M.active then
    return
  end
  apply_layout()
end

---@param win integer
function M.on_win_closed(win)
  if fillers[win] then
    fillers[win] = nil
    if win == pad_left then
      pad_left = nil
    elseif win == pad_right then
      pad_right = nil
    elseif win == pad_bottom then
      pad_bottom = nil
      restore_window(editor_win)
    end
    return
  end

  -- The editing window was closed (e.g. `:q`). End the session cleanly instead
  -- of leaving the writer on a blank padding window.
  if M.active and win == editor_win then
    local buf = session and session.buf
    vim.schedule(function()
      if buf then
        pcall(function()
          require("zenwrite").disable(buf)
        end)
      end
    end)
  end
end

--- Keep the cursor out of the padding windows.
---@param win integer
function M.on_win_enter(win)
  if not M.active or not fillers[win] or redirecting then
    return
  end
  if editor_win and api.nvim_win_is_valid(editor_win) then
    redirecting = true
    pcall(api.nvim_set_current_win, editor_win)
    redirecting = false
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
  fillers = {}
  pad_left, pad_right, pad_bottom = nil, nil, nil
  editor_saved = {}
  editor_win = nil
  show_lualine()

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

--- Re-apply the blank separator/statusline state. Statusline plugins and
--- colorschemes may reset 'laststatus' or the window highlights at any time
--- while zen mode is on, so this is called again on window/buffer events.
function M.reassert()
  if not M.active then
    return
  end
  hide_lualine()
  blank_separator()
end

---@param win integer
---@return boolean
function M.is_filler(win)
  return fillers[win] == true
end

--- Padding windows of the active zen session, left first then right.
---@return integer[]
function M.filler_windows()
  local out = {}
  if pad_left and api.nvim_win_is_valid(pad_left) then
    out[#out + 1] = pad_left
  end
  if pad_right and api.nvim_win_is_valid(pad_right) and pad_right ~= pad_left then
    out[#out + 1] = pad_right
  end
  if pad_bottom and api.nvim_win_is_valid(pad_bottom) then
    out[#out + 1] = pad_bottom
  end
  return out
end

--- The one-row window below the gap that holds the floating word count.
---@return integer|nil
function M.bottom_filler()
  return pad_bottom and api.nvim_win_is_valid(pad_bottom) and pad_bottom or nil
end

return M
