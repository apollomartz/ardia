set -uo pipefail
CC=$(command -v gcc || ls /c/mingw64/bin/gcc.exe /c/msys64/mingw64/bin/gcc.exe 2>/dev/null | head -1); echo "STEP cc $CC"
if [ -n "$CC" ]; then "$CC" -O2 -D_WIN32_WINNT=0x0A00 -o pipes.exe lab/pipes.c; else clang -O2 -D_WIN32_WINNT=0x0A00 -o pipes.exe lab/pipes.c; fi; echo "STEP build $?"
for way in nothing no-reads others one class threads nothing; do timeout 400 ./pipes.exe $way 16 70; done
