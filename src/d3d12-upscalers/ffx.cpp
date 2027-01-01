// Copyright 2026 Exevery
/*
 * AMD FSR 3.1 upscaling (amd_fidelityfx_dx12.dll, the FidelityFX API) answered
 * with MetalFX Temporal on DXMT's Direct3D 12 (upscaler.hpp).
 * AMD's MIT headers (ffx_api.h, ffx_upscale.h, dx12/ffx_api_dx12.h) declare
 * the API. Only upscaling is provided: a context for any other effect (frame
 * generation, its swapchain) answers FFX_API_RETURN_NO_PROVIDER, which games
 * treat as the effect being unavailable.
 */
#include "diagnostics.hpp"
#include "upscaler.hpp"
#include <cmath>
#include <mutex>


#include "ffx_api/dx12/ffx_api_dx12.h"
#include "ffx_api/ffx_upscale.h"

const wchar_t upscaler_log_name[] = L"fidelityfx.log";

namespace {

struct Context {
  uint64_t magic = 0x58464d5845564558ull; /* "EXEVEXMFX" */
  Upscaler upscaler;
  uint32_t flags = 0;
  FfxApiDimensions2D max_render = {}, max_upscale = {};
  bool warned = false;
  /* what the game had a reactive mask generated into: nothing is written */
  void *generated_reactive = nullptr;
  std::mutex mutex;
};

Context *
ctx_of(ffxContext *context) {
  if (!context || !*context)
    return nullptr;
  auto c = static_cast<Context *>(*context);
  return c->magic == 0x58464d5845564558ull ? c : nullptr;
}

bool
ratio_of(uint32_t mode, float *r) {
  switch (mode) {
  case FFX_UPSCALE_QUALITY_MODE_NATIVEAA: *r = 1.0f; return true;
  case FFX_UPSCALE_QUALITY_MODE_QUALITY: *r = 1.5f; return true;
  case FFX_UPSCALE_QUALITY_MODE_BALANCED: *r = 1.7f; return true;
  case FFX_UPSCALE_QUALITY_MODE_PERFORMANCE: *r = 2.0f; return true;
  case FFX_UPSCALE_QUALITY_MODE_ULTRA_PERFORMANCE: *r = 3.0f; return true;
  }
  return false;
}

float
halton(int32_t index, int32_t base) {
  float f = 1.0f, result = 0.0f;
  for (int32_t i = index; i > 0; i /= base) {
    f /= (float)base;
    result += f * (float)(i % base);
  }
  return result;
}

const char *const version_name = "3.1.4 (MetalFX Temporal)";
const uint64_t version_id = 0x00030001'00040000ull;

} // namespace

FFX_API_ENTRY ffxReturnCode_t
ffxCreateContext(ffxContext *context, ffxCreateContextDescHeader *desc, const ffxAllocationCallbacks *) {
  if (!context || !desc)
    return FFX_API_RETURN_ERROR_PARAMETER;
  const ffxCreateContextDescUpscale *upscale = nullptr;
  ID3D12Device *device = nullptr;
  for (auto h = (ffxApiHeader *)desc; h; h = h->pNext) {
    if (h->type == FFX_API_CREATE_CONTEXT_DESC_TYPE_UPSCALE)
      upscale = (const ffxCreateContextDescUpscale *)h;
    else if (h->type == FFX_API_CREATE_CONTEXT_DESC_TYPE_BACKEND_DX12)
      device = ((const ffxCreateBackendDX12Desc *)h)->device;
  }
  if (!upscale) {
    upscaler_log(Level::warning, "ffxCreateContext: only upscaling is provided (desc type 0x%llx)",
                 (unsigned long long)desc->type);
    return FFX_API_RETURN_NO_PROVIDER;
  }
  if (!device)
    return FFX_API_RETURN_ERROR_PARAMETER;
  auto c = new Context();
  if (!c->upscaler.init(device)) {
    delete c;
    return FFX_API_RETURN_ERROR_RUNTIME_ERROR;
  }
  c->flags = upscale->flags;
  c->max_render = upscale->maxRenderSize;
  c->max_upscale = upscale->maxUpscaleSize;
  *context = c;
  upscaler_log(Level::info,
               "ffxCreateContext: FSR upscaling answered with MetalFX Temporal, up to %ux%u -> %ux%u, flags %u",
               c->max_render.width, c->max_render.height, c->max_upscale.width, c->max_upscale.height, c->flags);
  return FFX_API_RETURN_OK;
}

