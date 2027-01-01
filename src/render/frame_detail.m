/* Copyright 2026 Exevery */
/*
 * Fine detail for inserted frames.
 *
 * The interpolation model works on a smaller 4:2:0 copy of the picture and
 * softens what it is given, so an inserted frame alone is a blurred one between
 * two sharp ones, and a game's text can no longer be read. What an inserted
 * frame shows is nearly always in the two real frames beside it, at full
 * resolution: this finds where, and puts those pixels in.
 *
 * On a copy of at most FG_MATCH_PIXELS of the frame before, the frame after
 * and the model's picture between them, blocks are followed from the one frame
 * through the model's picture to the other (coarse, then fine), and every small
 * pixel takes the best of its block's movement, its neighbours' and none (text
 * that stands still over a moving scene). Where both real frames and the
 * model's picture agree along that movement, the real frame's own pixel is
 * shown; where they do not (something uncovered, a light changing), the model's
 * picture stays. The cost follows the small copy, not the size of the frame.
 */
#include "frame_detail.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#define FG_MATCH_PIXELS (1024.0f * 576.0f)
#define FG_DETAIL_SLOTS 8

static NSString *const detail_source =
    @"#include <metal_stdlib>\n"
     "using namespace metal;\n"
     "constant float3 K = float3(0.2126, 0.7152, 0.0722);\n"
     "constexpr sampler lin(filter::linear, address::clamp_to_edge);\n"
     "struct MatchU { float2 small; float2 full; float phase; float pad[3]; };\n"
     /* A small luma copy, every pixel the average of what it covers. */
     "kernel void fg_small(texture2d<float> src [[texture(0)]], texture2d<float, access::write> dst [[texture(1)]],\n"
     "                     uint2 gid [[thread_position_in_grid]]) {\n"
     "  float2 size = float2(dst.get_width(), dst.get_height());\n"
     "  int n = float(src.get_width()) / size.x > 1.02 ? 2 : 1;\n"
     "  float sum = 0;\n"
     "  for (int j = 0; j < n; j++) for (int i = 0; i < n; i++)\n"
     "    sum += dot(saturate(src.sample(lin, (float2(gid) + (float2(i, j) + 0.5) / n) / size).rgb), K);\n"
     "  dst.write(float4(sum / (n * n)), gid);\n"
     "}\n"
     "kernel void fg_quarter(texture2d<float> src [[texture(0)]], texture2d<float, access::write> dst [[texture(1)]],\n"
     "                       uint2 gid [[thread_position_in_grid]]) {\n"
     "  float2 size = float2(src.get_width(), src.get_height()), p = float2(gid * 4);\n"
     "  float sum = 0;\n"
     "  for (int j = 0; j < 2; j++) for (int i = 0; i < 2; i++)\n"
     "    sum += src.sample(lin, (p + float2(i, j) * 2 + 1) / size).r;\n"
     "  dst.write(float4(sum * 0.25), gid);\n"
     "}\n"
     /* Movements are from the frame before to the frame after, in small pixels. */
     "kernel void fg_coarse(texture2d<float> prev [[texture(0)]], texture2d<float> cur [[texture(1)]],\n"
     "                      texture2d<float> mid [[texture(2)]], texture2d<float, access::write> out [[texture(3)]],\n"
     "                      constant MatchU &u [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {\n"
     "  constexpr int R = 7, W = 6;\n"
     "  int2 top = int2(prev.get_width(), prev.get_height()) - 1, o = int2(gid * 4) - 1;\n"
     "  float m[W * W];\n"
     "  for (int i = 0; i < W * W; i++) m[i] = mid.read(uint2(clamp(o + int2(i % W, i / W), int2(0), top))).r;\n"
     "  float best = 1e9; int2 bv = 0;\n"
     "  for (int k = -1; k < (2 * R + 1) * (2 * R + 1); k++) {\n"
     "    int2 v = k < 0 ? int2(0) : int2(k % (2 * R + 1), k / (2 * R + 1)) - R;\n"
     "    int2 a = o - int2(round(float2(v) * u.phase)), b = a + v;\n"
     "    float cost = 0.02 * length(float2(v));\n"
     "    for (int y = 0; y < W && cost < best; y++) for (int x = y & 1; x < W; x += 2) {\n"
     "      int2 d = int2(x, y); float n = m[y * W + x];\n"
     "      float p = prev.read(uint2(clamp(a + d, int2(0), top))).r, c = cur.read(uint2(clamp(b + d, int2(0), top))).r;\n"
     "      cost += abs(p - c) + 0.5 * (abs(p - n) + abs(c - n));\n"
     "    }\n"
     "    if (cost < best) { best = cost; bv = v; }\n"
     "  }\n"
     "  out.write(float4(float2(bv) * 4, 0, 0), gid);\n"
     "}\n"
     "static float block_cost(texture2d<float> prev, texture2d<float> cur, texture2d<float> mid, float2 c, float2 v,\n"
     "                        float phase, float2 size, float best, int apart) {\n"
     "  float cost = 0.02 * length(v);\n"
     "  float2 a = -v * phase, b = v * (1 - phase);\n"
     "  for (int j = -2; j <= 2 && cost < best; j++) for (int i = -2; i <= 2; i++) {\n"
     "    float2 q = c + float2(i * apart + (j & 1), j * apart);\n"
     "    float p = prev.sample(lin, (q + a) / size).r, n = cur.sample(lin, (q + b) / size).r;\n"
     "    float m = mid.sample(lin, q / size).r;\n"
     "    cost += abs(p - n) + 0.25 * (abs(p - m) + abs(n - m));\n"
     "  }\n"
     "  return cost;\n"
     "}\n"
     "kernel void fg_fine(texture2d<float> prev [[texture(0)]], texture2d<float> cur [[texture(1)]],\n"
     "                    texture2d<float> mid [[texture(2)]], texture2d<float> coarse [[texture(3)]],\n"
     "                    texture2d<float, access::write> out [[texture(4)]],\n"
     "                    constant MatchU &u [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {\n"
     "  float2 c = float2(gid * 8) + 4.5;\n"
     "  int2 top = int2(coarse.get_width(), coarse.get_height()) - 1, g = int2(gid / 2), s = int2(gid & 1) * 2 - 1;\n"
     "  float2 cand[5] = {float2(0), coarse.read(uint2(min(g, top))).xy,\n"
     "    coarse.read(uint2(clamp(g + int2(s.x, 0), int2(0), top))).xy,\n"
     "    coarse.read(uint2(clamp(g + int2(0, s.y), int2(0), top))).xy,\n"
     "    coarse.read(uint2(clamp(g + s, int2(0), top))).xy};\n"
     "  float best = 1e9; float2 bv = 0;\n"
     "  for (int i = 0; i < 5; i++) {\n"
     "    if (i && all(cand[i] == bv)) continue;\n"
     "    float e = block_cost(prev, cur, mid, c, cand[i], u.phase, u.small, best, 2);\n"
     "    if (e < best) { best = e; bv = cand[i]; }\n"
     "  }\n"
     "  for (float step = 2; step >= 0.5; step *= 0.5) {\n"
     "    float2 at = bv;\n"
     "    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {\n"
     "      if (!x && !y) continue;\n"
     "      float2 v = at + float2(x, y) * step;\n"
     "      float e = block_cost(prev, cur, mid, c, v, u.phase, u.small, best, 2);\n"
     "      if (e < best) { best = e; bv = v; }\n"
     "    }\n"
     "  }\n"
     "  out.write(float4(clamp(bv, -31.5, 31.5), 0, 0), gid);\n"
     "}\n"
     /* A block whose neighbours moved another way tries their movements on a
        wider window: one that found the wrong letter alone is put right. */
     "kernel void fg_agree(texture2d<float> prev [[texture(0)]], texture2d<float> cur [[texture(1)]],\n"
     "                     texture2d<float> mid [[texture(2)]], texture2d<float> fine [[texture(3)]],\n"
     "                     texture2d<float, access::write> out [[texture(4)]],\n"
     "                     constant MatchU &u [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {\n"
     "  float2 c = float2(gid * 8) + 4.5;\n"
     "  int2 top = int2(fine.get_width(), fine.get_height()) - 1;\n"
     "  float2 bv = fine.read(gid).xy;\n"
     "  float best = block_cost(prev, cur, mid, c, bv, u.phase, u.small, 1e9, 4);\n"
     "  for (int i = 0; i < 9; i++) {\n"
     "    float2 v = fine.read(uint2(clamp(int2(gid) + int2(i % 3, i / 3) - 1, int2(0), top))).xy;\n"
     "    if (i == 4 || all(v == bv)) continue;\n"
     "    float e = block_cost(prev, cur, mid, c, v, u.phase, u.small, best, 4);\n"
     "    if (e < best) { best = e; bv = v; }\n"
     "  }\n"
     "  out.write(float4(bv, 0, 0), gid);\n"
     "}\n"
     /* Per small pixel: the movement (xy / 32) and how far to trust it (z). */
     "kernel void fg_select(texture2d<float> prev [[texture(0)]], texture2d<float> cur [[texture(1)]],\n"
     "                      texture2d<float> mid [[texture(2)]], texture2d<float> fine [[texture(3)]],\n"
     "                      texture2d<float, access::write> out [[texture(4)]],\n"
     "                      constant MatchU &u [[buffer(0)]], uint2 gid [[thread_position_in_grid]]) {\n"
     "  const float2 taps[9] = {{0, 0}, {-1, -0.5}, {0.5, -1}, {1, 0.5}, {-0.5, 1}, {-2.5, 1}, {-1, -2.5}, {2.5, -1}, {1, 2.5}};\n"
     "  float2 c = float2(gid) + 0.5;\n"
     "  int2 top = int2(fine.get_width(), fine.get_height()) - 1, g = int2(gid / 8), s = int2((gid / 4) & 1) * 2 - 1;\n"
     "  float2 cand[5] = {float2(0), fine.read(uint2(min(g, top))).xy,\n"
     "    fine.read(uint2(clamp(g + int2(s.x, 0), int2(0), top))).xy,\n"
     "    fine.read(uint2(clamp(g + int2(0, s.y), int2(0), top))).xy,\n"
     "    fine.read(uint2(clamp(g + s, int2(0), top))).xy};\n"
     "  float mm = 0;\n"
     "  for (int i = 0; i < 9; i++) mm += mid.sample(lin, (c + taps[i]) / u.small).r / 9;\n"
     "  float best = 1e9; float2 bv = 0;\n"
     "  for (int k = 0; k < 5; k++) {\n"
     "    if (k && all(cand[k] == bv)) continue;\n"
     "    float2 v = cand[k], a = c - v * u.phase, b = c + v * (1 - u.phase);\n"
     "    if (any(a < 0) || any(b < 0) || any(a > u.small) || any(b > u.small)) continue;\n"
     "    float p[9], n[9], mp = 0, mn = 0, diff = 0, con = 0;\n"
     "    for (int i = 0; i < 9; i++) {\n"
     "      p[i] = prev.sample(lin, (a + taps[i]) / u.small).r; n[i] = cur.sample(lin, (b + taps[i]) / u.small).r;\n"
     "      mp += p[i] / 9; mn += n[i] / 9; diff += abs(p[i] - n[i]) / 9;\n"
     "    }\n"
     "    for (int i = 0; i < 9; i++) con += (abs(p[i] - mp) + abs(n[i] - mn)) / 18;\n"
     "    float off = max(0.0, abs(mm - (u.phase < 0.5 ? mp : mn)) - 0.5 * con);\n"
     "    float e = (diff + off) / (1 + 4 * con) + (k ? 0.004 : 0.0);\n"
     "    if (e < best) { best = e; bv = v; }\n"
     "  }\n"
     "  out.write(float4(bv / 32, 1 - smoothstep(0.035, 0.09, best), 0), gid);\n"
     "}\n"
     "struct VOut { float4 pos [[position]]; };\n"
     "vertex VOut fg_detail_vs(uint vid [[vertex_id]]) {\n"
     "  VOut o; o.pos = float4(vid == 1 ? 3.0 : -1.0, vid == 2 ? 3.0 : -1.0, 0, 1); return o;\n"
     "}\n"
     "fragment float4 fg_detail_fs(VOut in [[stage_in]], float4 model [[color(0)]],\n"
     "                             texture2d<float> prev [[texture(0)]], texture2d<float> cur [[texture(1)]],\n"
     "                             texture2d<float> moves [[texture(2)]], constant MatchU &u [[buffer(0)]]) {\n"
     "  float2 at = in.pos.xy / u.full * u.small;\n"
     "  float trust = moves.sample(lin, at / u.small).z;\n"
     "  if (trust <= 0) return model;\n"
     "  float2 v = moves.read(min(uint2(at), uint2(moves.get_width(), moves.get_height()) - 1)).xy * 32 * u.full / u.small;\n"
     /* A whole pixel, so that nothing is filtered: a shift of half a pixel cannot be seen, a blur can. */
     "  int2 p = int2(in.pos.xy), top = int2(u.full) - 1;\n"
     "  float3 real = u.phase < 0.5\n"
     "    ? prev.read(uint2(clamp(p - int2(round(v * u.phase)), int2(0), top))).rgb\n"
     "    : cur.read(uint2(clamp(p + int2(round(v * (1 - u.phase))), int2(0), top))).rgb;\n"
     "  return float4(mix(model.rgb, real, trust), model.a);\n"
     "}\n";

