// Exevery 2026. Apache-2.0. Replaces Recall's pipeline_prepare.m, written with it in view
// (THIRD_PARTY_NOTICES.md). Builds learned pipelines into the shader pack's archives and prints
// the result as one line of JSON.
#import "pipeline_cache.h"
#import <Metal/Metal.h>
#import <Foundation/Foundation.h>
#include <stdio.h>

static int prepare(id<MTLDevice> gpu) {
    NSDictionary *report = dxmt_pipeline_cache_prepare_saved(gpu);
    if (report == nil) return 3;
    NSError *problem = nil;
    NSData *line = [NSJSONSerialization dataWithJSONObject:report
                                                   options:NSJSONWritingSortedKeys error:&problem];
    if (!line || fwrite(line.bytes, 1, line.length, stdout) != line.length ||
        putchar('\n') == EOF || fflush(stdout) != 0) return 4;
    return 0;
}

int main(void) {
    @autoreleasepool {
        if (!dxmt_pipeline_cache_enabled()) return 2;
        id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
        if (gpu == nil) return 2;
        int result = prepare(gpu);
        dxmt_pipeline_cache_shutdown();
        return result;
    }
}
