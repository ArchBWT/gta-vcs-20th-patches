/*
 * SensFix for GTA Vice City Stories 20th Anniversary Edition (x64_fast_fix2).
 * Zero-CRT freestanding 64-bit .asi plugin with native in-game F9 menu & HUD toasts.
 *
 * Verified RVAs for gta_vcs.exe x64_fast_fix2 (SizeOfImage = 0x02609000):
 *   CCamera::m_fMouseAccelHorzntl  = base + 0x19a5f60 (stock default 0.0025f)
 *   CCamera::m_fMouseAccelVertical = base + 0x19a5f64 (stock default 0.0030f)
 *   TheCamera                      = base + 0x19a5f80
 *     ActiveCam (uint8_t)          = TheCamera + 0x7f
 *     Cams[i].Mode (int16_t)       = TheCamera + 0x198 + i * 0x1e8 + 0x0c
 *   CHud::SetHelpMessage           = base + 0x804150
 */

#include <stdint.h>
#include <stddef.h>

int _fltused = 1;

typedef uint32_t DWORD;
typedef int32_t  BOOL;
typedef int16_t  SHORT;
typedef void    *HANDLE;
typedef void    *HMODULE;
typedef void    *HINSTANCE;
typedef void    *HWND;
typedef void    *LPVOID;
typedef const char *LPCSTR;
typedef char       *LPSTR;

typedef void (*SetHelpMessage_t)(const uint16_t *text, uint8_t quick, uint8_t permanent, int32_t arg4);

#define DLL_PROCESS_ATTACH      1
#define GENERIC_WRITE           0x40000000u
#define FILE_SHARE_READ         0x00000001u
#define CREATE_ALWAYS           2u
#define FILE_ATTRIBUTE_NORMAL   0x80u
#define INVALID_HANDLE_VALUE    ((HANDLE)(intptr_t)-1)
#define INVALID_FILE_ATTRIBUTES 0xFFFFFFFFu

#define VK_RBUTTON  0x02
#define VK_BACK     0x08
#define VK_ESCAPE   0x1B
#define VK_LEFT     0x25
#define VK_UP       0x26
#define VK_RIGHT    0x27
#define VK_DOWN     0x28
#define VK_NUMPAD2  0x62
#define VK_NUMPAD4  0x64
#define VK_NUMPAD6  0x66
#define VK_NUMPAD8  0x68
#define VK_ADD      0x6B
#define VK_SUBTRACT 0x6D
#define VK_F9       0x78
#define VK_F10      0x79

#define TARGET_SIZE_OF_IMAGE 0x02609000u
#define RVA_SET_HELP_MSG     0x0804150u
#define RVA_SCREEN_MOUSE     0x0ca8930u
#define RVA_MOUSE_HORZ       0x19a5f60u
#define RVA_MOUSE_VERT       0x19a5f64u
#define RVA_THE_CAMERA       0x19a5f80u
#define OFF_ACTIVE_CAM       0x7fu
#define OFF_CAMS_ARRAY       0x198u
#define STRIDE_CCAM          0x1e8u
#define OFF_CCAM_MODE        0x0cu

#define BASE_HORZ_SENS 0.0025f

typedef struct {
    int32_t  m_Action;
    char     m_EntryName[8];
    uint8_t  _pad0c[4];
    void    *m_CFO;
    int32_t  m_SaveSlot;
    int32_t  m_TargetMenu;
    uint16_t m_X;
    uint16_t m_Y;
    uint8_t  m_Align;
    uint8_t  _pad25[3];
} CMenuEntry;

_Static_assert(sizeof(CMenuEntry) == 0x28, "CMenuEntry size must be 0x28");

typedef struct {
    uint8_t _pad00[0x18];
    const uint16_t *(*drawFunc)(uint8_t *disabled, uint8_t isSelected);
    void (*buttonPressFunc)(int8_t action);
} CFO_Dynamic;

_Static_assert(offsetof(CFO_Dynamic, drawFunc) == 0x18, "CFO_Dynamic.drawFunc offset");
_Static_assert(offsetof(CFO_Dynamic, buttonPressFunc) == 0x20, "CFO_Dynamic.buttonPressFunc offset");

