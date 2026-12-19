#!/usr/bin/env python3
"""Builds the print edition of the thesis: Markdown sources -> Pandoc -> one HTML file -> Umbruch -> PDF.

    python3 print/build.py [--html-only] [--chapters 2,5] [-o out.pdf]

Needs `pandoc` (3.x; override with $PANDOC) and `umbruch` (override with $UMBRUCH) on PATH. No Quarto and no LaTeX.
"""
import argparse, html, os, re, subprocess, sys, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
PANDOC = os.environ.get("PANDOC", "pandoc")
UMBRUCH = os.environ.get("UMBRUCH", "umbruch")

# (file, chapter label or "" for unnumbered, role)
BOOK = [
    ("chapters/01-introduction.md", "1", "chapter"),
    ("chapters/02-path-weight-sampling.md", "2", "chapter"),
    ("chapters/03-variants.md", "3", "chapter"),
    ("chapters/04-chemotaxis.md", "4", "chapter"),
    ("chapters/05-gaussian.md", "5", "chapter"),
    ("chapters/06-mlpws.md", "6", "chapter"),
    ("chapters/appendix.md", "A", "appendix"),
    ("chapters/summary.md", "", "back"),
    ("chapters/publications.md", "", "back"),
    ("chapters/acknowledgments.md", "", "back"),
    ("chapters/about-the-author.md", "", "back"),
]

def pandoc(args, source):
    cmd = [PANDOC, "--from", "markdown+tex_math_dollars+implicit_figures", "--to", "html5", "--mathml",
           "--wrap=none", "--syntax-highlighting=none", *args]
    r = subprocess.run(cmd, input=source, capture_output=True, text=True, cwd=ROOT)
    if r.returncode:
        sys.exit(f"pandoc failed:\n{r.stderr}")
    if r.stderr.strip():
        print(r.stderr.strip(), file=sys.stderr)
    return r.stdout

def read_chapter(path):
    """The Markdown without the YAML block at its head (each file carries its own)."""
    text = (ROOT / path).read_text()
    m = re.match(r"---\n(.*?)\n---\n", text, flags=re.S)
    body = text[m.end():] if m else text
    title = re.search(r"^title:\s*(.+)$", m.group(1), flags=re.M) if m else None
    if title and not re.search(r"^# ", body, flags=re.M):
        # the chapter title is in the YAML header (Quarto takes it from there)
        body = f"# {title.group(1).strip()} {{#sec-{Path(path).stem.split('-', 1)[-1]}}}\n\n" + body
    return body

def meta_args(chapter, mode, xref_in, xref_out):
    a = ["-M", f"chapter={chapter}", "-M", f"xref-mode={mode}", "-M", f"xref-in={xref_in}", "-M", f"xref-out={xref_out}"]
    return a

def build(chapters):
    entries = [e for e in BOOK if not chapters or e[1] in chapters or (e[2] == "back" and not chapters)]
    tmp = Path(tempfile.mkdtemp(prefix="thesis-"))
    # pass 1: collect labels and headings of every chapter
    labels = tmp / "labels.tsv"
    collected = []
    for path, chap, role in entries:
        out = tmp / (Path(path).stem + ".tsv")
        pandoc(["--lua-filter", str(HERE / "filters/xref.lua"), "-o", os.devnull, *meta_args(chap, "collect", labels, out)], read_chapter(path))
        collected.append(out)
    labels.write_text("".join(p.read_text() for p in collected))
    headings = [l.rstrip("\n").split("\t", 4) for p in collected for l in p.read_text().splitlines() if l.startswith("H\t")]

    # pass 2: render the chapters with all references known
    fragments = []
    for (path, chap, role), tsv in zip(entries, collected):
        body = pandoc(["--lua-filter", str(HERE / "filters/xref.lua"), "--citeproc",
                       "--bibliography", str(ROOT / "references.bib"), "--csl", str(ROOT / "american-physics-society.csl"),
                       "-M", "link-citations=true", "-M", "reference-section-title=References",
                       *meta_args(chap, "resolve", labels, os.devnull)], read_chapter(path))
        tag = Path(path).stem
        # bibliography ids repeat from chapter to chapter: make them unique
        body = body.replace('id="ref-', f'id="{tag}-ref-').replace('href="#ref-', f'href="#{tag}-ref-')
        body = body.replace('<h1 class="unnumbered" id="bibliography">References</h1>',
                            f'<h2 class="unnumbered references-title" id="{tag}-bibliography">References</h2>')
        fragments.append((role, chap, tag, body))
    return fragments, headings

def toc_html(headings, depth=2):
    items = []
    for _, level, hid, num, title in headings:
        if int(level) <= depth and hid:
            items.append(f'<li class="toc{level}"><a href="#{hid}">{'<span class="toc-num">' + num + '</span>' if num else ''}<span class="toc-title">{title}</span></a></li>')
    return '<nav class="toc" role="doc-toc"><h1 class="unnumbered">Contents</h1><ol>' + "".join(items) + "</ol></nav>"

def assemble(fragments, headings, css):
    parts = []
    for role, chap, tag, body in fragments:
        parts.append(f'<section class="{role}" id="{tag}">\n{body}\n</section>')
    title = "Quantifying the Flow of Information"
    front = (HERE / "front.html").read_text()
    return f"""<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><title>{title}</title>
<meta name="author" content="Manuel Reinhardt">
<link rel="stylesheet" href="{css}"></head><body>
{front}
{toc_html(headings)}
{"".join(parts)}
</body></html>"""

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--chapters", default="", help="comma-separated chapter labels, e.g. 2,5,A")
    ap.add_argument("--html-only", action="store_true")
    ap.add_argument("-o", "--output", default=str(HERE / "thesis.pdf"))
    opt = ap.parse_args()
    chapters = [c for c in opt.chapters.split(",") if c]
    fragments, headings = build(chapters)
    out_html = HERE / "thesis.html"
    out_html.write_text(assemble(fragments, headings, "thesis.css"))
    print(f"wrote {out_html}")
    if not opt.html_only:
        subprocess.run([UMBRUCH, str(out_html), opt.output], check=True)
        print(f"wrote {opt.output}")

if __name__ == "__main__":
    main()
