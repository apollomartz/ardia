set -uo pipefail
P=$(mktemp -d); cp scripts/agent/pinned-proof/* $P/; git rm -rqf scripts/agent/pinned-proof
D=crates/ardia-state/src/actions/pin_mirror.rs; T=crates/ardia-state/tests/integration/action_sequences.rs
cargo fmt -p ardia-state >/dev/null 2>&1; F=$(git diff --name-only); [ -z "$F" ] || echo "FMTTAR $(tar cz $F | base64 | tr -d "\n")"
run() { n=$1; shift; "$@" >$P/t 2>&1; echo "RESULT $n: $?"; grep -E "^error|^warning: unused|test result|panicked| became |wrong:|changed the tab|minimal failing" -A14 $P/t | cut -c1-900 | head -${LINES_MAX:-130}; }
t() { cargo test --locked -p ardia-state --test integration -- "$@"; }
build() { cargo test --release --locked -p ardia-state --test integration --no-run >$P/b 2>&1; bin=$(grep -oE "[^ (]*integration-[0-9a-f]+" $P/b | tail -1); [ -n "$bin" ] || { echo "RESULT build: 101"; grep -E "^error" -A9 $P/b | head -40; return 1; }; cp "$bin" $P/$1; }
many() { for i in 1 2 3 4; do (cd crates/ardia-state && PROPTEST_DISABLE_FAILURE_PERSISTENCE=true ARDIA_STATE_CASES=$3 perl -e 'alarm 400; exec @ARGV' $P/$2 any_sequence_of_actions >$P/$2.$i 2>&1; echo $? >$P/$2.$i.c) & done; wait; for i in 1 2 3 4; do echo "RESULT $1, $3 cases, part $i: $(cat $P/$2.$i.c) $(grep -oE 'finished in .*' $P/$2.$i)"; grep "Test failed:" $P/$2.$i | cut -c1-420; done; }
cargo test --locked -p ardia-state --test integration --no-run >$P/t 2>&1 || { echo "RESULT compile: 101"; grep -E "^error" -A14 $P/t | head -80; exit 1; }
echo "RESULT compile: 0"
W="a_pinned_folder a_page_ closed_pin pin_ reopened_ a_new_name a_folder_ a_page_that_left a_tab_leaves split_unsplit a_reopened_folder_joins moved_folder_joins_its_copy one_folder_per_window shared_tab_moves"
S=crates/ardia-state/src/actions; for f in action/group_patch group_ops tab_mirror/open_twins; do b=$(basename $f); cp $S/$f.rs $P/new-$b; cp $P/$b.old $S/$f.rs; touch $S/$f.rs; done
cp $D $P/new; cp $P/pin_mirror.old $D; touch $D; cargo fmt -p ardia-state --check >/dev/null 2>&1; LINES_MAX=60 run "pushed version" t $W
for f in action/group_patch group_ops tab_mirror/open_twins; do cp $P/new-$(basename $f) $S/$f.rs; touch $S/$f.rs; done
cp $P/new $D; touch $D; run "fixed" t $W
for n in "parity scripts/parity-check.test.mjs" "invariants scripts/gpui-invariants.test.mjs" "conventions apps/browser/src/conventions.test.mjs"; do set -- $n; node --test $2 >$P/$1 2>&1; echo $? >$P/$1.c & done
run "all ardia-state" cargo test --locked --no-fail-fast -p ardia-state
wait; for n in parity invariants conventions; do c=$(cat $P/$n.c); echo "RESULT $n: $c"; [ $c = 0 ] || grep -E "✖|Error|new  |exceeds" $P/$n | head -8 | cut -c1-240; done
run "clippy" scripts/gpui-checks.sh --crates ardia-state clippy
exit 0
