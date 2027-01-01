// Copyright 2026 Exevery
/*
 * Intel XeSS (libxess.dll, D3D12 API) answered with MetalFX Temporal on DXMT's
 * Direct3D 12 (upscaler.hpp). Intel's MIT headers (xess.h,
 * xess_d3d12.h) declare the API. Every export of Intel's libxess.dll exists,
 * so a game that imports one at load time still starts; Vulkan XeSS and the
 * Intel driver extensions answer XESS_RESULT_ERROR_UNSUPPORTED.
 */
#include "diagnostics.hpp"
#include "upscaler.hpp"
#include <algorithm>
#include <cmath>
#include <mutex>

#define XESS_SHARED_LIB
#define XESS_EXPORT_API
#include "xess/xess_d3d12.h"

const wchar_t upscaler_log_name[] = L"xess12.log";

namespace {

struct Context {
  Upscaler upscaler;
  bool initialized = false;
  xess_d3d12_init_params_t init = {};
  float jitter_scale_x = 1, jitter_scale_y = 1, velocity_scale_x = 1, velocity_scale_y = 1;
  float exposure_multiplier = 1, max_responsive_mask = 1;
  bool legacy = false, warned = false;
  xess_app_log_callback_t log_callback = nullptr;
  xess_logging_level_t log_level = XESS_LOGGING_LEVEL_WARNING;
  std::mutex mutex;
};

Context *
ctx_of(xess_context_handle_t h) {
  return reinterpret_cast<Context *>(h);
}

bool
ratio_of(xess_quality_settings_t q, bool legacy, float *r) {
  switch (q) {
  case XESS_QUALITY_SETTING_ULTRA_PERFORMANCE: *r = 3.0f; return true;
  case XESS_QUALITY_SETTING_PERFORMANCE: *r = legacy ? 2.0f : 2.3f; return true;
  case XESS_QUALITY_SETTING_BALANCED: *r = legacy ? 1.7f : 2.0f; return true;
  case XESS_QUALITY_SETTING_QUALITY: *r = legacy ? 1.5f : 1.7f; return true;
  case XESS_QUALITY_SETTING_ULTRA_QUALITY: *r = legacy ? 1.3f : 1.5f; return true;
  case XESS_QUALITY_SETTING_ULTRA_QUALITY_PLUS: *r = 1.3f; return true;
  case XESS_QUALITY_SETTING_AA: *r = 1.0f; return true;
  }
  return false;
}

uint32_t
scaled(uint32_t v, float r) {
  return std::max(1u, (uint32_t)std::lround(v / r));
}

} // namespace

#define CTX(h)                                                                                                         \
  auto c = ctx_of(h);                                                                                                  \
  if (!c)                                                                                                              \
  return XESS_RESULT_ERROR_INVALID_CONTEXT

