// Copyright 2026 Exevery
#pragma once

enum class Level { info, warning, error, none };

extern const wchar_t upscaler_log_name[];

void upscaler_log(Level level, const char *format, ...) __attribute__((format(printf, 2, 3)));