FFX_API_ENTRY ffxReturnCode_t
ffxDestroyContext(ffxContext *context, const ffxAllocationCallbacks *) {
  auto c = ctx_of(context);
  if (!c)
    return FFX_API_RETURN_ERROR_PARAMETER;
  c->magic = 0;
  delete c;
  *context = nullptr;
  return FFX_API_RETURN_OK;
}

FFX_API_ENTRY ffxReturnCode_t
ffxConfigure(ffxContext *, const ffxConfigureDescHeader *desc) {
  if (!desc)
    return FFX_API_RETURN_ERROR_PARAMETER;
  /* Debug output and the upscaler's key/value tuning have nothing to act on. */
  return FFX_API_RETURN_OK;
}

FFX_API_ENTRY ffxReturnCode_t
ffxQuery(ffxContext *context, ffxQueryDescHeader *desc) {
  if (!desc)
    return FFX_API_RETURN_ERROR_PARAMETER;
  switch (desc->type) {
  case FFX_API_QUERY_DESC_TYPE_UPSCALE_GETUPSCALERATIOFROMQUALITYMODE: {
    auto q = (ffxQueryDescUpscaleGetUpscaleRatioFromQualityMode *)desc;
    float r;
    if (!q->pOutUpscaleRatio || !ratio_of(q->qualityMode, &r))
      return FFX_API_RETURN_ERROR_PARAMETER;
    *q->pOutUpscaleRatio = r;
    return FFX_API_RETURN_OK;
  }
  case FFX_API_QUERY_DESC_TYPE_UPSCALE_GETRENDERRESOLUTIONFROMQUALITYMODE: {
    auto q = (ffxQueryDescUpscaleGetRenderResolutionFromQualityMode *)desc;
    float r;
    if (!ratio_of(q->qualityMode, &r))
      return FFX_API_RETURN_ERROR_PARAMETER;
    if (q->pOutRenderWidth)
      *q->pOutRenderWidth = (uint32_t)((float)q->displayWidth / r);
    if (q->pOutRenderHeight)
      *q->pOutRenderHeight = (uint32_t)((float)q->displayHeight / r);
    return FFX_API_RETURN_OK;
  }
  case FFX_API_QUERY_DESC_TYPE_UPSCALE_GETJITTERPHASECOUNT: {
    auto q = (ffxQueryDescUpscaleGetJitterPhaseCount *)desc;
    if (!q->pOutPhaseCount || !q->renderWidth)
      return FFX_API_RETURN_ERROR_PARAMETER;
    float ratio = (float)q->displayWidth / (float)q->renderWidth;
    *q->pOutPhaseCount = (int32_t)std::ceil(8.0f * ratio * ratio);
    return FFX_API_RETURN_OK;
  }
  case FFX_API_QUERY_DESC_TYPE_UPSCALE_GETJITTEROFFSET: {
    auto q = (ffxQueryDescUpscaleGetJitterOffset *)desc;
    if (q->phaseCount <= 0)
      return FFX_API_RETURN_ERROR_PARAMETER;
    int32_t i = (q->index % q->phaseCount) + 1;
    if (q->pOutX)
      *q->pOutX = halton(i, 2) - 0.5f;
    if (q->pOutY)
      *q->pOutY = halton(i, 3) - 0.5f;
    return FFX_API_RETURN_OK;
  }
  case FFX_API_QUERY_DESC_TYPE_UPSCALE_GPU_MEMORY_USAGE: {
    struct Usage {
      ffxQueryDescHeader header;
      FfxApiEffectMemoryUsage *usage;
    } *q = (Usage *)desc;
    if (q->usage)
      *q->usage = {};
    return FFX_API_RETURN_OK;
  }
  case FFX_API_QUERY_DESC_TYPE_GET_VERSIONS: {
    auto q = (ffxQueryDescGetVersions *)desc;
    if (q->createDescType != FFX_API_CREATE_CONTEXT_DESC_TYPE_UPSCALE) {
      if (q->outputCount)
        *q->outputCount = 0;
      return FFX_API_RETURN_OK;
    }
    if (!q->outputCount)
      return FFX_API_RETURN_ERROR_PARAMETER;
    if (*q->outputCount >= 1) {
      if (q->versionIds)
        q->versionIds[0] = version_id;
      if (q->versionNames)
        q->versionNames[0] = version_name;
    }
    *q->outputCount = 1;
    return FFX_API_RETURN_OK;
  }
  case FFX_API_QUERY_DESC_TYPE_GET_PROVIDER_VERSION: {
    auto q = (ffxQueryGetProviderVersion *)desc;
    bool ours = ctx_of(context) != nullptr;
    q->versionId = ours ? version_id : 0;
    q->versionName = ours ? version_name : nullptr;
    return FFX_API_RETURN_OK;
  }
  }
  return FFX_API_RETURN_ERROR_UNKNOWN_DESCTYPE;
}

