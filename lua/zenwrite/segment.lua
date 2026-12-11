--- Paragraph / sentence segmentation for prose buffers.
---
--- The buffer is split into "blocks": runs of non-blank lines. Markdown block
--- markers (headings, list items, fences, table rows, horizontal rules) start
--- a new block, so each list item / heading / table row is its own block.
---
--- Sentences are detected inside a block using a small heuristic scanner:
--- terminators (. ! ? … 。 ！ ？) followed by whitespace, with special cases
--- for abbreviations, initials and closing quotes/brackets.
local M = {}

--- Abbreviations that should never terminate a sentence, even when followed
--- by whitespace. Lowercase, without dots.
M.default_abbreviations = {
  -- English
  "mr", "mrs", "ms", "dr", "prof", "sr", "jr", "st", "mt", "vs", "etc",
  "eg", "ie", "fig", "figs", "no", "nos", "vol", "vols", "p", "pp", "ch",
  "sec", "al", "approx", "dept", "est", "inc", "ltd", "co", "corp", "cf",
  "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct",
  "nov", "dec", "sen", "rep", "gov", "gen", "col", "lt", "cmdr", "sgt",
  "capt", "rev", "hon", "pres", "op", "ed", "eds", "trans", "min", "max",
  -- Indonesian
  "dll", "dsb", "dst", "hlm", "hal", "tgl", "sdr", "yth", "sda", "ybs",
  "tsb", "thn", "bln", "jl", "kec", "kab", "prov", "pt", "cv", "dkk",
  "an", "up", "a", "u",
}

-- Byte sequences for multi-byte sentence terminators.
local MULTI_TERM = {
  ["\226\128\166"] = true, -- … U+2026
  ["\227\128\130"] = true, -- 。 U+3002
  ["\239\188\129"] = true, -- ！ U+FF01
  ["\239\188\159"] = true, -- ？ U+FF1F
}

-- CJK terminators where the next sentence starts without a space.
local CJK_TERM = {
  ["\227\128\130"] = true, -- 。 U+3002
  ["\239\188\129"] = true, -- ！ U+FF01
  ["\239\188\159"] = true, -- ？ U+FF1F
}

-- Byte sequences for closing characters that may follow a terminator.
local CLOSERS = {
  ['"'] = true,
  ["'"] = true,
  [")"] = true,
  ["]"] = true,
  ["}"] = true,
  ["\226\128\157"] = true, -- ” U+201D
  ["\226\128\153"] = true, -- ’ U+2019
  ["\194\187"] = true, -- » U+00BB
  ["\239\188\137"] = true, -- ） U+FF09
  ["\239\188\189"] = true, -- ］ U+FF3D
  ["\227\128\141"] = true, -- 」 U+300D
  ["\227\128\143"] = true, -- 』 U+300F
}

-- Lines that begin a new block.
local STARTER = {
  "^%s*#+%s", -- ATX heading
  "^%s*#+%s*$", -- empty heading
  "^%s*```", -- fenced code
  "^%s*~~~",
  "^%s*|.*|%s*$", -- table row
  "^%s*[%-%*_][%-%*_][%-%*_][%-%*_%s]*$", -- horizontal rule
  "^%s*==+%s*$", -- setext heading underline
  "^%s*[-%*+]%s+", -- bullet list item
  "^%s*[-%*+]%s*$", -- empty bullet
  "^%s*%d+[%.)]%s+", -- ordered list item
  "^%s*%d+[%.)]%s*$", -- empty ordered item
}

-- Lines that are a complete block on their own: a following line without a
-- blank line in between does not belong to them.
local SELF_CONTAINED = {
  "^%s*#+%s",
  "^%s*#+%s*$",
  "^%s*```",
  "^%s*~~~",
  "^%s*|.*|%s*$",
  "^%s*[%-%*_][%-%*_][%-%*_][%-%*_%s]*$",
  "^%s*==+%s*$",
}

local function matches_any(patterns, line)
  for i = 1, #patterns do
    if line:find(patterns[i]) then
      return true
    end
  end
  return false
end

