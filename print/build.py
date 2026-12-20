#!/usr/bin/env python3
"""Builds the print edition of the thesis: Markdown sources -> Pandoc -> one HTML file -> Umbruch -> PDF.

    python3 print/build.py [--html-only] [-o out.pdf]

Needs `pandoc` (3.x; override with $PANDOC) and `umbruch` (override with $UMBRUCH) on PATH, and the fonts
of `print/fonts/fetch.sh`. No Quarto and no LaTeX.
"""
import argparse, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
PANDOC = os.environ.get("PANDOC", "pandoc")
UMBRUCH = os.environ.get("UMBRUCH", "umbruch")

# (file, chapter label, role). The label is a number, a letter for the appendix, or empty.
BOOK = [
    ("chapters/01-introduction.md", "1", "chapter"),
    ("chapters/02-path-weight-sampling.md", "2", "chapter"),
    ("chapters/03-variants.md", "3", "chapter"),
    ("chapters/04-chemotaxis.md", "4", "chapter"),
    ("chapters/05-gaussian.md", "5", "chapter"),
    ("chapters/06-mlpws.md", "6", "chapter"),
    ("chapters/appendix.md", "A", "appendix"),
    (None, "", "references"),
    ("chapters/summary.md", "", "back"),
    ("chapters/publications.md", "", "back"),
    ("chapters/acknowledgments.md", "", "back"),
    ("chapters/about-the-author.md", "", "back"),
]

REFERENCES = "# References {.unnumbered #references}\n\n::: {#refs}\n:::\n"

def read_chapter(path):
    """The Markdown without its YAML header (each file has one)."""
    text = (ROOT / path).read_text()
    m = re.match(r"---\n(.*?)\n---\n", text, flags=re.S)
    body = text[m.end():] if m else text
    title = re.search(r"^title:\s*(.+)$", m.group(1), flags=re.M) if m else None
    if title and not re.search(r"^# ", body, flags=re.M):
        # the chapter title is in the YAML header (Quarto takes it from there)
        body = f"# {title.group(1).strip()} {{#sec-{Path(path).stem.split('-', 1)[-1]}}}\n\n" + body
    # LaTeX-only boxes (tcolorbox): pandoc would drop the whole raw block, text included
    body = re.sub(r"\\begin\{tcolorbox\}\[[^\]]*title=([^\],]*)[^\]]*\]",
                  lambda m: f'::: {{.box}}\n\n**{m.group(1).strip()}**\n', body)
    body = body.replace("\\end{tcolorbox}", ":::")
    # footnote labels repeat from chapter to chapter ([^1]): make them unique
    stem = Path(path).stem
    return re.sub(r"\[\^([^\]]+)\]", lambda m: f"[^{stem}-{m.group(1)}]", body)

def book_source():
    parts = []
    for path, chap, role in BOOK:
        body = REFERENCES if path is None else read_chapter(path)
        tag = "references" if path is None else Path(path).stem
        parts.append(f'::: {{.chapsrc chapter="{chap}" role="{role}" tag="{tag}"}}\n\n{body}\n\n:::\n')
    return "\n".join(parts)

def pandoc(args, source, mathml=True):
    cmd = [PANDOC, "--from", "markdown+tex_math_dollars-auto_identifiers+implicit_figures",
           "--to", "html5", *(["--mathml"] if mathml else ["--mathjax"]), "--wrap=none", "--syntax-highlighting=none", *args]
    r = subprocess.run(cmd, input=source, capture_output=True, text=True, cwd=ROOT)
    if r.returncode:
        sys.exit(f"pandoc failed:\n{r.stderr}")
    if r.stderr.strip():
        print(r.stderr.strip(), file=sys.stderr)
    return r.stdout

try:
    import math_core
    MATH_CORE = os.environ.get("THESIS_MATH", "math-core") == "math-core"
except ImportError:
    MATH_CORE = False

def convert_math(body):
    """Replace Pandoc's TeX math spans by MathML from math-core (pip install math-core)."""
    import html
    # The sources use \mathbfit (unicode-math) and siunitx's \num.
    macros = {"mathbfit": r"\symbf{#1}", "num": r"\mathrm{#1}", "smallsetminus": r"\setminus",
              "si": r"\mathrm{#1}", "milli": "m", "meter": "m", "ldots": "…", "dots": "…", "ref": r"\text{?}"}
    conv = math_core.LatexToMathML(tags="none", macros=macros)
    failures = []
    def repl(m):
        display = m.group(1) == "display"
        tex = re.sub(r"(?<!\\)\\(?=[ \n])", r"\\:", html.unescape(m.group(2)))  # control space
        try:
            return conv.convert_with_local_state(tex, displaystyle=display)
        except Exception as e:
            failures.append((tex[:60], re.sub(r"\x1b\[[0-9;]*m", "", str(e)).strip().replace("\n"," ")[:200]))
            return f'<code class="math-error">{m.group(2)}</code>'
    body = re.sub(r'<span class="math (inline|display)">\\[(\[](.*?)\\[)\]]</span>', repl, body, flags=re.S)
    for tex, err in failures:
        print(f"math-core: {err}: {tex}", file=sys.stderr)
    print(f"math-core: {len(failures)} failures", file=sys.stderr)
    return body

