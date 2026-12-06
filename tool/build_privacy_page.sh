#!/usr/bin/env bash
# Builds site/privacy/index.html from docs/play/privacy-policy.md (needs pandoc).
# Refuses to build while the policy still holds a placeholder.
set -euo pipefail
cd "$(dirname "$0")/.."
src=docs/play/privacy-policy.md
out=site/privacy/index.html
if grep -nE '\[(owner|date|contact|app name|verify|developer)[^]]*\]' "$src"; then
  echo "The policy still has placeholders (listed above). Fill them in first." >&2
  exit 1
fi
body=$(pandoc -f gfm -t html5 --wrap=none "$src" | awk 'NR == 1 && /^<h1/ { next } { print }')
mkdir -p "$(dirname "$out")"
cat > "$out" <<HTML
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>Privacy policy: Stax</title>
<meta name="description" content="What Stax stores on your phone, what it never collects, and how you remove it.">
<meta name="theme-color" content="#131418">
<meta name="color-scheme" content="dark">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self'; style-src 'self'; base-uri 'none'; form-action 'none'">
<link rel="canonical" href="https://markfoundry.github.io/stax/privacy/">
<link rel="icon" href="../favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="../style.css">
<link rel="stylesheet" href="policy.css">
</head>
<body class="policy-page">
<a class="skip" href="#main">Skip to content</a>
<header class="top">
  <div class="wrap bar">
    <a class="brand" href="../" aria-label="Stax, home"><img src="../favicon.svg" width="34" height="34" alt=""><span>Stax</span></a>
    <a class="btn ghost small" href="../">Back to the site</a>
  </div>
</header>
<main id="main" class="wrap">
<article class="doc">
<h1>Privacy policy</h1>
$body
</article>
</main>
<footer class="foot">
  <div class="wrap">
    <p>Source available under PolyForm Strict: free for personal and noncommercial use. Pull requests welcome.</p>
    <nav aria-label="Project links"><a href="https://github.com/markfoundry/stax">GitHub</a> <a href="https://github.com/markfoundry/stax/issues">Issues</a> <a href="../">Home</a></nav>
  </div>
</footer>
</body>
</html>
HTML
echo "wrote $out"
