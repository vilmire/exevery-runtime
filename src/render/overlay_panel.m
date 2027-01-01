/* Copyright 2026 Exevery */
#import <Cocoa/Cocoa.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <math.h>
#include <os/lock.h>
#include <unistd.h>
#include "exevery_render_abi.h"
#include "overlay_strings.h"

__attribute__((visibility("hidden")))
@interface ExeveryOverlayLayerState : NSObject {
@public
  CGImageRef image;
  CGRect frame;
  bool scheduled;
  CALayer *panel;
}
@end

@implementation ExeveryOverlayLayerState
- (void)dealloc {
  if (image)
    CGImageRelease(image);
  [panel release];
  [super dealloc];
}
@end

void
exevery_overlay_present(CALayer *layer, CGImageRef image, CGRect frame) {
  static char state_key;
  @synchronized(layer) {
    ExeveryOverlayLayerState *state = objc_getAssociatedObject(layer, &state_key);
    if (!state) {
      if (!image)
        return;
      state = [[ExeveryOverlayLayerState alloc] init];
      objc_setAssociatedObject(layer, &state_key, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      [state release];
    }
    if (state->image == image && (!image || CGRectEqualToRect(state->frame, frame)))
      return;
    if (image)
      CGImageRetain(image);
    if (state->image)
      CGImageRelease(state->image);
    state->image = image;
    state->frame = frame;
    if (state->scheduled)
      return;
    state->scheduled = true;
    dispatch_async(dispatch_get_main_queue(), ^{
      CGImageRef latest;
      CGRect rect;
      @synchronized(layer) {
        latest = state->image ? CGImageRetain(state->image) : NULL;
        rect = state->frame;
        state->scheduled = false;
      }
      [CATransaction begin];
      [CATransaction setDisableActions:YES];
      if (latest) {
        if (!state->panel) {
          state->panel = [[CALayer alloc] init];
          state->panel.anchorPoint = CGPointZero;
          state->panel.zPosition = 1000000;
        }
        if (state->panel.superlayer != layer)
          [layer addSublayer:state->panel];
        state->panel.frame = rect;
        state->panel.contents = (id)latest;
        state->panel.hidden = NO;
        CGImageRelease(latest);
      } else {
        state->panel.hidden = YES;
        state->panel.contents = nil;
      }
      [CATransaction commit];
    });
  }
}

#define OV_STRING_ID(id, ...) OV_S_##id,
enum { OV_STRINGS(OV_STRING_ID) OV_N_STRINGS };
#define OV_STRING_TEXT(id, ...) {__VA_ARGS__},
static const char *const ov_strings[OV_N_STRINGS][OV_N_LOCALES] = {OV_STRINGS(OV_STRING_TEXT)};
static NSString *const ov_locales[OV_N_LOCALES] = {@"en", @"ko", @"ja", @"zh-Hans", @"zh-Hant",
                                                   @"de", @"fr", @"es", @"pt",      @"ru"};

/* The language of the app that launched the game, else of the Mac. */
static int
ov_locale(void) {
  static int locale;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    const char *set = getenv("EXEVERY_UI_LOCALE");
    NSArray *want = set && *set ? @[ [NSString stringWithUTF8String:set] ?: @"en" ] : [NSLocale preferredLanguages];
    for (NSString *name in want) {
      if ([name hasPrefix:@"zh"]) {
        bool hant = [name containsString:@"Hant"] || [name containsString:@"TW"] || [name containsString:@"HK"] ||
                    [name containsString:@"MO"];
        locale = hant ? 4 : 3;
        return;
      }
      for (int i = 0; i < OV_N_LOCALES; i++)
        if ([name hasPrefix:ov_locales[i]]) {
          locale = i;
          return;
        }
    }
  });
  return locale;
}

static NSString *
ov_str(int id) {
  return [NSString stringWithUTF8String:ov_strings[id][ov_locale()]];
}
#define S(id) ov_str(OV_S_##id)

static const int ov_corner_names[] = {OV_S_TOP_LEFT, OV_S_TOP_RIGHT, OV_S_BOTTOM_LEFT, OV_S_BOTTOM_RIGHT};
static const int ov_size_names[] = {OV_S_SMALL, OV_S_MEDIUM, OV_S_LARGE};
static const char *const ov_mfx_scales[] = {"1.25", "1.5", "1.75", "2.0"};
static const struct {
  int bit;
  int label; /* an OV_S_ id, or -1 for MetalFX, the same in every language */
} ov_items[] = {
    {OV_ITEM_FPS, OV_S_FRAME_RATE}, {OV_ITEM_GRAPH, OV_S_GRAPH}, {OV_ITEM_TIMES, OV_S_TIMES},
    {OV_ITEM_METALFX, -1},          {OV_ITEM_FG, OV_S_FG},       {OV_ITEM_LOAD, OV_S_LOAD},
    {OV_ITEM_ENGINE, OV_S_ENGINE},
};

/* -------------------------------------------------------- drawing helpers */

/* Everything below draws in a bitmap of height ov_canvas_h with y measured
   from the top, the way the panel is laid out. */
static _Thread_local CGFloat ov_canvas_h;

static NSColor *
ov_rgb(double r, double g, double b, double a) {
  return [NSColor colorWithSRGBRed:r green:g blue:b alpha:a];
}
#define OV_GREEN ov_rgb(0.46, 0.91, 0.64, 1)
#define OV_PANEL(a) ov_rgb(0.045, 0.061, 0.078, (a))
#define OV_EDGE ov_rgb(0.78, 0.86, 0.94, 0.15)
#define OV_AMBER ov_rgb(1.0, 0.73, 0.27, 1)
#define OV_RED ov_rgb(1.0, 0.38, 0.35, 1)
#define OV_LABEL [NSColor colorWithWhite:1 alpha:0.58]
#define OV_VALUE [NSColor colorWithWhite:1 alpha:0.96]
#define OV_DIM [NSColor colorWithWhite:1 alpha:0.38]

static CTLineRef
ov_line(NSString *t, NSFont *f, NSColor *c) {
  NSDictionary *at = @{
    NSFontAttributeName : f,
    NSForegroundColorAttributeName : c,
    /* picks the Chinese or Japanese shape of a shared character */
    (id)kCTLanguageAttributeName : ov_locales[ov_locale()]
  };
  return CTLineCreateWithAttributedString(
      (CFAttributedStringRef)[[[NSAttributedString alloc] initWithString:t attributes:at] autorelease]);
}

