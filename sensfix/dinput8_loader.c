/*
 * Minimal 64-bit dinput8.dll proxy & *.asi loader for GTA VCS 20th Anniversary Edition.
 * Zero-CRT freestanding build for Windows & Wine/Proton (WINEDLLOVERRIDES="dinput8=n,b").
 */

#include <stdint.h>
#include <stddef.h>

typedef uint32_t DWORD;
typedef int32_t  BOOL;
typedef int32_t  HRESULT;
typedef void    *HANDLE;
typedef void    *HMODULE;
typedef void    *HINSTANCE;
typedef void    *LPVOID;
typedef const char *LPCSTR;
typedef char       *LPSTR;

#define DLL_PROCESS_ATTACH 1
#define INVALID_HANDLE_VALUE ((HANDLE)(intptr_t)-1)
#define E_FAIL ((HRESULT)0x80004005L)

typedef struct {
    DWORD dwFileAttributes;
    DWORD ftCreationTime[2];
    DWORD ftLastAccessTime[2];
    DWORD ftLastWriteTime[2];
    DWORD nFileSizeHigh;
    DWORD nFileSizeLow;
    DWORD dwReserved0;
    DWORD dwReserved1;
    char  cFileName[260];
    char  cAlternateFileName[14];
    char  _pad[2];
} WIN32_FIND_DATAA;

__declspec(dllimport) BOOL    DisableThreadLibraryCalls(HMODULE hLibModule);
__declspec(dllimport) DWORD   GetSystemDirectoryA(LPSTR lpBuffer, DWORD uSize);
__declspec(dllimport) DWORD   GetModuleFileNameA(HMODULE hModule, LPSTR lpFilename, DWORD nSize);
__declspec(dllimport) HMODULE LoadLibraryA(LPCSTR lpLibFileName);
__declspec(dllimport) void   *GetProcAddress(HMODULE hModule, LPCSTR lpProcName);
__declspec(dllimport) HANDLE  FindFirstFileA(LPCSTR lpFileName, WIN32_FIND_DATAA *lpFindFileData);
__declspec(dllimport) BOOL    FindNextFileA(HANDLE hFindFile, WIN32_FIND_DATAA *lpFindFileData);
__declspec(dllimport) BOOL    FindClose(HANDLE hFindFile);

typedef HRESULT (*DirectInput8Create_t)(HINSTANCE, DWORD, const void *, LPVOID *, void *);

static HMODULE g_self = NULL;
static HMODULE g_real_dinput8 = NULL;
static DirectInput8Create_t g_real_create = NULL;
static int g_asi_loaded = 0;

static void str_copy(char *dst, size_t cap, const char *src) {
    size_t i = 0;
    if (cap == 0) return;
    while (src[i] && i + 1 < cap) {
        dst[i] = src[i];
        i++;
    }
    dst[i] = '\0';
}

static void str_cat(char *dst, size_t cap, const char *src) {
    size_t i = 0, j = 0;
    while (i < cap && dst[i]) i++;
    while (src[j] && i + 1 < cap) {
        dst[i++] = src[j++];
    }
    if (i < cap) dst[i] = '\0';
}

static void load_asi_from_dir(const char *dir) {
    char pattern[512];
    char fullpath[512];
    WIN32_FIND_DATAA fd;
    HANDLE h;

    str_copy(pattern, sizeof(pattern), dir);
    str_cat(pattern, sizeof(pattern), "\\*.asi");

    h = FindFirstFileA(pattern, &fd);
    if (h == INVALID_HANDLE_VALUE) return;

    do {
        if (fd.dwFileAttributes & 0x10) continue; /* FILE_ATTRIBUTE_DIRECTORY */
        str_copy(fullpath, sizeof(fullpath), dir);
        str_cat(fullpath, sizeof(fullpath), "\\");
        str_cat(fullpath, sizeof(fullpath), fd.cFileName);
        LoadLibraryA(fullpath);
    } while (FindNextFileA(h, &fd));

    FindClose(h);
}

static void init_loader_once(void) {
    char mod_dir[512];
    char scripts_dir[512];
    DWORD len;
    int last_sep = -1;

    if (g_asi_loaded) return;
    g_asi_loaded = 1;

    len = GetModuleFileNameA(g_self, mod_dir, sizeof(mod_dir) - 1);
    if (len == 0 || len >= sizeof(mod_dir) - 1) return;
    mod_dir[len] = '\0';

    for (DWORD i = 0; i < len; i++) {
        if (mod_dir[i] == '\\' || mod_dir[i] == '/') last_sep = (int)i;
    }
    if (last_sep < 0) return;
    mod_dir[last_sep] = '\0';

    load_asi_from_dir(mod_dir);

    str_copy(scripts_dir, sizeof(scripts_dir), mod_dir);
    str_cat(scripts_dir, sizeof(scripts_dir), "\\scripts");
    load_asi_from_dir(scripts_dir);
}

static void ensure_real_dinput8(void) {
    char sysdir[512];
    DWORD len;

    if (g_real_create) return;
    len = GetSystemDirectoryA(sysdir, sizeof(sysdir) - 32);
    if (len == 0 || len >= sizeof(sysdir) - 32) return;
    sysdir[len] = '\0';
    str_cat(sysdir, sizeof(sysdir), "\\dinput8.dll");

    g_real_dinput8 = LoadLibraryA(sysdir);
    if (g_real_dinput8) {
        g_real_create = (DirectInput8Create_t)GetProcAddress(g_real_dinput8, "DirectInput8Create");
    }
}

HRESULT DirectInput8Create(HINSTANCE hinst, DWORD dwVersion, const void *riidltf, LPVOID *ppvOut, void *punkOuter) {
    ensure_real_dinput8();
    init_loader_once();
    if (!g_real_create) return E_FAIL;
    return g_real_create(hinst, dwVersion, riidltf, ppvOut, punkOuter);
}

BOOL DllMain(HINSTANCE hinstDLL, DWORD fdwReason, LPVOID lpvReserved) {
    (void)lpvReserved;
    if (fdwReason == DLL_PROCESS_ATTACH) {
        g_self = (HMODULE)hinstDLL;
        DisableThreadLibraryCalls(g_self);
    }
    return 1;
}