struct match_u {
  float small[2], full[2];
  float phase, pad[3];
};

enum { SMALL, QUARTER, COARSE, FINE, AGREE, SELECT, KERNELS };

struct exevery_fg_detail {
  id<MTLComputePipelineState> kernel[KERNELS];
  id<MTLRenderPipelineState> draw;
  id<MTLTexture> small[FG_DETAIL_SLOTS], quarter[FG_DETAIL_SLOTS];
  id<MTLTexture> mid, mid_small, mid_quarter, coarse, fine, agreed, moves;
  int slots;
  float scale; /* drawable pixels per small pixel */
  struct match_u u;
};

static id<MTLTexture>
detail_texture(id<MTLDevice> device, MTLPixelFormat format, int w, int h) {
  MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                                                               width:MAX(w, 1)
                                                                              height:MAX(h, 1)
                                                                           mipmapped:NO];
  d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsageRenderTarget;
  d.storageMode = MTLStorageModePrivate;
  return [device newTextureWithDescriptor:d];
}

void
exevery_fg_detail_destroy(struct exevery_fg_detail *d) {
  if (!d)
    return;
  for (int i = 0; i < KERNELS; i++)
    [d->kernel[i] release];
  [d->draw release];
  for (int s = 0; s < d->slots; s++) {
    [d->small[s] release];
    [d->quarter[s] release];
  }
  [d->mid release];
  [d->mid_small release];
  [d->mid_quarter release];
  [d->coarse release];
  [d->fine release];
  [d->agreed release];
  [d->moves release];
  free(d);
}

