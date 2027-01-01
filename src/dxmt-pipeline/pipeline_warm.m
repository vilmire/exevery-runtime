// Exevery 2026. Apache-2.0. Replaces Recall's pipeline_warm.m, written with it in view
// (THIRD_PARTY_NOTICES.md).
//
// pipeline-warm <learned folder> <Metal cache folder> <selection.json> <log prefix> <seconds>
//
// macOS keeps compiled shaders per app, and a game's cache starts empty after an update of it or of
// macOS. This compiles the selected learned pipelines into that cache before the session, so they
// are not compiled again mid-game. Writes one prewarm record per pipeline to <log prefix>-<pid>.jsonl,
// which exevery-dxmt-pipeline reads as progress, and prints a JSON summary.
#import "pipeline_recipe.h"
#import <CommonCrypto/CommonDigest.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

extern NSString *MTLGetShaderCachePath(void);
extern void MTLSetShaderCachePath(NSString *);

static NSData *contents(NSString *file, NSUInteger ceiling) {
    if (!file.length) return nil;
    int handle = open(file.fileSystemRepresentation, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC);
    if (handle == -1) return nil;
    @try {
        struct stat meta;
        if (fstat(handle, &meta) || !S_ISREG(meta.st_mode) ||
            meta.st_size <= 0 || (uint64_t)meta.st_size > ceiling) return nil;
        NSMutableData *result = [NSMutableData dataWithLength:(NSUInteger)meta.st_size];
        NSUInteger filled = 0;
        while (filled < result.length) {
            ssize_t n = read(handle, (char *)result.mutableBytes + filled, result.length - filled);
            if (n < 0 && errno == EINTR) continue;
            if (n <= 0) return nil;
            filled += (NSUInteger)n;
        }
        return result;
    } @finally {
        close(handle);
    }
}

static BOOL isDigest(id value) {
    if (![value isKindOfClass:[NSString class]] || [value length] != 64) return NO;
    for (NSUInteger i = 0; i != 64; ++i) {
        unichar c = [value characterAtIndex:i];
        if ((c < 'a' || c > 'f') && (c < '0' || c > '9')) return NO;
    }
    return YES;
}

