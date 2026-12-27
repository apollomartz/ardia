#include <windows.h>
#include <tlhelp32.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define MOST 64
static double now(void) { LARGE_INTEGER c, f; QueryPerformanceCounter(&c); QueryPerformanceFrequency(&f); return (double)c.QuadPart / f.QuadPart; }
static volatile LONG stop, phase[MOST], got;
static HANDLE pipes[MOST], port;
static OVERLAPPED ov[MOST];
static char buf[MOST][4096];
static int reads = 1, count;
static void more(int i) { memset(&ov[i], 0, sizeof ov[i]); ReadFile(pipes[i], buf[i], 4096, 0, &ov[i]); }
static DWORD WINAPI io_thread(void *x) {
  DWORD n; ULONG_PTR k; OVERLAPPED *o;
  for (int i = 0; i < count && reads; i++) more(i);
  while (!stop) if (GetQueuedCompletionStatus(port, &n, &k, &o, 5) && o) { got++; more((int)k); }
  for (int i = 0; i < count; i++) { phase[i] = 1; CancelIoEx(pipes[i], 0); phase[i] = 2; CloseHandle(pipes[i]); phase[i] = 3; }
  return 0;
}
typedef LONG(WINAPI *Query)(ULONG, void *, ULONG, ULONG *);
static int state_of(DWORD thread, DWORD process, int *interrupted) {
  static char *b; ULONG n = 0; int found = -1;
  if (!b) b = malloc(1 << 24);
  Query q = (Query)GetProcAddress(GetModuleHandleA("ntdll"), "NtQuerySystemInformation");
  *interrupted = 0;
  if (q(5, b, 1 << 24, &n)) return -2;
  for (char *p = b;; p += *(ULONG *)p) {
    ULONG c = *(ULONG *)(p + 4);
    for (ULONG i = 0; i < c; i++) {
      char *t = p + 0x100 + i * 0x50; ULONG state = *(ULONG *)(t + 0x44), reason = *(ULONG *)(t + 0x48);
      if (*(ULONG_PTR *)(t + 0x30) == thread) found = state == 5 ? (int)reason : 100 + (int)state;
      if (*(ULONG_PTR *)(p + 0x50) == process && state == 1 && (reason == 32 || reason == 30)) *interrupted = (int)reason;
    }
    if (!*(ULONG *)p) return found;
  }
}
static int each(DWORD pid, int to, int *base) {
  HANDLE s = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0); THREADENTRY32 e = {sizeof e}; int n = 0; *base = -1;
  for (BOOL m = Thread32First(s, &e); m; m = Thread32Next(s, &e))
    if (e.th32OwnerProcessID == pid) {
      if (e.tpBasePri > *base) *base = e.tpBasePri;
      if (to > -99) { HANDLE t = OpenThread(THREAD_SET_LIMITED_INFORMATION, FALSE, e.th32ThreadID); if (t) { n += !!SetThreadPriority(t, to); CloseHandle(t); } }
    }
  CloseHandle(s); return n;
}
int main(int c, char **v) {
  if (c > 1 && !strcmp(v[1], "busy")) { volatile unsigned long long n = 0; for (;;) n++; }
  if (c > 2 && !strcmp(v[1], "child")) {
    HANDLE p = CreateFileA(v[2], GENERIC_READ | GENERIC_WRITE, 0, 0, OPEN_EXISTING, FILE_FLAG_OVERLAPPED, 0), ev = CreateEventA(0, 1, 0, 0);
    char b[2048] = {0}; OVERLAPPED o; DWORD n;
    for (;;) { memset(&o, 0, sizeof o); o.hEvent = ev; if (WriteFile(p, b, sizeof b, 0, &o) || GetLastError() == ERROR_IO_PENDING) GetOverlappedResult(p, &o, &n, TRUE); else Sleep(1); }
  }
  const char *way = v[1]; int kids = atoi(v[2]), cpus = GetActiveProcessorCount(ALL_PROCESSOR_GROUPS), tag = GetCurrentProcessId(); double end = now() + atof(v[3]);
  char me[260], line[400], name[80]; GetModuleFileNameA(0, me, 260); SetPriorityClass(GetCurrentProcess(), HIGH_PRIORITY_CLASS);
  reads = strcmp(way, "no-reads") != 0; count = kids; srand(tag);
  int rounds = 0, stuck = 0, inside = 0, freed = 0, refused = 0, base = -9, reason = -9, interrupted = 0, marked = 0; double worst = 0, sum = 0;
  while (now() < end) {
    PROCESS_INFORMATION kid[MOST], b[128]; STARTUPINFOA s = {sizeof s}; DWORD io_id;
    rounds++; stop = 0; port = CreateIoCompletionPort(INVALID_HANDLE_VALUE, 0, 0, 1);
    for (int i = 0; i < kids; i++) {
      phase[i] = 0; sprintf(name, "\\\\.\\pipe\\q%d_%d_%d", tag, rounds, i);
      pipes[i] = CreateNamedPipeA(name, PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED, PIPE_TYPE_BYTE, 1, 4096, 4096, 0, 0);
      CreateIoCompletionPort(pipes[i], port, i, 0);
      sprintf(line, "\"%s\" child %s", me, name); CreateProcessA(0, line, 0, 0, 0, IDLE_PRIORITY_CLASS, 0, 0, &s, &kid[i]);
    }
    Sleep(120); HANDLE io = CreateThread(0, 0, io_thread, 0, 0, &io_id); Sleep(80);
    sprintf(line, "\"%s\" busy", me); for (int i = 0; i < cpus; i++) CreateProcessA(0, line, 0, 0, 0, NORMAL_PRIORITY_CLASS, 0, 0, &s, &b[i]);
    Sleep(20 + rand() % 60); for (int i = 0; i < kids; i++) TerminateProcess(kid[i].hProcess, 0);
    stop = 1;
    if (WaitForSingleObject(io, 150) == WAIT_TIMEOUT) {
      double at = now(); int x, k = 0; for (int i = 0; i < kids; i++) if (phase[i] == 1 || phase[i] == 2) k = i;
      stuck++; inside += phase[k] == 2; reason = state_of(io_id, kid[k].dwProcessId, &interrupted); marked += interrupted != 0;
      for (int j = 0; j < kids; j++) {
        if (!strcmp(way, "others") && j != k) each(kid[j].dwProcessId, 15, &x);
        if (!strcmp(way, "class")) refused += !SetPriorityClass(kid[j].hProcess, NORMAL_PRIORITY_CLASS);
        if (!strcmp(way, "threads")) each(kid[j].dwProcessId, 0, &x);
      }
      if (!strcmp(way, "one")) each(kid[k].dwProcessId, 15, &x);
      each(kid[k].dwProcessId, -99, &base); WaitForSingleObject(io, 15000);
      double d = now() - at; sum += d; if (d > worst) worst = d; freed += d < 0.3;
    }
    for (int i = 0; i < cpus; i++) { TerminateProcess(b[i].hProcess, 0); CloseHandle(b[i].hProcess); CloseHandle(b[i].hThread); }
    for (int i = 0; i < kids; i++) { WaitForSingleObject(kid[i].hProcess, 5000); CloseHandle(kid[i].hProcess); CloseHandle(kid[i].hThread); }
    WaitForSingleObject(io, INFINITE); CloseHandle(io); CloseHandle(port);
  }
  printf("PIPES %-8s rounds %d stuck %d (in CloseHandle %d, other end interrupted %d) ended within 0.3 s %d mean %.2f s longest %.2f s | wait reason %d refused %d base %d messages %ld\n",
         way, rounds, stuck, inside, marked, freed, stuck ? sum / stuck : 0, worst, reason, refused, base, got);
}
