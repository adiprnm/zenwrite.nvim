--- Highlight group management (the color used for unfocused text).
local M = {}

M.group = "ZenWriteDim"
M.word_count_group = "ZenWriteWordCount"
M.gap_group = "ZenWriteGap"

local function as_number(color)
  if type(color) == "number" then
    return color
  elseif type(color) == "string" then
    local hex = color:match("^#(%x%x%x%x%x%x)$")
    if hex then
      return tonumber(hex, 16)
    end
  end
  return nil
end

---@param n integer
---@return string
function M.hex(n)
  return string.format("#%06x", math.floor(n) % 0x1000000)
end

local function channels(n)
  n = math.floor(n) % 0x1000000
  return math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256
end

--- Blend `fg` towards `bg`. amount = 0 keeps fg, amount = 1 returns bg.
---@param fg integer 24-bit color
---@param bg integer 24-bit color
---@param amount number 0..1
---@return integer
function M.blend(fg, bg, amount)
  amount = math.max(0, math.min(1, amount or 0.5))
  local fr, fg_, fb = channels(fg)
  local br, bg_, bb = channels(bg)
  local function mix(f, b)
    return math.floor(f + (b - f) * amount + 0.5)
  end
  return mix(fr, br) * 65536 + mix(fg_, bg_) * 256 + mix(fb, bb)
end

--- Resolve the color of a highlight group.
---@param name string
---@param attribute "fg"|"bg"
---@return integer|nil
function M.group_color(name, attribute)
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = name, link = false })
  if not ok or type(hl) ~= "table" then
    return nil
  end
  return as_number(hl[attribute])
end

--- Groups that usually expose the color scheme's editor background, used when
--- "Normal" is transparent (many themes ship a transparent background).
local BG_CANDIDATES = {
  "Normal",
  "NormalFloat",
  "Pmenu",
  "CursorLine",
  "StatusLineNC",
  "StatusLine",
  "TabLineFill",
  "SignColumn",
}

--- Best guess at the color behind the text.
---@return integer
local function background_color()
  for _, name in ipairs(BG_CANDIDATES) do
    local bg = M.group_color(name, "bg")
    if bg then
      return bg
    end
  end
  -- Transparent themes remove `bg` from every group above. Blending 85% of
  -- the foreground into pure black would make unfocused text almost black,
  -- so fall back to a neutral gray that still reads as faded on a dark
  -- terminal. Use dim.fg when an exact color is needed.
  return vim.o.background == "light" and 0xffffff or 0x303030
end

--- The floating word count should be quieter than the text but still easy to
--- read, so fade it less than the unfocused prose (dim.amount defaults to .85).
local function setup_word_count()
  local fg = M.group_color("Normal", "fg") or M.group_color("Comment", "fg")
  if not fg then
    vim.api.nvim_set_hl(0, M.word_count_group, { link = "Comment" })
    return
  end
  vim.api.nvim_set_hl(0, M.word_count_group, {
    fg = M.hex(M.blend(fg, background_color(), 0.4)),
  })
end

--- (Re)define the ZenWriteDim highlight group from the current options and
--- the active color scheme.
---@param cfg table
function M.setup(cfg)
  setup_word_count()
  -- Blank separator between the text and the word count: it must read as
  -- empty space, not as a status bar.
  vim.api.nvim_set_hl(0, M.gap_group, { link = "Normal" })

  local spec = (cfg and cfg.dim) or {}

  -- A non-hex string is treated as a highlight group to link to.
  if type(spec.fg) == "string" and not spec.fg:match("^#%x%x%x%x%x%x$") then
    vim.api.nvim_set_hl(0, M.group, { link = spec.fg })
    return
  end

  local amount = spec.amount or 0.85
  local color = as_number(spec.fg)

  if not color then
    local fg = M.group_color("Normal", "fg") or M.group_color("Comment", "fg")
    if fg then
      color = M.blend(fg, background_color(), amount)
    end
  end

  if not color then
    color = M.group_color("Comment", "fg") or 0x7f7f7f
  end

  vim.api.nvim_set_hl(0, M.group, {
    fg = M.hex(color),
    italic = spec.italic or nil,
    -- "flat" drops bold/italic coming from syntax or treesitter, so faded
    -- text does not keep pulling the eye.
    nocombine = spec.flat and true or nil,
  })
end

return M