---@param line string
---@return boolean
function M.is_blank(line)
  return line:match("^%s*$") ~= nil
end

---@param line string
---@return boolean
function M.is_starter(line)
  return matches_any(STARTER, line)
end

---@param line string
---@return boolean
function M.is_self_contained(line)
  return matches_any(SELF_CONTAINED, line)
end

-- Lazily fetching line reader. Only reads a window of lines around the cursor
-- instead of the whole buffer.
local function reader(buf)
  local cache, lo, hi = {}, 0, 0
  return function(row)
    if row < 0 or row >= vim.api.nvim_buf_line_count(buf) then
      return nil
    end
    if row < lo or row >= hi then
      lo = math.max(0, row - 128)
      hi = lo + 384
      local lines = vim.api.nvim_buf_get_lines(buf, lo, hi, false)
      cache = {}
      hi = lo + #lines
      for i = 1, #lines do
        cache[lo + i - 1] = lines[i]
      end
    end
    return cache[row]
  end
end

--- Find the block (paragraph) containing `row`.
--- When the cursor is on a blank line, focus the nearest non-blank block,
--- preferring the one below. A trailing blank line with nothing written below
--- it is treated as its own (empty) block, so an unfinished new paragraph does
--- not focus the previous one.
---@param buf integer
---@param row integer 0-based
---@return integer top, integer bot 0-based, inclusive
function M.block(buf, row)
  local get = reader(buf)
  local count = vim.api.nvim_buf_line_count(buf)
  row = math.max(0, math.min(row, count - 1))
  local line = get(row)
  if not line then
    return row, row
  end

  if M.is_blank(line) then
    local found
    local r = row + 1
    while r < count do
      local l = get(r)
      if l and not M.is_blank(l) then
        found = r
        break
      end
      r = r + 1
    end
    -- Nothing below: the cursor sits on a freshly created paragraph. Do not
    -- fall back to the paragraph above, or its first sentence would light up
    -- while the writer has not typed anything yet.
    if not found then
      return row, row
    end
    row = found
  end

  -- Walk up: stop at a block starter, at a blank line, or below a line that
  -- is a self-contained block (e.g. a heading followed directly by text).
  local top = row
  while top > 0 do
    local cur = get(top)
    local prev = get(top - 1)
    if cur == nil or M.is_starter(cur) then
      break
    end
    if prev == nil or M.is_blank(prev) or M.is_self_contained(prev) then
      break
    end
    top = top - 1
  end

  -- Walk down: stop before a blank line, a block starter, or when the current
  -- line is a self-contained block.
  local bot = row
  while bot < count - 1 do
    local cur = get(bot)
    if cur == nil or M.is_self_contained(cur) then
      break
    end
    local nxt = get(bot + 1)
    if nxt == nil or M.is_blank(nxt) or M.is_starter(nxt) then
      break
    end
    bot = bot + 1
  end

  return top, bot
end

--- Join a range of lines into a single string, keeping a map from row to byte
--- offset so cursor positions can be translated both ways.
---@param buf integer
---@param top integer
---@param bot integer
---@return string text, integer[] offsets, string[] lines
function M.text(buf, top, bot)
  local lines = vim.api.nvim_buf_get_lines(buf, top, bot + 1, false)
  local offsets = {}
  local pos = 1
  for i = 1, #lines do
    offsets[i] = pos
    pos = pos + #lines[i] + 1 -- +1 for the "\n" separator
  end
  return table.concat(lines, "\n"), offsets, lines
end

--- Translate a byte offset inside block text to a 0-based row/col pair
--- relative to the block.
---@param offsets integer[]
---@param lines string[]
---@param off integer 1-based byte offset
---@return integer row 0-based, integer col
function M.pos_to_row(offsets, lines, off)
  local lo, hi = 1, #offsets
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    if offsets[mid] <= off then
      lo = mid
    else
      hi = mid - 1
    end
  end
  local col = off - offsets[lo]
  local len = #lines[lo]
  if col < 0 then
    col = 0
  elseif col > len then
    col = len
  end
  return lo - 1, col
end

