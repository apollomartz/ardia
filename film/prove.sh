set -uo pipefail
one() { local n=$1; shift; "$@" > "o-$n.txt" 2>&1; echo "PROOF $n =$?"; grep -aE '^test result|^test .*FAILED|panicked at|^error|opens an empty|on (Mac|Linux|Windows)' "o-$n.txt" | sort -u | head -${LINES_MAX:-14} | cut -c1-230 | sed 's/^/PROOF   /'; }
flags=(--locked --no-fail-fast); [ "$(uname -s)" = Linux ] && flags+=(--features gpui_platform/x11)
[ $1 = ui ] && one "ui" cargo test "${flags[@]}" -p ardia-ui -p gpui_platform --lib -- settings
[ $1 = app ] && one "app" cargo test "${flags[@]}" -p ardia-app -p gpui_platform --lib -- links::
[ $1 = app ] && one "routes" cargo test "${flags[@]}" -p ardia-app -p gpui_platform --test integration -- route_shortcut_parity
python3 - <<'P'
import re
f="crates/ardia-ui/src/settings/navigation.rs"; s=open(f).read()
a="    pub fn offered_on(self, capabilities: PlatformCapabilities) -> bool {\n"; assert s.count(a)==1
open(f,"w").write(s.replace(a,a+"        if Self::ALL.contains(&self) {\n            return true;\n        }\n"))
P
[ $1 = ui ] && one "ui-without-the-fix" cargo test "${flags[@]}" -p ardia-ui -p gpui_platform --lib -- settings::destination
[ $1 = app ] && one "app-without-the-fix" cargo test "${flags[@]}" -p ardia-app -p gpui_platform --lib -- links::
[ $1 = app ] && one "routes-without-the-fix" cargo test "${flags[@]}" -p ardia-app -p gpui_platform --test integration -- route_shortcut_parity
exit 0
