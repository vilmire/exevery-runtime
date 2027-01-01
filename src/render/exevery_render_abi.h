/* Copyright 2026 Exevery. Interface for the ARM64 runtime's rendering extension. */
#ifndef EXEVERY_RENDER_ABI_H
#define EXEVERY_RENDER_ABI_H

#include <stdbool.h>
#include <CoreGraphics/CoreGraphics.h>

#include <stdatomic.h>
#include <stdint.h>

struct exevery_fg_policy;
struct exevery_fg_detail;

struct exevery_fg_request {
  uint32_t multiplier;
  uint32_t token;
};

enum exevery_fg_activity { EXEVERY_FG_KEEP, EXEVERY_FG_ACTIVE, EXEVERY_FG_PAUSED };

struct exevery_fg_decision {
  int multiplier;
  int model_multiplier;
  int requested;
  int shown_multiplier; /* to tell the user: held, where `multiplier` is this frame's count */
  double frame_interval;
  double display_interval;
  double present_interval;
  enum exevery_fg_activity activity;
  bool direct_present;
};

enum exevery_fg_plan_result { EXEVERY_FG_PLANNED, EXEVERY_FG_NO_PLAN, EXEVERY_FG_NO_MORE_PLANS };
enum { EXEVERY_FG_PLAN_CAPACITY = 16 };

struct exevery_fg_tile {
  uint32_t conversion_parameters[4];
  uint32_t composition_parameters[12];
};

struct exevery_fg_plan {
  int tile_count;
  int tile_width, tile_height;
  int work_width, work_height; /* the whole picture as the model sees it */
  int session_frames;
  bool has_next;
  struct exevery_fg_tile tiles[EXEVERY_FG_PLAN_CAPACITY];
};

enum { OV_TOP_LEFT, OV_TOP_RIGHT, OV_BOTTOM_LEFT, OV_BOTTOM_RIGHT };
enum {
  OV_ITEM_FPS = 1, OV_ITEM_GRAPH = 2, OV_ITEM_TIMES = 4, OV_ITEM_METALFX = 8,
  OV_ITEM_FG = 16, OV_ITEM_LOAD = 32, OV_ITEM_ENGINE = 64, OV_ITEMS_ALL = 127,
};
enum {
  OV_LATENCY, OV_FPS, OV_SCALE, OV_QUEUE, OV_PICTURE,
  OV_LIMIT, OV_MODE, OV_MEMORY, OV_SHADER, OV_MOUSE, OV_DPI, OV_PAD, OV_MAP,
  OV_LAUNCHER_MOUSE, OV_SHORTCUT, OV_WRAPPER, OV_WINDOW, OV_ASPECT, OV_FILTER, OV_N_OPTIONS
};
enum { OV_RING = 512, OV_GAME_ROWS = 6, OV_N_ITEMS = 7, OV_N_MFX_SCALES = 4 };
enum {
  OV_TEMPORAL_ROW = 4, OV_SHARPNESS_ROW,
  OV_VIEW_ROW = OV_GAME_ROWS, OV_METRICS_ROW, OV_APPLE_ROW,
  OV_POSITION_ROW, OV_SIZE_ROW, OV_BACKGROUND_ROW, OV_FIRST_ITEM_ROW,
  OV_FIRST_MAC_ROW = OV_FIRST_ITEM_ROW + OV_N_ITEMS, OV_MAC_ROWS = 10,
  OV_OPTION_ROW = OV_FIRST_MAC_ROW + OV_MAC_ROWS,
  OV_RECIPE_ROW = OV_OPTION_ROW + OV_N_OPTIONS, OV_SETTINGS_ROWS,
  OV_PERFORMANCE_ITEMS = OV_ITEM_FPS | OV_ITEM_GRAPH | OV_ITEM_TIMES | OV_ITEM_LOAD,
};
enum { DXMT_FG_OFF, DXMT_FG_STARTING, DXMT_FG_RUNNING, DXMT_FG_FAILED, DXMT_FG_TOO_SLOW, DXMT_FG_GAME };

static inline bool ov_group_start(int row) {
  return row == 0 || row == OV_VIEW_ROW || row == OV_FIRST_ITEM_ROW ||
         row == OV_FIRST_MAC_ROW || row == OV_OPTION_ROW || row == OV_OPTION_ROW + OV_LIMIT ||
         row == OV_OPTION_ROW + OV_MOUSE || row == OV_OPTION_ROW + OV_WRAPPER || row == OV_RECIPE_ROW;
}

struct exevery_overlay_step {
  bool on;
  int in_w, in_h, out_w, out_h;
};