--- Length in bytes of the UTF-8 character starting at byte `i`.
---@param text string
---@param i integer
---@return integer
function M.char_len(text, i)
  local b = text:byte(i) or 0
  if b < 0x80 then
    return 1
  elseif b < 0xE0 then
    return 2
  elseif b < 0xF0 then
    return 3
  end
  return 4
end

local function is_space(b)
  return b == 32 or (b >= 9 and b <= 13)
end

local function terminator_at(text, i)
  local b = text:byte(i)
  if b == 46 or b == 33 or b == 63 then
    return 1, b == 46
  end
  local three = text:sub(i, i + 2)
  if MULTI_TERM[three] then
    return 3, false
  end
  return nil
end

local function word_before(text, pos)
  return text:sub(1, pos - 1):match("([%w%.\192-\255]+)$")
end

local function is_abbreviation(word, abbrevs)
  if not word then
    return false
  end
  word = word:lower():gsub("%.", "")
  if word == "" then
    return false
  end
  if #word == 1 then
    return true -- single letter initial, e.g. "J. Smith"
  end
  return abbrevs[word] == true
end

--- Detect sentence boundaries in `text`.
---@param text string
---@param abbrevs table<string, boolean>
---@param opts? { require_capital?: boolean }
---@return table[] boundaries each { start, term_end, after_ws } (1-based byte offsets)
function M.boundaries(text, abbrevs, opts)
  opts = opts or {}
  abbrevs = abbrevs or {}
  local out = {}
  local i, n = 1, #text

  while i <= n do
    local len = terminator_at(text, i)
    if not len then
      i = i + 1
    else
      local term_start = i
      local only_dots = true
      local cjk = false
      local p = i
      -- Consume a run of terminators ("?!", "...", "…").
      while true do
        local l2, dot2 = terminator_at(text, p)
        if not l2 then
          break
        end
        if not dot2 then
          only_dots = false
        end
        if CJK_TERM[text:sub(p, p + 2)] then
          cjk = true
        end
        p = p + l2
      end

      -- Closing quotes/brackets belong to the sentence.
      local after_closers = p
      while CLOSERS[text:sub(after_closers, after_closers)] do
        after_closers = after_closers + 1
      end

      local next_byte = text:byte(after_closers)
      local after_ws = after_closers
      local boundary

      if next_byte == nil then
        boundary = not (only_dots and is_abbreviation(word_before(text, term_start), abbrevs))
      elseif not is_space(next_byte) then
        -- CJK sentences are not separated by whitespace.
        boundary = cjk
      else
        while text:byte(after_ws) and is_space(text:byte(after_ws)) do
          after_ws = after_ws + 1
        end
        boundary = not (only_dots and is_abbreviation(word_before(text, term_start), abbrevs))
        if boundary and opts.require_capital then
          local nb = text:byte(after_ws)
          if nb and nb >= 97 and nb <= 122 then
            boundary = false
          end
        end
      end

      if boundary then
        out[#out + 1] = { start = term_start, term_end = after_closers - 1, after_ws = after_ws }
      end
      i = after_closers
    end
  end
  return out
end

--- Find the sentence containing byte offset `pos`.
---@param text string
---@param pos integer 1-based byte offset (clamped)
---@param abbrevs table<string, boolean>
---@param opts? { require_capital?: boolean }
---@return integer start, integer finish inclusive byte offsets; start > finish when empty
function M.sentence_range(text, pos, abbrevs, opts)
  local n = #text
  if n == 0 then
    return 1, 0
  end
  pos = math.max(1, math.min(pos, n))
  local boundaries = M.boundaries(text, abbrevs, opts)
  local start, finish = 1, n
  for _, b in ipairs(boundaries) do
    if pos < b.after_ws then
      finish = b.term_end
      break
    end
    start = b.after_ws
  end
  while start <= finish and is_space(text:byte(start) or 0) do
    start = start + 1
  end
  while finish >= start and is_space(text:byte(finish) or 0) do
    finish = finish - 1
  end
  if start > finish then
    return 1, 0
  end
  return start, finish
end

return M
