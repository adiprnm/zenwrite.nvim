local M = {}

function M.check()
  local config = require("zenwrite.config")
  local highlight = require("zenwrite.highlight")
  local typewriter = require("zenwrite.typewriter")

  vim.health.start("zenwrite.nvim")

  local version = vim.version()
  vim.health.info(("Neovim: %d.%d.%d"):format(version.major, version.minor, version.patch))

  if version.minor >= 10 or version.major > 0 then
    vim.health.ok("Neovim version supports extmark ranges and virt_lines")
  else
    vim.health.error("Neovim 0.10+ is required (extmark `end_col = -1` and `virt_lines`)")
  end

  local opts = config.options
  vim.health.info(("mode: %s"):format(opts.mode))
  vim.health.info(("autostart: %s"):format(tostring(opts.autostart)))
  vim.health.info(("dim amount: %s"):format(tostring(opts.dim.amount)))
  vim.health.info(("typewriter: %s (offset %s)"):format(tostring(typewriter.is_enabled()), tostring(opts.typewriter.offset)))
  vim.health.info(("zen mode: %s (max_width %s)"):format(tostring(opts.ui.zen), tostring(opts.ui.max_width)))
  vim.health.info(("word count: %s"):format(tostring(opts.ui.word_count)))
  vim.health.info(("hide blame: %s"):format(tostring(opts.ui.hide_blame)))
  vim.health.info(("flat dim: %s"):format(tostring(opts.dim.flat ~= false)))

  local hl = vim.api.nvim_get_hl(0, { name = highlight.group, link = false })
  if hl and hl.fg then
    vim.health.ok(("highlight %s = %s"):format(highlight.group, highlight.hex(hl.fg)))
  else
    vim.health.warn(("%s has no foreground color"):format(highlight.group))
  end

  if vim.o.background == "light" then
    vim.health.info("light background detected")
  else
    vim.health.info("dark background detected")
  end

  if vim.o.termguicolors then
    vim.health.ok("'termguicolors' is enabled")
  else
    vim.health.info("'termguicolors' is disabled; the dim color is approximated by the terminal palette")
  end

  if vim.fn.has("nvim-0.12") == 1 then
    vim.health.ok("tested on Neovim 0.12")
  end
end

return M
