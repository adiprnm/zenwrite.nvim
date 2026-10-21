--- Highlight group management (the color used for unfocused text).
local M = {}

M.group = "FocusWriteDim"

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

--- (Re)define the FocusWriteDim highlight group from the current options and
--- the active color scheme.
---@param cfg table
function M.setup(cfg)
  local spec = (cfg and cfg.dim) or {}

  -- A non-hex string is treated as a highlight group to link to.
  if type(spec.fg) == "string" and not spec.fg:match("^#%x%x%x%x%x%x$") then
    vim.api.nvim_set_hl(0, M.group, { link = spec.fg })
    return
  end

  local color = as_number(spec.fg)

  if not color then
    local fg = M.group_color("Normal", "fg")
    local bg = M.group_color("Normal", "bg")
    if fg then
      if bg then
        color = M.blend(fg, bg, spec.amount or 0.62)
      else
        -- Transparent background: prefer the color scheme's Comment color so
        -- the result still fits the palette.
        color = M.group_color("Comment", "fg")
        if not color then
          local fallback = vim.o.background == "light" and 0xffffff or 0x000000
          color = M.blend(fg, fallback, spec.amount or 0.62)
        end
      end
    end
  end

  if not color then
    color = M.group_color("Comment", "fg") or 0x7f7f7f
  end

  vim.api.nvim_set_hl(0, M.group, {
    fg = M.hex(color),
    italic = spec.italic or nil,
  })
end

return M
