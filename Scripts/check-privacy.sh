#!/bin/sh
# SPEC §8 lint: networking APIs only in Network/ (SPEC §18), and Engine imports Foundation only.
# Run from the repo root before committing:  sh Scripts/check-privacy.sh
set -u
status=0
if grep -rnE "URLSession|URLRequest|NWConnection|CFNetwork|WKWebView" App Models Engine Library Features Health Resources Watch WatchWidget WatchUITests LiveActivity Widgets; then
  echo "✗ networking API outside Network/ (SPEC §8, §18)"; status=1
fi
if grep -rn "^import " Engine | grep -v "import Foundation$"; then
  echo "✗ Engine must import Foundation only (CLAUDE.md)"; status=1
fi
[ $status -eq 0 ] && echo "✓ privacy lint passed"
exit $status
