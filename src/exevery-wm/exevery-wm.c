/* exevery-wm: a running app's windows and tray icons, for the host app.
 *
 * Copyright 2026 Exevery. LGPL-2.1-or-later.
 *
 * Run inside an app's Wine session (exevery-metal-runner --window-helper), it
 * answers with ordinary Win32 calls only:
 *
 *   exevery-wm list
 *       One JSON object on stdout: {"windows":[...],"tray":[...]}. A window
 *       is a top-level one a user would see in a taskbar -- shown, or hidden
 *       with a caption (a program that went to its tray icon hides its main
 *       window, and the host can show it again). A tray icon is one explorer
 *       recorded under HKCU\Software\Wine\Exevery\TrayIcons
 *       (wine-explorer-record-tray-icons), whose owner window still exists.
 *
 *   exevery-wm act window <hwnd> focus|recover|minimize|maximize|restore|show|close
 *   exevery-wm act window <hwnd> zoom-100|zoom-150|zoom-200
 *   exevery-wm act tray <owner> <id> left|right|double
 *       Acts on one window, or clicks a tray icon by sending its owner the
 *       callback messages the tray itself sends for that click.
 *
 * Exit status: 0 done, 1 usage, 2 no such window or icon. Nothing here is
 * taken from Wine; only documented Windows API is used.
 */

#define _WIN32_WINNT 0x0a00
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>

#ifndef NOTIFYICON_VERSION_4
#define NOTIFYICON_VERSION_4 4
#endif
#ifndef NIN_SELECT
#define NIN_SELECT (WM_USER + 0)
#endif

/* ---- output ---------------------------------------------------------- */

static char *out_buf;
static size_t out_len, out_cap;

static void out_raw( const char *s, size_t n )
{
    if (out_len + n + 1 > out_cap)
    {
        size_t cap = out_cap ? out_cap * 2 : 65536;
        while (cap < out_len + n + 1) cap *= 2;
        out_buf = realloc( out_buf, cap );
        if (!out_buf) ExitProcess( 3 );
        out_cap = cap;
    }
    memcpy( out_buf + out_len, s, n );
    out_len += n;
}

static void out_str( const char *s ) { out_raw( s, strlen( s ) ); }

static void out_fmt( const char *fmt, ... )
{
    char tmp[256];
    va_list ap;
    int n;
    va_start( ap, fmt );
    n = _vsnprintf( tmp, sizeof(tmp) - 1, fmt, ap );
    va_end( ap );
    if (n < 0) n = sizeof(tmp) - 1;
    out_raw( tmp, n );
}

/* A UTF-16 string as a JSON string literal (UTF-8, escaped). */
static void out_wstr( const WCHAR *w )
{
    char *utf8;
    int n, i;

    out_raw( "\"", 1 );
    n = WideCharToMultiByte( CP_UTF8, 0, w, -1, NULL, 0, NULL, NULL );
    if (n > 1 && (utf8 = malloc( n )))
    {
        WideCharToMultiByte( CP_UTF8, 0, w, -1, utf8, n, NULL, NULL );
        for (i = 0; i < n - 1; i++)
        {
            unsigned char c = utf8[i];
            if (c == '"' || c == '\\') { out_raw( "\\", 1 ); out_raw( (char *)&c, 1 ); }
            else if (c < 0x20) out_fmt( "\\u%04x", c );
            else out_raw( (char *)&c, 1 );
        }
        free( utf8 );
    }
    out_raw( "\"", 1 );
}

static void out_base64( const BYTE *data, DWORD len )
{
    static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    DWORD i;
    char q[4];

    out_raw( "\"", 1 );
    for (i = 0; i + 2 < len; i += 3)
    {
        q[0] = tbl[data[i] >> 2];
        q[1] = tbl[((data[i] & 3) << 4) | (data[i + 1] >> 4)];
        q[2] = tbl[((data[i + 1] & 15) << 2) | (data[i + 2] >> 6)];
        q[3] = tbl[data[i + 2] & 63];
        out_raw( q, 4 );
    }
    if (len - i == 1)
    {
        q[0] = tbl[data[i] >> 2]; q[1] = tbl[(data[i] & 3) << 4]; q[2] = q[3] = '=';
        out_raw( q, 4 );
    }
    else if (len - i == 2)
    {
        q[0] = tbl[data[i] >> 2];
        q[1] = tbl[((data[i] & 3) << 4) | (data[i + 1] >> 4)];
        q[2] = tbl[(data[i + 1] & 15) << 2]; q[3] = '=';
        out_raw( q, 4 );
    }
    out_raw( "\"", 1 );
}