static CGFloat
ov_text_w(NSString *t, NSFont *f) {
  CTLineRef line = ov_line(t, f, OV_VALUE);
  CGFloat w = ceil(CTLineGetTypographicBounds(line, NULL, NULL, NULL));
  CFRelease(line);
  return w;
}

/* The font, smaller when the text is wider than the room for it. */
static NSFont *
ov_fit(NSString *t, NSFont *f, CGFloat room) {
  CGFloat w = ov_text_w(t, f);
  return w <= room || w <= 0 ? f : [NSFont fontWithDescriptor:f.fontDescriptor size:f.pointSize * MAX(0.6, room / w)];
}

/* Text with the top of the font's own line at `top`, whatever font stands in
   for the letters it lacks; right-aligned to x when `right`. */
static void
ov_text(NSString *t, CGFloat x, CGFloat top, NSFont *f, NSColor *c, bool right) {
  CTLineRef line = ov_line(t, f, c);
  CGFloat w = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
  CGContextRef ctx = [[NSGraphicsContext currentContext] CGContext];
  CGContextSetTextMatrix(ctx, CGAffineTransformIdentity);
  CGContextSetTextPosition(ctx, right ? x - w : x, ov_canvas_h - top - f.ascender);
  CTLineDraw(line, ctx);
  CFRelease(line);
}

static void
ov_round_rect(CGFloat x, CGFloat top, CGFloat w, CGFloat h, CGFloat radius, NSColor *fill, NSColor *stroke) {
  NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, ov_canvas_h - top - h, w, h)
                                                       xRadius:radius
                                                       yRadius:radius];
  [fill setFill];
  [path fill];
  if (stroke) {
    [stroke setStroke];
    path.lineWidth = MAX(1.0, radius / 6);
    [path stroke];
  }
}

static NSColor *
ov_fps_color(double fps) {
  if (fps <= 0) return OV_DIM;
  return fps >= 55 ? OV_GREEN : fps >= 30 ? OV_AMBER : OV_RED;
}

struct ov_fonts {
  CGFloat b;
  NSFont *mono, *big, *small, *title, *label; /* label: beside mono on one line */
};

static struct ov_fonts
ov_fonts_for(CGFloat b) {
  struct ov_fonts f;
  f.b = b;
  f.mono = [NSFont monospacedDigitSystemFontOfSize:b weight:NSFontWeightSemibold];
  f.big = [NSFont monospacedDigitSystemFontOfSize:b * 2.3 weight:NSFontWeightBold];
  f.small = [NSFont monospacedDigitSystemFontOfSize:b * 0.82 weight:NSFontWeightMedium];
  f.label = [NSFont monospacedDigitSystemFontOfSize:b weight:NSFontWeightRegular];
  f.title = [NSFont systemFontOfSize:b * 1.05 weight:NSFontWeightBold];
  return f;
}

/* ------------------------------------------------------------- the panel */

static NSString *
ov_engine_short(const char *device, const char *api, const char *renderer) {
  const char *rt = getenv("EXEVERY_METAL_RUNTIME_DIR");
  /* the bundle directory's name, shortened to what follows its last dash */
  const char *dir = rt ? strrchr(rt, '/') : NULL, *rev = dir ? strrchr(dir, '-') : NULL;
  const char *shown = rev && rev[1] ? rev + 1 : dir && dir[1] ? dir + 1 : "?";
  if (!renderer)
    renderer = "DXMT";
  bool both = api && strcmp(api, renderer);
  return [NSString stringWithFormat:@"%s  /  %s%s%s  /  FEX %s", device ? device : "Metal", both ? api : "",
                                    both ? " " : "", renderer, shown];
}

#define OV_ROW 1.45 /* row height, in units of the base font size */

static NSString *
ov_latency_text(int status) {
  static const int labels[] = {OV_S_UNAVAILABLE, OV_S_ACTIVE, OV_S_COVERED, OV_S_DISPLAY, OV_S_SLOW,
                               OV_S_WAITING, OV_S_OFF, OV_S_INACTIVE, OV_S_CAPTURE, OV_S_WINDOWED, OV_S_FAILED};
  return ov_str(labels[status >= 0 && status <= 10 ? status : 0]);
}

/* Height of the full panel for the rows that are on. */
static CGFloat
ov_full_height(CGFloat b, int items, unsigned mac_mask) {
  CGFloat h = b * 0.8 * 2;
  int rows = __builtin_popcount(mac_mask);
  if (items & OV_ITEM_FPS)
    h += b * 3.15;
  else if (items & OV_ITEM_TIMES)
    rows += 2;
  if (items & OV_ITEM_GRAPH)
    h += b * (3.2 + OV_ROW);
  rows += ((items & OV_ITEM_METALFX) ? 3 : 0) + !!(items & OV_ITEM_FG) + ((items & OV_ITEM_LOAD) ? 2 : 0);
  h += rows * b * OV_ROW;
  if (items & OV_ITEM_ENGINE)
    h += b * 1.65;
  return ceil(MAX(h, b * 2));
}

static void
ov_row(struct ov_fonts *f, CGFloat lx, CGFloat rx, CGFloat *y, NSString *label, NSString *value, NSColor *dot) {
  ov_text(label, lx, *y + f->b * 0.1, f->small, OV_LABEL, false);
  NSFont *vf = ov_fit(value, f->mono, rx - lx - ov_text_w(label, f->small) - f->b * (dot ? 1.6 : 0.6));
  ov_text(value, rx, *y, vf, OV_VALUE, true);
  if (dot) {
    CGFloat d = f->b * 0.5;
    ov_round_rect(rx - ov_text_w(value, vf) - d * 1.7, *y + f->b * 0.36, d, d, d / 2, dot, nil);
  }
  *y += f->b * OV_ROW;
}