def build():
    source = book_source()
    tmp = Path(tempfile.mkdtemp(prefix="thesis-"))
    labels = tmp / "labels.tsv"
    xref = ["--lua-filter", str(HERE / "filters/rawrefs.lua"), "--lua-filter", str(HERE / "filters/xref.lua")]
    # pass 1: every label and heading of the book (a reference can point to a later chapter)
    pandoc([*xref, "-o", os.devnull, "-M", "xref-mode=collect", "-M", f"xref-out={labels}"], source)
    headings = [l.split("\t", 4) for l in labels.read_text().splitlines() if l.startswith("H\t")]
    # pass 2: render, with the references resolved and one numbered bibliography
    body = pandoc([*xref, "--citeproc", "--bibliography", str(ROOT / "references.bib"),
                   "--csl", str(HERE / "thesis.csl"), "-M", "link-citations=true",
                   "--lua-filter", str(HERE / "filters/notes.lua"),
                   "-M", "xref-mode=resolve", "-M", f"xref-in={labels}"], source, mathml=not MATH_CORE)
    if MATH_CORE:
        body = convert_math(body)
    # "Table @tbl-x" in the source: the reference already says "Table 4.1"
    body = re.sub(r"\b(Table|Fig\.|Figure|Section|Chapter|Appendix|Eq\.) \1 (?=<a )", lambda m: m.group(1) + " ", body)
    body = size_figures(body)
    body = body.replace("\\_", "_")  # BibTeX-escaped underscores in DOIs and URLs
    return body, headings

def toc_html(headings, depth=3):
    items = []
    for _, level, hid, num, title in headings:
        if int(level) <= depth and hid:
            n = f'<span class="toc-num">{num}</span>' if num else ""
            items.append(f'<li class="toc{level}"><a href="#{hid}">{n}<span class="toc-title">{title}</span></a></li>')
    return '<nav class="toc" role="doc-toc"><h1 class="unnumbered">Contents</h1><ol>' + "".join(items) + "</ol></nav>"

# Figures whose SVG has no intrinsic size (width="100%"), as a fraction of the text width (read off the published edition).
SIZE_FRACTION = {"mi-schema.svg": 0.62, "input_trajectories.svg": 0.85}
TEXT_WIDTH_PT = 133.6 / 25.4 * 72

def size_figures(body):
    """Give every figure its natural size. The SVGs were exported with sizes in px (1px = 0.75pt), as in the original."""
    def repl(m):
        name = m.group(1)
        if name in SIZE_FRACTION:
            w = SIZE_FRACTION[name] * TEXT_WIDTH_PT
        else:
            head = re.search(r"<svg[^>]*>", (ROOT / "chapters/figures" / name).read_text()).group(0)
            w = float(re.search(r'\swidth="([\d.]+)"', head).group(1)) * 0.75
        return f'<img src="figures/{name}" style="width: {min(w, TEXT_WIDTH_PT):.1f}pt;"'
    return re.sub(r'<img src="figures/([^"]+)"', repl, body)

def assemble(body, headings):
    title = "Quantifying the Flow of Information"
    front = (HERE / "front.html").read_text()
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>{title}</title>
<meta name="author" content="Manuel Reinhardt">
<link rel="stylesheet" href="thesis.css"></head><body>
<div class="front">
{front}
{toc_html(headings)}
</div>
<div class="main">
{body}
</div>
</body></html>"""

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--html-only", action="store_true")
    ap.add_argument("-o", "--output", default=str(HERE / "thesis.pdf"))
    opt = ap.parse_args()
    body, headings = build()
    out_html = HERE / "thesis.html"
    out_html.write_text(assemble(body, headings))
    # Umbruch only reads files below the document directory.
    figs = HERE / "figures"
    figs.mkdir(exist_ok=True)
    for f in (HERE.parent / "chapters" / "figures").iterdir():
        shutil.copy2(f, figs / f.name)
    print(f"wrote {out_html}")
    if not opt.html_only:
        subprocess.run([UMBRUCH, str(out_html), opt.output], check=True)
        print(f"wrote {opt.output}")

if __name__ == "__main__":
    main()
