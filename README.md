# zenwrite.nvim

*Zen + write.* A distraction-free, iA Writer style writing environment for
Neovim: **focus mode**, **typewriter scrolling**, a **centered measure**, a
**full zen layout** and a **floating word count**, for people who write prose
in Markdown (or LaTeX, Typst, org, plain text…).

When focus mode is on, everything except the sentence (or paragraph, or line)
you are editing fades into the background. The focused range keeps its normal
syntax highlighting, so headings, emphasis and links still look like
themselves. Everything else becomes a flat, quiet gray — the same way iA Writer
grays out the rest of the document.

```
┌──────────────────────────────────────────────────────────────┐
│                                                              │
│   # Bab satu                                    (dimmed)    │
│                                                              │
│   Ini kalimat pertama.  ◀── fully bright, syntax preserved   │
│                                                              │
│   Kalimat kedua juga ada di sini.               (dimmed)     │
│                                                              │
│   Paragraf berikutnya tetap redup.              (dimmed)     │
│                                                              │
│                      42 kata                    (floating)  │
└──────────────────────────────────────────────────────────────┘
```

## Features

- **Sentence focus** — only the sentence under the cursor stays bright.
- **Paragraph focus** — only the current paragraph stays bright.
- **Line focus** — only the current line stays bright.
- **Theme-aware dim color** — computed by blending your `Normal` foreground
  into the background (`dim.amount`, default `0.85`), or set your own color /
  highlight group. Works with transparent color schemes too (neutral fallback
  instead of black).
- **Syntax in the focused sentence is untouched**; outside it, colors and
  attributes are flattened so the faded text can no longer pull your eye.
- **Spell checking follows the focus** — squiggles only appear in the focused
  sentence (unless you turn `spell` off), so faded text stays quiet.
- **Typewriter scrolling** — the cursor line is kept vertically centered
  (configurable `offset`), with invisible padding below the file so the last
  line can be centered too.
- **Zen mode (on by default)** — every other window is hidden, including
  neo-tree, explorers, quickfix panes and other plugin UI, together with the
  statusline, tabline, ruler and winbar. The buffer temporarily lives in its
  own tab page, so your layout comes back untouched when focus ends.
- **Comfortable measure** — the text is centered at `ui.max_width` columns
  (80 by default, so it is never too wide or too narrow), using two invisible
  padding windows on the sides.
- **Floating word count** — a slightly dimmed counter at the bottom of the
  screen while zen mode is on, updated as you type and gone when focus mode
  ends.
- **Git blame hidden** — inline blame annotations from gitsigns.nvim or
  blamer.nvim disappear while focus mode is on and come back when it ends.
- **lualine aware** — the statusline (including `globalstatus`) is hidden while
  zen mode is on, so it cannot come back or cover the word count.
- Hide `number`, `relativenumber`, `signcolumn`, `cursorline`, `foldcolumn`,
  `colorcolumn` and `list` while focus mode is on.
- **Autostart** for selected filetypes.
- **Paragraph/sentence detection** built for prose: Markdown headings, lists,
  quotes, fenced code and tables are handled, sentences may span hard-wrapped
  lines, abbreviations (`Dr.`, `dll.`, `e.g.`), initials, numbers (`3.14`),
  ellipses and CJK punctuation (`。！？`) are understood.
- Statusline component, `:checkhealth` support, no dependencies.

## Requirements

- Neovim **0.10+** (developed and tested on 0.12, uses extmark ranges and
  `virt_lines`)
- A font/terminal with true color is recommended so the fade is smooth

## Installation

### lazy.nvim

From a local checkout:

```lua
{
  "zenwrite.nvim",
  dir = "~/Projects/zenwrite.nvim",
  opts = {},
}
```

Or from Git:

```lua
{
  "adiprnm/zenwrite.nvim",
  opts = {},
}
```

With lazy loading:

```lua
{
  "adiprnm/zenwrite.nvim",
  event = "VeryLazy",
  keys = {
    { "<leader>wz", function() require("zenwrite").toggle() end, desc = "Focus mode" },
    { "<leader>wM", function() require("zenwrite").next_mode() end, desc = "Focus mode: next" },
    { "<leader>wt", function() require("zenwrite.typewriter").toggle() end, desc = "Typewriter" },
  },
  opts = {},
}
```

### Manual

```sh
git clone https://github.com/adiprnm/zenwrite.nvim \
  ~/.local/share/nvim/site/pack/plugins/start/zenwrite.nvim
```

Then in your `init.lua`:

```lua
require("zenwrite").setup({})
```

Default commands (`:ZenWrite`, `:Typewriter`) and keymaps are created for
you. Keymaps are only created when the plugin is loaded, so with a lazy-loaded
setup prefer defining the keys yourself (see above).

## Setup

