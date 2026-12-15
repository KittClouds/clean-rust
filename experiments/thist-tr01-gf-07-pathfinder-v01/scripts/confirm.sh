#!/usr/bin/env bash
# Confirmation run (seeds and sets fixed in docs/CONFIRMATION-CONTRACT.md). Run from the campaign folder.
set -u
B=native/target-b/release
H="C:/code land/clean-rust/experiments/phoenix-hybrid-01"
T=D:/thist-tr01-gf-02-data/r01/h0scale-tree.json
S="$H/indexes/h0_scale/phxe1/gemma300_q4.spans.phxe1"
R=results/confirm
date -u +%FT%TZ > $R/started.txt
(cd native && cargo test --release --target-dir target-b 2>&1) > $R/tests.log; echo "tests exit $?" >> $R/exit.txt
$B/p_search.exe $R/search.json 91827364 $T "$S" confirm > $R/search.log 2>&1; echo "search exit $?" >> $R/exit.txt
$B/p_fb.exe $R/fb.json 55443322 $T "$S" D:/thist-living-atlas-gf-01-v01-data D:/thist-tr01-gf-07-data/fb-scratch confirm > $R/fb.log 2>&1; echo "fb exit $?" >> $R/exit.txt
$B/p_scope.exe $R/scope.json 66778899 $T "$S" D:/thist-tr01-gf-07-data/fb-scratch 8 > $R/scope.log 2>&1; echo "scope exit $?" >> $R/exit.txt
$B/p_persist.exe $R/persist.json 13572468 $T "$S" confirm > $R/persist.log 2>&1; echo "persist exit $?" >> $R/exit.txt
$B/p_typed.exe $R/typed.json 24681357 $T "$S" "$H/indexes/h0_scale/phxe1/gemma300_q4.queries.phxe1" "$H/queries/dev_queries_h0_scale.json" D:/thist-tr01-gf-05-data/real/dependency.json > $R/typed.log 2>&1; echo "typed exit $?" >> $R/exit.txt
date -u +%FT%TZ > $R/finished.txt
