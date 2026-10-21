-- Minimal init for headless tests: put the repo on the runtimepath.
vim.opt.runtimepath:prepend(vim.fn.getcwd())
vim.opt.termguicolors = true
vim.opt.swapfile = false
vim.cmd("runtime plugin/focuswrite.lua")
