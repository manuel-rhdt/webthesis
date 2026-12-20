# Setting the thesis with Pandoc and Umbruch: what it took

This report describes how the print edition in `print/` is made, which Pandoc problems the pipeline works around, which filters it needs, and how the stylesheet is organised. It also lists what does not work yet. All comparisons with the published PDF were made by looking at page images and comparing page numbers, equation numbers and extracted text; there was no page-by-page review.

## Pipeline

```
chapters/*.md ──build.py──▶ one Pandoc run (two passes) ──▶ thesis.html ──Umbruch + thesis.css──▶ thesis.pdf
                              rawrefs.lua, xref.lua, notes.lua, thesis.csl, math-core
```

`build.py` (about 180 lines) concatenates all chapters into one document, so that numbering and the bibliography run across the whole book, runs Pandoc twice, converts the math, adds the front matter and contents, and calls Umbruch. Pass one only collects labels and headings (`xref-mode=collect`). Pass two renders the book with all references resolved, so that a reference can point to a later chapter. The Umbruch step takes about 20 s for 179 pages; by my measurements most of that comes from placing floated figures on pages that also carry footnotes (see the last section), not from the line and page breaking as such.

The published edition is 170 × 240 mm, set in STIX Two Text 11/13.6 pt. With the current build the first four chapters start on the same pages as in the published PDF (1, 11, 33, 59); the later ones are two to four pages early, and the book has 179 pages against 190.

## Pandoc quirks and gaps in the sources, and what we did

**The sources are written for Quarto, not Pandoc.** Equation labels (`$$…$$ {#eq-x}`), figure and table labels (`{#fig-x}`, `::: {#tbl-x}`) and references (`@eq-x`, `[@fig-a; @fig-b]`) mean nothing to plain Pandoc, which treats `@eq-x` as a citation key. `xref.lua` does the numbering and the references (details below). It runs in two passes because of references to later chapters.

**Display math in the middle of a paragraph.** Pandoc leaves `$$…$$` inside the paragraph that contains it. `xref.lua` splits the paragraph, so the equation becomes a block of its own and the text before and after it stays a paragraph. The equation then becomes a grid with the formula in the middle and the number at the right margin. A `\label{…}` inside the formula, which the sources use alongside the `{#eq-…}` attribute, is treated as an alias of the same number.

**Aligned blocks with several rows.** The LaTeX original numbers every row of an `align`; the Markdown only has `aligned`, sometimes with one `\label` per row. Blocks with two or more labels are now split into rows and each labelled row is numbered. Three unlabelled multi-row blocks (chapter 3, chapter 6, appendix A) are numbered per row in the published edition, and the Markdown does not record this. Equation numbers are therefore too low after those three places (chapter 3 by two, the others by one). This needs a small override list.

**Math conversion.** Pandoc's MathML sets display equations in text style (sums with side limits, small integrals), and its plain-text fallback warns "Could not convert TeX math" for dozens of equations. `build.py` now has Pandoc output the TeX (`--mathjax`, which leaves `<span class="math">` elements), and converts every span with the Python package math-core, which keeps display style. math-core needs macros for `\mathbfit`, `\num`, `\si`, `\milli`, `\meter`, `\smallsetminus`, `\ldots`, `\dots` and `\ref`. It also fails on a control space (backslash followed by a space or newline), which `build.py` rewrites to `\:`. With these, all 1,300-odd equations convert without errors. Pandoc's own MathML remains as a fallback if math-core is not installed.

**Chapter metadata.** Each chapter file has a YAML header that Pandoc would treat as document metadata; chapter 1 has its title only there, so `build.py` removes the headers and writes the missing `# Introduction` heading itself. The level-2 "Introduction" heading that every chapter has in the web edition does not exist in the printed numbering and is dropped (its label is kept).

**Identifiers.** Automatic identifiers (`-auto_identifiers`) collide between chapters ("discussion"), which made the page numbers in the contents wrong. Headings without a `sec-` label now get `h-N-M` identifiers. Back-matter headings get `bm-…` identifiers so that they appear in the contents.

**Footnotes.** Footnote labels (`[^1]`) repeat from chapter to chapter, so `build.py` prefixes them with the chapter name. `notes.lua` runs after citeproc and turns notes into `<span class="footnote">` elements, which Umbruch can place with `float: footnote`. The "contents of this chapter have been published…" notice becomes a note without a mark. (An early version of that rule recursed forever and hung the build; it now checks that the paragraph has not already been converted.)

**Bibliography.** One numbered bibliography at the end of the book needs a single citeproc run over the concatenated sources, which is why the sources are concatenated. `thesis.csl` is the American Physics Society style with the citation sort and range collapse removed (the published edition lists `[155, 167, 69, 55]` in citation order) and with a hand-written bibliography layout, sorted by author, in the form authors, title, journal, volume(issue):pages, year, ISSN, DOI. BibTeX-escaped underscores in DOIs (`\_`) are removed after Pandoc.

**Tables.** For pipe tables Pandoc derives relative column widths from the dashes of the separator line; those made the description column of Table 4.1 narrow. `xref.lua` removes the widths. It also wraps a labelled table and its caption in one block, because Umbruch splits tables between rows and ignored `break-inside: avoid` on the `<table>`.