__declspec(dllimport) HMODULE GetModuleHandleA(LPCSTR lpModuleName);
__declspec(dllimport) DWORD   GetModuleFileNameA(HMODULE hModule, LPSTR lpFilename, DWORD nSize);
__declspec(dllimport) BOOL    DisableThreadLibraryCalls(HMODULE hLibModule);
__declspec(dllimport) HANDLE  CreateThread(LPVOID, size_t, DWORD (*)(LPVOID), LPVOID, DWORD, DWORD *);
__declspec(dllimport) void    Sleep(DWORD dwMilliseconds);
__declspec(dllimport) HANDLE  CreateFileA(LPCSTR, DWORD, DWORD, LPVOID, DWORD, DWORD, HANDLE);
__declspec(dllimport) BOOL    WriteFile(HANDLE, const void *, DWORD, DWORD *, LPVOID);
__declspec(dllimport) BOOL    CloseHandle(HANDLE);
__declspec(dllimport) DWORD   GetFileAttributesA(LPCSTR);
__declspec(dllimport) DWORD   GetPrivateProfileStringA(LPCSTR, LPCSTR, LPCSTR, LPSTR, DWORD, LPCSTR);
__declspec(dllimport) BOOL    WritePrivateProfileStringA(LPCSTR, LPCSTR, LPCSTR, LPCSTR);
__declspec(dllimport) DWORD   GetTickCount(void);
__declspec(dllimport) DWORD   GetCurrentProcessId(void);

__declspec(dllimport) SHORT   GetAsyncKeyState(int vKey);
__declspec(dllimport) HWND    GetForegroundWindow(void);
__declspec(dllimport) DWORD   GetWindowThreadProcessId(HWND hWnd, DWORD *lpdwProcessId);

static HMODULE g_hInst = NULL;
static char g_ini_path[512];
static char g_log_path[512];

static float g_global        = 1.000f;
static float g_aiming        = 0.600f;
static float g_aiming_sniper = 0.400f;
static float g_y_ratio       = 1.000f;
static float g_step          = 0.050f;
static int   g_hotkeys       = 1;

static int g_menu_open = 0;
static int g_menu_sel  = 0;

static const float g_step_presets[5] = { 0.010f, 0.025f, 0.050f, 0.100f, 0.250f };

static size_t str_len(const char *s) {
    size_t n = 0;
    while (s[n]) n++;
    return n;
}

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