static void flush_out( void )
{
    DWORD done;
    WriteFile( GetStdHandle( STD_OUTPUT_HANDLE ), out_buf, (DWORD)out_len, &done, NULL );
}

/* ---- processes ------------------------------------------------------- */

/* The file name of a process's executable, or an empty string. */
static void process_exe( DWORD pid, WCHAR *name, DWORD size )
{
    WCHAR path[MAX_PATH];
    DWORD len = ARRAYSIZE(path);
    HANDLE process;
    WCHAR *slash;

    name[0] = 0;
    if (!(process = OpenProcess( PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid ))) return;
    if (QueryFullProcessImageNameW( process, 0, path, &len ))
    {
        slash = wcsrchr( path, '\\' );
        lstrcpynW( name, slash ? slash + 1 : path, size );
    }
    CloseHandle( process );
}

/* Wine's own session processes, and this helper: none of their windows is
 * an app's. */
static BOOL is_session_process( const WCHAR *exe )
{
    static const WCHAR *const names[] =
    {
        L"explorer.exe", L"services.exe", L"winedevice.exe", L"plugplay.exe", L"svchost.exe",
        L"rpcss.exe", L"conhost.exe", L"start.exe", L"winebrowser.exe", L"wineboot.exe",
        L"winemenubuilder.exe", L"lsass.exe", L"exevery-wm.exe", L"tabtip.exe",
    };
    unsigned int i;
    for (i = 0; i < ARRAYSIZE(names); i++) if (!lstrcmpiW( exe, names[i] )) return TRUE;
    return FALSE;
}

/* ---- list ------------------------------------------------------------ */

static BOOL first_item;

static BOOL CALLBACK list_window( HWND hwnd, LPARAM lparam )
{
    LONG style = GetWindowLongW( hwnd, GWL_STYLE ), exstyle = GetWindowLongW( hwnd, GWL_EXSTYLE );
    BOOL visible = IsWindowVisible( hwnd ), app_window = (exstyle & WS_EX_APPWINDOW) != 0;
    HWND owner = GetWindow( hwnd, GW_OWNER );
    WCHAR title[512], cls[128], exe[MAX_PATH];
    BOOL owned_dialog;
    unsigned int zoom;
    DWORD pid = 0;
    RECT rc;

    GetWindowThreadProcessId( hwnd, &pid );
    if (pid == GetCurrentProcessId()) return TRUE;
    if (!GetWindowTextW( hwnd, title, ARRAYSIZE(title) )) title[0] = 0;
    if (!GetClassNameW( hwnd, cls, ARRAYSIZE(cls) )) cls[0] = 0;
    /* A visible owned dialog can block its parent even when the parent is
     * the only window macOS puts in the taskbar. Keep those dialogs alongside
     * the app windows, while excluding hidden owners and floating palettes. */
    owned_dialog = visible && owner && (!lstrcmpW( cls, L"#32770" ) ||
                   (title[0] && !(exstyle & WS_EX_TOOLWINDOW) && (style & WS_CAPTION) == WS_CAPTION));
    if (!app_window && !owned_dialog && (owner || (exstyle & WS_EX_TOOLWINDOW))) return TRUE;
    GetWindowRect( hwnd, &rc );
    if (rc.right <= rc.left || rc.bottom <= rc.top) return TRUE;
    /* A hidden window is listed only when it looks like a main window: a
     * title and a caption, or one marked for the taskbar. */
    if (!visible && (!title[0] || (!app_window && (style & WS_CAPTION) != WS_CAPTION))) return TRUE;
    if (!visible && !title[0]) return TRUE;
    process_exe( pid, exe, ARRAYSIZE(exe) );
    if (is_session_process( exe )) return TRUE;

    if (!first_item) out_str( "," );
    first_item = FALSE;
    out_fmt( "{\"hwnd\":\"%llx\",\"pid\":%lu,\"exe\":", (unsigned long long)(ULONG_PTR)hwnd, pid );
    out_wstr( exe );
    out_str( ",\"title\":" );
    out_wstr( title );
    out_str( ",\"class\":" );
    out_wstr( cls );
    out_fmt( ",\"visible\":%s,\"minimized\":%s,\"maximized\":%s,\"foreground\":%s,\"width\":%ld,\"height\":%ld",
             visible ? "true" : "false", IsIconic( hwnd ) ? "true" : "false",
             IsZoomed( hwnd ) ? "true" : "false", GetForegroundWindow() == hwnd ? "true" : "false",
             rc.right - rc.left, rc.bottom - rc.top );
    zoom = HandleToULong( GetPropW( hwnd, L"Exevery.WindowZoom" ));
    if (zoom == 100 || zoom == 150 || zoom == 200) out_fmt( ",\"zoom\":%u", zoom );
    out_str( "}" );
    return TRUE;
}