static void
ov_bar(struct ov_fonts *f, CGFloat lx, CGFloat rx, CGFloat *y, NSString *label, double pct) {
  double frac = MAX(0.0, pct / 100.0);
  CGFloat b = f->b;
  ov_text(label, lx, *y + b * 0.1, f->small, OV_LABEL, false);
  NSString *v = pct >= 0 ? [NSString stringWithFormat:@"%.0f%%", pct] : @"–";
  ov_text(v, rx, *y, f->mono, OV_VALUE, true);
  CGFloat bx = lx + b * 2.7, bw = rx - bx - b * 4.0, bh = MAX(2, b * 0.24);
  ov_round_rect(bx, *y + b * 0.5, bw, bh, bh / 2, [NSColor colorWithWhite:1 alpha:0.13], nil);
  if (frac > 0)
    ov_round_rect(bx, *y + b * 0.5, MAX(bh, bw * MIN(frac, 1)), bh, bh / 2,
                  frac > 0.9 ? OV_AMBER : [NSColor colorWithWhite:1 alpha:0.82], nil);
  *y += b * OV_ROW;
}

static void
ov_graph(struct ov_fonts *f, CGFloat x, CGFloat top, CGFloat w, CGFloat h, const struct exevery_overlay_panel *v) {
  CGFloat b = f->b;
  double guide_ms = v->guide_ms > 0 ? v->guide_ms : 1000.0 / 60;
  double maxv = MAX(2 * guide_ms, MIN(v->peak_ms * 1.15, 120));
  NSString *target = [NSString stringWithFormat:@"%@%.*f ms · %.1fs",
                       v->adaptive ? @"≈" : @"", guide_ms < 100, guide_ms, v->mean_ms * v->n_gaps / 1000];
  NSString *tail = v->n_gaps ? [NSString stringWithFormat:@"P99 %.*f  ↑%.*f ms · %@ %u",
                                  v->p99_ms < 100, v->p99_ms, v->peak_ms < 100, v->peak_ms, S(HITCHES), v->hitches] : @"P99 –";
  if (ov_text_w(target, ov_fit(target, f->small, w * 0.30)) +
      ov_text_w(tail, ov_fit(tail, f->small, w * 0.68)) + 4 >= w)
    target = [NSString stringWithFormat:@"%@%.*f ms", v->adaptive ? @"≈" : @"", guide_ms < 100, guide_ms];
  if (v->n_gaps && ov_text_w(target, ov_fit(target, f->small, w * 0.30)) +
      ov_text_w(tail, ov_fit(tail, f->small, w * 0.68)) + 2 >= w)
    tail = [NSString stringWithFormat:@"P99 %.0f ↑%.0f ms · %@ %u", v->p99_ms, v->peak_ms, S(HITCHES), v->hitches];
  ov_text(target, x, top, ov_fit(target, f->small, w * 0.30), OV_LABEL, false);
  ov_text(tail, x + w, top, ov_fit(tail, f->small, w * 0.68), OV_VALUE, true);
  top += b * OV_ROW;
  ov_round_rect(x, top, w, h, b * 0.15, [NSColor colorWithWhite:1 alpha:0.035], nil);
  CGFloat gy = top + h - h * guide_ms / maxv;
  NSBezierPath *guide = [NSBezierPath bezierPath];
  [guide moveToPoint:NSMakePoint(x, ov_canvas_h - gy)];
  [guide lineToPoint:NSMakePoint(x + w, ov_canvas_h - gy)];
  CGFloat dash[2] = {b * 0.25, b * 0.25};
  [guide setLineDash:dash count:2 phase:0];
  guide.lineWidth = 1;
  [[NSColor colorWithWhite:1 alpha:0.22] setStroke];
  [guide stroke];
  if (v->n_gaps < 2)
    return;
  NSBezierPath *line = [NSBezierPath bezierPath];
  for (unsigned i = 0; i < v->n_gaps; i++) {
    CGFloat px = x + w * i / (v->n_gaps - 1);
    CGFloat py = top + h - h * MIN(v->gaps_ms[v->n_gaps - 1 - i], maxv) / maxv;
    if (i == 0)
      [line moveToPoint:NSMakePoint(px, ov_canvas_h - py)];
    else
      [line lineToPoint:NSMakePoint(px, ov_canvas_h - py)];
  }
  line.lineWidth = MAX(1.2, b * 0.11);
  line.lineJoinStyle = NSLineJoinStyleRound;
  [ov_fps_color(v->mean_ms > 0 ? 1000 / v->mean_ms : 0) setStroke];
  [line stroke];
}

static NSString *
ov_size_text(int w, int h) {
  return w > 0 && h > 0 ? [NSString stringWithFormat:@"%d×%d", w, h] : @"–";
}

/* Only the settings bits select rows. A missing or expired reading
   leaves the row in place so the panel does not jump when sensors disappear. */
static NSString *
ov_mac_label(int i) {
  static const int names[] = {OV_S_MAC_TEMP, OV_S_MAC_CLOCK, OV_S_MAC_POWER, OV_S_MAC_RAM, OV_S_MAC_HEAT,
                              OV_S_MAC_CPU_CLOCK, OV_S_MAC_CPU_POWER, OV_S_MAC_GPU_MEMORY, OV_S_MAC_SWAP, OV_S_MAC_PRESSURE};
  return ov_str(names[i]);
}

static NSString *
ov_mac_number(unsigned value, double divisor) {
  return value ? [NSString stringWithFormat:@"%.1f", (value - 1) / divisor] : @"–";
}

