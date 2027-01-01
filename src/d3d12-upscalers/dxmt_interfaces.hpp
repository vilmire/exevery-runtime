// Copyright 2026 Exevery
/*
 * The interfaces of DXMT's Direct3D 12 that these DLLs call, declared again so
 * that they build without DXMT's source. DXMT declares them in
 * src/d3d12/d3d12_interfaces.hpp (dxmt-d3d12-metalfx-temporal-arm64.patch); the
 * two must match.
 */
#pragma once

#include <d3d12.h>

namespace dxmt_ext {

/* begin: as in DXMT */
struct MTL_TEMPORAL_UPSCALE_D3D12_DESC {
  ID3D12Resource *Color;
  ID3D12Resource *Depth;
  ID3D12Resource *MotionVector;
  ID3D12Resource *Output;
  ID3D12Resource *ExposureTexture;
  ID3D12Resource *ReactiveMask;
  UINT InputContentWidth;
  UINT InputContentHeight;
  UINT OutputWidth;
  UINT OutputHeight;
  UINT ColorBase[2];
  UINT DepthBase[2];
  UINT MotionVectorBase[2];
  UINT ReactiveMaskBase[2];
  UINT OutputBase[2];
  BOOL AutoExposure;
  BOOL InReset;
  BOOL DepthReversed;
  BOOL MotionVectorInDisplayRes;
  FLOAT MotionVectorScaleX;
  FLOAT MotionVectorScaleY;
  BOOL MotionVectorOffsetEnabled;
  FLOAT MotionVectorOffsetX;
  FLOAT MotionVectorOffsetY;
  FLOAT JitterOffsetX;
  FLOAT JitterOffsetY;
  FLOAT PreExposure;
};
/* end */

struct IMTLD3D12TemporalUpscaler : public IUnknown {};

struct IMTLD3D12DeviceExt : public IUnknown {
  virtual HRESULT STDMETHODCALLTYPE CreateTemporalUpscaler(IMTLD3D12TemporalUpscaler **upscaler) = 0;
};

struct IMTLD3D12GraphicsCommandListExt : public IUnknown {
  virtual HRESULT STDMETHODCALLTYPE
  TemporalUpscale(IMTLD3D12TemporalUpscaler *upscaler, const MTL_TEMPORAL_UPSCALE_D3D12_DESC *desc) = 0;
};

/* 5c0e6a0f-3f0d-4b1c-8a77-0e4f6f2d9b32 */
const GUID IID_IMTLD3D12DeviceExt = {
    0x5c0e6a0f, 0x3f0d, 0x4b1c, {0x8a, 0x77, 0x0e, 0x4f, 0x6f, 0x2d, 0x9b, 0x32}};
/* d27b9e58-1c64-4f0e-b3a5-92c1f7e0ad46 */
const GUID IID_IMTLD3D12GraphicsCommandListExt = {
    0xd27b9e58, 0x1c64, 0x4f0e, {0xb3, 0xa5, 0x92, 0xc1, 0xf7, 0xe0, 0xad, 0x46}};

} // namespace dxmt_ext
