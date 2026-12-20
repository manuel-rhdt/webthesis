-- xref.lua: numbering and cross-references for the print edition of the thesis.
--
-- The sources use Quarto's syntax: `$$ ... $$ {#eq-x}`, `![caption](file){#fig-x}`,
-- `::: {#tbl-x}`, `## Heading {#sec-x}` and references `@eq-x`, `[@fig-a; @fig-b]`. Pandoc alone
-- understands none of that. This filter numbers equations, figures, tables and headings within a
-- chapter and resolves the references, also across chapters.
--
-- The whole book goes through one Pandoc run, every chapter in a Div of the class `chapsrc` with the
-- attributes `chapter` (a number, a letter for an appendix, or empty), `role` and `tag`. The filter
-- runs twice. In the "collect" pass (metadata `xref-mode=collect`) it writes every label and every
-- heading to the file `xref-out`; in the "resolve" pass (`xref-mode=resolve`) it reads these from
-- `xref-in` and replaces the references with links. (A reference can point to a later chapter.)

local mode, chapter, out_path, in_path
local counters = { eq = 0, fig = 0, tbl = 0 }
local sec = { 0, 0, 0, 0, 0 }
local labels = {}      -- id -> { kind=, text= }   (this pass: own labels; resolve pass: all labels)
local headings = {}    -- for the table of contents
local errors = 0
local dropped_intro = false

local function str(x) return pandoc.utils.stringify(x) end

-- How a reference reads: "Eq. (2.3)", "Fig. 2.1", "Section 2.2", "Chapter 3", "Table 3.1"
local names = {
  eq  = { one = "Eq. ",  many = "Eqs. ",  fmt = function(n) return "(" .. n .. ")" end },
  fig = { one = "Fig. ", many = "Figs. ", fmt = function(n) return n end },
  tbl = { one = "Table ", many = "Tables ", fmt = function(n) return n end },
  sec = { one = "Section ", many = "Sections ", fmt = function(n) return n end },
}

local function number(kind)
  counters[kind] = counters[kind] + 1
  if chapter ~= "" then return chapter .. "." .. counters[kind] end
  return tostring(counters[kind])
end

function Meta(meta)
  mode = str(meta["xref-mode"] or "resolve")
  chapter = ""
  out_path = meta["xref-out"] and str(meta["xref-out"])
  in_path = meta["xref-in"] and str(meta["xref-in"])
  if mode == "resolve" and in_path then
    for line in io.lines(in_path) do
      local kind, id, text = line:match("^L\t([^\t]*)\t([^\t]*)\t(.*)$")
      if kind then
        local prefix
        if kind == "sec" then
          prefix = text:match("^%a$") and "Appendix " or (text:match("^%d+$") and "Chapter " or "Section ")
        end
        labels[id] = { kind = kind, text = text, prefix = prefix }
      end
    end
  end
end

