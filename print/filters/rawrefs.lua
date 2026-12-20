-- The sources contain a few LaTeX cross-references and citations as raw TeX (`\cref{fig-x}`, `\citet{key}`),
-- which only the LaTeX build understands. Turn them into the citations the other filters resolve.
local function cite(keys, mode)
  local cs = pandoc.List()
  for key in keys:gmatch("[^,%s]+") do
    cs:insert(pandoc.Citation(key, mode))
  end
  return pandoc.Cite({}, cs)
end

function RawInline(el)
  if not el.format:match("tex") then return nil end
  local cmd, keys = el.text:match("^\\(%a+)%s*{([^}]*)}$")
  if not cmd then return nil end
  if cmd == "cref" or cmd == "Cref" or cmd == "labelcref" or cmd == "ref" or cmd == "autoref" then
    return cite(keys, "NormalCitation")
  elseif cmd == "citet" or cmd == "Citet" then
    return cite(keys, "AuthorInText")
  elseif cmd == "citep" or cmd == "cite" then
    return cite(keys, "NormalCitation")
  end
end