extern "C" {

XESS_API xess_result_t
xessGetVersion(xess_version_t *v) {
  if (!v)
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  *v = {2, 0, 0, 0};
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessD3D12CreateContext(ID3D12Device *device, xess_context_handle_t *ph) {
  if (!device || !ph)
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  *ph = nullptr;
  auto c = new Context();
  if (!c->upscaler.init(device)) {
    delete c;
    return XESS_RESULT_ERROR_UNSUPPORTED_DEVICE;
  }
  *ph = reinterpret_cast<xess_context_handle_t>(c);
  upscaler_log(Level::info, "xessD3D12CreateContext: XeSS D3D12 answered with MetalFX Temporal");
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessD3D12BuildPipelines(xess_context_handle_t h, ID3D12PipelineLibrary *, bool, uint32_t) {
  CTX(h);
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessD3D12Init(xess_context_handle_t h, const xess_d3d12_init_params_t *p) {
  CTX(h);
  float r;
  if (!p || !p->outputResolution.x || !p->outputResolution.y || !ratio_of(p->qualitySetting, false, &r))
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  std::lock_guard lock(c->mutex);
  c->init = *p;
  c->initialized = true;
  upscaler_log(Level::info, "xessD3D12Init: output %ux%u quality %d flags %u",
               p->outputResolution.x, p->outputResolution.y, (int)p->qualitySetting, p->initFlags);
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessD3D12GetInitParams(xess_context_handle_t h, xess_d3d12_init_params_t *p) {
  CTX(h);
  if (!p)
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  std::lock_guard lock(c->mutex);
  if (!c->initialized)
    return XESS_RESULT_ERROR_UNINITIALIZED;
  *p = c->init;
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessD3D12Execute(xess_context_handle_t h, ID3D12GraphicsCommandList *list, const xess_d3d12_execute_params_t *p) {
  CTX(h);
  if (!list || !p || !p->pColorTexture || !p->pVelocityTexture || !p->pOutputTexture)
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  std::lock_guard lock(c->mutex);
  if (!c->initialized)
    return XESS_RESULT_ERROR_UNINITIALIZED;
  const uint32_t flags = c->init.initFlags;
  /* depth is only optional with motion vectors of the output's size */
  if (!p->pDepthTexture && !(flags & XESS_INIT_FLAG_HIGH_RES_MV))
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  uint32_t w = p->inputWidth, hgt = p->inputHeight;
  float mvx = c->velocity_scale_x, mvy = c->velocity_scale_y;
  if (flags & XESS_INIT_FLAG_USE_NDC_VELOCITY) {
    D3D12_RESOURCE_DESC d = p->pColorTexture->GetDesc();
    xess_2d_t size = {w ? w : (uint32_t)d.Width, hgt ? hgt : d.Height};
    if (flags & XESS_INIT_FLAG_HIGH_RES_MV)
      size = c->init.outputResolution;
    mvx *= 0.5f * (float)size.x;
    mvy *= -0.5f * (float)size.y;
  }
  float exposure = (p->exposureScale > 0.0f ? p->exposureScale : 1.0f) * c->exposure_multiplier;
  Frame f = {};
  f.color = p->pColorTexture;
  f.depth = p->pDepthTexture;
  f.motion = p->pVelocityTexture;
  f.output = p->pOutputTexture;
  f.exposure = (flags & XESS_INIT_FLAG_EXPOSURE_SCALE_TEXTURE) ? p->pExposureScaleTexture : nullptr;
  f.reactive = (flags & XESS_INIT_FLAG_RESPONSIVE_PIXEL_MASK) ? p->pResponsivePixelMaskTexture : nullptr;
  f.output_width = c->init.outputResolution.x;
  f.output_height = c->init.outputResolution.y;
  auto base = [](uint32_t(&to)[2], const xess_coord_t &from) {
    to[0] = from.x;
    to[1] = from.y;
  };
  base(f.color_base, p->inputColorBase);
  base(f.depth_base, p->inputDepthBase);
  base(f.motion_base, p->inputMotionVectorBase);
  base(f.reactive_base, p->inputResponsiveMaskBase);
  base(f.output_base, p->outputColorBase);
  f.display_motion = (flags & XESS_INIT_FLAG_HIGH_RES_MV) != 0;
  f.jittered_motion = (flags & XESS_INIT_FLAG_JITTERED_MV) != 0;
  f.content_width = w;
  f.content_height = hgt;
  f.jitter_x = p->jitterOffsetX * c->jitter_scale_x;
  f.jitter_y = p->jitterOffsetY * c->jitter_scale_y;
  f.motion_scale_x = mvx;
  f.motion_scale_y = mvy;
  f.pre_exposure = exposure > 0.0f ? 1.0f / exposure : 1.0f;
  f.flags = ((flags & XESS_INIT_FLAG_INVERTED_DEPTH) ? FLAG_DEPTH_REVERSED : 0) |
            ((flags & XESS_INIT_FLAG_ENABLE_AUTOEXPOSURE) ? FLAG_AUTO_EXPOSURE : 0) |
            (p->resetHistory ? FLAG_RESET : 0);
  return c->upscaler.encode(list, f) ? XESS_RESULT_SUCCESS : XESS_RESULT_ERROR_DEVICE;
}

XESS_API xess_result_t
xessGetOptimalInputResolution(
    xess_context_handle_t h, const xess_2d_t *out, xess_quality_settings_t q, xess_2d_t *opt, xess_2d_t *mn,
    xess_2d_t *mx
) {
  CTX(h);
  float r;
  if (!out || !opt || !ratio_of(q, c->legacy, &r))
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  *opt = {scaled(out->x, r), scaled(out->y, r)};
  /* Intel's range for a mode ends at the mode's own size. Offered a third of
     the output, a game went far below the quality the player had picked. */
  if (mn)
    *mn = *opt;
  if (mx)
    *mx = *out;
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessGetInputResolution(xess_context_handle_t h, const xess_2d_t *out, xess_quality_settings_t q, xess_2d_t *in) {
  return xessGetOptimalInputResolution(h, out, q, in, nullptr, nullptr);
}

XESS_API xess_result_t
xessGetProperties(xess_context_handle_t h, const xess_2d_t *, xess_properties_t *p) {
  CTX(h);
  if (!p)
    return XESS_RESULT_ERROR_INVALID_ARGUMENT;
  *p = {};
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessGetIntelXeFXVersion(xess_context_handle_t, xess_version_t *) {
  return XESS_RESULT_ERROR_UNSUPPORTED;
}

XESS_API xess_result_t
xessDestroyContext(xess_context_handle_t h) {
  CTX(h);
  delete c;
  return XESS_RESULT_SUCCESS;
}

#define SETGET2(set, get, a, b)                                                                                        \
  XESS_API xess_result_t set(xess_context_handle_t h, float x, float y) {                                              \
    CTX(h);                                                                                                            \
    std::lock_guard lock(c->mutex);                                                                                    \
    c->a = x;                                                                                                          \
    c->b = y;                                                                                                          \
    return XESS_RESULT_SUCCESS;                                                                                        \
  }                                                                                                                    \
  XESS_API xess_result_t get(xess_context_handle_t h, float *x, float *y) {                                            \
    CTX(h);                                                                                                            \
    if (!x || !y)                                                                                                      \
      return XESS_RESULT_ERROR_INVALID_ARGUMENT;                                                                       \
    std::lock_guard lock(c->mutex);                                                                                    \
    *x = c->a;                                                                                                         \
    *y = c->b;                                                                                                         \
    return XESS_RESULT_SUCCESS;                                                                                        \
  }
SETGET2(xessSetJitterScale, xessGetJitterScale, jitter_scale_x, jitter_scale_y)
SETGET2(xessSetVelocityScale, xessGetVelocityScale, velocity_scale_x, velocity_scale_y)

#define SETGET1(set, get, a)                                                                                           \
  XESS_API xess_result_t set(xess_context_handle_t h, float v) {                                                       \
    CTX(h);                                                                                                            \
    std::lock_guard lock(c->mutex);                                                                                    \
    c->a = v;                                                                                                          \
    return XESS_RESULT_SUCCESS;                                                                                        \
  }                                                                                                                    \
  XESS_API xess_result_t get(xess_context_handle_t h, float *v) {                                                      \
    CTX(h);                                                                                                            \
    if (!v)                                                                                                            \
      return XESS_RESULT_ERROR_INVALID_ARGUMENT;                                                                       \
    std::lock_guard lock(c->mutex);                                                                                    \
    *v = c->a;                                                                                                         \
    return XESS_RESULT_SUCCESS;                                                                                        \
  }
SETGET1(xessSetExposureMultiplier, xessGetExposureMultiplier, exposure_multiplier)
SETGET1(xessSetMaxResponsiveMaskValue, xessGetMaxResponsiveMaskValue, max_responsive_mask)

XESS_API xess_result_t
xessSetLoggingCallback(xess_context_handle_t h, xess_logging_level_t level, xess_app_log_callback_t cb) {
  CTX(h);
  std::lock_guard lock(c->mutex);
  c->log_level = level;
  c->log_callback = cb;
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessIsOptimalDriver(xess_context_handle_t h) {
  CTX(h);
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessForceLegacyScaleFactors(xess_context_handle_t h, bool force) {
  CTX(h);
  std::lock_guard lock(c->mutex);
  c->legacy = force;
  return XESS_RESULT_SUCCESS;
}

XESS_API xess_result_t
xessGetPipelineBuildStatus(xess_context_handle_t h) {
  CTX(h);
  return XESS_RESULT_SUCCESS;
}

} // extern "C"

/* The rest of Intel's libxess.dll exports: Vulkan XeSS, its D3D11 path (in
 * libxess_dx11.dll on this engine), profiling, dumps and Intel driver
 * extensions. None is reachable on a Mac. */
#define UNSUPPORTED(name)                                                                                              \
  extern "C" __declspec(dllexport) int name() { return XESS_RESULT_ERROR_UNSUPPORTED; }
UNSUPPORTED(xessAILGetDecision)
UNSUPPORTED(xessAILGetVersion)
UNSUPPORTED(xessD3D12GetProfilingData)
UNSUPPORTED(xessD3D12GetResourcesToDump)
UNSUPPORTED(xessGetContextParameterP)
UNSUPPORTED(xessGetProfilingData)
UNSUPPORTED(xessSelectNetworkModel)
UNSUPPORTED(xessSetContextParameterF)
UNSUPPORTED(xessStartDump)
UNSUPPORTED(xessTrinityCreateContext)
UNSUPPORTED(xessTrinityGetRequiredDeviceExtensions)
UNSUPPORTED(xessTrinityGetRequiredDeviceFeatures)
UNSUPPORTED(xessTrinityGetRequiredInstanceExtensions)
UNSUPPORTED(xessVKAILGetDecision)
UNSUPPORTED(xessVKBuildPipelines)
UNSUPPORTED(xessVKCreateContext)
UNSUPPORTED(xessVKExecute)
UNSUPPORTED(xessVKGetInitParams)
UNSUPPORTED(xessVKGetRequiredDeviceExtensions)
UNSUPPORTED(xessVKGetRequiredDeviceFeatures)
UNSUPPORTED(xessVKGetRequiredInstanceExtensions)
UNSUPPORTED(xessVKGetResourcesToDump)
UNSUPPORTED(xessVKInit)
UNSUPPORTED(INTC_D3D11_XessCreateContext)
UNSUPPORTED(INTC_D3D11_XessDestroyContext)
UNSUPPORTED(INTC_D3D11_XessExecute)
UNSUPPORTED(INTC_D3D11_XessForceLegacyScaleFactors)
UNSUPPORTED(INTC_D3D11_XessGetExposureMultiplier)
UNSUPPORTED(INTC_D3D11_XessGetInitParams)
UNSUPPORTED(INTC_D3D11_XessGetInputResolution)
UNSUPPORTED(INTC_D3D11_XessGetIntelXeFXVersion)
UNSUPPORTED(INTC_D3D11_XessGetJitterScale)
UNSUPPORTED(INTC_D3D11_XessGetOptimalInputResolution)
UNSUPPORTED(INTC_D3D11_XessGetProfilingData)
UNSUPPORTED(INTC_D3D11_XessGetVelocityScale)
UNSUPPORTED(INTC_D3D11_XessGetVersion)
UNSUPPORTED(INTC_D3D11_XessInit)
UNSUPPORTED(INTC_D3D11_XessIsOptimalDriver)
UNSUPPORTED(INTC_D3D11_XessSelectNetworkModel)
UNSUPPORTED(INTC_D3D11_XessSetExposureMultiplier)
UNSUPPORTED(INTC_D3D11_XessSetJitterScale)
UNSUPPORTED(INTC_D3D11_XessSetLoggingCallback)
UNSUPPORTED(INTC_D3D11_XessSetVelocityScale)
UNSUPPORTED(INTC_D3D12_GetApplicationInfo)
UNSUPPORTED(INTC_D3D12_GetGpuCrashDumpBufferInfo)
UNSUPPORTED(INTC_D3D12_GpuCrashDumpOnCommandListCreate)
UNSUPPORTED(INTC_D3D12_GpuCrashDumpOnCommandListDestroy)
UNSUPPORTED(INTC_D3D12_GpuCrashDumpOnDeviceDestroy)
UNSUPPORTED(INTC_D3D12_RegisterDriverCallbacks)

extern "C" BOOL WINAPI
DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH)
    DisableThreadLibraryCalls(instance);
  return TRUE;
}
