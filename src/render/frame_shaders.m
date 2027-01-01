/* Copyright 2026 Exevery */
#include "frame_policy.h"
#include "frame_detail.h"

#include <math.h>
#include <string.h>

/* The most pixels interpolated per frame; larger frames are scaled down to it. */
#define FG_WORK_PIXELS (1920.0f * 1080.0f)
#define FG_OVERLAP 64

/* VTLowLatencyFrameInterpolation's model initializes only up to 1280x720
   (921600 pixels; sides multiples of 16) on macOS 26.6: startSession reports
   success above that and every process call then fails with "Processor is not
   initialized". Larger frames are cut into overlapping tiles, and a tile size
   the model still refuses steps down to the next one. */
static const int fg_tile_limits[][2] = {{1280, 720}, {1024, 576}, {640, 368}};
#define FG_TILE_LIMIT_COUNT 3

static int
fg_round16(int v) {
  return (v + 15) & ~15;
}

/* Cuts one axis into the fewest tiles of at most max (a multiple of 16) that
   overlap by at least FG_OVERLAP. */
static int
fg_plan_axis(int full, int max, int *size, int *origin) {
  if (full <= max) {
    *size = fg_round16(full);
    origin[0] = 0;
    return 1;
  }
  int n = (full - FG_OVERLAP + (max - FG_OVERLAP) - 1) / (max - FG_OVERLAP);
  for (;; n++) {
    int s = fg_round16((full + (n - 1) * FG_OVERLAP + n - 1) / n);
    if (s <= max) {
      *size = s;
      break;
    }
  }
  if (n > 4)
    return 0;
  for (int i = 0; i < n; i++)
    origin[i] = (int)((double)i * (full - *size) / (n - 1) + 0.5);
  return n;
}

/* --------------------------------------------------------------- shaders */

static NSString *const fg_shader_source =
    @"#include <metal_stdlib>\n"
     "using namespace metal;\n"
     "constant float3 K = float3(0.2126, 0.7152, 0.0722);\n"
     "struct YuvU { int2 origin; int2 full; };\n"
     "kernel void fg_to_yuv(texture2d<float> src [[texture(0)]],\n"
     "                      texture2d<float, access::write> ty [[texture(1)]],\n"
     "                      texture2d<float, access::write> tc [[texture(2)]],\n"
     "                      constant YuvU &u [[buffer(0)]],\n"
     "                      uint2 gid [[thread_position_in_grid]]) {\n"
     "  if (gid.x >= tc.get_width() || gid.y >= tc.get_height()) return;\n"
     "  constexpr sampler lin(filter::linear, address::clamp_to_edge);\n"
     /* The model's picture is smaller than the frame: average what each of its
        pixels covers, or thin lines and letters come out broken. */
     "  float scale = float(src.get_width()) / u.full.x;\n"
     "  int n = scale <= 1.02 ? 1 : scale <= 2.5 ? 2 : 3;\n"
     "  float3 acc = 0;\n"
     "  for (uint j = 0; j < 2; j++) for (uint i = 0; i < 2; i++) {\n"
     "    uint2 l = gid * 2 + uint2(i, j);\n"
     "    int2 s = clamp(u.origin + int2(l), int2(0), u.full - 1);\n"
     "    float3 rgb = 0;\n"
     "    for (int b = 0; b < n; b++) for (int a = 0; a < n; a++)\n"
     "      rgb += saturate(src.sample(lin, (float2(s) + (float2(a, b) + 0.5) / n) / float2(u.full)).rgb);\n"
     "    rgb /= n * n;\n"
     "    ty.write(float4(16.0/255.0 + dot(rgb, K) * 219.0/255.0), l);\n"
     "    acc += rgb;\n"
     "  }\n"
     "  acc *= 0.25; float y = dot(acc, K);\n"
     "  tc.write(float4(128.0/255.0 + (acc.b - y) / 1.8556 * 224.0/255.0,\n"
     "                  128.0/255.0 + (acc.r - y) / 1.5748 * 224.0/255.0, 0, 0), gid);\n"
     "}\n"
     "struct TileU { float2 origin; float2 size; float4 ov; float2 full; float k; float pad; };\n"
     "struct VOut { float4 pos [[position]]; };\n"
     "vertex VOut fg_vs(uint vid [[vertex_id]], constant TileU &t [[buffer(0)]]) {\n"
     "  float2 c = float2((vid & 1) ? 1.0 : 0.0, (vid & 2) ? 1.0 : 0.0);\n"
     "  float2 p = mix(t.origin, min(t.origin + t.size, t.full), c);\n"
     "  VOut o; o.pos = float4(p.x / t.full.x * 2.0 - 1.0, 1.0 - p.y / t.full.y * 2.0, 0, 1);\n"
     "  return o;\n"
     "}\n"
     "fragment float4 fg_fs(VOut in [[stage_in]], constant TileU &t [[buffer(0)]],\n"
     "                      texture2d<float> ty [[texture(0)]], texture2d<float> tc [[texture(1)]],\n"
     "                      sampler s [[sampler(0)]]) {\n"
     "  float2 l = in.pos.xy / t.k - t.origin;\n"
     "  float wl = t.ov.x > 0 ? saturate(l.x / t.ov.x) : 1.0;\n"
     "  float wr = t.ov.y > 0 ? saturate((t.size.x - l.x) / t.ov.y) : 1.0;\n"
     "  float wt = t.ov.z > 0 ? saturate(l.y / t.ov.z) : 1.0;\n"
     "  float wb = t.ov.w > 0 ? saturate((t.size.y - l.y) / t.ov.w) : 1.0;\n"
     "  float w = min(wl, wr) * min(wt, wb);\n"
     "  float Y = (ty.sample(s, l / t.size).r - 16.0/255.0) * (255.0/219.0);\n"
     "  float2 C = (tc.sample(s, l / t.size).rg - 128.0/255.0) * (255.0/224.0);\n"
     "  float r = Y + 1.5748 * C.y, b = Y + 1.8556 * C.x;\n"
     "  float g = (Y - 0.2126 * r - 0.0722 * b) / 0.7152;\n"
     "  return float4(saturate(float3(r, g, b)) * w, w);\n"
     "}\n";

