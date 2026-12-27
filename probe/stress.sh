set -uo pipefail
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode_27.1.app/Contents/Developer}
python3 probe/patch.py || exit 1
cargo test --locked -p ardia-app -p ardia-test-features --features gpui_macos/runtime_shaders,gpui_platform/runtime_shaders --test macos_harnesses --no-run --message-format json 2> build.txt > build.json || { grep -E '^error' -A8 build.txt | head -40; python3 -c "
import json
for l in open('build.json'):
    m=json.loads(l)
    if m.get('reason')=='compiler-message' and m['message']['level']=='error': print(m['message']['rendered'][:900])" | head -60; exit 1; }
bin=$(python3 -c "
import json
print([m['executable'] for m in map(json.loads,open('build.json')) if m.get('executable') and m['target']['name']=='macos_harnesses'][-1])")
cd crates/ardia-app; export CARGO_MANIFEST_DIR=$PWD
sysctl -n hw.ncpu
echo "== probe, idle"; ONLY=probe ROUNDS=3 "$bin" hosted_input 2>/dev/null | grep '^probe'
out=$(mktemp -d)
stress() { local what=$1 label=$2 procs=$3 rounds=$4 i; for i in $(seq "$procs"); do ONLY="$what" ROUNDS=$rounds "$bin" hosted_input > "$out/$label.$i" 2>&1 & done; wait; }
burn() { for i in $(seq "$1"); do yes > /dev/null & done; }
burn 36; trap 'pkill -x yes' EXIT
t=$SECONDS; stress "${CHECK:-as soon as it is shown}" once 24 "${ROUNDS_EACH:-150}"
echo "== check under load: $(cat "$out"/once.* | grep -c '^test .* ok$') ok, $(cat "$out"/once.* | grep -c 'FAILED') failed, $((SECONDS-t)) s"
cat "$out"/once.* | grep FAILED | sed 's/window [0-9]*$/window N/' | sort | uniq -c | sort -rn | head -5
cat "$out"/once.* | grep 'listed it after' | sed 's/.*after //' | python3 -c "
import sys,re
v=[]
for l in sys.stdin:
    m=re.match(r'([\d.]+)(ms|µs|s)',l.strip()); v.append(float(m[1])*{'ms':1,'µs':.001,'s':1000}[m[2]])
v.sort(); print('waits', len(v), 'longest ms', v[-5:] if v else '-')"
t=$SECONDS; stress probe probe 24 40
echo "== probe under load, $((SECONDS-t)) s"; cat "$out"/probe.* | grep '^probe' | sed -E 's/index (-?[0-9]+) (-?[0-9]+)/index \1 \2/' | sort | uniq -c | sort -rn | head -30
t=$SECONDS; stress "" whole 12 "${WHOLE:-3}"
echo "== whole harness under load: $(cat "$out"/whole.* | grep -c '^test .* ok$') ok, $(cat "$out"/whole.* | grep -c 'FAILED') failed, $((SECONDS-t)) s"
cat "$out"/whole.* | grep FAILED | sed 's/window [0-9]*/window N/g' | sort | uniq -c | sort -rn | head -10
true
