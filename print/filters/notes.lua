-- notes.lua: footnotes are set at the foot of the page (CSS `float: footnote`). Runs after citeproc,
-- so that the citations inside a note are already resolved.
function Note(note)
  local unmarked = false
  local first = note.content[1]
  if first and first.content and first.content[1] and first.content[1].t == "Span"
     and first.content[1].classes:includes("unmarked") then
    unmarked = true
    first.content:remove(1)
    while first.content[1] and first.content[1].t == "Space" do first.content:remove(1) end
  end
  local parts = {}
  for _, block in ipairs(note.content) do
    local html = pandoc.write(pandoc.Pandoc({ block }), "html5")
    html = html:gsub("^%s*<p>", ""):gsub("</p>%s*$", "")
    parts[#parts + 1] = html
  end
  local class = unmarked and "footnote unmarked" or "footnote"
  return pandoc.RawInline("html", '<span class="' .. class .. '">' .. table.concat(parts, " ") .. "</span>")
end
