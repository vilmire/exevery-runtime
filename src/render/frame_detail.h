/* Copyright 2026 Exevery */
#ifndef EXEVERY_FRAME_DETAIL_H
#define EXEVERY_FRAME_DETAIL_H

#import <Metal/Metal.h>
#include "exevery_render_abi.h"

struct exevery_fg_detail *exevery_fg_detail_create(id<MTLDevice>, MTLPixelFormat, int width, int height, int slots);
void exevery_fg_detail_destroy(struct exevery_fg_detail *);
void exevery_fg_detail_input(struct exevery_fg_detail *, id<MTLCommandBuffer>, id<MTLTexture> frame, int slot);
void exevery_fg_detail_match(struct exevery_fg_detail *, id<MTLCommandBuffer>, const struct exevery_fg_plan *,
                             const struct exevery_fg_pipelines *, const id<MTLTexture> *y, const id<MTLTexture> *c,
                             int prev, int cur, float phase);
void exevery_fg_detail_draw(struct exevery_fg_detail *, id<MTLRenderCommandEncoder>, id<MTLTexture> prev,
                            id<MTLTexture> cur);

/* The model's tiles, blended; `scale` multiplies the plan's drawable size. */
void exevery_fg_compose(id<MTLRenderCommandEncoder>, const struct exevery_fg_plan *, const struct exevery_fg_pipelines *,
                        const id<MTLTexture> *y, const id<MTLTexture> *c, float scale);

#endif
