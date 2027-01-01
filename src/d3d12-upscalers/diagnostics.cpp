// Copyright 2026 Exevery
#include "diagnostics.hpp"

#include <windows.h>
#include <cstdarg>
#include <cstdio>
#include <cstdlib>
#include <cwchar>
#include <mutex>
#include <string>

namespace {

using WineOutput = int (__cdecl *)(const char *);

Level minimum_level() {
    const wchar_t *value = _wgetenv(L"DXMT_LOG_LEVEL");
    if (!value)
        return Level::info;
    if (!wcscmp(value, L"none"))
        return Level::none;
    if (!wcscmp(value, L"error"))
        return Level::error;
    if (!wcscmp(value, L"warn"))
        return Level::warning;
    return Level::info;
}

FILE *open_log_file(WineOutput wine_output) {
    const wchar_t *directory = _wgetenv(L"DXMT_LOG_PATH");
    if ((directory && !wcscmp(directory, L"none")) || ((!directory || !*directory) && wine_output))
        return nullptr;

    std::wstring path(directory ? directory : L"");
    if (!path.empty() && path.back() != L'/' && path.back() != L'\\')
        path += L'/';
    std::wstring program(32768, L'\0');
    const DWORD length = GetModuleFileNameW(nullptr, program.data(), static_cast<DWORD>(program.size()));
    if (!length || length >= program.size())
        return nullptr;
    program.resize(length);
    program.erase(0, program.find_last_of(L"/\\") + 1);
    if (program.size() >= 4 && !_wcsicmp(program.c_str() + program.size() - 4, L".exe"))
        program.resize(program.size() - 4);
    return _wfopen((path + program + L"_" + upscaler_log_name).c_str(), L"w");
}

struct Output {
    WineOutput wine = reinterpret_cast<WineOutput>(
        GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "__wine_dbg_output"));
    FILE *file = open_log_file(wine);
    std::mutex mutex;

    ~Output() {
        if (file)
            fclose(file);
    }
};

} // namespace

void upscaler_log(Level level, const char *format, ...) {
    static const Level minimum = minimum_level();
    if (level < minimum)
        return;

    static const char *const prefixes[] = {"info:  ", "warn:  ", "err:   "};
    char message[512];
    va_list args;
    va_start(args, format);
    vsnprintf(message, sizeof(message), format, args);
    va_end(args);

    char line[sizeof(message) + 8];
    snprintf(line, sizeof(line), "%s%s\n", prefixes[static_cast<unsigned>(level)], message);
    static Output output;
    const std::lock_guard lock(output.mutex);
    if (output.wine)
        output.wine(line);
    else
        fputs(line, stderr);
    if (output.file) {
        fputs(line, output.file);
        fflush(output.file);
    }
}
