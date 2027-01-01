#!/usr/bin/env bash
# Regenerates FlyWithLua/README.pdf from README.md so the two stay in sync.
#
# Usage: ./make_readme_pdf.sh
#
# The PDF is regenerated only when it differs from a fresh render of the
# markdown (byte-for-byte, timestamps pinned via SOURCE_DATE_EPOCH), and any
# fresh render is staged with git add so a pre-commit run picks it up.
# Wired into .pre-commit-config.yaml as a local hook (id: readme-pdf) that
# fires whenever README.md is staged.
set -euo pipefail

cd "$(dirname "$0")"

SRC="README.md"
OUT="FlyWithLua/README.pdf"

for tool in pandoc weasyprint; do
	if ! command -v "$tool" >/dev/null 2>&1; then
		echo "make_readme_pdf.sh: $tool is not installed (needed to render $OUT)" >&2
		exit 1
	fi
done

if [ ! -f "$SRC" ]; then
	echo "make_readme_pdf.sh: $SRC not found in $(pwd)" >&2
	exit 1
fi

# Fixed build directory, not mktemp: weasyprint embeds file:// URIs for the
# markdown's relative links, and while the -u flag below pins the base URL
# explicitly, a stable location here is belt-and-braces for byte-identical
# renders (which the staleness check below relies on).
TMP="${TMPDIR:-/tmp}/bravo_readme_pdf_build"
mkdir -p "$TMP"
trap 'rm -rf "$TMP"' EXIT

cat >"$TMP/style.css" <<'CSS'
@page {
	margin: 2cm 1.8cm;
}
body {
	font-family: "DejaVu Sans", sans-serif;
	font-size: 10pt;
	line-height: 1.45;
}
h1, h2, h3, h4 {
	font-family: "DejaVu Sans", sans-serif;
}
h1 {
	border-bottom: 1px solid #ccc;
	padding-bottom: 4px;
}
code {
	font-family: "DejaVu Sans Mono", monospace;
	font-size: 85%;
	background-color: #f2f2f2;
	padding: 0 2px;
}
pre {
	background-color: #f6f6f6;
	border: 1px solid #e0e0e0;
	border-radius: 4px;
	padding: 8px;
	white-space: pre-wrap;
	overflow-wrap: break-word;
}
pre code {
	background: none;
	padding: 0;
	font-size: 85%;
}
table {
	border-collapse: collapse;
}
th, td {
	border: 1px solid #999;
	padding: 3px 8px;
}
a {
	color: #0645ad;
	text-decoration: none;
}
CSS

# Pin timestamps so repeated renders are byte-identical (stable git diffs).
export SOURCE_DATE_EPOCH=0

# Two-stage render: pandoc produces standalone HTML (with a proper <title>),
# the duplicated title-block header is stripped (the markdown has its own
# top-level heading), and weasyprint renders the PDF.
pandoc "$SRC" \
	--standalone \
	--css="$TMP/style.css" \
	--metadata title="Bravo++ multi-mode" \
	-o "$TMP/README.html"

sed '/<header id="title-block-header">/,/<\/header>/d' "$TMP/README.html" >"$TMP/README.stripped.html"

weasyprint -u "file://$(pwd)/" "$TMP/README.stripped.html" "$TMP/README.pdf" 2>"$TMP/weasyprint.log" || {
	cat "$TMP/weasyprint.log" >&2
	echo "make_readme_pdf.sh: weasyprint failed to render $OUT" >&2
	exit 1
}

if [ -f "$OUT" ] && cmp -s "$TMP/README.pdf" "$OUT"; then
	echo "make_readme_pdf.sh: $OUT is up to date"
	exit 0
fi

mkdir -p "$(dirname "$OUT")"
mv "$TMP/README.pdf" "$OUT"
if git rev-parse --git-dir >/dev/null 2>&1; then
	git add -- "$OUT"
	echo "make_readme_pdf.sh: regenerated $OUT from $SRC (staged)"
else
	echo "make_readme_pdf.sh: regenerated $OUT from $SRC"
fi
