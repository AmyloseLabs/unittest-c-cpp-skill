/* The crashes in these programs are intended: no error window on Windows. SPDX: MIT-0 */
#ifdef _WIN32
__declspec(dllimport) unsigned int __stdcall SetErrorMode(unsigned int);
#define QUIET() ((void)SetErrorMode(0x0003u))
#else
#define QUIET() ((void)0)
#endif
