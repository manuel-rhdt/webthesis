#!/usr/bin/env node
// Post-process the rendered Quarto book: replace every MathML <math> element with an
// SVG rendered by formel, stored once per unique equation under <book>/math/.
//
// Usage: node scripts/formel-math.mjs <book-dir> <formel-dir>
//
// <formel-dir> must contain pkg/formel_wasm.js, pkg/formel_wasm_bg.wasm and a font with a
// MATH table (fonts/lisnoti-regular.ttf, the sans maths face that matches the Noto Sans body).
// The CI workflow downloads those and checks them against .github/formel-checksums.txt.
//
// The book is rendered with `html-math-method: mathml`, so the input is pandoc's MathML, and that
// is what formel gets: it reads the function application marks, accent attributes, script variants
// and stretchiness of pandoc's output by itself, so the equations reach the renderer as Quarto
// emitted them. Three things are added on the way, all below: the roundhand request for \mathcal,
// `displaystyle` on the tables of aligned environments, and the cell padding of tables.
//
// Each <math> becomes formel's HTML for it (`render_inline`): a <span class="formel"> holding an
// <svg> sized in em, with role="math" and formel's speech text as its <title> (screen readers
// announce it as maths, not as an image), and after it the
// MathML in a <span class="formel-source" aria-hidden="true">, hidden visually only, as Wikipedia
// keeps its MathML next to its SVG images. So the MathML is in the HTML (with pandoc's TeX
// annotation) for search engines, scrapers and the copy handler in theme/copy-math.html, while
// screen readers read formel's speech instead of their own reading of the MathML (VoiceOver's
// switches to a Greek voice for Greek letters and skips parentheses). It is the MathML formel was
// given, with the three additions below, which a browser reading it natively understands as well.
// The glyphs in the <svg> are swapped here for a <use> of …/math/<hash>.svg#formel, where each
// distinct equation is stored once. Display equations are placed by theme/equations.css
// (.formel-display).
// Equation anchors (<span id="eq-…">) are untouched. If formel fails on an equation, its <math> is
// left as it is, displayed.
//
// The stored SVG is formel's element for HTML (`Rendering.inline_svg`): its viewBox is the
// formula's own box, without margin, and ink reaching past the box (the hook of an integral, the
// overhang of an italic f) is drawn through overflow="visible". The <svg> on the page has the same
// viewBox, so it takes exactly the room the layout gave the formula and its baseline is the text's.
//
// The stored SVGs paint in `currentColor`. An SVG loaded through <img> cannot see the page's text
// colour (currentColor would resolve to black there), so the pages reference the file with <use>,
// which inherits `color` from the surrounding text. That needs the pages to be served over
// http(s), as on GitHub Pages — not opened from file://.

import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { pathToFileURL } from "node:url";

const [bookDir, formelDir] = process.argv.slice(2);
if (!bookDir || !formelDir) {
  console.error("usage: node scripts/formel-math.mjs <book-dir> <formel-dir>");
  process.exit(2);
}

const pkgDir = path.join(formelDir, "pkg");
const fontFile = path.join(formelDir, "fonts", "lisnoti-regular.ttf");
const mathDir = path.join(bookDir, "math");

const { initSync, MathRenderer } = await import(pathToFileURL(path.join(pkgDir, "formel_wasm.js")));
initSync({ module: new WebAssembly.Module(fs.readFileSync(path.join(pkgDir, "formel_wasm_bg.wasm"))) });
const fontBytes = fs.readFileSync(fontFile);
const renderer = new MathRenderer(new Uint8Array(fontBytes));
const upm = renderer.units_per_em();
// The file name has to follow the font too: same MathML in another face is another picture, and
// the old name would keep serving the previous glyphs from caches. Likewise the version of the
// stored format: since v2 the files are fitted to the formula's box rather than its ink plus a
// margin, and a cached old file under a new page would be drawn at the wrong place.
const fontId = crypto.createHash("sha256").update(fontBytes).digest("hex").slice(0, 8);
const FORMAT = "v2";

const MATH_RE = /<math\b[^>]*>[\s\S]*?<\/math>/g;

function htmlFiles(dir) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...htmlFiles(p));
    else if (entry.name.endsWith(".html")) out.push(p);
  }
  return out;
}

fs.mkdirSync(mathDir, { recursive: true });

// Unique equations only: one SVG file per distinct MathML string.
const stored = new Set();
let occurrences = 0;
let failures = 0;
let svgBytes = 0;

// \mathcal is `mathvariant="script"`. The default script in Lisnoti is a swashy chancery hand that
// clashes with the sans body text; its `ss01` stylistic set is a plain roundhand. formel takes
// `font-feature-settings` from a token's `style`, so only the script letters are tagged and the
// rest of the maths is untouched. This is the one place where pandoc's MathML is rewritten, and it
// asks for a font feature rather than working around a rendering quirk.
const ROUNDHAND = "font-feature-settings: 'ss01'";
const roundhandScript = (mathml) =>
  mathml.replace(/<mi\b([^>]*\bmathvariant="(?:bold-)?script"[^>]*)>/g, (tag, attrs) =>
    /\bstyle=/.test(attrs) ? tag : `<mi${attrs} style="${ROUNDHAND}">`);