static NSString *
ov_mac_value(int i, const struct exevery_overlay_panel *v) {
  uint64_t data = v->mac_sample, processor = v->mac_processor, memory = v->mac_memory;
  unsigned cpu = data & 255, gpu = (data >> 8) & 255, mhz = (data >> 16) & 8191;
  unsigned power = (data >> 29) & 4095, ram = (data >> 41) & 131071, heat = (data >> 58) & 7;
  switch (i) {
  case 0:
    return [NSString stringWithFormat:@"%@ / %@ °C", cpu ? @(cpu) : @"–", gpu ? @(gpu) : @"–"];
  case 1:
    return mhz ? [NSString stringWithFormat:@"%u MHz", mhz] : @"–";
  case 2:
    return power ? [NSString stringWithFormat:@"%.1f W", (power - 1) / 10.0] : @"–";
  case 3:
    return ram ? [NSString stringWithFormat:@"%.1f GiB", ram / 64.0] : @"–";
  case 4:
    return heat == 1 ? S(MAC_NOMINAL) : heat == 2 ? S(MAC_FAIR) :
           heat == 3 ? S(MAC_SERIOUS) : heat == 4 ? S(MAC_CRITICAL) : @"–";
  case 5: {
    unsigned p = processor & 8191, e = (processor >> 13) & 8191;
    return [NSString stringWithFormat:@"%@ / %@ MHz", p ? @(p) : @"–", e ? @(e) : @"–"];
  }
  case 6:
    return [NSString stringWithFormat:@"%@ / %@ W", ov_mac_number((processor >> 26) & 4095, 10),
                                ov_mac_number((processor >> 38) & 4095, 10)];
  case 7:
    return [NSString stringWithFormat:@"%@ GiB", ov_mac_number(memory & 131071, 64)];
  case 8:
    return [NSString stringWithFormat:@"%@ / %@ GiB", ov_mac_number((memory >> 17) & 131071, 64),
                                ov_mac_number((memory >> 34) & 131071, 64)];
  case 9: {
    unsigned percent = (memory >> 51) & 127;
    return percent && percent <= 101 ? [NSString stringWithFormat:@"%u%%", percent - 1] : @"–";
  }
  default:
    return @"–";
  }
}

static void
ov_draw_full(struct ov_fonts *f, CGFloat x, CGFloat top, CGFloat w, int items, double bg, const struct exevery_overlay_panel *v) {
  CGFloat b = f->b, h = ov_full_height(b, items, v->mac_mask);
  ov_round_rect(x, top, w, h, b * 0.42, OV_PANEL(bg), OV_EDGE);
  CGFloat lx = x + b * 0.9, rx = x + w - b * 0.9, y = top + b * 0.8;
  /* Keep telemetry in a stable layout across all UI languages. */
  if (items & OV_ITEM_FPS) {
    NSString *fps = [NSString stringWithFormat:@"%.0f", v->shown];
    CGFloat split = lx + b * 7.2;
    NSFont *large = ov_fit(fps, f->big, b * 5.0);
    ov_text(fps, lx, y - b * 0.16, large, OV_VALUE, false);
    CGFloat beside = lx + ov_text_w(fps, large) + b * 0.28;
    ov_text(@"FPS", beside, y + b * 1.24, f->small, ov_fps_color(v->shown), false);
    if (v->api) { /* above the unit, so it is there whatever else is */
      NSString *api = @(v->api);
      ov_text(api, beside, y + b * 0.18, ov_fit(api, f->small, split - beside), OV_LABEL, false);
    }
    NSString *render = [NSString stringWithFormat:@"Render  %.0f FPS", v->rendered];
    ov_text(render, rx, y + ((items & OV_ITEM_TIMES) ? b * 0.12 : b * 0.68),
            ov_fit(render, f->mono, rx - split), OV_VALUE, true);
    if (items & OV_ITEM_TIMES) {
      NSString *times = [NSString stringWithFormat:@"%.1f ms   /   1%% low %.0f", v->mean_ms, v->low];
      ov_text(times, rx, y + b * 1.53, ov_fit(times, f->small, rx - split), OV_LABEL, true);
    }
    y += b * 3.15;
  } else if (items & OV_ITEM_TIMES) {
    ov_row(f, lx, rx, &y, @"Frame time", [NSString stringWithFormat:@"%.1f ms", v->mean_ms], nil);
    ov_row(f, lx, rx, &y, @"1% low", [NSString stringWithFormat:@"%.0f FPS", v->low], nil);
  }
  if (items & OV_ITEM_GRAPH) {
    ov_graph(f, lx, y, rx - lx, b * 2.6, v);
    y += b * (3.2 + OV_ROW);
  }
  if (items & OV_ITEM_METALFX) {
    /* One row a step, so that two steps never share a name: the picture the
       game hands over, what its own upscaler made that from, and the size it
       is brought to. */
    bool fitted = v->fit.on || (v->picture_w > 0 && v->output_w > v->picture_w);
    ov_row(f, lx, rx, &y, S(RESOLUTION), ov_size_text(v->picture_w, v->picture_h), nil);
    ov_row(f, lx, rx, &y, S(UPSCALING),
           v->upscale.on ? [NSString stringWithFormat:@"%@ → %@", ov_size_text(v->upscale.in_w, v->upscale.in_h),
                                                      ov_size_text(v->upscale.out_w, v->upscale.out_h)]
                         : S(OFF),
           v->upscale.on ? OV_GREEN : OV_DIM);
    ov_row(f, lx, rx, &y, S(FIT),
           fitted ? [NSString stringWithFormat:@"→ %@", ov_size_text(v->output_w, v->output_h)] : S(OFF),
           fitted ? OV_GREEN : OV_DIM);
  }
  if (items & OV_ITEM_FG) {
    NSString *t;
    NSColor *dot;
    int fs = v->fg_state;
    NSString *want = v->fg_requested == 1 ? @"Auto" : [NSString stringWithFormat:@"%d×", v->fg_requested];
    if (v->fg_unavailable) {
      t = S(UNAVAILABLE);
      dot = OV_DIM;
    } else if (v->fg_requested < 1) {
      t = S(OFF);
      dot = OV_DIM;
    } else if (fs == DXMT_FG_FAILED) {
      t = [NSString stringWithFormat:@"%@ · %@", want, S(FG_FAILED)];
      dot = OV_RED;
    } else if (fs == DXMT_FG_TOO_SLOW) {
      t = [NSString stringWithFormat:@"%@ · %@", want, S(FG_SLOW)];
      dot = OV_RED;
    } else if (fs == DXMT_FG_GAME) {
      t = S(FG_GAME);
      dot = OV_GREEN;
    } else if (fs != DXMT_FG_RUNNING) {
      t = [NSString stringWithFormat:@"%@ · %@", want, S(FG_START)];
      dot = OV_AMBER;
    } else if (v->fg_requested == 1) {
      /* Auto fills to the display; how much it adds shows in shown vs rendered. */
      t = v->fg_inserting ? [NSString stringWithFormat:@"%@ · %d×", S(AUTO), v->fg_current] : S(FG_IDLE);
      dot = OV_GREEN;
    } else if (v->fg_current < 2) {
      t = [NSString stringWithFormat:@"%@ · %@", want, S(FG_PAUSED)];
      dot = OV_AMBER;
    } else if (v->fg_current != v->fg_requested) {
      t = [NSString stringWithFormat:@"%d× / %d×", v->fg_current, v->fg_requested];
      dot = OV_AMBER;
    } else {
      t = [NSString stringWithFormat:@"%d×", v->fg_current];
      dot = OV_GREEN;
    }
    ov_row(f, lx, rx, &y, @"Frame Gen", t, dot);
  }
  if (items & OV_ITEM_LOAD) {
    long ncpu = MAX(1, sysconf(_SC_NPROCESSORS_ONLN));
    /* Use the same whole-machine scale for the number and its bar. */
    double cpu = v->cpu < 0 ? -1 : MIN(v->cpu / ncpu, 100.0);
    ov_bar(f, lx, rx, &y, @"CPU", cpu);
    ov_bar(f, lx, rx, &y, @"GPU", v->gpu);
  }
  if (v->mac_mask) {
    static NSString *const names[] = {@"CPU / GPU", @"GPU MHz", @"GPU W", @"RAM", @"Thermal",
                                       @"CPU P/E", @"CPU/SoC", @"GPU Mem", @"Swap/Comp", nil};
    for (int i = 0; i < OV_MAC_ROWS; ++i)
      if (v->mac_mask & (1u << i))
        ov_row(f, lx, rx, &y, names[i] ?: ov_mac_label(i), ov_mac_value(i, v), nil);
  }
  if (items & OV_ITEM_ENGINE) {
    NSString *engine = ov_engine_short(v->device_name, v->api, v->renderer);
    if (v->latency_state)
      engine = [NSString stringWithFormat:@"%@ · %@ %@", engine, S(LATENCY), v->latency_state == 1 ? @"✓" : @"–"];
    if (items & ~OV_ITEM_ENGINE)
      ov_round_rect(lx, y + b * 0.12, rx - lx, 1, 0, OV_EDGE, nil);
    ov_text(engine, lx, y + b * 0.57, ov_fit(engine, f->small, rx - lx), OV_LABEL, false);
  }
}