static DWORD reg_dword( HKEY key, const WCHAR *name, DWORD def )
{
    DWORD value, size = sizeof(value), type;
    if (RegQueryValueExW( key, name, NULL, &type, (BYTE *)&value, &size ) || type != REG_DWORD) return def;
    return value;
}

static void list_tray( void )
{
    HKEY root, key;
    WCHAR name[64], tip[256], exe[MAX_PATH];
    DWORD i, size, type, pid;
    BYTE image[64 * 64 * 4];
    HWND owner;

    if (RegOpenKeyExW( HKEY_CURRENT_USER, L"Software\\Wine\\Exevery\\TrayIcons", 0, KEY_READ, &root )) return;
    for (i = 0;; i++)
    {
        size = ARRAYSIZE(name);
        if (RegEnumKeyExW( root, i, name, &size, NULL, NULL, NULL, NULL )) break;
        if (RegOpenKeyExW( root, name, 0, KEY_READ, &key )) continue;
        owner = (HWND)(ULONG_PTR)reg_dword( key, L"Owner", 0 );
        pid = 0;
        if (owner && IsWindow( owner ) && GetWindowThreadProcessId( owner, &pid ))
        {
            process_exe( pid, exe, ARRAYSIZE(exe) );
            size = sizeof(tip);
            if (RegQueryValueExW( key, L"Tip", NULL, &type, (BYTE *)tip, &size ) || type != REG_SZ) tip[0] = 0;
            tip[ARRAYSIZE(tip) - 1] = 0;
            if (!first_item) out_str( "," );
            first_item = FALSE;
            out_fmt( "{\"owner\":\"%llx\",\"id\":%lu,\"pid\":%lu,\"exe\":",
                     (unsigned long long)(ULONG_PTR)owner, reg_dword( key, L"Id", 0 ), pid );
            out_wstr( exe );
            out_str( ",\"tip\":" );
            out_wstr( tip );
            out_fmt( ",\"hidden\":%s", reg_dword( key, L"Hidden", 0 ) ? "true" : "false" );
            size = sizeof(image);
            if (!RegQueryValueExW( key, L"Image", NULL, &type, image, &size ) && type == REG_BINARY)
            {
                DWORD side = reg_dword( key, L"ImageSize", 0 );
                if (side && side * side * 4 == size)
                {
                    out_fmt( ",\"image_size\":%lu,\"image_bgra\":", side );
                    out_base64( image, size );
                }
            }
            out_str( "}" );
        }
        RegCloseKey( key );
    }
    RegCloseKey( root );
}

static int cmd_list( void )
{
    out_str( "{\"windows\":[" );
    first_item = TRUE;
    EnumWindows( list_window, 0 );
    out_str( "],\"can_recover\":true,\"tray\":[" );
    first_item = TRUE;
    list_tray();
    out_str( "]}\n" );
    flush_out();
    return 0;
}

