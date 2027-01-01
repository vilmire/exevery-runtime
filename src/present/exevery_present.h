/* Copyright 2026 Exevery */
/*
 * One way for any renderer to give a finished frame the features a Direct3D
 * 11 game has: the stats overlay and display status, live settings, MetalFX
 * upscaling, frame generation, the frame rate limit and development captures.
 *
 * Implemented in winemetal.so (DXMT's unix half, present_bridge.c) and found
 * at run time:
 *
 *   void *so = dlopen("<wine>/lib/wine/aarch64-unix/winemetal.so", RTLD_NOW | RTLD_LOCAL);
 *   exevery_present_api_v1_fn get = dlsym(so, "exevery_present_api_v1");
 *   const struct exevery_present_api *api = get ? get() : NULL;
 *
 * Without it, or with NULL, present as if this did not exist. A renderer with a
 * Metal present of its own calls present, one with a finished picture submit.
 *
 * This header is plain C. Objective-C objects are passed as void *; none is
 * consumed, and one that is returned says so.
 *
 * Compatibility: a function or field is only ever added at the end. A caller
 * checks `size` before it uses an entry added after version 1's; the callee
 * reads no more of a caller's struct than its `size`. Anything else is a new
 * name, exevery_present_api_v2.
 */
#ifndef EXEVERY_PRESENT_H
#define EXEVERY_PRESENT_H

#include <stdint.h>

/* struct exevery_present_frame.flags */
enum {
  /* The renderer itself enlarged the frame with MetalFX, spatial or temporal.
     Without either, a source smaller than the output is told as unscaled. */
  EXEVERY_FRAME_METALFX_SPATIAL = 1,
  EXEVERY_FRAME_METALFX_TEMPORAL = 2,
  /* submit only: the first row of the source is the bottom one (OpenGL). */
  EXEVERY_FRAME_BOTTOM_UP = 4,
  /* submit only: enlarge with the nearest pixel instead of MetalFX or the
     smooth filter. */
  EXEVERY_FRAME_NEAREST = 8,
};

/* A finished frame, about to be presented. Set size to sizeof, the rest to 0
   where it is not known. */
struct exevery_present_frame {
  uint32_t size;
  uint32_t flags;
  /* What the game drew: its own resolution, before any scaling. */
  uint32_t source_width, source_height;
  /* Where that picture goes in the drawable, in drawable pixels from the top
     left. All 0: the whole drawable; for submit, the largest rectangle of the
     source's shape, centred, with black around it. */
  uint32_t output_x, output_y, output_width, output_height;
  /* The least time in seconds this frame stays up (vsync, a present interval,
     the renderer's own limit), or 0. The user's limit is settings'. */
  double min_duration;
};

/* The user's choices as they are now. Cheap; read it for every frame. */
struct exevery_present_settings {
  uint32_t size; /* the caller's sizeof */
  uint32_t metalfx;          /* enlarge with MetalFX (1) or a plain filter (0) */
  double min_frame_duration; /* 1 / the frame rate limit, 0 without one */
  uint32_t frame_generation; /* 0 off, 1 auto, 2 to 4 the multiplier */
};

enum { EXEVERY_SOURCE_TEXTURE = 1, EXEVERY_SOURCE_IOSURFACE = 2 };

/* What a call answers. */
enum {
  EXEVERY_PRESENT_NOT_TAKEN = 0, /* nothing was shown; the caller presents */
  EXEVERY_PRESENT_TAKEN = 1,     /* shown, or will be; the caller must not */
};

struct exevery_present_api {
  uint32_t version; /* 1 */
  uint32_t size;

  /* A CAMetalLayer was made, or configured again, for a game's window. Once
     its device and pixel format are set, on a thread of the Windows program
     (which knows the program's name). `renderer` is shown in the overlay's
     engine line and must stay valid. */
  void (*attach)(void *layer, const char *renderer);

  /* Path A, a renderer that encodes its present itself.

     next_drawable: call in place of [layer nextDrawable], with drawableSize
     already set. Returns frame generation's stand-in, retained for the
     caller, which answers to -texture and to nothing else; or NULL, and the
     caller takes the layer's own drawable.

     present: the frame is complete in `drawable` through `command_buffer`,
     which has no open encoder and is not committed. Draws the overlay, and
     answers TAKEN for a stand-in. On NOT_TAKEN the caller presents its
     drawable as it always did. The caller commits in either case. */
  void *(*next_drawable)(void *layer);
  int (*present)(void *command_buffer, void *layer, void *drawable, const struct exevery_present_frame *frame);

  /* Path B, a renderer that has a picture and no Metal present (OpenGL,
     GDI, DirectDraw). `source` is an id<MTLTexture> of the layer's device or
     an IOSurfaceRef (BGRA8), by `source_kind`, whose contents are finished or
     are ordered before this by the caller. Scales it onto the layer by the
     user's settings, draws the overlay and presents. It waits as a present
     does: for a drawable, and for the frame rate limit. The source may be
     drawn into again once `done(context)` has run, on any thread, exactly
     once for a TAKEN frame and never otherwise; `done` may be NULL. */
  int (*submit)(void *layer, uint32_t source_kind, void *source, const struct exevery_present_frame *frame,
                void (*done)(void *context), void *context);

  void (*settings)(struct exevery_present_settings *settings);

  /* Present when size covers them. Path C, a renderer that can only draw into
     a CAMetalLayer (Vulkan, and OpenGL on it).

     layer_create: does what attach does and returns an object, retained for
     the caller, to use as the layer in its place. It has the size of the
     game's picture and gives out drawables of that size; each one presented
     goes to `layer` the way submit's pictures do. Vulkan's Metal 4 driver must
     know these drawables (kk-present-stand-in.patch). NULL: use the layer.

     layer_set_source: the size of the game's picture, also when it changes,
     and frame flags (EXEVERY_FRAME_NEAREST). Any thread. */
  void *(*layer_create)(void *layer, const char *renderer);
  void (*layer_set_source)(void *stand_in, uint32_t width, uint32_t height, uint32_t flags);
};

typedef const struct exevery_present_api *(*exevery_present_api_v1_fn)(void);

#endif
