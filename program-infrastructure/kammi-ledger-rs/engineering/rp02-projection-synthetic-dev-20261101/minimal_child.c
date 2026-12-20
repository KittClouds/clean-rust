/* Synthetic loader probe: no CRT, data inputs, files, or network. */
__declspec(dllimport) void __stdcall ExitProcess(unsigned int code);

void mainCRTStartup(void) {
    ExitProcess(0);
}
