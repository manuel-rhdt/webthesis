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
```

- `filters/xref.lua` implements what the sources take from Quarto: numbering of chapters, sections, equations,
  figures and tables, and the references `@eq-…`, `@fig-…`, `@sec-…`, `@tbl-…` (also to a later chapter, so the build
  has two passes). It drops the "Introduction" heading that each chapter has in the web edition.
- `filters/notes.lua` sets notes as footnotes at the page foot (`float: footnote`).
- `thesis.csl` is the style of the web edition with the bibliography sorted by author, which is how the published
  edition numbers its references.
- `thesis.css` is the whole design. `front.html` is the front matter of the published edition (without the cover
  and the logos).

## Where it differs from the published edition

Chapter 2 starts on page 11 in both, but the later chapters are 2 to 6 pages shorter each (159 pages in all against
190 with the cover and front matter, and 181 in the body):

- the bibliography entries are those of the web edition (compact, without DOI, ISSN and ISBN), which are
  smaller than the published ones; the original has 22 pages of references;
- floats are placed by Umbruch's rules, so figures and their captions are not where the published ones are, and
  some figures are sized by the stylesheet because the Markdown does not carry the widths of the LaTeX original;
- spacing around displayed equations, lists and headings is set by eye, not measured;
- links in the published PDF are coloured; here only the citations and cross-references are.
