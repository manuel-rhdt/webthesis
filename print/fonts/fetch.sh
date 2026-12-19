#!/bin/sh
# Fetches STIX Two Text (SIL Open Font License), the text face of the printed thesis, from CTAN.
set -e
cd "$(dirname "$0")"
tmp=$(mktemp -d)
curl -fsSL -o "$tmp/stix2.zip" https://ctan.math.illinois.edu/fonts/stix2-otf.zip
unzip -o -q -j "$tmp/stix2.zip" 'stix2-otf/STIXTwoText-*.otf' stix2-otf/OFL.txt -d .
rm -rf "$tmp"
ls *.otf
