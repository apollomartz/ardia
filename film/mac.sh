set -uo pipefail
command -v ffmpeg >/dev/null || brew install -q ffmpeg >/dev/null 2>&1
scripts/agent/film-macos-app before --before "$1" --out target/before || { echo "PROOF before build failed"; exit 1; }
scripts/agent/film-macos-app after --out target/after || { echo "PROOF after build failed"; exit 1; }
mkdir -p target/film
for page in webEngine engines; do scripts/agent/film-flow --scenario settings-page --page $page --mode both --before target/before/Ardia.app --after target/after/Ardia.app --out target/film/$page.mp4 > film-$page.txt 2>&1; echo "PROOF film $page =$?"; tail -4 film-$page.txt | cut -c1-300 | sed 's/^/PROOF   /'; done
