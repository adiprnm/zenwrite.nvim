-- Headless test suite. Run with: make test
local focuswrite = require("focuswrite")
local segment = require("focuswrite.segment")
local config = require("focuswrite.config")
local typewriter = require("focuswrite.typewriter")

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

local function new_buf(lines)
  local buf = vim.api.nvim_create_buf(false, true)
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

focuswrite.setup({
  keys = { toggle = false, mode = false, typewriter = false },
  notify = false,
})

local function with_buffer(lines, cursor, fn)
  local buf = new_buf(lines)
  vim.api.nvim_win_set_buf(0, buf)
  vim.api.nvim_win_set_cursor(0, cursor)
  local ok, err = xpcall(fn, debug.traceback, buf)
  focuswrite.disable(buf)
  typewriter.disable()
  vim.api.nvim_buf_delete(buf, { force = true })
  if not ok then
    error(err, 0)
  end
end

local ns = focuswrite._ns

local function marks(buf)
  local out = {}
  for _, mark in ipairs(vim.api.nvim_buf_get_extmarks(buf, ns, 0, -1, { details = true })) do
    local d = mark[4]
    out[#out + 1] = { mark[2], mark[3], d.end_row, d.end_col, d.hl_group }
  end
  return out
end

local lines = {
  "# Judul",
  "",
  "Kalimat pertama. Kalimat kedua ada di sini.",
  "",
  "Paragraf dua lebih panjang.",
}

test("sentence mode fades everything outside the sentence", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    assert(focuswrite.enable("sentence"))
    local focus = focuswrite.focus_range(buf)
    eq(focus, { 2, 0, 2, 16 }, "focus range")
    local m = marks(buf)
    eq(#m, 2, "number of dim marks")
    eq(m[1], { 0, 0, 2, 0, "FocusWriteDim" }, "leading mark")
    eq(m[2], { 2, 16, 4, #lines[5], "FocusWriteDim" }, "trailing mark (end_col resolved to line length)")
    eq(vim.b[buf].focuswrite_enabled, true)
    eq(vim.b[buf].focuswrite_mode, "sentence")
  end)
end)

test("moving the cursor moves the focus", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    focuswrite.enable("sentence")
    vim.api.nvim_win_set_cursor(0, { 3, 20 })
    focuswrite.refresh(buf)
    eq(focuswrite.focus_range(buf), { 2, 17, 2, #lines[3] })
  end)
end)

test("paragraph mode focuses the whole block", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    focuswrite.enable("paragraph")
    eq(focuswrite.focus_range(buf), { 2, 0, 2, #lines[3] })
  end)
end)

test("line mode focuses the current line", function()
  with_buffer(lines, { 5, 2 }, function(buf)
    focuswrite.enable("line")
    eq(focuswrite.focus_range(buf), { 4, 0, 4, #lines[5] })
  end)
end)

test("disabling clears all dim marks", function()
  with_buffer(lines, { 3, 3 }, function(buf)
    focuswrite.enable("sentence")
    eq(#marks(buf), 2)
    focuswrite.disable(buf)
    eq(#marks(buf), 0)
    eq(vim.b[buf].focuswrite_enabled, false)
    eq(focuswrite.is_enabled(buf), false)
  end)
end)

test("no leading mark at the start of the buffer", function()
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    focuswrite.enable("sentence")
    local m = marks(buf)
    eq(#m, 1, "only the trailing region is faded")
    eq(m[1], { 0, 5, 0, #"Satu. Dua.", "FocusWriteDim" })
  end)
end)

test("no trailing mark at the end of the buffer", function()
  with_buffer({ "Satu. Dua." }, { 1, 10 }, function(buf)
    focuswrite.enable("sentence")
    local m = marks(buf)
    eq(#m, 1, "only the leading region is faded")
    eq(m[1], { 0, 0, 0, 6, "FocusWriteDim" })
  end)
end)

test("focus range never points outside the buffer", function()
  with_buffer({ "", "Teks." }, { 1, 0 }, function(buf)
    focuswrite.enable("sentence")
    local f = focuswrite.focus_range(buf)
    assert(f[1] >= 0 and f[3] <= vim.api.nvim_buf_line_count(buf) - 1, vim.inspect(f))
  end)
end)

test("status and mode cycling", function()
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(_)
    eq(focuswrite.status(), "")
    focuswrite.enable("sentence")
    eq(focuswrite.status(), "✍ » sentence")
    focuswrite.next_mode()
    eq(focuswrite.get_mode(), "paragraph")
    focuswrite.next_mode()
    eq(focuswrite.get_mode(), "line")
    focuswrite.next_mode()
    eq(focuswrite.get_mode(), "sentence")
  end)
end)

io.write("\noptions\n")

test("ui.hide hides window decorations while active", function()
  focuswrite.setup({
    keys = { toggle = false, mode = false, typewriter = false },
    ui = { hide = true },
  })
  local number, signcolumn = vim.wo.number, vim.wo.signcolumn
  with_buffer({ "Satu. Dua." }, { 1, 1 }, function(buf)
    focuswrite.enable()
    eq(vim.wo.number, false, "number hidden")
    eq(vim.wo.relativenumber, false, "relativenumber hidden")
    eq(vim.wo.signcolumn, "no", "signcolumn hidden")
    focuswrite.disable(buf)
    eq(vim.wo.number, number, "number restored")
    eq(vim.wo.signcolumn, signcolumn, "signcolumn restored")
  end)
  focuswrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("autostart by filetype", function()
  focuswrite.setup({
    autostart = { "focuswrite_test" },
    keys = { toggle = false, mode = false, typewriter = false },
  })
  local buf = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, buf)
  vim.bo[buf].filetype = "focuswrite_test"
  vim.api.nvim_exec_autocmds("FileType", { pattern = "focuswrite_test" })
  eq(focuswrite.is_enabled(buf), true, "enabled for matching filetype")

  local other = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, other)
  vim.bo[other].filetype = "focuswrite_other"
  vim.api.nvim_exec_autocmds("FileType", { pattern = "focuswrite_other" })
  eq(focuswrite.is_enabled(other), false, "not enabled for other filetypes")

  focuswrite.disable(buf)
  vim.api.nvim_buf_delete(buf, { force = true })
  vim.api.nvim_buf_delete(other, { force = true })
  focuswrite.setup({ keys = { toggle = false, mode = false, typewriter = false } })
end)

test("buffer types that cannot be focused", function()
  local buf = new_buf({ "Satu. Dua." })
  vim.api.nvim_win_set_buf(0, buf)
  vim.bo[buf].buftype = "prompt"
  eq(focuswrite.enable(), false, "prompt buffers are refused")
  eq(focuswrite.is_enabled(buf), false)
  vim.api.nvim_buf_delete(buf, { force = true })
end)

io.write("\ntypewriter\n")

test("typewriter sets scrolloff and padding", function()
  with_buffer({ "satu", "dua", "tiga" }, { 1, 0 }, function(buf)
    local before = vim.wo.scrolloff
    typewriter.enable()
    assert(vim.wo.scrolloff > before, "scrolloff should grow")
    local tw_ns = vim.api.nvim_get_namespaces()["focuswrite.typewriter"]
    local pad = vim.api.nvim_buf_get_extmarks(buf, tw_ns, 0, -1, { details = true })
    eq(#pad, 1, "bottom padding")
    typewriter.disable()
    eq(vim.wo.scrolloff, before, "scrolloff restored")
    eq(#vim.api.nvim_buf_get_extmarks(buf, tw_ns, 0, -1, {}), 0, "padding removed")
  end)
end)

test("dim highlight has a foreground color", function()
  local hl = vim.api.nvim_get_hl(0, { name = "FocusWriteDim", link = false })
  assert(hl and hl.fg, "FocusWriteDim should define a foreground")
end)

test("blend() interpolates between colors", function()
  local highlight = require("focuswrite.highlight")
  eq(highlight.blend(0x000000, 0xffffff, 0), 0x000000)
  eq(highlight.blend(0x000000, 0xffffff, 1), 0xffffff)
  eq(highlight.blend(0x000000, 0xff0000, 0.5), 0x800000)
end)

io.write(("\n%d passed, %d failed\n"):format(pass, fail))
for _, f in ipairs(failures) do
  io.write(("\n[%s]\n%s\n"):format(f.name, f.err))
end

vim.cmd(fail == 0 and "quitall!" or "cquit 1")