/* ---- act ------------------------------------------------------------- */

static HWND parse_hwnd( const WCHAR *s )
{
    return (HWND)(ULONG_PTR)_wcstoui64( s, NULL, 16 );
}

static void bring_to_front( HWND hwnd )
{
    if (IsIconic( hwnd )) ShowWindowAsync( hwnd, SW_RESTORE );
    else if (!IsWindowVisible( hwnd )) ShowWindowAsync( hwnd, SW_SHOW );
    SetForegroundWindow( hwnd );
    BringWindowToTop( hwnd );
}

static BOOL recover_window( HWND hwnd )
{
    WINDOWPLACEMENT placement = { .length = sizeof(placement) };
    MONITORINFO monitor = { .cbSize = sizeof(monitor) };
    RECT *normal = &placement.rcNormalPosition;
    LONG width, height, left, top;

    if (GetAncestor( hwnd, GA_ROOT ) != hwnd) return FALSE;
    SetThreadDpiAwarenessContext( DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2 );
    if (!GetWindowPlacement( hwnd, &placement ) ||
        !GetMonitorInfoW( MonitorFromWindow( hwnd, MONITOR_DEFAULTTONEAREST ), &monitor )) return FALSE;
    width = normal->right - normal->left;
    height = normal->bottom - normal->top;
    if (width <= 0 || height <= 0) return FALSE;
    left = monitor.rcWork.left + max( 0, (monitor.rcWork.right - monitor.rcWork.left - width) / 2 );
    top = monitor.rcWork.top + max( 0, (monitor.rcWork.bottom - monitor.rcWork.top - height) / 2 );
    if (IsIconic( hwnd ) || IsZoomed( hwnd )) ShowWindowAsync( hwnd, SW_RESTORE );
    if (!SetWindowPos( hwnd, HWND_TOP, left, top, 0, 0,
                       SWP_NOSIZE | SWP_SHOWWINDOW | SWP_ASYNCWINDOWPOS )) return FALSE;
    SetForegroundWindow( hwnd );
    return TRUE;
}

static int set_window_zoom( HWND hwnd, unsigned int zoom )
{
    static const WCHAR request[] = L"Exevery.WindowZoomRequest";
    static const WCHAR applied[] = L"Exevery.WindowZoom";
    HANDLE current = GetPropW( hwnd, applied ), target = ULongToHandle(zoom);
    HANDLE pending = GetPropW( hwnd, request );
    unsigned int i;

    if (!current || !IsWindowVisible( hwnd ) || IsIconic( hwnd ) || IsZoomed( hwnd )) return 1;
    if (current == target && (!pending || pending == target)) return 0;
    if (!SetPropW( hwnd, request, target )) return 1;
    /* A frame update lets the window's own macOS driver apply the scale on its
     * UI thread. Windows keeps the original client size and HWND. */
    if (SetWindowPos( hwnd, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE |
                      SWP_NOACTIVATE | SWP_NOZORDER | SWP_FRAMECHANGED | SWP_ASYNCWINDOWPOS ))
    {
        for (i = 0; i < 40 && IsWindow( hwnd ); i++)
        {
            if (GetPropW( hwnd, applied ) == target) return 0;
            Sleep( 25 );
        }
    }
    if (GetPropW( hwnd, request ) == target) SetPropW( hwnd, request, current );
    return 1;
}

