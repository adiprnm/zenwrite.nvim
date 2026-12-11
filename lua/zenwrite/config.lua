--- Configuration handling for zenwrite.nvim.
local M = {}

---@class ZenWriteConfig
---@field mode "sentence"|"paragraph"|"line"
---@field autostart boolean|string[]
---@field dim { amount?: number, fg?: string, italic?: boolean, flat?: boolean, priority?: integer }
---@field typewriter { enabled?: boolean, offset?: number, padding?: boolean }
---@field ui { hide?: boolean, zen?: boolean, max_width?: integer|string, hide_blame?: boolean, word_count?: boolean }
---@field sentence { abbreviations?: string[], require_capital?: boolean }
---@field keys { toggle?: string|false, mode?: string|false, typewriter?: string|false }
---@field notify boolean

---@type ZenWriteConfig
M.defaults = {
  -- Default focus granularity. One of "sentence", "paragraph" or "line".
  mode = "sentence",

  -- Automatically enable focus mode. `true` for every buffer, or a list of
  -- filetypes (e.g. { "markdown", "text" }).
  autostart = false,

  dim = {
    -- How much the unfocused text fades into the background (0..1).
    -- 0 keeps the original color, 1 makes it identical to the background.
    amount = 0.85,

    -- Use a fixed color instead of blending Normal's foreground into its
    -- background. Accepts "#rrggbb" or a highlight group name to link to
    -- (e.g. "Comment").
    fg = nil,

    -- Render unfocused text in italics as well.
    italic = false,

    -- Drop syntax attributes (bold/italic/underline) from unfocused text so
    -- it becomes a flat, quiet gray instead of still drawing attention.
    flat = true,

    -- Extmark priority. Needs to be above treesitter's default (100) so the
    -- faded foreground wins over syntax colors while bold/italic stay intact.
    priority = 101,
  },

  typewriter = {
    -- Start with typewriter scrolling enabled.
    enabled = false,

    -- Where the cursor line sits vertically, as a fraction of the window
    -- height. 0.5 = centered.
    offset = 0.5,

    -- Add invisible virtual lines below the buffer so the last line can be
    -- scrolled to the middle of the window too. (The top edge is anchored to
    -- the top of the window: Neovim cannot scroll above the first buffer line.)
    padding = true,
  },

  ui = {
    -- Hide line numbers, sign column, cursorline etc. while focus mode is on.
    hide = true,

    -- Zen mode: hide every other window (neo-tree, explorers, quickfix, …),
    -- the statusline, tabline and winbar. The buffer is temporarily moved to
    -- its own tab page, so the previous layout comes back when focus ends.
    zen = true,

    -- While zen mode is active, center the text at this maximum width (in
    -- columns). A percentage string such as "60%" is also accepted; 0 turns
    -- the measure off. 80 columns is a comfortable width for prose.
    max_width = 80,

    -- Hide inline git blame (gitsigns.nvim / blamer.nvim) while focus mode is
    -- on.
    hide_blame = true,

    -- Show a floating word count at the bottom of the screen in zen mode.
    word_count = true,
  },

  sentence = {
    -- Extra abbreviations (besides the built-in list) that should never end a
    -- sentence, e.g. { "dll", "dsb", "hlm" }.
    abbreviations = {},

    -- When true, a terminator followed by a lowercase word does not end a
    -- sentence ("see no. 5" stays one sentence). Off by default, matching how
    -- iA Writer behaves for prose.
    require_capital = false,
  },

  keys = {
    -- Toggle focus mode.
    toggle = "<leader>wz",
    -- Cycle sentence -> paragraph -> line.
    mode = "<leader>wM",
    -- Toggle typewriter scrolling.
    typewriter = "<leader>wt",
  },

  -- Show a notification when focus mode is toggled or the mode changes.
  notify = false,
}

---@type ZenWriteConfig
M.options = vim.deepcopy(M.defaults)

--- Merge user options into the defaults.
---@param opts table|nil
---@return ZenWriteConfig
function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  M._abbrev = nil
  return M.options
end

--- Abbreviation lookup table (built once, invalidated by setup()).
---@return table<string, boolean>
function M.abbreviations()
  if M._abbrev then
    return M._abbrev
  end
  local set = {}
  for _, word in ipairs(require("zenwrite.segment").default_abbreviations) do
    set[word] = true
  end
  for _, word in ipairs(M.options.sentence.abbreviations or {}) do
    word = tostring(word):lower():gsub("%.", "")
    if word ~= "" then
      set[word] = true
    end
  end
  M._abbrev = set
  return set
end

return M
