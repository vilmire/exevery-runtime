/* Copyright 2026 Exevery
 *
 * d3d12.dll for 32-bit programs. Direct3D 12 itself is there for 64-bit
 * programs only, but a program that links d3d12.dll does not even start
 * without the file. This one answers as Windows does on a machine whose
 * graphics card has no Direct3D 12: the file and its functions are there, no
 * device can be made, and the program chooses Direct3D 11 or tells its user.
 */
#include <windows.h>

#define UNSUPPORTED ((HRESULT)0x887a0004)           /* DXGI_ERROR_UNSUPPORTED */
#define SDK_COMPONENT_MISSING ((HRESULT)0x887a002d) /* DXGI_ERROR_SDK_COMPONENT_MISSING */

static HRESULT none(void **out, HRESULT result)
{
    if (out) *out = NULL;
    return result;
}

HRESULT WINAPI D3D12CreateDevice(IUnknown *adapter, int level, REFIID iid, void **device)
{
    return none(device, UNSUPPORTED);
}

HRESULT WINAPI D3D12GetDebugInterface(REFIID iid, void **debug)
{
    return none(debug, SDK_COMPONENT_MISSING);
}

HRESULT WINAPI D3D12GetInterface(REFCLSID clsid, REFIID iid, void **out)
{
    return none(out, UNSUPPORTED);
}

HRESULT WINAPI D3D12EnableExperimentalFeatures(UINT count, const IID *iids, void *configs, UINT *sizes)
{
    return UNSUPPORTED;
}

HRESULT WINAPI D3D12CreateRootSignatureDeserializer(const void *data, SIZE_T size, REFIID iid, void **out)
{
    return none(out, UNSUPPORTED);
}

HRESULT WINAPI D3D12CreateVersionedRootSignatureDeserializer(const void *data, SIZE_T size, REFIID iid, void **out)
{
    return none(out, UNSUPPORTED);
}

HRESULT WINAPI D3D12SerializeRootSignature(const void *desc, int version, void **blob, void **error)
{
    none(error, S_OK);
    return none(blob, UNSUPPORTED);
}

HRESULT WINAPI D3D12SerializeVersionedRootSignature(const void *desc, void **blob, void **error)
{
    none(error, S_OK);
    return none(blob, UNSUPPORTED);
}

BOOL WINAPI DllMainCRTStartup(HINSTANCE instance, DWORD reason, void *reserved)
{
    if (reason == DLL_PROCESS_ATTACH) DisableThreadLibraryCalls(instance);
    return TRUE;
}