-- Headings: number "2", "2.1", "2.1.3"; appendix chapters "A", "A.1". The level 1 heading
-- of a chapter is the chapter itself.
function Header(h)
  if h.level == 2 and not dropped_intro and chapter:match("^%d+$") and sec[1] == 0
     and str(h.content) == "Introduction" then
    -- The printed thesis has no numbered "Introduction" section in a chapter: the text that opens the
    -- chapter simply stands before its first section.
    dropped_intro = true
    if h.identifier ~= "" then labels[h.identifier] = { kind = "sec", text = chapter, prefix = "Chapter " } end
    return {}
  end
  if h.classes:includes("unnumbered") or chapter == "" and h.level == 1 then
    if h.level == 1 and chapter == "" and h.identifier == "" then
      h.identifier = "bm-" .. str(h.content):lower():gsub("[^%w]+", "-")
    end
    if h.level == 1 and chapter == "" and h.identifier ~= "" then
      headings[#headings + 1] = { id = h.identifier, level = 1, num = "",
        html = pandoc.write(pandoc.Pandoc({ pandoc.Plain(h.content) }), "html5"):gsub("%s+$", "") }
    end
    h.content = pandoc.List({ pandoc.Span(h.content, pandoc.Attr("", { "htitle" })) })
    return h
  end
  local num
  if h.level == 1 then
    num = chapter
    sec = { 0, 0, 0, 0, 0 }
  else
    sec[h.level - 1] = sec[h.level - 1] + 1
    for i = h.level, 5 do sec[i] = 0 end
    num = chapter
    for i = 1, h.level - 1 do num = num .. "." .. sec[i] end
  end
  if h.identifier ~= "" then
    local kind = (h.level == 1) and (chapter:match("^%a$") and "Appendix " or "Chapter ") or "Section "
    labels[h.identifier] = { kind = "sec", text = num, prefix = kind }
  end
  if not h.identifier:match("^sec%-") then h.identifier = "h-" .. num:gsub("%.", "-") end
  if h.level <= 3 then
    headings[#headings + 1] = { id = h.identifier, level = h.level, num = num,
      html = pandoc.write(pandoc.Pandoc({ pandoc.Plain(h.content) }), "html5"):gsub("%s+$", "") }
  end
  h.attributes["data-number"] = num
  h.content = pandoc.List({ pandoc.Span(h.content, pandoc.Attr("", { "htitle" })) })
  h.content:insert(1, pandoc.Span({ pandoc.Str(num) }, pandoc.Attr("", { "num" })))
  h.content:insert(2, pandoc.Space())
  return h
end