/* The one-line summary: one size of letters, every value beside its name. A
   value's slot is as wide as the most digits it had in the last seconds, so
   nothing moves when a digit comes and goes, and no empty digit is left in
   front of it. A part is there because of a setting, never because of a value. */
struct ov_part {
  NSString *before, *value, *after; /* before and after are quiet */
  NSString *widest;                 /* what the value's slot is measured from */
  NSColor *color;
};
/* Renderer, FPS, Render, ms, 1% low, upscaling, FG. */
enum { OV_MAX_PARTS = 7 };

static NSString *
ov_ms_text(double ms) {
  return ms >= 99.95 ? [NSString stringWithFormat:@"%.0f", MIN(ms, 9999)] : [NSString stringWithFormat:@"%.1f", ms];
}

/* What a value's slot is measured from: its own shape with every digit a 0, or
   the longer one it had until lately. */
enum { OV_SLOT_SHOWN, OV_SLOT_RENDERED, OV_SLOT_MS, OV_SLOT_LOW, OV_N_SLOTS };
#define OV_SLOT_SECONDS 10

static NSString *
ov_slot_text(int slot, NSString *value) {
  static struct { unsigned length; CFTimeInterval seen; } held[OV_N_SLOTS];
  static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
  unsigned length = MAX((unsigned)value.length, slot == OV_SLOT_MS ? 3u : 2u);
  CFTimeInterval now = CACurrentMediaTime();
  os_unfair_lock_lock(&lock);
  if (length >= held[slot].length || now - held[slot].seen > OV_SLOT_SECONDS) {
    held[slot].length = length;
    held[slot].seen = now;
  }
  length = held[slot].length;
  os_unfair_lock_unlock(&lock);
  if (slot == OV_SLOT_MS)
    return length == 3 && [value containsString:@"."] ? @"0.0" : @"00.0";
  return length == 2 ? @"00" : length == 3 ? @"000" : @"0000";
}

static int
ov_summary_parts(const struct exevery_overlay_panel *v, bool fps_only, struct ov_part p[static OV_MAX_PARTS]) {
  int n = 0;
  NSString *shown = [NSString stringWithFormat:@"%.0f", v->shown], *low = [NSString stringWithFormat:@"%.0f", v->low];
  NSString *rendered = [NSString stringWithFormat:@"%.0f", v->rendered], *ms = ov_ms_text(v->mean_ms);
  /* What draws the game stays the same: no slot of its own for the value. */
  if (v->api)
    p[n++] = (struct ov_part){@(v->api), @"", @"", @"", OV_VALUE};
  p[n++] = (struct ov_part){@"", shown, @"FPS", ov_slot_text(OV_SLOT_SHOWN, shown), OV_VALUE};
  if (fps_only)
    return n;
  if (v->fg_requested >= 1)
    p[n++] = (struct ov_part){@"Render", rendered, @"", ov_slot_text(OV_SLOT_RENDERED, rendered), OV_VALUE};
  p[n++] = (struct ov_part){@"", ms, @"ms", ov_slot_text(OV_SLOT_MS, ms), OV_VALUE};
  p[n++] = (struct ov_part){@"1% low", low, @"", ov_slot_text(OV_SLOT_LOW, low), OV_VALUE};
  if (v->upscale.on)
    p[n++] = (struct ov_part){@"", [NSString stringWithFormat:@"%d→%d", v->upscale.in_h, v->upscale.out_h], @"p",
                              @"0000→0000", OV_VALUE};
  if (v->fg_requested >= 1) {
    /* Its state is in the colour: words of different lengths would move the line. */
    bool automatic = v->fg_requested == 1;
    NSColor *c = v->fg_state == DXMT_FG_FAILED || v->fg_state == DXMT_FG_TOO_SLOW ? OV_RED
                 : v->fg_state == DXMT_FG_GAME ? OV_GREEN
                 : v->fg_state != DXMT_FG_RUNNING || (!automatic && v->fg_current < v->fg_requested) ? OV_AMBER
                                                                                                   : OV_GREEN;
    p[n++] = (struct ov_part){@"FG", automatic ? @"Auto" : [NSString stringWithFormat:@"%d×", v->fg_requested], @"",
                              automatic ? @"Auto" : @"0×", c};
  }
  return n;
}