// An aligned environment comes out of pandoc with `padding-right: 0` on its right-aligned cells and
// `padding-left: 0` on its left-aligned ones, so the two sides of the alignment point touch: formel
// spaces cells with the CSS padding of the `<mtd>`, and the zeros are all it gets. They are replaced
// by a padding on both sides, TeX's \arraycolsep (5 pt per side) being about this much. The vertical
// space is formel's own: an `<mtable displaystyle="true">` puts \jot (0.15 em per side) between the
// rows, which is what LaTeX's align does. A matrix is centre-aligned and a cases block left-aligned,
// neither has an alignment point and LaTeX adds no \jot to them, so only a table that comes with a
// right-aligned and a left-aligned column is a candidate.
const CELL_PADDING = "0.35em";

const alignedDisplayStyle = (mathml) =>
  mathml.replace(/<mtable\b([^>]*)>([\s\S]*?)<\/mtable>/g, (table, attrs, body) =>
    /\bdisplaystyle=/.test(attrs) || !/columnalign="left"/.test(body) || !/columnalign="right"/.test(body)
      ? table
      : `<mtable${attrs} displaystyle="true">${body}</mtable>`);

// longhand, so that the padding the user agent stylesheet puts above and below the rows of a
// display-style table stays as it is
const cellPadding = (mathml) =>
  mathml.replace(/<mtd\b([^>]*)>/g, (tag, attrs) => {
    const declarations = (attrs.match(/\sstyle="([^"]*)"/) || [, ""])[1]
      .split(";")
      .map((declaration) => declaration.trim())
      .filter((declaration) => declaration && !/^padding(-|$)/.test(declaration));
    declarations.push(`padding-left: ${CELL_PADDING}`, `padding-right: ${CELL_PADDING}`);
    const rest = attrs.replace(/\s*style="[^"]*"/, "");
    return `<mtd${rest} style="${declarations.join("; ")}">`;
  });

// Stores the picture of an equation once, and returns its file name.
function store(mathml) {
  const hash = crypto.createHash("sha256").update(FORMAT).update(fontId).update(mathml).digest("hex").slice(0, 16);
  if (!stored.has(hash)) {
    const r = renderer.render(mathml, false);
    // the renderer's element for HTML: fitted to the formula's box, painted in currentColor; its
    // size and placement come from the <svg> on the page, so they are dropped
    const svg = r.inline_svg
      .replace(/^<svg\b([^>]*)>/, (open, attrs) =>
        `<svg id="formel"${attrs.replace(/\s(?:width|height|style)="[^"]*"/g, "")}>`);
    r.free();
    if (/"black"/.test(svg) || !svg.includes('overflow="visible"')) {
      throw new Error("unexpected SVG from formel");
    }
    fs.writeFileSync(path.join(mathDir, `${hash}.svg`), svg);
    svgBytes += svg.length;
    stored.add(hash);
  }
  return `${hash}.svg`;
}

// Replaces what formel's <svg> draws (everything after its <title>) by a <use> of the stored file,
// which has the same viewBox, covering the same box.
function useStored(html, href) {
  const [x, y, width, height] = html.match(/<svg\b[^>]*\sviewBox="([^"]*)"/)[1].split(/[\s,]+/);
  const use = `<use href="${href}" x="${x}" y="${y}" width="${width}" height="${height}"/>`;
  const out = html.replace(/(<\/title>)[\s\S]*?(<\/svg>)/, `$1${use}$2`);
  if (out === html) throw new Error("unexpected HTML from formel");
  return out;
}

const pages = htmlFiles(bookDir).filter((p) => !p.startsWith(mathDir));
let written = 0;

for (const page of pages) {
  const html = fs.readFileSync(page, "utf8");
  if (!html.includes("<math")) continue;
  const rel = path.relative(path.dirname(page), mathDir).split(path.sep).join("/");
  let changed = false;

  const out = html.replace(MATH_RE, (original) => {
    occurrences++;
    const mathml = cellPadding(alignedDisplayStyle(roundhandScript(original)));
    try {
      const html = useStored(renderer.render_inline(mathml), `${rel}/${store(mathml)}#formel`);
      changed = true;
      return html;
    } catch (err) {
      failures++;
      console.error(`FAIL ${path.relative(bookDir, page)}: ${err && err.message ? err.message : err}`);
      console.error(`  ${original.replace(/\s+/g, " ").slice(0, 200)}`);
      return original;
    }
  });

  if (changed) {
    fs.writeFileSync(page, out);
    written++;
  }
}

renderer.free();

const summary = {
  pages: written,
  occurrences,
  uniqueSvg: stored.size,
  svgMB: +(svgBytes / 1048576).toFixed(2),
  failures,
};
console.log(`formel: ${summary.occurrences} equations on ${summary.pages} pages, ` +
  `${summary.uniqueSvg} unique SVGs (${summary.svgMB} MB), ${summary.failures} failures`);
if (failures) process.exit(1);
