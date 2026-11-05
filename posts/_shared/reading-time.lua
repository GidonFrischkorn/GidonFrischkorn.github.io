-- reading-time.lua: estimate the reading time of a blog post and store it in
-- the metadata field `reading-time`, which posts/_shared/title-metadata.html
-- shows in the title block next to the publication date.
--
-- Counts words of prose only: code blocks, inline code, raw HTML/Typst, math,
-- and figure alt text are skipped; captions, callouts and tables are counted.
-- Rate: 200 words per minute (a common figure for technical prose).
-- Set `reading-time: false` in a post's front matter to suppress it.

local WORDS_PER_MINUTE = 200

local function count_words(blocks)
  local n = 0
  local doc = pandoc.Pandoc(blocks)
  doc:walk({
    CodeBlock = function() return {} end,
    RawBlock  = function() return {} end,
    Code      = function() return {} end,
    RawInline = function() return {} end,
    Math      = function() return {} end,
    Image     = function() return {} end,   -- alt text is not read
  }):walk({
    Str = function(s)
      if s.text:match("[%w]") then n = n + 1 end
    end
  })
  return n
end

function Pandoc(doc)
  if doc.meta["reading-time"] == false then return doc end
  local words = count_words(doc.blocks)
  local minutes = math.max(1, math.floor(words / WORDS_PER_MINUTE + 0.5))
  doc.meta["reading-time"] = pandoc.MetaString(minutes .. " min")
  doc.meta["word-count"] = pandoc.MetaString(tostring(words))
  io.stderr:write(string.format("[reading-time] %d words -> %d min\n", words, minutes))
  return doc
end