struct exevery_overlay_panel {
  double rendered, shown, mean_ms, low;
  double guide_ms, peak_ms, p99_ms;
  double gaps_ms[OV_RING]; /* newest first */
  unsigned n_gaps, hitches;
  /* The game's own upscaler (DLSS, XeSS, FSR) and the fit of its picture to
     the place it is shown in: two steps, each with its sizes, and a frame can
     go through both. */
  struct exevery_overlay_step upscale, fit;
  int items, corner, size, bg, settings_row, target_h;
  bool full, settings;
  bool mfx_live, mfx_off, mfx_next, fg_unavailable;
  int mfx_scale, fg_requested, fg_current, fg_state, fg_multiplier;
  bool fg_inserting;
  double cpu, gpu;
  unsigned mac_mask;
  uint64_t mac_sample, mac_processor, mac_memory;
  const char *options[OV_N_OPTIONS]; /* immutable keys, settings card only */
  int latency_state;
  const char *device_name;
  unsigned display_width, display_height;
  bool display_editing, display_edit_invalid;
  int temporal_choice, sharpness;
  bool follows_display_limit, hud_available, hud_visible, visible, summary;
  char display_input[10];
  uint64_t favorites;
  bool confirm_reset, save_failed, adaptive;
  signed char recipe;
  /* The picture the game hands over, and the frame given to macOS; 0 when not
     known. */
  int picture_w, picture_h, output_w, output_h;
  const char *renderer; /* NULL: DXMT */
  const char *api;      /* "DX11", "OpenGL"; NULL: not known */
};

#ifdef __OBJC__
#import <Metal/Metal.h>
@class CALayer;

struct exevery_fg_pipelines {
  id<MTLComputePipelineState> convert;
  id<MTLRenderPipelineState> compose;
  id<MTLSamplerState> sampler;
};

struct exevery_render_api {
  struct exevery_fg_policy *(*fg_create)(int requested, _Atomic(struct exevery_fg_request) *);
  void (*fg_destroy)(struct exevery_fg_policy *);
  void (*fg_set_multiplier)(struct exevery_fg_policy *, int requested);
  struct exevery_fg_decision (*fg_decide)(struct exevery_fg_policy *, double dt, double after,
                                         double now, unsigned refresh, int built_multiplier);
  enum exevery_fg_activity (*fg_account)(struct exevery_fg_policy *, double cost, double now);
  enum exevery_fg_activity (*fg_fail)(struct exevery_fg_policy *, double now);
  enum exevery_fg_plan_result (*fg_plan)(struct exevery_fg_request, unsigned attempt, int width, int height,
                                        struct exevery_fg_plan *);
  /* New pipelines are retained and released by the caller. */
  bool (*fg_pipelines)(id<MTLDevice>, MTLPixelFormat, struct exevery_fg_pipelines *);
  /* Draws the model's tiles (its Y and CbCr textures, one of each per tile)
     over the whole render target. */
  void (*fg_compose)(id<MTLRenderCommandEncoder>, const struct exevery_fg_plan *, const struct exevery_fg_pipelines *,
                     const id<MTLTexture> *y, const id<MTLTexture> *c, float scale);
  /* Puts the real frames' own pixels into inserted ones (frame_detail.m).
     input: after a real frame is drawn, for its slot. match: before the render
     pass of the inserted frame at `phase` between two slots. draw: in that
     pass, after fg_compose. */
  struct exevery_fg_detail *(*fg_detail_create)(id<MTLDevice>, MTLPixelFormat, int width, int height, int slots);
  void (*fg_detail_destroy)(struct exevery_fg_detail *);
  void (*fg_detail_input)(struct exevery_fg_detail *, id<MTLCommandBuffer>, id<MTLTexture> frame, int slot);
  void (*fg_detail_match)(struct exevery_fg_detail *, id<MTLCommandBuffer>, const struct exevery_fg_plan *,
                          const struct exevery_fg_pipelines *, const id<MTLTexture> *y, const id<MTLTexture> *c,
                          int prev, int cur, float phase);
  void (*fg_detail_draw)(struct exevery_fg_detail *, id<MTLRenderCommandEncoder>, id<MTLTexture> prev,
                         id<MTLTexture> cur);
  /* Retained premultiplied RGBA bitmap. */
  CGContextRef (*overlay_draw)(const struct exevery_overlay_panel *);
  void (*overlay_present)(CALayer *, CGImageRef, CGRect);
};

typedef const struct exevery_render_api *(*exevery_render_api_v15_fn)(void);
typedef void (*exevery_capture_present_v1_fn)(id<MTLCommandBuffer>, id drawable, NSString *directory);
#endif

#endif