**LaTeX inside the Markdown.** The sources contain raw TeX that only a LaTeX build understands. Inline commands (`\cref{…}`, `\labelcref{…}`, `\ref{…}`, `\citet{…}`) were silently dropped, leaving gaps like "In  we show". `rawrefs.lua` turns them into ordinary citations, which `xref.lua` and citeproc then resolve. A `\begin{tcolorbox}…\end{tcolorbox}` block in chapter 4 is parsed by Pandoc as one raw block and dropped together with its text (about a page of the chapter). `build.py` rewrites it into a fenced box before Pandoc runs. Literal "Table @tbl-x" in the text produced "Table Table 4.1", which a regex after Pandoc repairs.

**Content that was missing from the Markdown.** Table 4.2 (fit coefficients) had been lost in the conversion from LaTeX; I restored it from the arXiv source of the PWS paper. The Shannon epigraph had no attribution; I added it. Figures without a label were left unnumbered, which shifted all figure numbers in chapter 4 by one, and one raw reference pointed to such a figure; figures are now numbered in any case and take a label from the file name.

## Filters

- `filters/rawrefs.lua` (22 lines): raw TeX references and citations to citations.
- `filters/xref.lua` (about 380 lines): numbering of chapters, sections (A, A.1 for the appendix), equations, figures and tables; resolving references ("Eq. (2.3)", "Fig. 2.1", "Section 2.2", "Chapter 3", "Appendix A", "Table 3.1"); splitting display math; per-row numbering; table blocks; heading identifiers; the chapter's publication note; collecting labels in pass one.
- `filters/notes.lua` (20 lines): notes to footnote spans.
- `build.py` adds what filters cannot: concatenation, tcolorbox rewriting, math-core conversion, figure sizes, post-fixes, front matter, contents and copying the figures.

## Stylesheet (`thesis.css`, about 180 lines)

- **Fonts and page.** `@font-face` for STIX Two Text (OTF files fetched by `fonts/fetch.sh`, not stored in the repository) and for Noto Sans. `@page` is 170 × 240 mm with mirrored margins: `:left` and `:right` pages have the inner margin at the binding side.
- **Running heads and folios.** `string-set` on headings sets `chapter` and `section`; left pages show the chapter, right pages the section, in italics. The folio is at the outer bottom corner. Back matter and the references set both strings from their own title.
- **Page groups.** `page: front` (roman numerals, no heads), `halftitle`, `main`, and `opening` for the first page of a chapter (no head, larger top margin). `@page :nth(1 of main) { counter-reset: page 0; }` makes chapter 1 page 1. This is the only form of the reset that works in Umbruch; the element form does not (issue 348 on manuel-rhdt/umbruch).
- **Text.** `hyphens: auto`, indented paragraphs, orphans and widows of 2, headings in the sans font with `break-after: avoid`, chapters opening on right-hand pages, and the abstract alone on the opening page (`break-after: page` on the first blockquote).
- **Equations.** A three-column grid with the number at the right margin; `break-before: avoid` keeps an equation with the text above it, and groups of numbered rows are not split.
- **Figures and tables.** `float: top` for figures and table blocks, captions in 9 pt below, tables with rules in the style of the published edition and `table.wide` at full text width.
- **Footnotes.** `float: footnote` with an `@footnote` area limited to 32% of the page, and a counter reset per chapter.
- **Contents.** `leader()` and `target-counter()` for the dotted lines and page numbers.
- **Bibliography.** 10 pt, hanging indent, teal links.
- **Box.** Frame and light background for the tcolorbox.

## Umbruch limits that mattered

- Only SVG, PNG and JPEG, and only files below the HTML file's own directory. A missing image gives no warning, so figures were silently missing at first. `build.py` copies them next to the HTML.
- SVGs with `width="100%"` have no size of their own; two figures get a width from `SIZE_FRACTION`, taken from the published edition. All others get their stated size converted from px to pt.
- Table fragmentation ignores `break-inside: avoid`, hence the block wrapper.
- Page counter reset only works inside `@page` (issue 348).
- Footnote placement is slow. In synthetic tests a single flow with a footnote on every third paragraph takes 1.9 s at 200 paragraphs, 11 s at 400 and 77 s at 800, roughly cubic growth; breaks every 40 paragraphs reduce it a lot. In the thesis as it was when I measured, floated figures together with footnotes cost about 18 of the 21 s, while either alone was cheap (about 3 s). I have not profiled it.

## Known differences from the published edition

- Equation numbers after three unlabelled multi-row blocks (above).
- Headings: the CSS asks for Noto Sans, but the PDF embeds TeX Gyre Heros, i.e. the fallback was used and the woff2 files were not. This happens to match the published edition's sans font, but it is not what the stylesheet says.
- Line breaks differ in about half of the compared lines; there is no equivalent of microtype.
- Figure placement follows Umbruch's float rules, not LaTeX's. The book is 11 pages shorter than the original (179 against 190); I have not traced all of it, but spacing set by eye and the bibliography (20 pages against 22) contribute.
- Capitalisation in some bibliography titles follows the BibTeX file; the cover and logos are not reproduced.