struct fg_yuv_u {
  int32_t origin[2];
  int32_t full[2];
};

struct fg_tile_u {
  float origin[2];
  float size[2];
  float ov[4];
  float full[2];
  float k; /* drawable pixels per work pixel */
  float pad;
};

_Static_assert(sizeof(struct fg_yuv_u) == sizeof(((struct exevery_fg_tile *)0)->conversion_parameters),
               "conversion parameter ABI");
_Static_assert(sizeof(struct fg_tile_u) == sizeof(((struct exevery_fg_tile *)0)->composition_parameters),
               "composition parameter ABI");

static enum exevery_fg_plan_result
fg_plan(struct exevery_fg_request request, unsigned attempt, int width, int height, struct exevery_fg_plan *out) {
  if (attempt >= FG_TILE_LIMIT_COUNT)
    return EXEVERY_FG_NO_MORE_PLANS;

  int sx[4], sy[4];
  int work_w = 0, work_h = 0, tile_w = 0, tile_h = 0, nx = 0, ny = 0;
  float budget = exevery_fg_request_budget(request);
  float scale = MAX(1.0f, sqrtf((float)width * height / (FG_WORK_PIXELS * budget)));
  for (; scale <= 4.0f; scale += 0.25f) {
    work_w = (int)ceilf(width / scale);
    work_h = (int)ceilf(height / scale);
    nx = fg_plan_axis(work_w, fg_tile_limits[attempt][0], &tile_w, sx);
    ny = fg_plan_axis(work_h, fg_tile_limits[attempt][1], &tile_h, sy);
    if (nx && ny)
      break;
  }
  if (!nx || !ny)
    return EXEVERY_FG_NO_PLAN;

  out->tile_count = nx * ny;
  out->tile_width = tile_w;
  out->tile_height = tile_h;
  out->work_width = work_w;
  out->work_height = work_h;
  out->session_frames = request.multiplier == 2 ? 1 : 2;
  out->has_next = attempt + 1 < FG_TILE_LIMIT_COUNT;
  for (int j = 0; j < ny; j++)
    for (int i = 0; i < nx; i++) {
      struct exevery_fg_tile *tile = &out->tiles[j * nx + i];
      struct fg_yuv_u conversion = {{sx[i], sy[j]}, {work_w, work_h}};
      struct fg_tile_u composition = {
          .origin = {sx[i], sy[j]}, .size = {tile_w, tile_h}, .full = {work_w, work_h}, .k = scale,
          .ov = {i > 0 ? (float)(sx[i - 1] + tile_w - sx[i]) : 0,
                 i < nx - 1 ? (float)(sx[i] + tile_w - sx[i + 1]) : 0,
                 j > 0 ? (float)(sy[j - 1] + tile_h - sy[j]) : 0,
                 j < ny - 1 ? (float)(sy[j] + tile_h - sy[j + 1]) : 0},
      };
      memcpy(tile->conversion_parameters, &conversion, sizeof(conversion));
      memcpy(tile->composition_parameters, &composition, sizeof(composition));
    }
  return EXEVERY_FG_PLANNED;
}