```lua
require("zenwrite").setup({
  -- Default focus granularity: "sentence" | "paragraph" | "line".
  mode = "sentence",

  -- Enable focus mode automatically. true = every buffer, or a list of
  -- filetypes, e.g. { "markdown", "text", "norg", "tex", "typst" }.
  autostart = false,

  dim = {
    -- How far unfocused text fades into the background (0..1).
    -- 0.85 = strong fade; lower it (e.g. 0.7) if you still want to read ahead.
    amount = 0.85,

    -- Fixed color instead of blending Normal's fg into its bg.
    -- "#rrggbb", or a highlight group name to link to (e.g. "Comment").
    fg = nil,

    -- Also render unfocused text in italics.
    italic = false,

    -- Drop bold/italic/underline from unfocused text (flat quiet gray).
    flat = true,

    -- Extmark priority. Must stay above treesitter's default (100) so the
    -- faded color wins.
    priority = 101,
  },

  typewriter = {
    -- Start with typewriter scrolling enabled.
    enabled = false,

    -- Vertical position of the cursor line (fraction of window height).
    offset = 0.5,

    -- Invisible padding below the buffer so the last line can be centered.
    padding = true,
  },

  ui = {
    -- Hide numbers, sign column, cursorline, … while focus mode is on.
    hide = true,

    -- Hide everything else: other windows (neo-tree, explorers, quickfix, …),
    -- statusline, tabline, ruler and winbar. The layout is restored when focus
    -- mode ends.
    zen = true,

    -- Maximum width of the text column in zen mode (in columns).
    -- A percentage string such as "60%" is also accepted; 0 disables it.
    max_width = 80,

    -- Hide inline git blame (gitsigns.nvim / blamer.nvim) while focused.
    hide_blame = true,

    -- Floating word count at the bottom of the screen in zen mode.
    word_count = true,
  },

  sentence = {
    -- Extra abbreviations that never end a sentence (built-ins already
    -- include English and Indonesian ones).
    abbreviations = { "dkk", "yth" },

    -- When true, "see no. 5" stays one sentence: a terminator followed by a
    -- lowercase word does not split. Off by default.
    require_capital = false,
  },

  keys = {
    toggle = "<leader>wz", -- toggle focus mode
    mode = "<leader>wM", -- cycle sentence -> paragraph -> line
    typewriter = "<leader>wt", -- toggle typewriter scrolling
    -- Set any of them to false to disable it.
  },

  notify = false,
})
```

## Commands

| Command                   | Description                                      |
| ------------------------- | ------------------------------------------------ |
| `:ZenWrite`             | Toggle focus mode                                |
| `:ZenWrite on`          | Enable focus mode                                |
| `:ZenWrite off`         | Disable focus mode                               |
| `:ZenWrite sentence`    | Enable/switch to sentence focus                  |
| `:ZenWrite paragraph`   | Enable/switch to paragraph focus                 |
| `:ZenWrite line`        | Enable/switch to line focus                      |
| `:ZenWrite status`      | Print the current state                          |
| `:Typewriter`             | Toggle typewriter scrolling                      |
| `:Typewriter on` / `off`  | Enable/disable typewriter scrolling              |
| `:checkhealth zenwrite` | Show configuration and highlight information     |

## Default keymaps

| Key           | Action                                              |
| ------------- | --------------------------------------------------- |
| `<leader>wz`  | Toggle focus mode                                   |
| `<leader>wM`  | Cycle sentence → paragraph → line                   |
| `<leader>wt`  | Toggle typewriter scrolling                         |

## Lua API

```lua
local focus = require("zenwrite")

focus.enable("sentence")   -- or "paragraph", "line"; also enables
focus.disable()            -- for the current buffer
focus.toggle()             -- returns true when enabled
focus.set_mode("paragraph")
focus.next_mode()
focus.refresh()            -- force a repaint of the focus range

focus.is_enabled(buf)      -- boolean
focus.get_mode(buf)        -- "sentence" | "paragraph" | "line" | nil
focus.focus_range(buf)     -- { start_row, start_col, end_row, end_col }
focus.status()             -- statusline string, "" when off

local typewriter = require("zenwrite.typewriter")
typewriter.enable()
typewriter.disable()
typewriter.toggle()
typewriter.is_enabled()
```

### Statusline (lualine)

```lua
require("lualine").setup({
  sections = {
    lualine_x = {
      require("zenwrite").status,
      "encoding",
      "filetype",
    },
  },
})
```

`vim.b.zenwrite_enabled` and `vim.b.zenwrite_mode` are also kept up to date
for plain `statusline`/`winbar` expressions.

### Autocommands

```lua
vim.api.nvim_create_autocmd("User", {
  pattern = "ZenWriteChanged",
  callback = function(ev)
    -- ev.data = { buf, action = "enable"|"disable"|"mode", enabled, mode }
  end,
})
```

## How it works

The dimming is done with two buffer extmarks per redraw: one covering
everything before the focus range and one covering everything after it. The
highlight group only sets a foreground color, so Vim combines it with syntax
and treesitter attributes: colors fade, bold/italic survive, and the focused
range is not decorated at all.