-- Display equations: `$$ ... $$ {#eq-x}`. Every display equation becomes a block of its own, even in
-- the middle of a paragraph (the text before and after it stays a paragraph), and is numbered
-- unless it is followed by `{#no-eq}`. `\label{eq-y}` inside the formula is an alias of the number.
local function equation(m, id, noeq)
  local body = m.text:match("^%s*\\begin{aligned}(.*)\\end{aligned}%s*$")
  local _, nlabels = m.text:gsub("\\label{eq%-", "")
  if body and nlabels >= 2 and not noeq then
    -- As in LaTeX `align`: every row that carries a label gets a number of its own.
    local rows = pandoc.List()
    for row in (body .. "\\\\"):gmatch("(.-)\\\\") do
      if row:match("%S") then rows:insert(row) end
    end
    local divs = pandoc.List()
    local first = true
    for _, row in ipairs(rows) do
      local rm = pandoc.Math("DisplayMath", "\\begin{aligned}" .. row .. "\\end{aligned}")
      if row:match("\\label{eq%-") then
        divs:insert(equation(rm, first and id or nil, false))
        first = false
      else
        divs:insert(equation(rm, nil, true))
      end
    end
    return pandoc.Div(divs, pandoc.Attr("", { "equation-group" }))
  end
  local aliases = {}
  for alias in m.text:gmatch("\\label{(eq%-[^}]*)}") do aliases[#aliases + 1] = alias end
  m.text = m.text:gsub("\\label%b{}", "")
  m.text = m.text:gsub("%s+$", "")
  if noeq then
    return pandoc.Div({ pandoc.Plain({ m }) }, pandoc.Attr("", { "equation", "unnumbered" }))
  end
  local n = number("eq")
  if id then labels[id] = { kind = "eq", text = n } end
  for _, alias in ipairs(aliases) do labels[alias] = { kind = "eq", text = n } end
  local num = pandoc.Span({ pandoc.Str("(" .. n .. ")") }, pandoc.Attr("", { "eqno" }))
  return pandoc.Div({ pandoc.Plain({ pandoc.Span({ m }, pandoc.Attr("", { "eqbody" })), num }) },
    pandoc.Attr(id or "", { "equation" }))
end

function Para(p)
  if p.content[1] and p.content[1].t ~= "Note" and not (p.content[1].t == "Span" and p.content[1].classes:includes("unmarked")) and str(p):match("^The contents of this chapter have been published") then
    -- an unnumbered footnote at the foot of the chapter's first page
    local content = pandoc.List({ pandoc.Span({}, pandoc.Attr("", { "unmarked" })) })
    content:extend(p.content)
    return pandoc.Para({ pandoc.Note({ pandoc.Para(content) }) })
  end
  local has_display = false
  for _, el in ipairs(p.content) do
    if el.t == "Math" and el.mathtype == "DisplayMath" then has_display = true end
  end
  if not has_display then return nil end
  local out, cur = pandoc.List(), pandoc.List()
  local continued = false
  local function flush()
    while cur[1] and (cur[1].t == "Space" or cur[1].t == "SoftBreak") do cur:remove(1) end
    while cur[#cur] and (cur[#cur].t == "Space" or cur[#cur].t == "SoftBreak") do cur:remove(#cur) end
    if #cur > 0 then
      local para = pandoc.Para(cur)
      if continued then para = pandoc.Div({ para }, pandoc.Attr("", { "continued" })) end
      out:insert(para)
    end
    cur = pandoc.List()
  end
  local i, n = 1, #p.content
  while i <= n do
    local el = p.content[i]
    if el.t == "Math" and el.mathtype == "DisplayMath" then
      flush()
      local j = i + 1
      while p.content[j] and (p.content[j].t == "Space" or p.content[j].t == "SoftBreak") do j = j + 1 end
      local id, noeq
      local nxt = p.content[j]
      if nxt and nxt.t == "Str" then
        id = nxt.text:match("^{#(eq%-[%w_%.%-]+)}$")
        noeq = nxt.text == "{#no-eq}"
        if id or noeq then
          -- the punctuation after the label belongs to the text that follows
          i = j
        end
      end
      out:insert(equation(el, id, noeq))
      continued = true
    else
      cur:insert(el)
    end
    i = i + 1
  end
  flush()
  return out
end

-- Figures (`![caption](file){#fig-x}`) and tables (`{#tbl-x}`)
local function prefix_caption(caption, label)
  local long = caption.long
  local lead = pandoc.Strong({ pandoc.Str(label .. ".") })
  if #long == 0 then
    caption.long = pandoc.List({ pandoc.Plain({ lead }) })
  elseif long[1].t == "Para" or long[1].t == "Plain" then
    long[1].content:insert(1, pandoc.Space())
    long[1].content:insert(1, lead)
  end
  return caption
end

function Figure(f)
  local id = f.identifier
  if id == "" then
    for _, b in ipairs(f.content) do
      if (b.t == "Plain" or b.t == "Para") and b.content[1] and b.content[1].t == "Image" then
        id = b.content[1].identifier
        b.content[1].identifier = ""
      end
    end
  end
  if id == "" then
    -- a figure without a label is numbered all the same, and can be referenced by its file name
    for _, b in ipairs(f.content) do
      if (b.t == "Plain" or b.t == "Para") and b.content[1] and b.content[1].t == "Image" then
        local stem = b.content[1].src:match("([^/]+)%.%w+$")
        if stem then id = "fig-" .. stem end
      end
    end
  end
  if id:match("^fig%-") then
    local n = number("fig")
    labels[id] = { kind = "fig", text = n }
    f.identifier = id
    f.caption = prefix_caption(f.caption, "Figure " .. n)
    return f
  end
end

local function table_label(id, t)
  t.attributes["xref-done"] = "1"
  local n = number("tbl")
  labels[id] = { kind = "tbl", text = n }
  t.caption = prefix_caption(t.caption, "Table " .. n)
  -- The caption goes below the table, and table and caption are one block that is not split across pages.
  local wide = false
  for _, body in ipairs(t.bodies) do
    for _, row in ipairs(body.body) do
      for _, cell in ipairs(row.cells) do
        if #pandoc.utils.stringify(cell.contents) > 35 then wide = true end
      end
    end
  end
  local caption = pandoc.Div(t.caption.long, pandoc.Attr("", { "tablecaption" }))
  t.caption = pandoc.Caption({})
  t.identifier = ""
  if wide then t.classes:insert("wide") end
  return pandoc.Div({ t, caption }, pandoc.Attr(id, { "tablefig" }))
end

function Table(t)
  if t.attributes["xref-done"] then return nil end
  -- Pandoc derives relative column widths from the dashes of a pipe table; let the columns size themselves.
  for i = 1, #t.colspecs do t.colspecs[i][2] = nil end
  local id = t.identifier
  if id == "" then
    -- `: caption {#tbl-x}` leaves the attribute at the end of the caption
    local cap = t.caption.long[1]
    if cap and cap.content then
      local last = cap.content[#cap.content]
      if last and last.t == "Str" and last.text:match("^{#tbl%-") then
        id = last.text:match("^{#(tbl%-[%w_%.%-]+)}$")
        cap.content:remove(#cap.content)
      end
    end
  end
  if id and id:match("^tbl%-") then
    t.identifier = id
    return table_label(id, t)
  end
end

function Div(d)
  if d.classes:includes("chapsrc") then
    chapter = d.attributes.chapter or ""
    counters = { eq = 0, fig = 0, tbl = 0 }
    sec = { 0, 0, 0, 0, 0 }
    dropped_intro = false
    local role = d.attributes.role or "chapter"
    return pandoc.Div(d.content, pandoc.Attr(d.attributes.tag, { "section", role }))
  end
  -- `::: {#tbl-x}` around a table whose caption is its last paragraph
  if d.identifier:match("^tbl%-") then
    for _, b in ipairs(d.content) do
      if b.t == "Table" then
        b.attributes["xref-done"] = "1"
        local t = table_label(d.identifier, b)
        d.content = { t }
        return d.content
      end
    end
  end
end

-- References. A Cite whose keys are all labels becomes links; a mixed one keeps its
-- bibliographic keys for citeproc.
local function link_for(id)
  local l = labels[id]
  if not l then
    io.stderr:write("xref: unresolved reference @" .. id .. "\n")
    errors = errors + 1
    return nil
  end
  return l
end

local function is_label(id) return id:match("^eq%-") or id:match("^fig%-") or id:match("^tbl%-") or id:match("^sec%-") end

function Cite(c)
  if mode ~= "resolve" then return nil end
  local xrefs, rest = {}, {}
  for _, cit in ipairs(c.citations) do
    if is_label(cit.id) then xrefs[#xrefs + 1] = cit else rest[#rest + 1] = cit end
  end
  if #xrefs == 0 then return nil end
  local out = pandoc.List()
  -- group by kind: "Eqs. (1), (2)"
  local i = 1
  while i <= #xrefs do
    local first = xrefs[i]
    local l = link_for(first.id)
    local kind = l and l.kind or "eq"
    local group = { first }
    while xrefs[i + 1] and (labels[xrefs[i + 1].id] or {}).kind == kind do
      i = i + 1
      group[#group + 1] = xrefs[i]
    end
    i = i + 1
    local nm = names[kind]
    local prefix = l and l.prefix
    if #out > 0 then out:insert(pandoc.Str("; ")) end
    if kind == "sec" and prefix then
      out:insert(pandoc.Str(prefix))
    else
      out:insert(pandoc.Str(#group > 1 and nm.many or nm.one))
    end
    for k, cit in ipairs(group) do
      local gl = link_for(cit.id)
      local text = gl and nm.fmt(gl.text) or "??"
      if k > 1 then out:insert(pandoc.Str(", ")) end
      out:insert(pandoc.Link(text, "#" .. cit.id, "", pandoc.Attr("", { "xref", kind })))
    end
  end
  if #rest > 0 then
    out:insert(pandoc.Str(" "))
    out:insert(pandoc.Cite(c.content, rest))
    c.citations = rest
  end
  return out
end

function Pandoc(doc)
  if mode == "collect" and out_path then
    local f = assert(io.open(out_path, "w"))
    for id, l in pairs(labels) do
      f:write("L\t", l.kind, "\t", id, "\t", l.text, "\n")
    end
    for _, h in ipairs(headings) do
      f:write("H\t", h.level, "\t", h.id, "\t", h.num, "\t", (h.html:gsub("[\t\n]", " ")), "\n")
    end
    f:close()
  end
  return doc
end

-- Run the traversals in the order: headings, equations, ... (document order matters for numbering)
return {
  { Meta = Meta },
  { traverse = "topdown", Div = Div, Header = Header, Para = Para, Figure = Figure, Table = Table },
  { Cite = Cite },
  { Pandoc = Pandoc },
}