static bool
fg_build_pipelines(id<MTLDevice> device, MTLPixelFormat format, struct exevery_fg_pipelines *out) {
  NSError *error = nil;
  id<MTLLibrary> lib = [device newLibraryWithSource:fg_shader_source options:nil error:&error];
  if (!lib)
    return false;

  id<MTLFunction> kernel = [lib newFunctionWithName:@"fg_to_yuv"];
  id<MTLFunction> vertex = [lib newFunctionWithName:@"fg_vs"];
  id<MTLFunction> fragment = [lib newFunctionWithName:@"fg_fs"];
  id<MTLComputePipelineState> convert = [device newComputePipelineStateWithFunction:kernel error:&error];
  MTLRenderPipelineDescriptor *rp = [[MTLRenderPipelineDescriptor alloc] init];
  rp.vertexFunction = vertex;
  rp.fragmentFunction = fragment;
  rp.colorAttachments[0].pixelFormat = format;
  rp.colorAttachments[0].blendingEnabled = YES;
  rp.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorOne;
  rp.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOne;
  rp.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
  rp.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOne;
  id<MTLRenderPipelineState> compose = [device newRenderPipelineStateWithDescriptor:rp error:&error];
  [rp release];
  [kernel release];
  [vertex release];
  [fragment release];
  [lib release];

  if (!convert || !compose) {
    [convert release];
    [compose release];
    return false;
  }

  id<MTLSamplerState> sampler = out->sampler;
  if (!sampler) {
    MTLSamplerDescriptor *sd = [[MTLSamplerDescriptor alloc] init];
    sd.minFilter = MTLSamplerMinMagFilterLinear;
    sd.magFilter = MTLSamplerMinMagFilterLinear;
    sd.sAddressMode = MTLSamplerAddressModeClampToEdge;
    sd.tAddressMode = MTLSamplerAddressModeClampToEdge;
    sampler = [device newSamplerStateWithDescriptor:sd];
    [sd release];
  }
  if (!sampler) {
    [convert release];
    [compose release];
    return false;
  }
  [out->convert release];
  [out->compose release];
  *out = (struct exevery_fg_pipelines){.convert = convert, .compose = compose, .sampler = sampler};
  return true;
}

void
exevery_fg_compose(id<MTLRenderCommandEncoder> enc, const struct exevery_fg_plan *plan,
                   const struct exevery_fg_pipelines *pipelines, const id<MTLTexture> *y, const id<MTLTexture> *c,
                   float scale) {
  [enc setRenderPipelineState:pipelines->compose];
  [enc setFragmentSamplerState:pipelines->sampler atIndex:0];
  for (int t = 0; t < plan->tile_count; t++) {
    struct fg_tile_u tile;
    memcpy(&tile, plan->tiles[t].composition_parameters, sizeof(tile));
    tile.k *= scale;
    [enc setVertexBytes:&tile length:sizeof(tile) atIndex:0];
    [enc setFragmentBytes:&tile length:sizeof(tile) atIndex:0];
    [enc setFragmentTexture:y[t] atIndex:0];
    [enc setFragmentTexture:c[t] atIndex:1];
    [enc drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4];
  }
}

CGContextRef exevery_overlay_draw(const struct exevery_overlay_panel *);
void exevery_overlay_present(CALayer *, CGImageRef, CGRect);

__attribute__((visibility("default")))
const struct exevery_render_api *
exevery_render_api_v15(void) {
  static const struct exevery_render_api api = {
      .fg_create = exevery_fg_create,
      .fg_destroy = exevery_fg_destroy,
      .fg_set_multiplier = exevery_fg_set_multiplier,
      .fg_decide = exevery_fg_decide,
      .fg_account = exevery_fg_account,
      .fg_fail = exevery_fg_fail,
      .fg_plan = fg_plan,
      .fg_pipelines = fg_build_pipelines,
      .fg_compose = exevery_fg_compose,
      .fg_detail_create = exevery_fg_detail_create,
      .fg_detail_destroy = exevery_fg_detail_destroy,
      .fg_detail_input = exevery_fg_detail_input,
      .fg_detail_match = exevery_fg_detail_match,
      .fg_detail_draw = exevery_fg_detail_draw,
      .overlay_draw = exevery_overlay_draw,
      .overlay_present = exevery_overlay_present,
  };
  return &api;
}
