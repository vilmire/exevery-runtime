/* Copyright 2026 Exevery */
/*
 * Present capture: a picture of what a program presents, taken inside the
 * program, for development tools. It needs no screen recording permission.
 *
 * The folder is DXMT_CAPTURE_DIR, or "capture" beside DXMT_OVERLAY_CONFIG.
 * Touching <folder>/request asks every program presenting there for one
 * picture of each of up to four surfaces (known by size and format). The frame
 * is copied in the command buffer that presents it, then written to
 * <folder>/<pid>-<n>.png, with a line in <folder>/index.txt:
 *
 *   <file> pid=<pid> size=<w>x<h> format=<MTLPixelFormat> layer=<address>
 *
 * A request is answered once per program, keyed on the request file's
 * modification time; the requester deletes it. Nothing is read or written
 * without a request beyond a stat of the request file at most four times a
 * second.
 */
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>
#include <os/lock.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>
#include "exevery_render_abi.h"

static os_unfair_lock cap_lock = OS_UNFAIR_LOCK_INIT;
static NSString *cap_dir;
static bool cap_init_done;
static double cap_next_check;
static struct timespec cap_handled; /* the request time already answered */
static struct timespec cap_pending; /* a request being answered */
static double cap_pending_until;
static uint64_t cap_layers[4]; /* size and format of each surface answered */
static unsigned cap_layer_count, cap_seq;

static double
cap_now(void) {
  return CACurrentMediaTime();
}

static void
cap_init(NSString *directory) {
  cap_dir = [directory retain];
  /* Requests made before this program started are not for it; one made
     after it started but before its first present is. */
  struct kinfo_proc info;
  size_t size = sizeof(info);
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
  if (!sysctl(mib, 4, &info, &size, NULL, 0) && size == sizeof(info)) {
    cap_handled.tv_sec = info.kp_proc.p_starttime.tv_sec;
    cap_handled.tv_nsec = (long)info.kp_proc.p_starttime.tv_usec * 1000;
  } else {
    clock_gettime(CLOCK_REALTIME, &cap_handled);
  }
}

static float
cap_half(uint16_t h) {
  uint32_t sign = (h >> 15) & 1, exp = (h >> 10) & 0x1f, man = h & 0x3ff;
  float v;
  if (exp == 0) v = ldexpf((float)man, -24);
  else if (exp == 31) v = man ? 0.f : INFINITY;
  else v = ldexpf((float)(man | 0x400), (int)exp - 25);
  return sign ? -v : v;
}

static uint8_t
cap_unit(float v, bool encode_srgb) {
  if (!(v > 0.f)) return 0;
  if (v >= 1.f) return 255;
  if (encode_srgb) v = v <= 0.0031308f ? v * 12.92f : 1.055f * powf(v, 1.f / 2.4f) - 0.055f;
  return (uint8_t)lrintf(v * 255.f);
}

/* RGBA8 from the formats a DXMT swap chain presents; false for any other. */
static bool
cap_convert(MTLPixelFormat format, const uint8_t *src, size_t stride, size_t w, size_t h, uint8_t *dst) {
  for (size_t y = 0; y < h; ++y) {
    const uint8_t *row = src + y * stride;
    uint8_t *out = dst + y * w * 4;
    for (size_t x = 0; x < w; ++x, out += 4) {
      switch (format) {
      case MTLPixelFormatBGRA8Unorm:
      case MTLPixelFormatBGRA8Unorm_sRGB:
        out[0] = row[x * 4 + 2]; out[1] = row[x * 4 + 1]; out[2] = row[x * 4 + 0]; out[3] = 255;
        break;
      case MTLPixelFormatRGBA8Unorm:
      case MTLPixelFormatRGBA8Unorm_sRGB:
        out[0] = row[x * 4 + 0]; out[1] = row[x * 4 + 1]; out[2] = row[x * 4 + 2]; out[3] = 255;
        break;
      case MTLPixelFormatRGB10A2Unorm:
      case MTLPixelFormatBGR10A2Unorm: {
        uint32_t p = ((const uint32_t *)row)[x];
        uint32_t a = p & 0x3ff, b = (p >> 10) & 0x3ff, c = (p >> 20) & 0x3ff;
        bool rgb = format == MTLPixelFormatRGB10A2Unorm;
        out[0] = (uint8_t)((rgb ? a : c) >> 2); out[1] = (uint8_t)(b >> 2); out[2] = (uint8_t)((rgb ? c : a) >> 2);
        out[3] = 255;
        break;
      }
      case MTLPixelFormatRGBA16Float: {
        const uint16_t *p = (const uint16_t *)row + x * 4;
        /* A float swap chain holds linear values; encode them as sRGB. */
        out[0] = cap_unit(cap_half(p[0]), true); out[1] = cap_unit(cap_half(p[1]), true);
        out[2] = cap_unit(cap_half(p[2]), true); out[3] = 255;
        break;
      }
      default:
        return false;
      }
    }
  }
  return true;
}

