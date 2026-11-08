#!/bin/sh
# SPEC §8 lint: no networking APIs in the app, and Engine imports Foundation only.
# Run from the repo root before committing:  sh Scripts/check-privacy.sh
set -u
status=0
if grep -rnE "URLSession|URLRequest|NWConnection|CFNetwork|WKWebView" App Models Engine Library Features Health; then
  echo "✗ networking API found in app sources (SPEC §8)"; status=1
fi
if grep -rn "^import " Engine | grep -v "import Foundation$"; then
  echo "✗ Engine must import Foundation only (CLAUDE.md)"; status=1
fi
[ $status -eq 0 ] && echo "✓ privacy lint passed"
exit $status