struct exevery_fg_detail *
exevery_fg_detail_create(id<MTLDevice> device, MTLPixelFormat format, int width, int height, int slots) {
  if (slots < 1 || slots > FG_DETAIL_SLOTS)
    return NULL;
  struct exevery_fg_detail *d = calloc(1, sizeof(*d));
  if (!d)
    return NULL;
  d->slots = slots;
  d->scale = MAX(1.0f, sqrtf((float)width * height / FG_MATCH_PIXELS));
  int w = (int)ceilf(width / d->scale), h = (int)ceilf(height / d->scale);
  d->u = (struct match_u){.small = {w, h}, .full = {width, height}};

  static const char *const names[KERNELS] = {"fg_small", "fg_quarter", "fg_coarse", "fg_fine", "fg_agree", "fg_select"};
  bool good = true;
  @autoreleasepool {
    NSError *error = nil;
    id<MTLLibrary> lib = [[device newLibraryWithSource:detail_source options:nil error:&error] autorelease];
    good = lib != nil;
    for (int i = 0; i < KERNELS && good; i++) {
      id<MTLFunction> f = [[lib newFunctionWithName:@(names[i])] autorelease];
      d->kernel[i] = f ? [device newComputePipelineStateWithFunction:f error:&error] : nil;
      good = d->kernel[i] != nil;
    }
    if (good) {
      MTLRenderPipelineDescriptor *rp = [[[MTLRenderPipelineDescriptor alloc] init] autorelease];
      rp.vertexFunction = [[lib newFunctionWithName:@"fg_detail_vs"] autorelease];
      rp.fragmentFunction = [[lib newFunctionWithName:@"fg_detail_fs"] autorelease];
      rp.colorAttachments[0].pixelFormat = format;
      d->draw = [device newRenderPipelineStateWithDescriptor:rp error:&error];
      good = d->draw != nil;
    }
  }
  int qw = (w + 3) / 4, qh = (h + 3) / 4;
  for (int s = 0; s < slots && good; s++) {
    d->small[s] = detail_texture(device, MTLPixelFormatR8Unorm, w, h);
    d->quarter[s] = detail_texture(device, MTLPixelFormatR8Unorm, qw, qh);
    good = d->small[s] && d->quarter[s];
  }
  if (good) {
    d->mid = detail_texture(device, format, w, h);
    d->mid_small = detail_texture(device, MTLPixelFormatR8Unorm, w, h);
    d->mid_quarter = detail_texture(device, MTLPixelFormatR8Unorm, qw, qh);
    d->coarse = detail_texture(device, MTLPixelFormatRG16Float, (qw + 3) / 4, (qh + 3) / 4);
    d->fine = detail_texture(device, MTLPixelFormatRG16Float, (w + 7) / 8, (h + 7) / 8);
    d->agreed = detail_texture(device, MTLPixelFormatRG16Float, (w + 7) / 8, (h + 7) / 8);
    d->moves = detail_texture(device, MTLPixelFormatRGBA8Snorm, w, h);
    good = d->mid && d->mid_small && d->mid_quarter && d->coarse && d->fine && d->agreed && d->moves;
  }
  if (!good) {
    exevery_fg_detail_destroy(d);
    return NULL;
  }
  return d;
}