static NSData *library(NSString *folder, NSString *token) {
    if (!isDigest(token)) return nil;
    NSString *name = [token stringByAppendingPathExtension:@"air"];
    NSData *air = contents([folder stringByAppendingPathComponent:name], DXMT_RECIPE_LIBRARY_MAX_BYTES);
    if (!air || air.length > UINT32_MAX) return nil;
    unsigned char bytes[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(air.bytes, (CC_LONG)air.length, bytes);
    const char *hex = "0123456789abcdef";
    const char *expected = token.UTF8String;
    for (size_t i = 0; i != sizeof(bytes); ++i) {
        if (hex[bytes[i] >> 4] != expected[2*i] || hex[bytes[i] & 15] != expected[2*i+1]) return nil;
    }
    return air;
}

// The learned pipeline as a descriptor the caller releases, or nil when the recipe, its key or one
// of its libraries does not check out.
static MTLRenderPipelineDescriptor *restore(id<MTLDevice> gpu, NSString *recipes, NSString *libraries, NSString *key) {
    NSString *filename = [key stringByAppendingPathExtension:@"json"];
    NSData *json = contents([recipes stringByAppendingPathComponent:filename], 2 * DXMT_RECIPE_ENCODED_MAX_BYTES);
    id entry = json ? [NSJSONSerialization JSONObjectWithData:json options:0 error:NULL] : nil;
    if (![entry isKindOfClass:[NSDictionary class]]) return nil;
    id fields = [entry objectForKey:@"recipe"];
    if (![fields isKindOfClass:[NSDictionary class]]) return nil;
    NSData *canonical = dxmt_recipe_encode(fields);
    NSDictionary *decoded = canonical ? dxmt_recipe_decode(canonical) : nil;
    if (!decoded || ![key isEqual:dxmt_recipe_key(decoded)]) return nil;
    NSError *problem = nil;
    return dxmt_recipe_restore(gpu, decoded, ^NSData *(NSString *token) { return library(libraries, token); }, &problem);
}

static uint64_t uptime(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

// Metal compiles several pipelines at once for one process, so `width` compiles are kept in flight:
// one process, because separate ones writing the same cache lose each other's entries. At the end of
// the time allowed no more are started; those in flight cannot be cancelled and get a minute.
static int warm(NSArray *keys, NSString *root, NSString *cache, double seconds, FILE *feed, id<MTLDevice> gpu) {
    NSString *recipes = [root stringByAppendingPathComponent:@"recipes"];
    NSString *libraries = [root stringByAppendingPathComponent:@"libraries"];
    const NSUInteger cores = NSProcessInfo.processInfo.activeProcessorCount;
    const NSUInteger width = MIN((NSUInteger)16, MAX((NSUInteger)4, cores + cores / 2));
    dispatch_semaphore_t slots = dispatch_semaphore_create((long)width);
    dispatch_group_t flight = dispatch_group_create();
    NSObject *gate = [NSObject new];
    __block NSUInteger good = 0, bad = 0;
    __block BOOL closed = NO;
    NSUInteger attempted = 0;
    const uint64_t start = uptime();
    void (^record)(NSString *, BOOL, uint64_t) = ^(NSString *key, BOOL success, uint64_t us) {
        @synchronized (gate) {
            if (closed) return;
            if (success) ++good; else ++bad;
            fprintf(feed, "{\"event\":\"prewarm\",\"success\":%s,\"key\":\"%s\",\"duration_us\":%llu}\n",
                    success ? "true" : "false", key.UTF8String, (unsigned long long)us);
            fflush(feed);
        }
    };
    record = [record copy];
    for (NSString *key in keys) {
        if (uptime() - start >= seconds * NSEC_PER_SEC) break;
        ++attempted;
        @autoreleasepool {
            MTLRenderPipelineDescriptor *desc = restore(gpu, recipes, libraries, key);
            if (!desc) { record(key, NO, 0); continue; }
            dispatch_semaphore_wait(slots, DISPATCH_TIME_FOREVER);
            dispatch_group_enter(flight);
            const uint64_t began = uptime();
            [gpu newRenderPipelineStateWithDescriptor:desc completionHandler:^(id<MTLRenderPipelineState> state, NSError *problem) {
                (void)problem;
                record(key, state != nil, (uptime() - began) / 1000);
                dispatch_semaphore_signal(slots);
                dispatch_group_leave(flight);
            }];
            [desc release];
        }
    }
    const BOOL drained = dispatch_group_wait(flight, dispatch_time(DISPATCH_TIME_NOW, 60LL * NSEC_PER_SEC)) == 0;
    NSData *line;
    @synchronized (gate) {
        closed = YES;
        NSDictionary *stats = @{@"cache":cache, @"width":@(width), @"warmed":@(good), @"failed":@(bad),
                                @"attempted":@(attempted), @"complete":@(drained && attempted == keys.count)};
        line = [NSJSONSerialization dataWithJSONObject:stats options:NSJSONWritingSortedKeys error:NULL];
    }
    // What a late callback may still use is left to the process exit.
    if (!line || fwrite(line.bytes, 1, line.length, stdout) != line.length) return 5;
    return putchar('\n') == EOF || fflush(stdout) ? 5 : 0;
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 6) return 64;
        char *tail;
        double seconds = strtod(argv[5], &tail);
        NSString *cache = [NSString stringWithUTF8String:argv[2]];
        if (!cache.isAbsolutePath || *tail || !isfinite(seconds) || seconds <= 0 ||
            seconds > 86400) return 64;
        NSData *data = contents(@(argv[3]), 64u << 20);
        NSArray *keys = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL] : nil;
        if (![keys isKindOfClass:[NSArray class]] || keys.count > 32768) return 4;
        for (id value in keys) if (!isDigest(value)) return 4;
        if (![NSFileManager.defaultManager createDirectoryAtPath:cache withIntermediateDirectories:YES
                                                     attributes:nil error:NULL]) return 3;
        // Before any other Metal call, and confirmed: warming another cache would only cost time.
        MTLSetShaderCachePath(cache);
        if (![cache isEqual:MTLGetShaderCachePath()]) return 3;
        id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
        if (!gpu) return 2;
        NSString *path = [NSString stringWithFormat:@"%@-%d.jsonl", @(argv[4]), getpid()];
        int fd = open(path.fileSystemRepresentation, O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC | O_WRONLY, 0600);
        if (fd < 0) return 5;
        FILE *feed = fdopen(fd, "w");
        if (!feed) { close(fd); return 5; }
        int status = warm(keys, @(argv[1]), cache, seconds, feed, gpu);
        fclose(feed);
        return status;
    }
}