static void
cap_write(id<MTLTexture> copy, unsigned seq, void *layer) {
  @autoreleasepool {
    size_t w = copy.width, h = copy.height;
    MTLPixelFormat format = copy.pixelFormat;
    size_t bpp = format == MTLPixelFormatRGBA16Float ? 8 : 4;
    uint8_t *raw = malloc(w * h * bpp), *rgba = malloc(w * h * 4);
    if (!raw || !rgba) { free(raw); free(rgba); return; }
    [copy getBytes:raw bytesPerRow:w * bpp fromRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0];
    NSString *name = [NSString stringWithFormat:@"%d-%u.png", (int)getpid(), seq];
    if (cap_convert(format, raw, w * bpp, w, h, rgba)) {
      unsigned char *planes[1] = {rgba};
      NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:planes pixelsWide:(NSInteger)w
          pixelsHigh:(NSInteger)h bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
          colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:(NSInteger)(w * 4) bitsPerPixel:32];
      NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
      NSString *path = [cap_dir stringByAppendingPathComponent:name];
      if (png && [png writeToFile:path atomically:YES]) {
        NSString *line = [NSString stringWithFormat:@"%@ pid=%d size=%zux%zu format=%lu layer=%p\n", name,
            (int)getpid(), w, h, (unsigned long)format, layer];
        FILE *f = fopen([[cap_dir stringByAppendingPathComponent:@"index.txt"] fileSystemRepresentation], "a");
        if (f) { fputs(line.UTF8String, f); fclose(f); }
      }
      [rep release];
    } else {
      fprintf(stderr, "dxmt-capture: pixel format %lu is not supported\n", (unsigned long)format);
    }
    free(raw);
    free(rgba);
  }
}

__attribute__((visibility("default"))) void
exevery_capture_present_v1(id<MTLCommandBuffer> cmdbuf, id drawable, NSString *directory) {
  if (!cmdbuf || ![drawable respondsToSelector:@selector(texture)])
    return;
  double now = cap_now();
  id<MTLTexture> source = nil;
  void *layer = NULL;
  unsigned seq = 0;
  os_unfair_lock_lock(&cap_lock);
  if (!cap_init_done) { cap_init_done = true; cap_init(directory); }
  if (!cap_dir) { os_unfair_lock_unlock(&cap_lock); return; }
  if (cap_pending_until && now > cap_pending_until) {
    /* A request is answered for the layers that presented within a second. */
    cap_handled = cap_pending; cap_pending_until = 0; cap_layer_count = 0;
  }
  if (!cap_pending_until && now >= cap_next_check) {
    cap_next_check = now + 0.25;
    struct stat st;
    NSString *request = [cap_dir stringByAppendingPathComponent:@"request"];
    if (!stat(request.fileSystemRepresentation, &st) &&
        (st.st_mtimespec.tv_sec > cap_handled.tv_sec ||
         (st.st_mtimespec.tv_sec == cap_handled.tv_sec && st.st_mtimespec.tv_nsec > cap_handled.tv_nsec))) {
      cap_pending = st.st_mtimespec; cap_pending_until = now + 1.0; cap_layer_count = 0;
    }
  }
  if (cap_pending_until) {
    /* One picture per surface: a swap chain's drawables, and the stand-ins
       frame generation hands out, change every frame, so a surface is
       known by its size and format. */
    id<MTLTexture> texture = [(id<CAMetalDrawable>)drawable texture];
    layer = [drawable respondsToSelector:@selector(layer)] ? (void *)[(id<CAMetalDrawable>)drawable layer] : NULL;
    uint64_t key = texture ? ((uint64_t)texture.width << 40) | ((uint64_t)texture.height << 16) | (uint64_t)texture.pixelFormat : 0;
    bool seen = !key;
    for (unsigned i = 0; i < cap_layer_count; ++i) seen |= cap_layers[i] == key;
    if (!seen && cap_layer_count < 4) {
      cap_layers[cap_layer_count++] = key;
      source = texture;
      seq = ++cap_seq;
    }
  }
  os_unfair_lock_unlock(&cap_lock);
  if (!source || source.framebufferOnly || source.textureType != MTLTextureType2D)
    return;
  MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:source.pixelFormat
      width:source.width height:source.height mipmapped:NO];
  desc.storageMode = MTLStorageModeShared;
  desc.usage = MTLTextureUsageShaderRead;
  id<MTLTexture> copy = [source.device newTextureWithDescriptor:desc];
  if (!copy)
    return;
  id<MTLBlitCommandEncoder> blit = [cmdbuf blitCommandEncoder];
  if (!blit) { [copy release]; return; }
  [blit copyFromTexture:source toTexture:copy];
  [blit endEncoding];
  [[NSFileManager defaultManager] createDirectoryAtPath:cap_dir withIntermediateDirectories:YES attributes:nil error:nil];
  [cmdbuf addCompletedHandler:^(id<MTLCommandBuffer> done) {
    if (done.status == MTLCommandBufferStatusCompleted)
      dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        cap_write(copy, seq, layer);
        [copy release];
      });
    else
      [copy release];
  }];
}