The dim color is derived from your colorscheme (`Normal` foreground mixed
towards `Normal` background by `dim.amount`), and is recomputed on
`:colorscheme`. If your theme has a transparent background, a neutral gray
(or white for light backgrounds) is used as the blend target, so faded text
stays gray instead of turning black. For an exact color, set
`dim.fg = "#3a3a3a"`, or link the group with `dim.fg = "Comment"`.

Typewriter scrolling uses a large window-local `scrolloff` plus invisible
`virt_lines` below the buffer. Because Neovim cannot scroll above the first
buffer line, the top of the file is anchored to the top of the window; the
cursor is centered as soon as you are half a screen into the document. (This is
true for every scrolloff-based typewriter implementation.)

Zen mode is layout-preserving: if the tab page has more than one window (a
sidebar is open), focus mode moves the buffer into a fresh tab page with a
single window (`:tab split`). The original tab page — neo-tree, splits and all
— is left exactly as it was and is returned to when focus mode is turned off
(cursor and scroll position are carried over). If there is only one window, no
tab is created; the statusline/tabline are simply hidden.

The measure (`ui.max_width`) is implemented with two empty padding windows
with `winfixwidth`/`winfixbuf`, so plugins cannot resize them or replace their
buffer. The cursor is kept out of them, and they are removed when focus mode
ends. The padding is recomputed on `VimResized`, so the text follows terminal
resizes. When padding is needed, the dedicated tab page is always used, which
also means `:q` inside the focused tab brings back the original window instead
of leaving you on a blank padding window.

With `ui.word_count` on, zen mode opens a small, non-focusable floating window
at the bottom center of the screen, inside a reserved one-row split. A blank
row separates the text from the counter (the split's statusline is blanked, so
nothing statusline-like is drawn). The counter uses `wordcount()` on the buffer
you are writing, follows resizes and closes when focus mode ends. It never
changes the buffer or takes the cursor away from the text.

The faded ranges also carry `spell = false` extmarks, which stops spell
squiggles from appearing outside the focused sentence while `spell` stays on.

### Sentence detection

Sentences are detected inside a block of consecutive non-blank lines. A
terminator (`.`, `!`, `?`, `…`, `。`, `！`, `？`) followed by whitespace ends a
sentence, with these exceptions:

- the word before the dot is a known abbreviation (`Dr.`, `dll.`, `e.g.`, …),
- the dot follows a single letter (`J. Smith`),
- the dot is part of a number (`3.14`) — no whitespace follows anyway,
- `sentence.require_capital` is on and the next word starts lowercase.

Closing quotes and brackets belong to the sentence they end, and sentences may
span hard-wrapped line breaks. Markdown block markers (headings, list items,
fences, table rows, horizontal rules) start a new block; blockquote lines are
treated as one paragraph. When the cursor is on a blank line, the nearest block
below is focused. A trailing blank line with no text after it is its own empty
block, so starting a new paragraph does not light up the previous paragraph's
first sentence before you have typed anything.

## Notes

- Focus mode only works in regular (`buftype == ""` or `acwrite`) buffers;
  plugin-managed buffers such as neo-tree, explorers, help, quickfix or
  terminals are refused.
- `vim.b.zenwrite_enabled` is per buffer: focus mode keeps working when you
  switch buffers, and follows each buffer's own state.
- With `ui.zen = true` the buffer lives in an extra tab page while focus mode
  is on. This also happens when only the word-count row needs reserving, so the
  original layout always comes back untouched. Closing that tab or switching
  to another tab ends the zen layout (focus mode itself stays on until you
  toggle it off). If you open a new sidebar while writing, it will be visible
  in the focus tab; close it or leave focus mode to get your layout back.
- Set `ui.zen = false` if you prefer the fades without any layout changes (the
  floating word count is part of the zen layout and is hidden too).
- If the same buffer is shown in two windows, the focus follows the cursor of
  the window you last entered.
- `ui.hide` stores and restores the window options it changes; nothing is
  written to your config.
- Insert-mode completion popups, diagnostics, etc. are unaffected.
- Floating windows (completion docs, hover, notifications) are not closed by
  zen mode; they are transient/content-related and disappear on their own.
- The padding windows for `ui.max_width` are regular splits, but they are
  blank, unfocusable (`winfixwidth` + cursor redirect) and not editable.
  Setting `ui.max_width = 0` disables the measure.

## Development

```sh
make test   # headless test suite (no dependencies)
make fmt    # stylua, if installed
```

The test suite covers block detection, sentence splitting, dim extmark ranges,
window option handling, autostart and typewriter state.

## Inspiration

The focus/typewriter concept and the writing feel come from
[iA Writer](https://ia.net/writer). zenwrite.nvim is an independent,
dependency-free implementation for Neovim.

## License

MIT. See [LICENSE](LICENSE).