static int act_window( HWND hwnd, const WCHAR *action )
{
    if (!IsWindow( hwnd )) return 2;
    if (!lstrcmpW( action, L"zoom-100" )) return set_window_zoom( hwnd, 100 );
    if (!lstrcmpW( action, L"zoom-150" )) return set_window_zoom( hwnd, 150 );
    if (!lstrcmpW( action, L"zoom-200" )) return set_window_zoom( hwnd, 200 );
    if (!lstrcmpW( action, L"focus" )) bring_to_front( hwnd );
    else if (!lstrcmpW( action, L"recover" )) return recover_window( hwnd ) ? 0 : 1;
    else if (!lstrcmpW( action, L"minimize" )) ShowWindowAsync( hwnd, SW_MINIMIZE );
    else if (!lstrcmpW( action, L"maximize" )) { ShowWindowAsync( hwnd, SW_MAXIMIZE ); SetForegroundWindow( hwnd ); }
    else if (!lstrcmpW( action, L"restore" )) { ShowWindowAsync( hwnd, SW_RESTORE ); SetForegroundWindow( hwnd ); }
    else if (!lstrcmpW( action, L"show" ))
    {
        ShowWindowAsync( hwnd, SW_SHOW );
        if (IsIconic( hwnd )) ShowWindowAsync( hwnd, SW_RESTORE );
        SetForegroundWindow( hwnd );
    }
    else if (!lstrcmpW( action, L"close" )) PostMessageW( hwnd, WM_CLOSE, 0, 0 );
    else return 1;
    return 0;
}

/* What explorer's notify_owner sends for a click on an icon of this version. */
static void notify_owner( HWND owner, UINT id, UINT callback, UINT version, UINT msg )
{
    POINT pt;
    WPARAM wp = id;
    LPARAM lp = msg;

    GetCursorPos( &pt );
    if (version >= NOTIFYICON_VERSION_4)
    {
        wp = MAKEWPARAM( pt.x, pt.y );
        lp = MAKELPARAM( msg, id );
    }
    SendNotifyMessageW( owner, callback, wp, lp );
}

static int act_tray( HWND owner, UINT id, const WCHAR *click )
{
    WCHAR name[64];
    HKEY key;
    UINT callback, version;

    if (!IsWindow( owner )) return 2;
    wsprintfW( name, L"Software\\Wine\\Exevery\\TrayIcons\\%08lx-%u", (ULONG)(ULONG_PTR)owner, id );
    if (RegOpenKeyExW( HKEY_CURRENT_USER, name, 0, KEY_READ, &key )) return 2;
    callback = reg_dword( key, L"CallbackMessage", 0 );
    version = reg_dword( key, L"Version", 0 );
    RegCloseKey( key );
    if (!callback) return 2;

    /* A program shows its tray menu or window from its own process; let it
     * take the foreground as it would after a click on its icon. */
    AllowSetForegroundWindow( ASFW_ANY );
    if (!lstrcmpW( click, L"left" ))
    {
        notify_owner( owner, id, callback, version, WM_LBUTTONDOWN );
        notify_owner( owner, id, callback, version, WM_LBUTTONUP );
        if (version >= NOTIFYICON_VERSION_4) notify_owner( owner, id, callback, version, NIN_SELECT );
    }
    else if (!lstrcmpW( click, L"double" ))
    {
        notify_owner( owner, id, callback, version, WM_LBUTTONDOWN );
        notify_owner( owner, id, callback, version, WM_LBUTTONUP );
        notify_owner( owner, id, callback, version, WM_LBUTTONDBLCLK );
        notify_owner( owner, id, callback, version, WM_LBUTTONUP );
    }
    else if (!lstrcmpW( click, L"right" ))
    {
        notify_owner( owner, id, callback, version, WM_RBUTTONDOWN );
        notify_owner( owner, id, callback, version, WM_RBUTTONUP );
        if (version >= NOTIFYICON_VERSION_4) notify_owner( owner, id, callback, version, WM_CONTEXTMENU );
    }
    else return 1;
    return 0;
}

int wmain( int argc, WCHAR **argv )
{
    if (argc >= 2 && !lstrcmpW( argv[1], L"list" )) return cmd_list();
    if (argc == 5 && !lstrcmpW( argv[1], L"act" ) && !lstrcmpW( argv[2], L"window" ))
        return act_window( parse_hwnd( argv[3] ), argv[4] );
    if (argc == 6 && !lstrcmpW( argv[1], L"act" ) && !lstrcmpW( argv[2], L"tray" ))
        return act_tray( parse_hwnd( argv[3] ), (UINT)wcstoul( argv[4], NULL, 10 ), argv[5] );
    fprintf( stderr, "usage: exevery-wm list | act window <hwnd> <action> | act tray <owner> <id> <click>\n" );
    return 1;
}