/* Draws the parts from x, or only measures them; returns where they end. */
static CGFloat
ov_summary(const struct ov_fonts *f, const struct ov_part *p, int n, CGFloat x, CGFloat top, CGFloat h, bool draw) {
  CGFloat b = f->b, value_top = top + (h - b * 1.25) / 2;
  for (int i = 0; i < n; i++) {
    if (i) {
      if (draw)
        ov_round_rect(x + b * 0.62, top + h * 0.3, 1, h * 0.4, 0, [NSColor colorWithWhite:1 alpha:0.2], nil);
      x += b * 1.24;
    }
    if (p[i].before.length) {
      if (draw)
        ov_text(p[i].before, x, value_top, f->label, OV_LABEL, false);
      x += ov_text_w(p[i].before, f->label) + b * 0.4;
    }
    CGFloat slot = ov_text_w(p[i].widest, f->mono);
    if (draw) {
      NSFont *font = ov_fit(p[i].value, f->mono, slot);
      ov_text(p[i].value, x + slot, value_top + f->mono.ascender - font.ascender, font, p[i].color, true);
    }
    x += slot;
    if (p[i].after.length) {
      x += b * 0.3;
      if (draw)
        ov_text(p[i].after, x, value_top, f->label, OV_LABEL, false);
      x += ov_text_w(p[i].after, f->label);
    }
  }
  return x;
}

/* ------------------------------------------------------- the settings card */

enum { OV_PAGE_ROWS = 16 };

static CGFloat
ov_settings_height(CGFloat b) {
  return ceil(b * 0.8 * 2 + b * 1.9 + OV_PAGE_ROWS * b * OV_ROW + b * 0.6 + b * 1.6);
}

static NSString *
ov_item_label(int i) {
  return ov_items[i].label < 0 ? @"MetalFX" : ov_str(ov_items[i].label);
}

/* Wide enough for the longest names beside a value, the same for every value
   so the card does not change size under the arrow keys. */
static NSString *
ov_option_label(int index) {
  static const int labels[OV_N_OPTIONS] = {
      OV_S_LATENCY, OV_S_GAME_FPS, OV_S_RENDER_SCALE, OV_S_QUEUE, OV_S_PICTURE,
      OV_S_LIMIT, OV_S_MODE, OV_S_MEMORY, OV_S_SHADER, OV_S_MOUSE, OV_S_DPI,
      OV_S_PAD, OV_S_MAP, OV_S_LAUNCHER_MOUSE, OV_S_SHORTCUT, -1, OV_S_WINDOW, OV_S_ASPECT, OV_S_FILTER};
  return index == OV_WRAPPER ? @"DirectDraw" : ov_str(labels[index]);
}

static NSString *
ov_option_value(int index, const char *value) {
  if (!value)
    return S(UNAVAILABLE);
  static const struct { const char *key; int label; } names[] = {
      {"default", OV_S_DEFAULT}, {"custom", OV_S_CUSTOM}, {"on", OV_S_ON}, {"off", OV_S_OFF}, {"auto", OV_S_AUTO},
      {"always", OV_S_ALWAYS}, {"native", OV_S_NATIVE}, {"smooth", OV_S_SMOOTH}, {"sharp", OV_S_SHARP},
      {"integer", OV_S_INTEGER}, {"stretch", OV_S_STRETCH}, {"windowed", OV_S_DEFAULT},
      {"fullscreen_window", OV_S_FULLSCREEN},
      {"less", OV_S_LESS}, {"more", OV_S_MORE}, {"first", OV_S_FIRST}, {"all", OV_S_ALL},
      {"0", OV_S_GAME}, {"1000", OV_S_UNLIMITED},
  };
  for (unsigned j = 0; j < sizeof(names) / sizeof(*names); ++j)
    if (!strcmp(value, names[j].key))
      return ov_str(names[j].label);
  switch (index) {
  case OV_SCALE: return [NSString stringWithFormat:@"%s%%", value];
  case OV_SHADER: return [NSString stringWithFormat:@"%s MiB", value];
  case OV_PAD: return @"Xbox";
  case OV_WINDOW: return @"1×";
  case OV_FILTER: return !strcmp(value, "xbr") ? @"xBR" : @(value).uppercaseString;
  case OV_SHORTCUT:
    return !strcmp(value, "control+option+o") ? @"⌃⌥O" : !strcmp(value, "control+option+h") ? @"⌃⌥H"
           : !strcmp(value, "control+option+f12") ? @"⌃⌥F12" : @"⌘⌥O";
  default: return @(value);
  }
}

static CGFloat
ov_settings_width(const struct ov_fonts *f) {
  static const int rows[] = {OV_S_FG, OV_S_MFX_SPATIAL, OV_S_MFX_SCALE, OV_S_RESOLUTION,
                             OV_S_TEMPORAL, OV_S_SHARPNESS, OV_S_VIEW, OV_S_METRICS, OV_S_POSITION, OV_S_SIZE, OV_S_BACKGROUND};
  CGFloat label = 0;
  for (size_t i = 0; i < sizeof(rows) / sizeof(*rows); i++)
    label = MAX(label, ov_text_w(ov_str(rows[i]), f->mono) + f->b * 9);
  for (int i = 0; i < OV_MAC_ROWS; i++)
    label = MAX(label, ov_text_w(ov_mac_label(i), f->mono) + f->b * 6);
  for (int i = 0; i < OV_N_ITEMS; i++) /* on or off */
    label = MAX(label, ov_text_w(ov_item_label(i), f->mono) + f->b * 5);
  label = MAX(label, MAX(ov_text_w(S(HELP), f->small), ov_text_w(S(HELP_RESOLUTION), f->small)));
  return MIN(MAX(f->b * 19, ceil(label + f->b * 1.8)), f->b * 26);
}