/* One kernel over the whole of its last texture. */
static void
detail_run(struct exevery_fg_detail *d, id<MTLComputeCommandEncoder> enc, int kernel, int count,
           const id<MTLTexture> *textures) {
  [enc setComputePipelineState:d->kernel[kernel]];
  for (int i = 0; i < count; i++)
    [enc setTexture:textures[i] atIndex:i];
  id<MTLTexture> out = textures[count - 1];
  [enc dispatchThreads:MTLSizeMake(out.width, out.height, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
}

void
exevery_fg_detail_input(struct exevery_fg_detail *d, id<MTLCommandBuffer> cb, id<MTLTexture> frame, int slot) {
  id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
  detail_run(d, enc, SMALL, 2, (id<MTLTexture>[]){frame, d->small[slot]});
  detail_run(d, enc, QUARTER, 2, (id<MTLTexture>[]){d->small[slot], d->quarter[slot]});
  [enc endEncoding];
}

void
exevery_fg_detail_match(struct exevery_fg_detail *d, id<MTLCommandBuffer> cb, const struct exevery_fg_plan *plan,
                        const struct exevery_fg_pipelines *pipelines, const id<MTLTexture> *y, const id<MTLTexture> *c,
                        int prev, int cur, float phase) {
  d->u.phase = phase;
  MTLRenderPassDescriptor *rp = [MTLRenderPassDescriptor renderPassDescriptor];
  rp.colorAttachments[0].texture = d->mid;
  rp.colorAttachments[0].loadAction = MTLLoadActionClear;
  rp.colorAttachments[0].storeAction = MTLStoreActionStore;
  id<MTLRenderCommandEncoder> draw = [cb renderCommandEncoderWithDescriptor:rp];
  exevery_fg_compose(draw, plan, pipelines, y, c, 1.0f / d->scale);
  [draw endEncoding];

  id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
  detail_run(d, enc, SMALL, 2, (id<MTLTexture>[]){d->mid, d->mid_small});
  detail_run(d, enc, QUARTER, 2, (id<MTLTexture>[]){d->mid_small, d->mid_quarter});
  [enc setBytes:&d->u length:sizeof(d->u) atIndex:0];
  detail_run(d, enc, COARSE, 4, (id<MTLTexture>[]){d->quarter[prev], d->quarter[cur], d->mid_quarter, d->coarse});
  detail_run(d, enc, FINE, 5, (id<MTLTexture>[]){d->small[prev], d->small[cur], d->mid_small, d->coarse, d->fine});
  detail_run(d, enc, AGREE, 5, (id<MTLTexture>[]){d->small[prev], d->small[cur], d->mid_small, d->fine, d->agreed});
  detail_run(d, enc, SELECT, 5, (id<MTLTexture>[]){d->small[prev], d->small[cur], d->mid_small, d->agreed, d->moves});
  [enc endEncoding];
}

void
exevery_fg_detail_draw(struct exevery_fg_detail *d, id<MTLRenderCommandEncoder> enc, id<MTLTexture> prev,
                       id<MTLTexture> cur) {
  [enc setRenderPipelineState:d->draw];
  [enc setFragmentTexture:prev atIndex:0];
  [enc setFragmentTexture:cur atIndex:1];
  [enc setFragmentTexture:d->moves atIndex:2];
  [enc setFragmentBytes:&d->u length:sizeof(d->u) atIndex:0];
  [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
}
