set -uo pipefail
before=$1; scripts/linux/apt-install.sh ffmpeg xvfb >/dev/null 2>&1 || sudo apt-get install -y -q ffmpeg xvfb >/dev/null 2>&1; command -v ffmpeg Xvfb
scripts/agent/film-linux-app before --before "$before" --out target/before || { echo "PROOF before build failed"; exit 1; }
scripts/agent/film-linux-app after --out target/after || { echo "PROOF after build failed"; exit 1; }
engine=$(scripts/linux/fetch-engine.sh --nearest --deepen) || { echo "PROOF no engine"; exit 1; }
for s in before after; do python3 scripts/linux/package.py --out "$engine" --app-lib target/$s/libardia_app_host.so --stage-only target/stage-$s/ardia --no-ubo-seed > stage-$s.txt 2>&1 || { tail -5 stage-$s.txt | sed 's/^/PROOF /'; exit 1; }; done
python3 - <<'P'
f="scripts/agent/film-flow-lib.mjs"; s=open(f).read()
a='''    if (!action.fallback || !/^unknown_method\\b/.test(String(error?.message ?? ""))) throw error;\n'''; assert s.count(a)==1
open(f,"w").write(s.replace(a,'''    if (action.label === "open-page") { console.error(`PROOF ${action.params.url} answered: ${error.message}`); return {}; }\n'''+a))
P
mkdir -p target/film
for page in webEngine engines; do scripts/agent/film-flow --scenario settings-page --page $page --mode both --before target/stage-before/ardia --after target/stage-after/ardia --out target/film/$page.mp4 > film-$page.txt 2>&1; echo "PROOF film $page =$?"; grep -a PROOF film-$page.txt; tail -4 film-$page.txt | cut -c1-300 | sed 's/^/PROOF   /'; done
ls -R target/film | tr '\n' ' ' | sed 's/^/PROOF /'