static void
ov_draw_settings(struct ov_fonts *f, CGFloat x, CGFloat top, CGFloat w, double bg, const struct exevery_overlay_panel *v) {
  CGFloat b = f->b, h = ov_settings_height(b);
  ov_round_rect(x, top, w, h, b * 0.42, OV_PANEL(MAX(bg, 0.9)), OV_EDGE);
  CGFloat lx = x + b * 0.9, rx = x + w - b * 0.9, y = top + b * 0.8;
  int option = v->settings_row - OV_OPTION_ROW;
  int row = v->settings_row;
  NSString *title = row == OV_RECIPE_ROW ? S(RECIPE) : row < OV_VIEW_ROW ? S(GAME) : row < OV_FIRST_ITEM_ROW ? @"HUD"
                  : row < OV_FIRST_MAC_ROW ? S(METRICS) : option < 0 ? @"Mac"
                  : option <= OV_PICTURE ? S(GAME) : option < OV_MOUSE ? S(ENVIRONMENT)
                  : option < OV_WRAPPER ? S(CONTROLS) : @"DirectDraw";
  ov_text(title, lx, y, f->title, OV_VALUE, false);
  y += b * 1.9;
  int sel = v->settings_row, items = v->items;
  NSString *page = [NSString stringWithFormat:@"%d / %d", sel + 1, OV_SETTINGS_ROWS];
  ov_text(page, rx, y - b * 1.9, f->small, OV_DIM, true);
  int first = MAX(0, MIN(sel - OV_PAGE_ROWS / 2, OV_SETTINGS_ROWS - OV_PAGE_ROWS));
  for (int r = first; r < first + OV_PAGE_ROWS; r++) {
    NSString *label, *value;
    if (r == OV_GAME_ROWS)
      y += b * 0.6; /* the game's rows, then the overlay's */
    NSColor *vc = OV_VALUE;
    if (r == 0) {
      int m = v->fg_multiplier;
      label = S(FG);
      value = v->fg_unavailable ? S(UNAVAILABLE)
              : m == 1                         ? S(AUTO)
              : m >= 2                         ? [NSString stringWithFormat:@"%d×", m]
                                               : S(OFF);
      vc = m >= 1 ? OV_GREEN : OV_DIM;
    } else if (r == 1) {
      bool on = v->mfx_live ? !v->mfx_off : v->mfx_next;
      label = S(MFX_SPATIAL);
      value = on ? S(ON) : S(OFF);
      if (!v->mfx_live && on)
        value = S(NEXT_LAUNCH);
      else if (on && !v->fit.on)
        value = S(NOT_ACTIVE);
      vc = on && v->mfx_live && v->fit.on ? OV_GREEN : on ? OV_AMBER : OV_DIM;
    } else if (r == 2) {
      label = S(MFX_SCALE);
      value = [NSString stringWithFormat:@"%s×", ov_mfx_scales[v->mfx_scale]];
      if (!v->mfx_live)
        value = [NSString stringWithFormat:@"%@ · %@", value, S(NEXT_LAUNCH)];
      vc = v->mfx_live ? OV_VALUE : OV_DIM;
    } else if (r == 3) {
      label = S(SEEN_DISPLAY);
      if (v->display_editing) {
        value = v->display_input[0] ? [NSString stringWithUTF8String:v->display_input] : @"1280x800, 75%";
        vc = v->display_edit_invalid ? OV_AMBER : OV_VALUE;
      } else {
        value = !v->display_width    ? S(MONITOR)
                : v->display_height ? [NSString stringWithFormat:@"%u×%u", v->display_width, v->display_height]
                                    : [NSString stringWithFormat:@"%u%%", v->display_width];
        if (v->follows_display_limit)
          value = [NSString stringWithFormat:@"%@ · %@", S(DEFAULT), value];
      }
    } else if (r == OV_TEMPORAL_ROW) {
      label = S(TEMPORAL);
      bool spatial = v->mfx_live ? !v->mfx_off : v->mfx_next;
      bool on = v->temporal_choice < 0 ? spatial : v->temporal_choice;
      value = on ? S(ON) : S(OFF);
      vc = on ? OV_AMBER : OV_DIM;
    } else if (r == OV_SHARPNESS_ROW) {
      label = S(SHARPNESS);
      value = v->sharpness == 0 ? S(OFF) : v->sharpness == 1 ? S(STANDARD) : S(SHARPER);
    } else if (r == OV_VIEW_ROW) {
      label = S(VIEW);
      value = !v->visible ? S(OFF) : v->summary ? S(ONE_LINE) : S(FULL);
    } else if (r == OV_METRICS_ROW) {
      label = S(METRICS);
      value = items == OV_ITEM_FPS ? @"FPS" : items == OV_PERFORMANCE_ITEMS ? S(PERFORMANCE)
                                            : items == OV_ITEMS_ALL ? S(ALL) : S(CUSTOM);
    } else if (r == OV_APPLE_ROW) {
      label = @"Apple Metal HUD";
      value = !v->hud_available ? S(UNAVAILABLE) : v->hud_visible ? S(ON) : S(OFF);
      vc = v->hud_available && v->hud_visible ? OV_GREEN : OV_DIM;
    } else if (r == OV_POSITION_ROW) {
      label = S(POSITION);
      value = ov_str(ov_corner_names[v->corner]);
    } else if (r == OV_SIZE_ROW) {
      label = S(SIZE);
      value = ov_str(ov_size_names[v->size]);
    } else if (r == OV_BACKGROUND_ROW) {
      label = S(BACKGROUND);
      value = [NSString stringWithFormat:@"%d%%", v->bg];
    } else if (r == OV_RECIPE_ROW) {
      label = S(RECIPE);
      switch (v->recipe) {
      case 0: value = @"—"; break;
      case 1: value = @"1920×1080 · 60 FPS"; break;
      case 2: value = @"1280×720 · 30 FPS"; break;
      case 3: value = [NSString stringWithFormat:@"%@ · %@ 1", S(LATENCY), S(QUEUE)]; break;
      case 4: value = [NSString stringWithFormat:@"100%% · %@", S(SHARP)]; break;
      case 5: value = S(RECIPE_SAVED); vc = OV_GREEN; break;
      default: value = S(UNAVAILABLE); vc = OV_DIM; break;
      }
    } else if (r >= OV_OPTION_ROW) {
      int i = r - OV_OPTION_ROW;
      label = ov_option_label(i);
      value = ov_option_value(i, v->options[i]);
      if (!v->options[i])
        vc = OV_DIM;
    } else if (r >= OV_FIRST_MAC_ROW) {
      int i = r - OV_FIRST_MAC_ROW;
      bool on = (v->mac_mask & (1u << i)) != 0;
      label = ov_mac_label(i);
      value = on ? S(ON) : S(OFF);
      vc = on ? OV_GREEN : OV_DIM;
    } else {
      bool on = items & ov_items[r - OV_FIRST_ITEM_ROW].bit;
      label = ov_item_label(r - OV_FIRST_ITEM_ROW);
      value = on ? S(ON) : S(OFF);
      vc = on ? OV_GREEN : OV_DIM;
    }
    if (r == sel) {
      ov_round_rect(lx - b * 0.45, y - b * 0.2, rx - lx + b * 0.9, b * OV_ROW, b * 0.35,
                    [NSColor colorWithWhite:1 alpha:0.14], nil);
      if (!v->display_editing && (sel == OV_RECIPE_ROW ? v->recipe >= 0 : option < 0 || v->options[option]))
        value = [NSString stringWithFormat:@"‹ %@ ›", value];
    }
    if (v->favorites & (1ull << r)) label = [@"★ " stringByAppendingString:label];
    CGFloat room = rx - lx - b * 0.8;
    CGFloat split = MIN(room * 0.62, MAX(room * 0.42, room - ov_text_w(value, f->mono)));
    NSFont *lf = ov_fit(label, f->mono, split);
    ov_text(label, lx, y, lf, r == sel ? OV_VALUE : OV_LABEL, false);
    ov_text(value, rx, y, ov_fit(value, f->mono, room - ov_text_w(label, lf)), vc, true);
    y += b * OV_ROW;
  }
  NSString *help = v->save_failed ? S(SAVE_FAILED)
                   : v->confirm_reset ? S(CONFIRM_RESET)
                   : v->display_editing ? (v->display_edit_invalid ? S(HELP_INVALID) : S(HELP_EDIT))
                   : sel == OV_RECIPE_ROW ? (v->recipe < 0 ? S(UNAVAILABLE) : S(RECIPE_HELP))
                   : option == OV_FPS && v->options[OV_FPS] ? S(PROFILE_RESET)
                   : option == OV_LATENCY ? [NSString stringWithFormat:@"%@ · %@", S(LATENCY), ov_latency_text(v->latency_state)]
                   : option >= 0      ? S(RESTART)
                   : sel == 3         ? S(HELP_RESOLUTION)
                   : sel == OV_TEMPORAL_ROW ? S(RESTART)
                   : sel == OV_SHARPNESS_ROW ? S(TEMPORAL_NOTE)
                   : sel == OV_VIEW_ROW || sel == OV_APPLE_ROW ? S(SESSION)
                                      : S(HELP);
  if (!v->display_editing && !v->save_failed && !v->confirm_reset && sel != OV_RECIPE_ROW && (sel == 0 || ov_group_start(sel)))
    help = [NSString stringWithFormat:@"%@ · %@", help, S(NAV)];
  ov_text(help, lx, y + b * 0.35, ov_fit(help, f->small, rx - lx), v->save_failed || v->confirm_reset || (v->display_edit_invalid && v->display_editing) ? OV_AMBER : OV_DIM, false);
}