static float clampf(float v, float lo, float hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static float parse_float(const char *s, float fallback) {
    int neg = 0;
    int seen_digit = 0;
    double val = 0.0;
    double frac = 0.1;

    while (*s == ' ' || *s == '\t') s++;
    if (*s == '-') { neg = 1; s++; }
    else if (*s == '+') { s++; }

    while (*s >= '0' && *s <= '9') {
        seen_digit = 1;
        val = val * 10.0 + (double)(*s - '0');
        s++;
    }
    if (*s == '.' || *s == ',') {
        s++;
        while (*s >= '0' && *s <= '9') {
            seen_digit = 1;
            val += (double)(*s - '0') * frac;
            frac *= 0.1;
            s++;
        }
    }
    if (!seen_digit) return fallback;
    return (float)(neg ? -val : val);
}

static void format_float_3dp(float v, char *out, size_t cap) {
    char tmp[32];
    size_t pos = 0;
    int neg = 0;
    uint32_t scaled;
    uint32_t whole;
    uint32_t dec;
    char digits[16];
    int dn = 0;

    if (cap < 8) {
        if (cap > 0) out[0] = '\0';
        return;
    }
    if (v < 0.0f) {
        neg = 1;
        v = -v;
    }
    scaled = (uint32_t)(v * 1000.0f + 0.5f);
    whole = scaled / 1000u;
    dec = scaled % 1000u;

    if (neg) tmp[pos++] = '-';
    if (whole == 0) {
        tmp[pos++] = '0';
    } else {
        while (whole > 0 && dn < 12) {
            digits[dn++] = (char)('0' + (whole % 10u));
            whole /= 10u;
        }
        while (dn > 0) tmp[pos++] = digits[--dn];
    }
    tmp[pos++] = '.';
    tmp[pos++] = (char)('0' + (dec / 100u));
    tmp[pos++] = (char)('0' + ((dec / 10u) % 10u));
    tmp[pos++] = (char)('0' + (dec % 10u));
    tmp[pos] = '\0';
    str_copy(out, cap, tmp);
}

static void write_file_text(const char *path, const char *text) {
    HANDLE h = CreateFileA(path, GENERIC_WRITE, FILE_SHARE_READ, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
    if (h != INVALID_HANDLE_VALUE) {
        DWORD written = 0;
        WriteFile(h, text, (DWORD)str_len(text), &written, NULL);
        CloseHandle(h);
    }
}

static void write_status_log(const char *status_line) {
    char buf[512];
    char n1[24], n2[24], n3[24], n4[24];
    format_float_3dp(g_global, n1, sizeof(n1));
    format_float_3dp(g_aiming, n2, sizeof(n2));
    format_float_3dp(g_aiming_sniper, n3, sizeof(n3));
    format_float_3dp(g_y_ratio, n4, sizeof(n4));

    str_copy(buf, sizeof(buf), "SensFix for GTA VCS 20th Anniversary Edition (x64_fast_fix2)\r\n");
    str_cat(buf, sizeof(buf), "status: ");
    str_cat(buf, sizeof(buf), status_line);
    str_cat(buf, sizeof(buf), "\r\nglobal=");
    str_cat(buf, sizeof(buf), n1);
    str_cat(buf, sizeof(buf), " aiming=");
    str_cat(buf, sizeof(buf), n2);
    str_cat(buf, sizeof(buf), " aiming_sniper=");
    str_cat(buf, sizeof(buf), n3);
    str_cat(buf, sizeof(buf), " y_ratio=");
    str_cat(buf, sizeof(buf), n4);
    str_cat(buf, sizeof(buf), "\r\n");
    write_file_text(g_log_path, buf);
}

static void ensure_default_ini(void) {
    if (GetFileAttributesA(g_ini_path) != INVALID_FILE_ATTRIBUTES) return;
    write_file_text(
        g_ini_path,
        "[SensFix]\r\n"
        "; Multipliers relative to stock horizontal sensitivity (0.0025):\r\n"
        "global=1.000\r\n"
        "aiming=0.600\r\n"
        "aiming_sniper=0.400\r\n"
        "; Vertical-to-horizontal ratio (1.000 = 1:1 X/Y fix, 1.200 = stock)\r\n"
        "y_ratio=1.000\r\n"
        "; In-game menu: F9 (Up/Down select, Left/Right adjust, F9/Esc close)\r\n"
        "; Quick hotkeys: 1/2/3/4 + Up/Down, F10 = reload\r\n"
        "step=0.050\r\n"
        "hotkeys=1\r\n"
    );
}

static float read_ini_float(const char *key, const char *def_str, float def_val, float lo, float hi) {
    char buf[64];
    GetPrivateProfileStringA("SensFix", key, def_str, buf, sizeof(buf), g_ini_path);
    return clampf(parse_float(buf, def_val), lo, hi);
}

static void load_config(void) {
    char buf[32];
    ensure_default_ini();
    g_global        = read_ini_float("global",        "1.000", 1.000f, 0.05f, 10.0f);
    g_aiming        = read_ini_float("aiming",        "0.600", 0.600f, 0.05f, 10.0f);
    g_aiming_sniper = read_ini_float("aiming_sniper", "0.400", 0.400f, 0.05f, 10.0f);
    g_y_ratio       = read_ini_float("y_ratio",       "1.000", 1.000f, 0.10f, 4.0f);
    g_step          = read_ini_float("step",          "0.050", 0.050f, 0.005f, 1.0f);
    GetPrivateProfileStringA("SensFix", "hotkeys", "1", buf, sizeof(buf), g_ini_path);
    g_hotkeys = (buf[0] != '0') ? 1 : 0;
}

static void save_ini_float(const char *key, float val) {
    char buf[32];
    format_float_3dp(val, buf, sizeof(buf));
    WritePrivateProfileStringA("SensFix", key, buf, g_ini_path);
}

static void show_hud_ascii(SetHelpMessage_t fn, const char *ascii, uint8_t permanent) {
    uint16_t wbuf[256];
    size_t i = 0;
    if (!fn) return;
    while (ascii[i] && i < 240) {
        wbuf[i] = (uint16_t)(unsigned char)ascii[i];
        i++;
    }
    wbuf[i] = 0;
    fn(wbuf, 1, permanent, -1);
}

static void show_toast_value(SetHelpMessage_t fn, const char *label, float val) {
    char buf[128];
    char num[24];
    format_float_3dp(val, num, sizeof(num));
    str_copy(buf, sizeof(buf), "~y~SensFix~w~ ");
    str_cat(buf, sizeof(buf), label);
    str_cat(buf, sizeof(buf), ": ~g~");
    str_cat(buf, sizeof(buf), num);
    show_hud_ascii(fn, buf, 0);
}

static void append_menu_row(char *buf, size_t cap, int selected, const char *label, float val) {
    char num[24];
    format_float_3dp(val, num, sizeof(num));
    str_cat(buf, cap, selected ? "~n~~y~> " : "~n~~w~  ");
    str_cat(buf, cap, label);
    str_cat(buf, cap, ": ");
    str_cat(buf, cap, num);
}

static void render_menu(SetHelpMessage_t fn, int sel) {
    char buf[240];
    str_copy(buf, sizeof(buf), "~y~SensFix~w~ (F9)");
    append_menu_row(buf, sizeof(buf), sel == 0, "Global", g_global);
    append_menu_row(buf, sizeof(buf), sel == 1, "Aiming", g_aiming);
    append_menu_row(buf, sizeof(buf), sel == 2, "Sniper", g_aiming_sniper);
    append_menu_row(buf, sizeof(buf), sel == 3, "Y/X",    g_y_ratio);
    append_menu_row(buf, sizeof(buf), sel == 4, "Step",   g_step);
    str_cat(buf, sizeof(buf), "~n~~g~Up/Dn: sel  L/R: +/-");
    show_hud_ascii(fn, buf, 1);
}

static float cycle_step(float cur, int dir) {
    int best = 2;
    float best_diff = 999.0f;
    for (int i = 0; i < 5; i++) {
        float d = cur - g_step_presets[i];
        if (d < 0.0f) d = -d;
        if (d < best_diff) {
            best_diff = d;
            best = i;
        }
    }
    best += dir;
    if (best < 0) best = 0;
    if (best > 4) best = 4;
    return g_step_presets[best];
}

static void adjust_selected_param(int sel, int dir) {
    float delta = (float)dir * g_step;
    if (sel == 0) {
        g_global = clampf(g_global + delta, 0.05f, 10.0f);
        save_ini_float("global", g_global);
    } else if (sel == 1) {
        g_aiming = clampf(g_aiming + delta, 0.05f, 10.0f);
        save_ini_float("aiming", g_aiming);
    } else if (sel == 2) {
        g_aiming_sniper = clampf(g_aiming_sniper + delta, 0.05f, 10.0f);
        save_ini_float("aiming_sniper", g_aiming_sniper);
    } else if (sel == 3) {
        g_y_ratio = clampf(g_y_ratio + delta, 0.10f, 4.0f);
        save_ini_float("y_ratio", g_y_ratio);
    } else {
        g_step = cycle_step(g_step, dir);
        save_ini_float("step", g_step);
    }
}

static uint16_t g_cfo_wbuf[64];

static const uint16_t *sensfix_menu_draw(uint8_t *disabled, uint8_t isSelected) {
    char buf[64];
    char num[24];
    const char *tag;
    float val;
    size_t i = 0;

    (void)isSelected;
    if (disabled) *disabled = 0;

    if (g_menu_sel == 0)      { tag = "GLOBAL "; val = g_global; }
    else if (g_menu_sel == 1) { tag = "AIMING "; val = g_aiming; }
    else if (g_menu_sel == 2) { tag = "SNIPER "; val = g_aiming_sniper; }
    else if (g_menu_sel == 3) { tag = "Y/X ";    val = g_y_ratio; }
    else                      { tag = "STEP ";   val = g_step; }

    format_float_3dp(val, num, sizeof(num));
    str_copy(buf, sizeof(buf), "SENSFIX: ");
    str_cat(buf, sizeof(buf), tag);
    str_cat(buf, sizeof(buf), num);

    while (buf[i] && i < 63) {
        g_cfo_wbuf[i] = (uint16_t)(unsigned char)buf[i];
        i++;
    }
    g_cfo_wbuf[i] = 0;
    return g_cfo_wbuf;
}

static void sensfix_menu_press(int8_t action) {
    if (action == 2) {
        g_menu_sel = (g_menu_sel + 1) % 5;
    } else if (action == 0 || action == 1) {
        adjust_selected_param(g_menu_sel, action == 1 ? 1 : -1);
        write_status_log("OK (updated via Pause Menu)");
    }
}

static CFO_Dynamic g_cfo_sensfix = {
    { 0 },
    sensfix_menu_draw,
    sensfix_menu_press
};

static int install_pause_menu_entry(uintptr_t base) {
    CMenuEntry *entries = (CMenuEntry *)(base + RVA_SCREEN_MOUSE + 0x20u);
    volatile uint8_t *src;
    volatile uint8_t *dst;
    const char label[8] = "FEC_MOU";

    if (entries[0].m_Action != 0x34 || entries[3].m_Action != 0x22) {
        return 0;
    }

    /* Move Back (FEDS_TB) from slot 3 to slot 4 */
    src = (volatile uint8_t *)&entries[3];
    dst = (volatile uint8_t *)&entries[4];
    for (size_t i = 0; i < sizeof(CMenuEntry); i++) {
        dst[i] = src[i];
    }

    /* Zero slot 3 and write MENUACTION_CFO_DYNAMIC (-1) */
    dst = (volatile uint8_t *)&entries[3];
    for (size_t i = 0; i < sizeof(CMenuEntry); i++) {
        dst[i] = 0;
    }
    entries[3].m_Action = -1;
    for (size_t i = 0; i < 8; i++) {
        entries[3].m_EntryName[i] = label[i];
    }
    entries[3].m_CFO = &g_cfo_sensfix;
    entries[3].m_SaveSlot = 0;
    entries[3].m_TargetMenu = 31;
    entries[3].m_X = 0;
    entries[3].m_Y = 0;
    entries[3].m_Align = 1;
    return 1;
}

static int is_game_foreground(DWORD self_pid) {
    HWND fg = GetForegroundWindow();
    DWORD pid = 0;
    if (!fg) return 0;
    GetWindowThreadProcessId(fg, &pid);
    return pid == self_pid;
}

static int key_down(int vk) {
    return (GetAsyncKeyState(vk) & 0x8000) != 0;
}

static int is_sniper_mode(int16_t mode) {
    return mode == 7 || mode == 8 || mode == 39 || mode == 40 || mode == 46;
}

static int is_aiming_mode(int16_t mode) {
    if (mode == 6 || mode == 29 || mode == 32 || mode == 33 || mode == 34 ||
        mode == 37 || mode == 41 || mode == 42 || mode == 43 || mode == 45) {
        return 1;
    }
    if (mode == 4 && key_down(VK_RBUTTON)) {
        return 1;
    }
    return 0;
}

static uint32_t read_pe_size_of_image(uintptr_t base) {
    const uint8_t *p = (const uint8_t *)base;
    if (p[0] != 'M' || p[1] != 'Z') return 0;
    uint32_t pe_off = *(const uint32_t *)(p + 0x3c);
    if (pe_off > 0x1000u) return 0;
    if (p[pe_off] != 'P' || p[pe_off + 1] != 'E') return 0;
    return *(const uint32_t *)(p + pe_off + 24 + 56);
}

static DWORD SensFixThread(LPVOID param) {
    char mod_dir[512];
    DWORD len;
    int last_sep = -1;
    uintptr_t base;
    uint32_t size_of_image;
    volatile float *pHorz;
    volatile float *pVert;
    const uint8_t *pCamera;
    SetHelpMessage_t set_help;
    DWORD self_pid;
    DWORD last_hk_tick = 0;
    DWORD last_menu_refresh = 0;
    int prev_f9 = 0;
    int prev_esc = 0;

    (void)param;

    len = GetModuleFileNameA(g_hInst, mod_dir, sizeof(mod_dir) - 1);
    if (len == 0 || len >= sizeof(mod_dir) - 1) return 0;
    mod_dir[len] = '\0';
    for (DWORD i = 0; i < len; i++) {
        if (mod_dir[i] == '\\' || mod_dir[i] == '/') last_sep = (int)i;
    }
    if (last_sep >= 0) mod_dir[last_sep] = '\0';

    str_copy(g_ini_path, sizeof(g_ini_path), mod_dir);
    str_cat(g_ini_path, sizeof(g_ini_path), "\\sensfix.ini");
    str_copy(g_log_path, sizeof(g_log_path), mod_dir);
    str_cat(g_log_path, sizeof(g_log_path), "\\sensfix.log");

    base = (uintptr_t)GetModuleHandleA(NULL);
    size_of_image = read_pe_size_of_image(base);
    if (size_of_image != TARGET_SIZE_OF_IMAGE) {
        write_status_log("ERROR: unsupported gta_vcs.exe build (expected x64_fast_fix2)");
        return 0;
    }

    load_config();
    if (install_pause_menu_entry(base)) {
        write_status_log("OK (attached to x64_fast_fix2, Pause Menu + F9 ready)");
    } else {
        write_status_log("OK (attached to x64_fast_fix2, F9 ready, Pause Menu slot skipped)");
    }

    pHorz    = (volatile float *)(base + RVA_MOUSE_HORZ);
    pVert    = (volatile float *)(base + RVA_MOUSE_VERT);
    pCamera  = (const uint8_t *)(base + RVA_THE_CAMERA);
    set_help = (SetHelpMessage_t)(base + RVA_SET_HELP_MSG);
    self_pid = GetCurrentProcessId();

    for (;;) {
        uint8_t active_cam = pCamera[OFF_ACTIVE_CAM];
        int16_t mode = 4;
        float mult;
        float h, v;

        if (active_cam < 3) {
            mode = *(const int16_t *)(pCamera + OFF_CAMS_ARRAY + (size_t)active_cam * STRIDE_CCAM + OFF_CCAM_MODE);
        }

        if (is_sniper_mode(mode)) {
            mult = g_aiming_sniper;
        } else if (is_aiming_mode(mode)) {
            mult = g_aiming;
        } else {
            mult = g_global;
        }

        h = clampf(BASE_HORZ_SENS * mult, 0.00005f, 0.05f);
        v = clampf(h * g_y_ratio,         0.00005f, 0.05f);
        *pHorz = h;
        *pVert = v;

        if (g_hotkeys && is_game_foreground(self_pid)) {
            DWORD now = GetTickCount();
            int f9_now  = key_down(VK_F9);
            int esc_now = key_down(VK_ESCAPE) || key_down(VK_BACK);

            if (f9_now && !prev_f9) {
                g_menu_open = !g_menu_open;
                if (g_menu_open) {
                    render_menu(set_help, g_menu_sel);
                    last_menu_refresh = now;
                } else {
                    show_hud_ascii(set_help, "~y~SensFix~w~: saved to sensfix.ini", 0);
                }
                last_hk_tick = now;
            } else if (g_menu_open && esc_now && !prev_esc) {
                g_menu_open = 0;
                show_hud_ascii(set_help, "~y~SensFix~w~: saved to sensfix.ini", 0);
                last_hk_tick = now;
            }
            prev_f9 = f9_now;
            prev_esc = esc_now;

            if (g_menu_open) {
                if ((DWORD)(now - last_hk_tick) >= 130u) {
                    int nav_up   = key_down(VK_UP)    || key_down(VK_NUMPAD8);
                    int nav_down = key_down(VK_DOWN)  || key_down(VK_NUMPAD2);
                    int adj_dec  = key_down(VK_LEFT)  || key_down(VK_NUMPAD4) || key_down(VK_SUBTRACT);
                    int adj_inc  = key_down(VK_RIGHT) || key_down(VK_NUMPAD6) || key_down(VK_ADD);

                    if (nav_up && !nav_down) {
                        g_menu_sel = (g_menu_sel + 4) % 5;
                        render_menu(set_help, g_menu_sel);
                        last_hk_tick = now;
                        last_menu_refresh = now;
                    } else if (nav_down && !nav_up) {
                        g_menu_sel = (g_menu_sel + 1) % 5;
                        render_menu(set_help, g_menu_sel);
                        last_hk_tick = now;
                        last_menu_refresh = now;
                    } else if (adj_inc != adj_dec) {
                        int dir = adj_inc ? 1 : -1;
                        adjust_selected_param(g_menu_sel, dir);
                        write_status_log("OK (updated via F9 menu)");
                        render_menu(set_help, g_menu_sel);
                        last_hk_tick = now;
                        last_menu_refresh = now;
                    } else if (key_down(VK_F10)) {
                        load_config();
                        write_status_log("OK (reloaded sensfix.ini via F10)");
                        render_menu(set_help, g_menu_sel);
                        last_hk_tick = now + 200u;
                        last_menu_refresh = now;
                    }
                }
                if ((DWORD)(now - last_menu_refresh) >= 2000u) {
                    render_menu(set_help, g_menu_sel);
                    last_menu_refresh = now;
                }
            } else if ((DWORD)(now - last_hk_tick) >= 120u) {
                int up   = key_down(VK_UP)   || key_down(VK_ADD);
                int down = key_down(VK_DOWN) || key_down(VK_SUBTRACT);
                int dir  = (up ? 1 : 0) - (down ? 1 : 0);

                if (key_down(VK_F10)) {
                    load_config();
                    write_status_log("OK (reloaded sensfix.ini via F10)");
                    show_hud_ascii(set_help, "~y~SensFix~w~: reloaded sensfix.ini", 0);
                    last_hk_tick = now + 200u;
                } else if (dir != 0) {
                    float delta = (float)dir * g_step;
                    if (key_down('1')) {
                        g_global = clampf(g_global + delta, 0.05f, 10.0f);
                        save_ini_float("global", g_global);
                        write_status_log("OK (updated global)");
                        show_toast_value(set_help, "Global", g_global);
                        last_hk_tick = now;
                    } else if (key_down('2')) {
                        g_aiming = clampf(g_aiming + delta, 0.05f, 10.0f);
                        save_ini_float("aiming", g_aiming);
                        write_status_log("OK (updated aiming)");
                        show_toast_value(set_help, "Aiming", g_aiming);
                        last_hk_tick = now;
                    } else if (key_down('3')) {
                        g_aiming_sniper = clampf(g_aiming_sniper + delta, 0.05f, 10.0f);
                        save_ini_float("aiming_sniper", g_aiming_sniper);
                        write_status_log("OK (updated aiming_sniper)");
                        show_toast_value(set_help, "Sniper", g_aiming_sniper);
                        last_hk_tick = now;
                    } else if (key_down('4')) {
                        g_y_ratio = clampf(g_y_ratio + delta, 0.10f, 4.0f);
                        save_ini_float("y_ratio", g_y_ratio);
                        write_status_log("OK (updated y_ratio)");
                        show_toast_value(set_help, "Y/X", g_y_ratio);
                        last_hk_tick = now;
                    }
                }
            }
        }

        Sleep(10);
    }
}

BOOL DllMain(HINSTANCE hinstDLL, DWORD fdwReason, LPVOID lpvReserved) {
    (void)lpvReserved;
    if (fdwReason == DLL_PROCESS_ATTACH) {
        HANDLE hThread;
        g_hInst = (HMODULE)hinstDLL;
        DisableThreadLibraryCalls(g_hInst);
        hThread = CreateThread(NULL, 0, SensFixThread, NULL, 0, NULL);
        if (hThread) CloseHandle(hThread);
    }
    return 1;
}
