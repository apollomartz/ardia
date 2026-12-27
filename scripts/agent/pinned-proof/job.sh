set -uo pipefail
P=$(mktemp -d); cp scripts/agent/pinned-proof/* $P/; git rm -rqf scripts/agent/pinned-proof
T=crates/ardia-state/tests/integration/moved_folder_joins_its_copy.rs; cat $P/probe.rs >> $T
cargo test --locked -p ardia-state --test integration -- --nocapture zz_probe >$P/z 2>&1; echo "RESULT probe: $?"; grep -E "^error" -A12 $P/z | head -40; grep -oE "OPERA.*|panicked.*" $P/z | cut -c1-700
exit 0
