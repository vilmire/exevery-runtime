// Copyright 2026 Exevery
/*
 * MetalFX Temporal for D3D12 games, recorded by DXMT's Direct3D 12
 * (dxmt_interfaces.hpp).
 */
#pragma once

#include <d3d12.h>
#include <stdint.h>

namespace dxmt_ext {
struct IMTLD3D12TemporalUpscaler;
}

enum : uint32_t {
  FLAG_DEPTH_REVERSED = 1u << 0,
  FLAG_AUTO_EXPOSURE = 1u << 1,
  FLAG_RESET = 1u << 2,
};

struct Frame {
  ID3D12Resource *color, *depth, *motion, *output, *exposure; /* depth and exposure may be null */
  uint32_t content_width, content_height;                     /* 0: the whole color resource */
  float jitter_x, jitter_y;
  float motion_scale_x, motion_scale_y;
  float pre_exposure;
  uint32_t flags;
  ID3D12Resource *reactive;             /* may be null; 0 follows the history, 1 ignores it */
  uint32_t output_width, output_height; /* 0: the whole output resource */
  uint32_t color_base[2], depth_base[2], motion_base[2], reactive_base[2], output_base[2];
  bool display_motion;  /* motion vectors have the output's size, and are in its pixels */
  bool jittered_motion; /* motion vectors hold the change in jitter as well */
};

class Upscaler {
public:
  /* False when the device is not DXMT's, or has no MetalFX. */
  bool init(ID3D12Device *device);
  /* Records the upscale into the command list; false if it could not. */
  bool encode(ID3D12GraphicsCommandList *list, const Frame &frame);
  Upscaler() = default;
  Upscaler(const Upscaler &) = delete;
  ~Upscaler();

private:
  dxmt_ext::IMTLD3D12TemporalUpscaler *native_ = nullptr;
  /* of the last frame, for the change in jitter */
  float jitter_[2] = {};
  uint32_t content_[2] = {};
};
