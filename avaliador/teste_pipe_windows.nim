## Fixture native Windows: actual Win32 UTF-16 argv and pipe handles.
## No shell, no double-close of std/osproc-owned streams.
when not defined(windows):
  {.error: "Windows test helper only".}
import std/os
import ambiente
{.emit: """
#include <windows.h>
static int fixture_child(const WCHAR *exe, WCHAR *cmd, char *buf,
                         DWORD cap, DWORD cut, unsigned int *used, unsigned int *code) {
  SECURITY_ATTRIBUTES sa = {sizeof(sa), NULL, TRUE};
  STARTUPINFOEXW si;
  PROCESS_INFORMATION pi;
  HANDLE rd = NULL, wr = NULL, in = INVALID_HANDLE_VALUE;
  HANDLE inheritable[2];
  SIZE_T attrSize = 0;
  int attrReady = 0, ok = 0;
  ZeroMemory(&si, sizeof(si));
  ZeroMemory(&pi, sizeof(pi));
  *used = 0; *code = 0;
  if (!CreatePipe(&rd, &wr, &sa, 4096)) goto done;
  if (!SetHandleInformation(rd, HANDLE_FLAG_INHERIT, 0)) goto done;
  in = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                   &sa, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
  if (in == INVALID_HANDLE_VALUE) goto done;
  inheritable[0] = in; inheritable[1] = wr;
  InitializeProcThreadAttributeList(NULL, 1, 0, &attrSize);
  if (!attrSize) goto done;
  si.lpAttributeList = (LPPROC_THREAD_ATTRIBUTE_LIST)HeapAlloc(
      GetProcessHeap(), 0, attrSize);
  if (!si.lpAttributeList) goto done;
  if (!InitializeProcThreadAttributeList(si.lpAttributeList, 1, 0, &attrSize))
    goto done;
  attrReady = 1;
  if (!UpdateProcThreadAttribute(si.lpAttributeList, 0,
      PROC_THREAD_ATTRIBUTE_HANDLE_LIST, inheritable, sizeof(inheritable),
      NULL, NULL)) goto done;
  si.StartupInfo.cb = sizeof(si);
  si.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
  si.StartupInfo.hStdInput = in;
  si.StartupInfo.hStdOutput = wr;
  si.StartupInfo.hStdError = wr;
  if (!CreateProcessW(exe, cmd, NULL, NULL, TRUE,
      EXTENDED_STARTUPINFO_PRESENT | CREATE_NO_WINDOW, NULL, NULL,
      &si.StartupInfo, &pi)) goto done;
  CloseHandle(wr); wr = NULL;
  CloseHandle(in); in = INVALID_HANDLE_VALUE;
  ULONGLONG deadline = GetTickCount64() + 30000;
  while (GetTickCount64() < deadline) {
    DWORD available = 0, got = 0, want = 0;
    if (cut && *used == cut) break;
    if (!PeekNamedPipe(rd, NULL, 0, NULL, &available, NULL)) {
      if (GetLastError() == ERROR_BROKEN_PIPE) break;
      goto done;
    }
    if (!available) { Sleep(5); continue; }
    if (*used >= cap) goto done;
    want = available;
    if (want > cap - *used) want = cap - *used;
    if (cut && want > cut - *used) want = cut - *used;
    if (!ReadFile(rd, buf + *used, want, &got, NULL) || !got) goto done;
    *used += got;
  }
  if (GetTickCount64() >= deadline) goto done;
  /* In cut mode, this is the real consumer closing its pipe. */
  CloseHandle(rd); rd = NULL;
  ULONGLONG now = GetTickCount64();
  if (now >= deadline ||
      WaitForSingleObject(pi.hProcess, (DWORD)(deadline-now)) != WAIT_OBJECT_0)
    goto done;
  DWORD exitCode = 0;
  if (!GetExitCodeProcess(pi.hProcess, &exitCode)) goto done;
  *code = (unsigned int)exitCode;
  if (cut && *used != cut) goto done;
  ok = 1;
done:
  if (rd) CloseHandle(rd);
  if (wr) CloseHandle(wr);
  if (in != INVALID_HANDLE_VALUE) CloseHandle(in);
  if (pi.hProcess) {
    /* Only the fixture's own child: timeout/error cleanup. */
    if (WaitForSingleObject(pi.hProcess, 0) == WAIT_TIMEOUT) {
      TerminateProcess(pi.hProcess, 255);
      WaitForSingleObject(pi.hProcess, 2000);
    }
    CloseHandle(pi.hProcess);
  }
  if (pi.hThread) CloseHandle(pi.hThread);
  if (attrReady) DeleteProcThreadAttributeList(si.lpAttributeList);
  if (si.lpAttributeList) HeapFree(GetProcessHeap(), 0, si.lpAttributeList);
  return ok;
}
""".}
proc fixtureChild(exe: WideCString, cmd: ptr uint16, buf: pointer,
                  cap, cut: uint32, used, code: ptr uint32): cint
                  {.importc: "fixture_child", nodecl.}

proc runWindowsFixture*(exe: string, args: openArray[string], cutAfter = 0,
                        rawTail: seq[uint16] = @[]):
                        tuple[outp: string, code: int] =
  ## rawTail is deliberately raw UTF-16 for tests of malformed Windows argv.
  var cmd = quoteShell(exe)
  for a in args: cmd.add(" " & quoteShell(a))
  var units = utf8ParaUtf16(cmd)
  if rawTail.len > 0:
    units.add(uint16(ord(' ')))
    units.add(rawTail)
  units.add(0'u16)
  let capacity = if cutAfter > 0: cutAfter else: 64*1024
  result.outp = newString(capacity)
  var used, code: uint32
  if fixtureChild(newWideCString(exe), addr units[0], addr result.outp[0],
                  uint32(capacity), uint32(cutAfter), addr used, addr code) == 0:
    raise newException(IOError, "native Windows test process failed or timed out")
  result.outp.setLen(int(used))
  result.code = int(code)