/* Renders what is visible into a premultiplied RGBA texture: the panel in
   its state (the full one while the settings card is open, so changes show),
   with the card stacked below it (above, in a bottom corner). */
CGContextRef
exevery_overlay_draw(const struct exevery_overlay_panel *v) {
  @autoreleasepool {
    bool settings = v->settings, full = v->full;
    int items = v->items, corner = v->corner;
    static const double div[] = {120, 96, 78};
    CGFloat b = round(MAX(10.0, MIN(30.0, v->target_h / div[v->size])));
    double bg = v->bg / 100.0;
    // Keep the entire settings card inside small game surfaces.
    if (settings && v->target_h > 0) {
      CGFloat available = v->target_h - 2 * MAX(12, v->target_h / 48) - 4;
      CGFloat required = ov_settings_height(b) + b * 0.6 + ov_full_height(b, items, v->mac_mask);
      if (required > available)
        b = MAX(6, floor(b * available / required));
    }
    struct ov_fonts f = ov_fonts_for(b);
    bool bottom = corner == OV_BOTTOM_LEFT || corner == OV_BOTTOM_RIGHT;
    bool right = corner == OV_TOP_RIGHT || corner == OV_BOTTOM_RIGHT;
    bool fps_only = full && items == OV_ITEM_FPS && !v->mac_mask;
    if (fps_only)
      full = false;
    struct ov_part parts[OV_MAX_PARTS];
    int n_parts = full ? 0 : ov_summary_parts(v, fps_only, parts);
    CGFloat pw = full ? b * 18.5 : ov_summary(&f, parts, n_parts, b * 1.65, 0, 0, false) + b * 0.75;
    CGFloat ph = full ? ov_full_height(b, items, v->mac_mask) : ceil(b * 1.9);
    CGFloat sw = settings ? ov_settings_width(&f) : 0, sh = settings ? ov_settings_height(b) : 0, gap = settings ? b * 0.6 : 0;
    int w = (int)ceil(MAX(pw, sw)) + 2, h = (int)ceil(ph + gap + sh) + 2;
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, w * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx)
      return NULL;
    ov_canvas_h = h;
    NSGraphicsContext *g = [NSGraphicsContext graphicsContextWithCGContext:ctx flipped:NO];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:g];
    CGFloat panel_top = bottom ? sh + gap + 1 : 1, card_top = bottom ? 1 : ph + gap + 1;
    CGFloat px = right ? w - pw - 1 : 1, sx = right ? w - sw - 1 : 1;
    if (full) {
      ov_draw_full(&f, px, panel_top, pw, items, bg, v);
    } else {
      ov_round_rect(px, panel_top, pw, ph, b * 0.35, OV_PANEL(bg), OV_EDGE);
      CGFloat d = b * 0.48;
      ov_round_rect(px + b * 0.7, panel_top + (ph - d) / 2, d, d, d / 2, ov_fps_color(v->shown), nil);
      ov_summary(&f, parts, n_parts, px + b * 1.65, panel_top, ph, true);
    }
    if (settings)
      ov_draw_settings(&f, sx, card_top, sw, bg, v);
    [NSGraphicsContext restoreGraphicsState];
    return ctx;
  }
}
