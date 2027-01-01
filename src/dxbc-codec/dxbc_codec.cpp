// Copyright 2026 Exevery
#include "dxmt_lz.hpp"

using WritePacked = bool (__cdecl *)(void *context, const void *bytes, size_t size);

extern "C" __declspec(dllexport) bool __cdecl exevery_dxbc_pack_v1(
    const void *data, size_t size, WritePacked write, void *context) noexcept
{
    try {
        std::vector<uint8_t> packed;
        dxmt::lz::compress(data, size, packed);
        return !packed.empty() && packed.size() < size &&
               write(context, packed.data(), packed.size());
    } catch (...) {
        return false;
    }
}

extern "C" __declspec(dllexport) bool __cdecl exevery_dxbc_unpack_v1(
    const uint8_t *data, size_t size, void *output, size_t output_size) noexcept
{
    return dxmt::lz::decompress(data, size, output, output_size);
}
