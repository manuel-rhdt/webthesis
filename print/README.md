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

The first two chapters start on the same pages as in the published PDF (1 and 11). Later chapters fall behind
(chapter 3 starts on page 31 against 33, chapter 6 on 97 against 111, the references on 127 against 145), and the
whole book has 161 pages against 190. Known reasons, checked only by looking at page images side by side, not page by page:

- the published bibliography is set in larger type with more space between entries (22 pages against about 6 here);
- floats are placed by Umbruch's rules, so figures and captions are not where the published ones are, and figure sizes
  come from the stylesheet because the Markdown does not carry the widths used in the LaTeX original;
- spacing around displayed equations, lists and headings was set by eye, not measured;
- the cover and logos are not reproduced.