FFX_API_ENTRY ffxReturnCode_t
ffxDispatch(ffxContext *context, const ffxDispatchDescHeader *desc) {
  if (!desc)
    return FFX_API_RETURN_ERROR_PARAMETER;
  auto c = ctx_of(context);
  if (!c)
    return FFX_API_RETURN_ERROR_PARAMETER;
  if (desc->type == FFX_API_DISPATCH_DESC_TYPE_UPSCALE_GENERATEREACTIVEMASK) {
    std::lock_guard lock(c->mutex);
    c->generated_reactive = ((const ffxDispatchDescUpscaleGenerateReactiveMask *)desc)->outReactive.resource;
    return FFX_API_RETURN_OK; /* the upscale then goes without one */
  }
  if (desc->type != FFX_API_DISPATCH_DESC_TYPE_UPSCALE)
    return FFX_API_RETURN_ERROR_UNKNOWN_DESCTYPE;
  auto d = (const ffxDispatchDescUpscale *)desc;
  std::lock_guard lock(c->mutex);
  Frame f = {};
  f.color = (ID3D12Resource *)d->color.resource;
  f.depth = (ID3D12Resource *)d->depth.resource;
  f.motion = (ID3D12Resource *)d->motionVectors.resource;
  f.output = (ID3D12Resource *)d->output.resource;
  f.exposure = (ID3D12Resource *)d->exposure.resource;
  if (d->reactive.resource != c->generated_reactive)
    f.reactive = (ID3D12Resource *)d->reactive.resource;
  f.output_width = d->upscaleSize.width ? d->upscaleSize.width : c->max_upscale.width;
  f.output_height = d->upscaleSize.height ? d->upscaleSize.height : c->max_upscale.height;
  f.display_motion = (c->flags & FFX_UPSCALE_ENABLE_DISPLAY_RESOLUTION_MOTION_VECTORS) != 0;
  f.jittered_motion = (c->flags & FFX_UPSCALE_ENABLE_MOTION_VECTORS_JITTER_CANCELLATION) != 0;
  f.content_width = d->renderSize.width;
  f.content_height = d->renderSize.height;
  f.jitter_x = d->jitterOffset.x;
  f.jitter_y = d->jitterOffset.y;
  f.motion_scale_x = d->motionVectorScale.x;
  f.motion_scale_y = d->motionVectorScale.y;
  f.pre_exposure = d->preExposure;
  f.flags = ((c->flags & FFX_UPSCALE_ENABLE_DEPTH_INVERTED) ? FLAG_DEPTH_REVERSED : 0) |
            ((c->flags & FFX_UPSCALE_ENABLE_AUTO_EXPOSURE) ? FLAG_AUTO_EXPOSURE : 0) |
            (d->reset ? FLAG_RESET : 0);
  if (!f.color || !f.motion || !f.output) {
    if (!c->warned)
      upscaler_log(Level::error, "ffxDispatch: the color, motion or output texture is missing");
    c->warned = true;
    return FFX_API_RETURN_ERROR_PARAMETER;
  }
  return c->upscaler.encode((ID3D12GraphicsCommandList *)d->commandList, f) ? FFX_API_RETURN_OK
                                                                             : FFX_API_RETURN_ERROR_RUNTIME_ERROR;
}

extern "C" BOOL WINAPI
DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
  if (reason == DLL_PROCESS_ATTACH)
    DisableThreadLibraryCalls(instance);
  return TRUE;
}
