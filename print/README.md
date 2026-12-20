# Print edition of the thesis

`build.py` makes a PDF that follows the published edition (170 × 240 mm, STIX Two Text 11/13.6 pt,
Noto Sans headings, one alphabetically numbered bibliography at the end) from the same Markdown
sources as the web edition:

```
chapters/*.md ──Pandoc (+ filters/xref.lua, citeproc, filters/notes.lua)──▶ thesis.html ──Umbruch (+ thesis.css)──▶ thesis.pdf
```

No Quarto and no LaTeX. The whole book takes about ten seconds.

```sh
print/fonts/fetch.sh          # STIX Two Text from CTAN (OFL); the Noto Sans files are the web edition's
python3 print/build.py        # needs pandoc >= 3.2 and umbruch on PATH (or $PANDOC, $UMBRUCH)
pip install math-core         # optional: LaTeX to MathML (see below); THESIS_MATH=pandoc forces Pandoc's converter
```

- `filters/xref.lua` implements what the sources take from Quarto: numbering of chapters, sections, equations,
  figures and tables, and the references `@eq-…`, `@fig-…`, `@sec-…`, `@tbl-…` (also to a later chapter, so the build
  has two passes). It drops the "Introduction" heading that each chapter has in the web edition.
- If the Python package `math-core` is installed, `build.py` converts the TeX math itself instead of letting Pandoc write MathML.
  Pandoc's MathML sets display equations in text style (sums with side limits, small integrals); math-core keeps
  display style, as in LaTeX. It does not know `\mathbfit`, `\num`, `\si` and a few more, so `convert_math` defines them as macros.
- `filters/notes.lua` sets notes as footnotes at the page foot (`float: footnote`).
- `thesis.csl` is the style of the web edition with the bibliography sorted by author, which is how the published
  edition numbers its references.
- `thesis.css` is the whole design. `front.html` is the front matter of the published edition (without the cover
  and the logos).

## Where it differs from the published edition

Chapters 1 to 4 start on the same pages as in the published PDF (1, 11, 33, 59). The later ones are a few pages
early (chapter 5 on 83 against 85, chapter 6 on 108 against 111, appendix A on 133 against 137), and the whole book has
179 pages against 190. This was checked by comparing page numbers and looking at page images side by side, not page by page.

- Figures are given the size stored in their SVG (the SVGs were exported with sizes in px); two SVGs have no size, and
  `build.py` gives them a fraction of the text width (`SIZE_FRACTION`). Placement is Umbruch's float placement,
  so figures sit at other places than in the LaTeX original.
- The bibliography uses a hand-written layout in `thesis.csl` (authors, title, journal, ISSN, DOI) close to the published one.
  Capitalisation of titles follows the BibTeX file, which differs for a few entries.
- Spacing around displayed equations, lists and headings was set by eye, not measured.
- The cover and logos are not reproduced.
