--- Floating word count shown at the bottom of the screen while zen mode is
--- active. It lives in its own non-focusable window, so it never takes the
--- cursor away from the text and leaves the buffer untouched.
local M = {}

local api = vim.api
local config = require("zenwrite.config")
local highlight = require("zenwrite.highlight")
local zen = require("zenwrite.zen")

---@type integer|nil
local win = nil
---@type integer|nil
local display_buf = nil
---@type integer|nil
local target_buf = nil
---@type integer|nil
local target_win = nil
---@type string|nil
local shown = nil
local last_row, last_col, last_width
local updating = false

local function valid_win(w)
  return type(w) == "number" and api.nvim_win_is_valid(w)
end

local function valid_buf(buf)
  return type(buf) == "number" and api.nvim_buf_is_valid(buf)
end

---@return integer
local function get_display_buf()
  if valid_buf(display_buf) then
    return display_buf
  end
  display_buf = api.nvim_create_buf(false, true)
  vim.bo[display_buf].buftype = "nofile"
  vim.bo[display_buf].bufhidden = "hide"
  vim.bo[display_buf].swapfile = false
  vim.bo[display_buf].modifiable = false
  return display_buf
end

--- Count the words in the focused buffer. `wordcount()` only knows about the
--- current window's buffer, so run it in the editor window rather than in the
--- floating window (or wherever an autocmd happens to fire).
---@param buf integer
---@param w integer
---@return integer
local function count_words(buf, w)
  if valid_win(w) and api.nvim_win_get_buf(w) == buf then
    local ok, counts = pcall(api.nvim_win_call, w, vim.fn.wordcount)
    if ok and type(counts) == "table" then
      return tonumber(counts.words) or 0
    end
  end

  -- Fallback for windows that cannot be entered (should not happen in zen
  -- mode, but a count of zero is worse than a local scan).
  local words = 0
  if valid_buf(buf) then
    for _, line in ipairs(api.nvim_buf_get_lines(buf, 0, -1, false)) do
      words = words + select(2, line:gsub("%S+", ""))
    end
  end
  return words
end

---@param words integer
---@return string
local function label(words)
  return ("%d kata"):format(words)
end

--- Prefer a zen padding window over the text area: a long last line would
--- otherwise sit underneath the counter at the bottom of the screen.
---@param text string
---@param w integer editor window showing the counted buffer
---@return integer row, integer col, integer width
local function placement(text, w)
  local width = math.max(1, #text)
  local row = math.max(0, vim.o.lines - vim.o.cmdheight - 1)

  local tab = valid_win(w) and api.nvim_win_get_tabpage(w) or nil
  local best_col, best_room
  for _, filler in ipairs(zen.filler_windows()) do
    if tab and api.nvim_win_get_tabpage(filler) ~= tab then
      goto continue
    end
    local info = vim.fn.getwininfo(filler)[1]
    if info and info.width >= width then
      local room = info.width - width
      if not best_room or room < best_room then
        best_room = room
        -- wincol is 1-based; float columns are 0-based.
        best_col = info.wincol - 1 + math.floor(room / 2)
      end
    end
    ::continue::
  end
  if best_col then
    return row, math.max(0, best_col), width
  end

  -- No measure/padding (e.g. ui.max_width = 0): keep the old bottom-center
  -- placement so the counter is still visible.
  local col = math.max(0, math.floor((vim.o.columns - width) / 2))
  return row, col, width
end

---@param text string
local function render(text)
  local buf = valid_buf(display_buf) and display_buf or get_display_buf()
  updating = true
  vim.bo[buf].modifiable = true
  pcall(api.nvim_buf_set_lines, buf, 0, -1, false, { text })
  vim.bo[buf].modifiable = false
  shown = text
  updating = false
end

--- Open the floating counter for `buf` in `w`.
---@param buf integer
---@param w integer
---@return boolean
function M.enable(buf, w)
  if not config.options.ui.word_count or not config.options.ui.zen then
    M.disable()
    return false
  end
  if not valid_buf(buf) or not valid_win(w) then
    return false
  end
  if valid_win(win) and target_buf == buf and target_win == w then
    M.refresh()
    return true
  end
  -- A different buffer/window needs a float in that window's tab page.
  M.disable()

  target_buf, target_win = buf, w
  local text = label(count_words(buf, w))
  render(text)
  local row, col, width = placement(text, w)
  local ok, created = pcall(api.nvim_open_win, get_display_buf(), false, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = 1,
    style = "minimal",
    border = "none",
    focusable = false,
    noautocmd = true,
    zindex = 100,
  })
  if not ok then
    target_buf, target_win = nil, nil
    return false
  end
  win = created
  last_row, last_col, last_width = row, col, width
  pcall(function()
    vim.wo[win].winhighlight = "NormalFloat:" .. highlight.word_count_group
    vim.wo[win].cursorline = false
    vim.wo[win].number = false
    vim.wo[win].relativenumber = false
    vim.wo[win].signcolumn = "no"
  end)
  return true
end

--- Close the counter and forget the buffer it was following.
function M.disable()
  if valid_win(win) then
    pcall(api.nvim_win_close, win, true)
  end
  win = nil
  target_buf = nil
  target_win = nil
  shown = nil
  last_row, last_col, last_width = nil, nil, nil
end

--- Update the count, wording and screen position of the floating window.
function M.refresh()
  if not config.options.ui.word_count or not config.options.ui.zen then
    M.disable()
    return
  end
  if updating or not valid_win(win) or not valid_buf(target_buf) then
    return
  end
  if not target_win or not valid_win(target_win) or api.nvim_win_get_buf(target_win) ~= target_buf then
    M.disable()
    return
  end

  local text = label(count_words(target_buf, target_win))
  if text ~= shown then
    render(text)
  end
  local row, col, width = placement(text, target_win)
  if row == last_row and col == last_col and width == last_width then
    return
  end
  local config_ok = pcall(api.nvim_win_set_config, win, {
    relative = "editor",
    row = row,
    col = col,
    width = width,
    height = 1,
    style = "minimal",
    border = "none",
    focusable = false,
    zindex = 100,
  })
  if not config_ok then
    M.disable()
    return
  end
  last_row, last_col, last_width = row, col, width
end

function M.on_resize()
  M.refresh()
end

---@param w integer
function M.on_win_closed(w)
  if w == win then
    win = nil
  end
  if w == target_win then
    M.disable()
  end
end

function M.on_tab_closed()
  M.disable()
end

---@return boolean
function M.is_visible()
  return valid_win(win)
end

--- Exposed for tests.
---@return integer|nil
function M.window()
  return M.is_visible() and win or nil
end

---@return string|nil
function M.text()
  return shown
end

return M
