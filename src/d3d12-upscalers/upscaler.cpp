// Copyright 2026 Exevery
#include "upscaler.hpp"

#include "diagnostics.hpp"
#include "dxmt_interfaces.hpp"
#include <algorithm>
#include <iterator>

bool
Upscaler::init(ID3D12Device *device) {
  if (!device)
    return false;
  dxmt_ext::IMTLD3D12DeviceExt *ext = nullptr;
  if (FAILED(device->QueryInterface(dxmt_ext::IID_IMTLD3D12DeviceExt, (void **)&ext)))
    return false;
  HRESULT hr = ext->CreateTemporalUpscaler(&native_);
  ext->Release();
  if (FAILED(hr)) {
    native_ = nullptr;
    upscaler_log(Level::warning, "MetalFX Temporal is not available (0x%08lx)", (unsigned long)hr);
    return false;
  }
  return true;
}

Upscaler::~Upscaler() {
  if (native_)
    native_->Release();
}

bool
Upscaler::encode(ID3D12GraphicsCommandList *list, const Frame &f) {
  if (!native_ || !list || !f.color || !f.motion || !f.output)
    return false;

  dxmt_ext::IMTLD3D12GraphicsCommandListExt *ext = nullptr;
  if (FAILED(list->QueryInterface(dxmt_ext::IID_IMTLD3D12GraphicsCommandListExt, (void **)&ext))) {
    upscaler_log(Level::error, "the command list is not of the device's Direct3D 12");
    return false;
  }
  dxmt_ext::MTL_TEMPORAL_UPSCALE_D3D12_DESC d = {};
  d.Color = f.color;
  d.Depth = f.depth;
  d.MotionVector = f.motion;
  d.Output = f.output;
  d.ExposureTexture = f.exposure;
  d.ReactiveMask = f.reactive;
  d.InputContentWidth = f.content_width;
  d.InputContentHeight = f.content_height;
  d.OutputWidth = f.output_width;
  d.OutputHeight = f.output_height;
  auto base = [](UINT(&to)[2], const uint32_t(&from)[2]) { std::copy(std::begin(from), std::end(from), to); };
  base(d.ColorBase, f.color_base);
  base(d.DepthBase, f.depth_base);
  base(d.MotionVectorBase, f.motion_base);
  base(d.ReactiveMaskBase, f.reactive_base);
  base(d.OutputBase, f.output_base);
  d.AutoExposure = (f.flags & FLAG_AUTO_EXPOSURE) != 0;
  d.InReset = (f.flags & FLAG_RESET) != 0;
  d.DepthReversed = (f.flags & FLAG_DEPTH_REVERSED) != 0;
  d.MotionVectorInDisplayRes = f.display_motion;
  d.MotionVectorScaleX = f.motion_scale_x;
  d.MotionVectorScaleY = f.motion_scale_y;
  d.JitterOffsetX = f.jitter_x;
  d.JitterOffsetY = f.jitter_y;
  d.PreExposure = f.pre_exposure;

  if (f.jittered_motion) {
    /* MetalFX wants motion without the change in jitter, which is this
     * frame's less the last one's, that one in this frame's pixels. */
    D3D12_RESOURCE_DESC color = f.color->GetDesc();
    const uint32_t content[2] = {f.content_width ? f.content_width : (uint32_t)color.Width,
                                 f.content_height ? f.content_height : color.Height};
    const float jitter[2] = {f.jitter_x, f.jitter_y};
    float offset[2] = {};
    for (int i = 0; i < 2; i++) {
      if (!d.InReset && content_[i])
        offset[i] = jitter[i] - jitter_[i] * (float)content[i] / (float)content_[i];
      jitter_[i] = jitter[i];
      content_[i] = content[i];
    }
    d.MotionVectorOffsetEnabled = TRUE;
    d.MotionVectorOffsetX = offset[0];
    d.MotionVectorOffsetY = offset[1];
  }
  HRESULT hr = ext->TemporalUpscale(native_, &d);
  ext->Release();
  return SUCCEEDED(hr);
}
