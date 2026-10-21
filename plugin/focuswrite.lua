--- User commands. Loaded once at startup (or when the plugin is lazy-loaded).
if vim.g.loaded_focuswrite then
  return
end
vim.g.loaded_focuswrite = true

local modes = { "on", "off", "toggle", "sentence", "paragraph", "line", "status" }

local function complete_list(list)
  return function(arg)
    return vim.tbl_filter(function(m)
      return m:find(arg, 1, true) == 1
    end, list)
  end
end

vim.api.nvim_create_user_command("FocusWrite", function(cmd)
  local M = require("focuswrite")
  local arg = cmd.args:lower()
  if arg == "" or arg == "toggle" then
    M.toggle()
  elseif arg == "on" or arg == "enable" then
    M.enable()
  elseif arg == "off" or arg == "disable" then
    M.disable()
  elseif arg == "sentence" or arg == "paragraph" or arg == "line" then
    M.set_mode(arg)
  elseif arg == "status" then
    M.notify_status()
  else
    vim.notify(
      ("focuswrite.nvim: unknown argument %q (expected on, off, toggle, sentence, paragraph, line, status)"):format(
        cmd.args
      ),
      vim.log.levels.ERROR
    )
  end
end, {
  nargs = "?",
  complete = complete_list(modes),
  desc = "Toggle iA Writer style focus mode",
})

vim.api.nvim_create_user_command("Typewriter", function(cmd)
  local typewriter = require("focuswrite.typewriter")
  local arg = cmd.args:lower()
  if arg == "" or arg == "toggle" then
    typewriter.toggle()
  elseif arg == "on" or arg == "enable" then
    typewriter.enable()
  elseif arg == "off" or arg == "disable" then
    typewriter.disable()
  else
    vim.notify(
      ("focuswrite.nvim: unknown argument %q (expected on, off, toggle)"):format(cmd.args),
      vim.log.levels.ERROR
    )
  end
end, {
  nargs = "?",
  complete = complete_list({ "on", "off", "toggle" }),
  desc = "Toggle typewriter scrolling",
})
