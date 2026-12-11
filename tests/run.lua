-- Headless test suite. Run with: make test
local zenwrite = require("zenwrite")
local segment = require("zenwrite.segment")
local config = require("zenwrite.config")
local typewriter = require("zenwrite.typewriter")

local pass, fail = 0, 0
local failures = {}

local function test(name, fn)
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    pass = pass + 1
    io.write(("  ok   %s\n"):format(name))
  else
    fail = fail + 1
    failures[#failures + 1] = { name = name, err = err }
    io.write(("  FAIL %s\n"):format(name))
  end
end

local function eq(actual, expected, what)
  local a = vim.inspect(actual)
  local e = vim.inspect(expected)
  if a ~= e then
    error(("%s: expected %s, got %s"):format(what or "value", e, a), 2)
  end
end

local function normal_wins(tab)
  local out = {}
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(tab or 0)) do
    if vim.api.nvim_win_get_config(w).relative == "" then
      out[#out + 1] = w
    end
  end
  return out
end

local function new_buf(lines)
  -- A regular (non-scratch) buffer: buftype is "", like a file being edited.
  local buf = vim.api.nvim_create_buf(true, false)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  return buf
end

local function sentence(text, needle, opts)
  local ok, err = pcall(config.abbreviations)
  assert(ok, err)
  local pos = text:find(needle, 1, true)
  assert(pos, "needle not found: " .. needle)
  local s, e = segment.sentence_range(text, pos, config.abbreviations(), opts)
  return text:sub(s, e)
end

io.write("\nsegment.block\n")

test("paragraph spans consecutive lines", function()
  local b = new_buf({ "satu", "dua", "", "tiga" })
  eq({ segment.block(b, 0) }, { 0, 1 })
  eq({ segment.block(b, 1) }, { 0, 1 })
  eq({ segment.block(b, 3) }, { 3, 3 })
  vim.api.nvim_buf_delete(b, { force = true })
end)

test("blank line focuses the block below", function()
  local b = new_buf({ "satu", "", "tiga" })
  eq({ segment.block(b, 1) }, { 2, 2 })
  vim.api.nvim_buf_delete(b, { force = true })
end)

test("trailing blank line is its own empty block", function()
  local b = new_buf({ "satu dua", "" })
  eq({ segment.block(b, 1) }, { 1, 1 })
  vim.api.nvim_buf_delete(b, { force = true })
end)

test("heading is its own block", function()
  local b = new_buf({ "# Judul", "Teks di bawah heading" })
  eq({ segment.block(b, 0) }, { 0, 0 })
  eq({ segment.block(b, 1) }, { 1, 1 })
  vim.api.nvim_buf_delete(b, { force = true })
end)

test("list items are separate blocks, continuations merge", function()
  local b = new_buf({ "- satu", "  lanjutan", "- dua" })
  eq({ segment.block(b, 0) }, { 0, 1 })
  eq({ segment.block(b, 1) }, { 0, 1 })
  eq({ segment.block(b, 2) }, { 2, 2 })
  vim.api.nvim_buf_delete(b, { force = true })
end)

test("blockquote lines form one block", function()
  local b = new_buf({ "> satu", "> dua" })
  eq({ segment.block(b, 1) }, { 0, 1 })
  vim.api.nvim_buf_delete(b, { force = true })
end)

test("empty buffer", function()
  local b = new_buf({ "" })
  eq({ segment.block(b, 0) }, { 0, 0 })
  vim.api.nvim_buf_delete(b, { force = true })
end)

io.write("\nsegment.sentence_range\n")

test("plain sentences", function()
  eq(sentence("Halo dunia. Apa kabar?", "dunia"), "Halo dunia.")
  eq(sentence("Halo dunia. Apa kabar?", "kabar"), "Apa kabar?")
end)

test("multiple terminators", function()
  eq(sentence("Apa?! Tidak mungkin.", "Apa"), "Apa?!")
end)

test("abbreviations", function()
  eq(sentence("Dr. Smith pergi. Dia tidur.", "Smith"), "Dr. Smith pergi.")
  eq(sentence("Lihat dll. lainnya. Selesai.", "lainnya"), "Lihat dll. lainnya.")
end)

test("decimals do not split", function()
  eq(sentence("Versi 3.14 dirilis. Bagus.", "3.14"), "Versi 3.14 dirilis.")
end)

test("closing quotes belong to the sentence", function()
  eq(sentence('Dia bilang "Stop." Lalu pergi.', "Stop"), 'Dia bilang "Stop."')
end)

test("ellipsis and CJK terminators", function()
  eq(sentence("Tunggu… lalu pergi. Oke.", "Tunggu"), "Tunggu…")
  eq(sentence("Tunggu… lalu pergi. Oke.", "lalu"), "lalu pergi.")
  eq(sentence("你好。世界！", "世界"), "世界！")
end)

test("sentences can span line breaks", function()
  eq(sentence("Satu kalimat\npanjang. Dua.", "panjang"), "Satu kalimat\npanjang.")
end)

test("require_capital", function()
  local opts = { require_capital = true }
  eq(sentence("lihat no. 5 dulu. Selesai.", "no", opts), "lihat no. 5 dulu.")
  eq(sentence("Satu. dua. Tiga.", "dua", opts), "Satu. dua.")
end)

test("cursor at end of line stays in the sentence", function()
  local text = "Halo dunia. Apa kabar?"
  local s, e = segment.sentence_range(text, #"Halo dunia.", config.abbreviations())
  eq(text:sub(s, e), "Halo dunia.")
  s, e = segment.sentence_range(text, #text + 5, config.abbreviations())
  eq(text:sub(s, e), "Apa kabar?")
end)

io.write("\nintegration\n")

zenwrite.setup({
  keys = { toggle = false, mode = false, typewriter = false },
  notify = false,
})

local function with_buffer(lines, cursor, fn)
  local buf = new_buf(lines)
  vim.api.nvim_win_set_buf(0, buf)
  vim.api.nvim_win_set_cursor(0, cursor)
  local ok, err = xpcall(fn, debug.traceback, buf)
  zenwrite.disable(buf)
  typewriter.disable()
  vim.api.nvim_buf_delete(buf, { force = true })
  if not ok then
    error(err, 0)
  end
end

local ns = zenwrite._ns

local function marks(buf)
  local out = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
    local d = mark[4]
    if d.hl_group == "ZenWriteDim" then
      out[#out + 1] = { mark[2], mark[3], d.end_row, d.end_col, d.hl_group }
    end
  end
  return out
end

local function spell_marks(buf)
  local out = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
    if mark[4].spell then
      out[#out + 1] = { mark[2], mark[3], mark[4].end_row, mark[4].end_col }
    end
  end
  return out
end

test("floating word count appears on first enable", function()
  with_buffer({ "satu dua" }, { 1, 1 }, function(_)
    zenwrite.enable()
    assert(zenwrite.wordcount.is_visible(), "floating counter is open")
    eq(zenwrite.wordcount.text(), "2 kata", "count on first enable")
  end)
end)

local lines = {
  "# Judul",
  "",
  "Kalimat pertama. Kalimat kedua ada di sini.",
  "",
  "Paragraf dua lebih panjang.",
}

test("sentence mode fades everything outside the sentence", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    assert(zenwrite.enable("sentence"))
    local focus = zenwrite.focus_range(buf)
    eq(focus, { 2, 0, 2, 16 }, "focus range")
    local m = marks(buf)
    eq(#m, 2, "number of dim marks")
    eq(m[1], { 0, 0, 2, 0, "ZenWriteDim" }, "leading mark")
    eq(m[2], { 2, 16, 4, #lines[5], "ZenWriteDim" }, "trailing mark (end_col resolved to line length)")
    eq(spell_marks(buf), { { 2, 0, 2, 16 } }, "spell checking limited to the focus")
    for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
      if mark[4].hl_group == "ZenWriteDim" then
        eq(mark[4].spell, false, "spell checking disabled on faded ranges")
      end
    end
    eq(vim.b[buf].zenwrite_enabled, true)
    eq(vim.b[buf].zenwrite_mode, "sentence")
  end)
end)

test("moving the cursor moves the focus", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    zenwrite.enable("sentence")
    vim.api.nvim_win_set_cursor(0, { 3, 20 })
    zenwrite.refresh(buf)
    eq(zenwrite.focus_range(buf), { 2, 17, 2, #lines[3] })
  end)
end)

test("paragraph mode focuses the whole block", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    zenwrite.enable("paragraph")
    eq(zenwrite.focus_range(buf), { 2, 0, 2, #lines[3] })
  end)
end)

test("line mode focuses the current line", function()
  with_buffer(lines, { 5, 2 }, function(buf)
    zenwrite.enable("line")
    eq(zenwrite.focus_range(buf), { 4, 0, 4, #lines[5] })
  end)
end)

test("disabling clears all dim marks", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    zenwrite.enable("sentence")
    eq(#marks(buf), 2)
    zenwrite.disable(buf)
    eq(#marks(buf), 0)
    eq(vim.b[buf].zenwrite_enabled, false)
    eq(zenwrite.is_enabled(buf), false)
  end)
end)

test("no leading mark at the start of the buffer", function()
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    zenwrite.enable("sentence")
    local m = marks(buf)
    eq(#m, 1, "only the trailing region is faded")
    eq(m[1], { 0, 5, 0, #"Satu. Dua.", "ZenWriteDim" })
  end)
end)

test("no trailing mark at the end of the buffer", function()
  with_buffer({ "Satu. Dua." }, { 1, 10 }, function(buf)
    zenwrite.enable("sentence")
    local m = marks(buf)
    eq(#m, 1, "only the leading region is faded")
    eq(m[1], { 0, 0, 0, 6, "ZenWriteDim" })
  end)
end)

test("empty new paragraph does not focus the previous sentence", function()
  with_buffer({ "Kalimat pertama. Kalimat kedua.", "" }, { 2, 0 }, function(buf)
    zenwrite.enable("sentence")
    eq(zenwrite.focus_range(buf), { 1, 0, 1, 0 }, "empty focus range")
    eq(marks(buf), { { 0, 0, 1, 0, "ZenWriteDim" } }, "the whole document is faded")

    -- Once the writer types, the new paragraph becomes the focused block.
    vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "Ide baru" })
    vim.api.nvim_win_set_cursor(0, { 2, 1 })
    zenwrite.refresh(buf)
    eq(zenwrite.focus_range(buf), { 1, 0, 1, #"Ide baru" })
  end)
end)

test("focus range never points outside the buffer", function()
  with_buffer({ "", "Teks." }, { 1, 0 }, function(buf)
    zenwrite.enable("sentence")
    local f = zenwrite.focus_range(buf)
    assert(f[1] >= 0 and f[3] <= vim.api.nvim_buf_line_count(buf) - 1, vim.inspect(f))
  end)
end)

test("status and mode cycling", function()
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(_)
    eq(zenwrite.status(), "")
    zenwrite.enable("sentence")
    eq(zenwrite.status(), "✍ » sentence")
    zenwrite.next_mode()
    eq(zenwrite.get_mode(), "paragraph")
    zenwrite.next_mode()
    eq(zenwrite.get_mode(), "line")
    zenwrite.next_mode()
    eq(zenwrite.get_mode(), "sentence")
  end)
end)

io.write("\noptions\n")

test("ui.hide hides window decorations while active", function()
  zenwrite.setup({
    keys = { toggle = false, mode = false, typewriter = false },
    ui = { hide = true },
  })
  local number, signcolumn = vim.wo.number, vim.wo.signcolumn
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    zenwrite.enable()
    eq(vim.wo.number, false, "number hidden")
    eq(vim.wo.relativenumber, false, "relativenumber hidden")
    eq(vim.wo.signcolumn, "no", "signcolumn hidden")
    zenwrite.disable(buf)
    eq(vim.wo.number, number, "number restored")
    eq(vim.wo.signcolumn, signcolumn, "signcolumn restored")
  end)
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("autostart by filetype", function()
  zenwrite.setup({
    autostart = { "zenwrite_test" },
    keys = { toggle = false, mode = false, typewriter = false },
  })
  local buf = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, buf)
  vim.bo[buf].filetype = "zenwrite_test"
  vim.api.nvim_exec_autocmds("FileType", { pattern = "zenwrite_test" })
  eq(zenwrite.is_enabled(buf), true, "enabled for matching filetype")

  local other = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, other)
  vim.bo[other].filetype = "zenwrite_other"
  vim.api.nvim_exec_autocmds("FileType", { pattern = "zenwrite_other" })
  eq(zenwrite.is_enabled(other), false, "not enabled for other filetypes")

  zenwrite.disable(buf)
  vim.api.nvim_buf_delete(buf, { force = true })
  vim.api.nvim_buf_delete(other, { force = true })
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("sidebar and scratch buffers are refused", function()
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { "sidebar" })
  vim.bo[buf].buftype = "nofile" -- like neo-tree / explorers
  vim.api.nvim_win_set_buf(0, buf)
  local ok = zenwrite.enable()
  local enabled = zenwrite.is_enabled(buf)
  zenwrite.disable(buf)
  vim.api.nvim_buf_delete(buf, { force = true })
  eq(ok, false, "nofile buffers are refused")
  eq(enabled, false)
end)

test("buffer types that cannot be focused", function()
  local buf = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, buf)
  vim.bo[buf].buftype = "prompt"
  eq(zenwrite.enable(), false, "prompt buffers are refused")
  eq(zenwrite.is_enabled(buf), false)
  vim.api.nvim_buf_delete(buf, { force = true })
end)

test("zen moves the buffer into a single-window tab", function()
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false }, ui = { word_count = false } })
  local buf = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, buf)
  vim.cmd("split")
  local tabs = vim.fn.tabpagenr("$")
  local laststatus, showtabline, ruler = vim.o.laststatus, vim.o.showtabline, vim.o.ruler

  zenwrite.enable("sentence")
  eq(vim.fn.tabpagenr("$"), tabs + 1, "a dedicated tab page is created")
  eq(#normal_wins(0), 1, "the focused tab has a single window")
  eq(vim.o.laststatus, 0, "statusline hidden")
  eq(vim.o.showtabline, 0, "tabline hidden")
  eq(vim.o.ruler, false, "ruler hidden")
  eq(vim.wo.winbar, "", "winbar hidden")

  zenwrite.disable(buf)
  eq(vim.fn.tabpagenr("$"), tabs, "the dedicated tab page is closed again")
  eq(#normal_wins(0), 2, "the original split layout is back")
  eq(vim.o.laststatus, laststatus, "statusline restored")
  eq(vim.o.showtabline, showtabline, "tabline restored")
  eq(vim.o.ruler, ruler, "ruler restored")

  vim.cmd("only")
  vim.api.nvim_buf_delete(buf, { force = true })
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("zen does not add a tab for a single-window layout", function()
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false }, ui = { word_count = false } })
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    local tabs = vim.fn.tabpagenr("$")
    zenwrite.enable()
    eq(vim.fn.tabpagenr("$"), tabs, "no extra tab")
    eq(vim.o.laststatus, 0, "statusline still hidden")
    zenwrite.disable(buf)
    eq(vim.fn.tabpagenr("$"), tabs, "still no extra tab")
  end)
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("zen can be disabled", function()
  zenwrite.setup({
    keys = { toggle = false, mode = false, typewriter = false },
    ui = { zen = false },
  })
  local buf = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, buf)
  vim.cmd("split")
  local tabs = vim.fn.tabpagenr("$")
  zenwrite.enable()
  eq(vim.fn.tabpagenr("$"), tabs, "layout is left alone")
  eq(vim.o.laststatus, 2, "statusline untouched")
  zenwrite.disable(buf)
  vim.cmd("only")
  vim.api.nvim_buf_delete(buf, { force = true })
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("zen keeps the text at max_width", function()
  zenwrite.setup({
    keys = { toggle = false, mode = false, typewriter = false },
    ui = { max_width = 60, word_count = false },
  })
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    local zen = require("zenwrite.zen")
    local columns = vim.o.columns
    zenwrite.enable()
    local editor = vim.api.nvim_get_current_win()
    eq(vim.api.nvim_win_get_width(editor), math.min(60, columns), "editor width")
    local pads = {}
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if zen.is_filler(win) then
        pads[#pads + 1] = vim.api.nvim_win_get_width(win)
      end
    end
    if columns >= 60 + 2 + 4 then
      eq(#pads, 2, "two padding windows")
      assert(pads[1] >= 2 and pads[2] >= 2, "padding should be symmetric")
      eq(pads[1] + pads[2] + 60 + 2, columns, "widths fill the screen")
    end
    zenwrite.disable(buf)
    eq(#normal_wins(0), 1, "padding windows removed")
  end)
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("max_width = 0 disables the measure", function()
  zenwrite.setup({
    keys = { toggle = false, mode = false, typewriter = false },
    ui = { max_width = 0, word_count = false },
  })
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    zenwrite.enable()
    eq(#normal_wins(0), 1, "no padding windows")
    zenwrite.disable(buf)
  end)
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("blame annotations are hidden and restored", function()
  vim.g.blamer_loaded = 1
  vim.g.blamer_enabled = 1
  local calls = {}
  vim.api.nvim_create_user_command("BlamerHide", function()
    calls.hide = true
    vim.g.blamer_enabled = 0
  end, {})
  vim.api.nvim_create_user_command("BlamerShow", function()
    calls.show = true
    vim.g.blamer_enabled = 1
  end, {})
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    zenwrite.enable()
    eq(calls.hide, true, "blame hidden on enable")
    zenwrite.disable(buf)
    eq(calls.show, true, "blame restored on disable")
  end)
  pcall(vim.api.nvim_del_user_command, "BlamerHide")
  pcall(vim.api.nvim_del_user_command, "BlamerShow")
  vim.g.blamer_loaded = nil
  vim.g.blamer_enabled = nil
end)

test("lualine is hidden while zen mode is on", function()
  local saved = package.loaded["lualine"]
  local state = { hidden = false, hide_calls = 0, show_calls = 0 }
  package.loaded["lualine"] = {
    hide = function()
      state.hidden = true
      state.hide_calls = state.hide_calls + 1
    end,
    show = function()
      state.hidden = false
      state.show_calls = state.show_calls + 1
    end,
  }
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    zenwrite.enable()
    eq(state.hidden, true, "lualine hidden on enable")
    zenwrite.zen.reassert()
    eq(state.hide_calls, 1, "hiding is idempotent")
    zenwrite.disable(buf)
    eq(state.hidden, false, "lualine restored on disable")
  end)
  package.loaded["lualine"] = saved
end)

test("gitsigns current_line_blame is hidden and restored", function()
  local keys = { "gitsigns", "gitsigns.config", "gitsigns.current_line_blame" }
  local saved = {}
  for _, k in ipairs(keys) do
    saved[k] = package.loaded[k]
  end
  local cfg = { current_line_blame = true }
  package.loaded["gitsigns"] = {
    toggle_current_line_blame = function(value)
      cfg.current_line_blame = value
    end,
  }
  package.loaded["gitsigns.config"] = { config = cfg }
  package.loaded["gitsigns.current_line_blame"] = { refresh = function() end }

  local blame = require("zenwrite.blame")
  blame.acquire()
  eq(cfg.current_line_blame, false, "blame disabled")
  blame.release()
  eq(cfg.current_line_blame, true, "blame re-enabled")

  for _, k in ipairs(keys) do
    package.loaded[k] = saved[k]
  end
end)

test("dim is flat (nocombine) by default", function()
  local hl = vim.api.nvim_get_hl(0, { name = "ZenWriteDim", link = false })
  eq(hl.nocombine, true, "nocombine set")
end)

test("word count color is dimmed less than unfocused prose", function()
  local normal = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
  local dim = vim.api.nvim_get_hl(0, { name = "ZenWriteDim", link = false })
  local wc = vim.api.nvim_get_hl(0, { name = "ZenWriteWordCount", link = false })
  local highlight = require("zenwrite.highlight")
  assert(normal.fg and dim.fg and wc.fg, "all three groups have a foreground")
  eq(wc.fg, highlight.blend(normal.fg, highlight.group_color("Normal", "bg") or 0x303030, 0.4))
  assert(wc.fg ~= dim.fg, "word count should not be as faint as the dimmed text")
end)

io.write("\ntypewriter\n")

test("typewriter sets scrolloff and padding", function()
  with_buffer({ "satu", "dua", "tiga" }, { 1, 0 }, function(buf)
    local before = vim.wo.scrolloff
    typewriter.enable()
    assert(vim.wo.scrolloff > before, "scrolloff should grow")
    local tw_ns = vim.api.nvim_get_namespaces()["zenwrite.typewriter"]
    local pad = vim.api.nvim_buf_get_extmarks(buf, tw_ns, 0, -1, { details = true })
    eq(#pad, 1, "bottom padding")
    typewriter.disable()
    eq(vim.wo.scrolloff, before, "scrolloff restored")
    eq(#vim.api.nvim_buf_get_extmarks(buf, tw_ns, 0, -1, {}), 0, "padding removed")
  end)
end)

test("floating word count follows the zen buffer", function()
  local wc = zenwrite.wordcount
  with_buffer({ "satu dua", "tiga" }, { 1, 1 }, function(buf)
    zenwrite.enable("sentence")
    assert(wc.is_visible(), "floating counter is open")
    eq(vim.o.laststatus, 0, "statusline stays hidden")
    eq(wc.text(), "3 kata", "initial count")

    local w = wc.window()
    local cfg = vim.api.nvim_win_get_config(w)
    eq(cfg.relative, "editor", "screen-relative float")
    eq(cfg.focusable, false, "counter never takes the cursor")
    eq(vim.wo[w].winhighlight, "NormalFloat:ZenWriteWordCount", "counter text is dimmed")
    assert(cfg.row >= vim.o.lines - vim.o.cmdheight - 2, "counter sits at the bottom")
    eq(cfg.col, math.floor((vim.o.columns - #"3 kata") / 2), "counter is centered")

    local old_lines = vim.o.lines
    vim.o.lines = old_lines - 3
    vim.api.nvim_exec_autocmds("VimResized", {})
    local bar = vim.fn.getwininfo(zenwrite.zen.bottom_filler())[1]
    eq(vim.api.nvim_win_get_config(w).row, bar.winrow - 1, "counter follows the reserved row")
    vim.o.lines = old_lines
    vim.api.nvim_exec_autocmds("VimResized", {})

    vim.api.nvim_buf_set_lines(buf, 1, 2, false, { "tiga empat" })
    vim.api.nvim_exec_autocmds("TextChanged", {})
    eq(wc.text(), "4 kata", "count is updated")
    eq(wc.window(), w, "the same float is reused")
  end)
  eq(zenwrite.wordcount.is_visible(), false, "counter closes on disable")
end)

test("a blank row separates the text from the word count", function()
  zenwrite.setup({
    keys = { toggle = false, mode = false, typewriter = false },
    ui = { max_width = 40 },
  })
  with_buffer({ string.rep("kata ", 40) }, { 1, 1 }, function(buf)
    zenwrite.enable()
    local w = zenwrite.wordcount.window()
    assert(w, "floating counter is open")
    local cfg = vim.api.nvim_win_get_config(w)
    local bar = zenwrite.zen.bottom_filler()
    assert(bar, "a one-row window below the editor holds the counter")

    local editor = vim.fn.getwininfo(vim.api.nvim_get_current_win())[1]
    local info = vim.fn.getwininfo(bar)[1]
    eq(info.height, 1, "counter row is one line tall")
    eq(info.winrow - 1, cfg.row, "counter sits in that row")

    -- The row between the editor and the counter is a blank separator.
    local gap = editor.winrow + editor.height
    eq(gap + 1, info.winrow, "gap row between text and counter")
    eq(cfg.row, info.winrow - 1, "counter below the gap")
    eq(vim.wo[vim.api.nvim_get_current_win()].statusline, " ", "separator shows nothing")
    assert(
      vim.wo[vim.api.nvim_get_current_win()].winhighlight:find("StatusLine:ZenWriteGap", 1, true),
      "separator is painted like normal text"
    )
    eq(vim.o.laststatus, 0, "no statusline")
    eq(cfg.col, math.floor((vim.o.columns - #zenwrite.wordcount.text()) / 2), "still centered")

    local editor_win = vim.api.nvim_get_current_win()
    local height = vim.api.nvim_win_get_height(editor_win)
    for _ = 1, 5 do
      zenwrite.zen.on_resize()
    end
    eq(vim.api.nvim_win_get_height(editor_win), height, "resize must not shrink the editor")
  end)
  eq(zenwrite.zen.bottom_filler(), nil, "reserved row removed on disable")
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("word count can be disabled", function()
  zenwrite.setup({
    keys = { toggle = false, mode = false, typewriter = false },
    ui = { word_count = false },
  })
  with_buffer({ "satu dua" }, { 1, 1 }, function(_)
    zenwrite.enable()
    eq(zenwrite.wordcount.is_visible(), false)
  end)
  zenwrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("dim highlight has a foreground color", function()
  local hl = vim.api.nvim_get_hl(0, { name = "ZenWriteDim", link = false })
  assert(hl and hl.fg, "ZenWriteDim should define a foreground")
end)

test("transparent background fades to gray, not black", function()
  local highlight = require("zenwrite.highlight")
  local names = {
    "Normal",
    "NormalFloat",
    "Pmenu",
    "CursorLine",
    "StatusLineNC",
    "StatusLine",
    "TabLineFill",
    "SignColumn",
  }
  local saved = {}
  for _, name in ipairs(names) do
    saved[name] = vim.api.nvim_get_hl(0, { name = name, link = false })
  end
  local old_background = vim.o.background

  local ok, err = pcall(function()
    vim.o.background = "dark"
    for _, name in ipairs(names) do
      local hl = vim.deepcopy(saved[name])
      hl.bg = "NONE"
      vim.api.nvim_set_hl(0, name, hl)
    end
    vim.api.nvim_set_hl(0, "Normal", { fg = 0xd3c6aa, bg = "NONE" })
    highlight.setup({ dim = { amount = 0.85, flat = true } })

    local hl = vim.api.nvim_get_hl(0, { name = highlight.group, link = false })
    eq(hl.fg, 0x484742, "dim color with transparent background")
  end)

  vim.o.background = old_background
  for _, name in ipairs(names) do
    vim.api.nvim_set_hl(0, name, saved[name])
  end
  highlight.setup(config.options)
  if not ok then
    error(err, 0)
  end
end)

test("blend() interpolates between colors", function()
  local highlight = require("zenwrite.highlight")
  eq(highlight.blend(0x000000, 0xffffff, 0), 0x000000)
  eq(highlight.blend(0x000000, 0xffffff, 1), 0xffffff)
  eq(highlight.blend(0x000000, 0xff0000, 0.5), 0x800000)
end)

io.write(("\n%d passed, %d failed\n"):format(pass, fail))
for _, f in ipairs(failures) do
  io.write(("\n[%s]\n%s\n"):format(f.name, f.err))
end

vim.cmd(fail == 0 and "quitall!" or "cquit 1")
