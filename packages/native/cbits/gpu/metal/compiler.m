#include <assert.h>
#include <stdatomic.h>

#import "gpu/metal/private.h"

#define COMPILE_COUNT 4
#define AHEAD_COUNT   9
#define BEHIND_COUNT  1
#define QUIET_TIME    100000000ll

extern const char durian_shaders[];
extern const char durian_shaders_end[];

static struct {
    NSOperationQueue *__strong now;
    NSOperationQueue *__strong ahead;
    NSOperationQueue *__strong behind;
    _Atomic uint32_t urgent;
    _Atomic uint64_t turn;
    _Atomic uint64_t built;
} compiler;

id<MTLLibrary> metal_library(const char *source, const char *end)
{
    MTL4LibraryDescriptor *descriptor = [MTL4LibraryDescriptor new];
    descriptor.source =
        [[NSString alloc] initWithBytes:source
                                 length:(NSUInteger) (end - source)
                               encoding:NSUTF8StringEncoding];
    descriptor.options = [MTLCompileOptions new];
    descriptor.options.languageVersion = MTLLanguageVersion4_0;
    descriptor.options.preserveInvariance = YES;
    descriptor.options.mathMode = MTLMathModeRelaxed;

    NSError *error = nil;
    id<MTLLibrary> library =
        [metal.compiler newLibraryWithDescriptor:descriptor error:&error];
    if (!library) {
        gpu_report("%s", error.description.UTF8String);
    }
    assert(library && "failed to compile the built-in shaders");
    return library;
}

static NSOperationQueue *queue_create(
    NSInteger count, NSQualityOfService quality)
{
    NSOperationQueue *queue = [NSOperationQueue new];
    queue.maxConcurrentOperationCount = count;
    queue.qualityOfService = quality;
    return queue;
}

void compiler_create(void)
{
    compiler.now =
        queue_create(COMPILE_COUNT, NSQualityOfServiceUserInteractive);
    compiler.ahead = queue_create(AHEAD_COUNT, NSQualityOfServiceUtility);
    compiler.behind = queue_create(BEHIND_COUNT, NSQualityOfServiceUtility);

    NSError *error = nil;
    metal.compiler =
        [metal.device newCompilerWithDescriptor:[MTL4CompilerDescriptor new]
                                          error:&error];
    assert(metal.compiler && "failed to create a compiler");
    metal.library = metal_library(durian_shaders, durian_shaders_end);
}

static void resume_behind(void)
{
    uint64_t turn = atomic_load(&compiler.turn);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, QUIET_TIME),
        dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            if (atomic_load(&compiler.turn) == turn) {
                compiler.behind.suspended = NO;
            }
        });
}

static void schedule_now(NSOperation *operation)
{
    atomic_fetch_add(&compiler.turn, 1);
    atomic_fetch_add(&compiler.urgent, 1);
    compiler.ahead.suspended = YES;
    compiler.behind.suspended = YES;
    operation.completionBlock = ^{
        if (atomic_fetch_sub(&compiler.urgent, 1) == 1) {
            compiler.ahead.suspended = NO;
            resume_behind();
        }
    };
    [compiler.now addOperation:operation];
}

void metal_schedule(NSOperation *operation, enum urgency urgency)
{
    switch (urgency) {
        case URGENCY_NOW: schedule_now(operation); break;
        case URGENCY_AHEAD: [compiler.ahead addOperation:operation]; break;
        case URGENCY_BEHIND: [compiler.behind addOperation:operation]; break;
    }
}

uint64_t durian_gpu_shaders_built(void)
{
    return atomic_load(&compiler.built);
}

id<MTLRenderPipelineState> metal_pipeline(
    MTL4RenderPipelineDescriptor *descriptor, id<MTLRenderPipelineState> open)
{
    NSError *error = nil;
    id<MTLRenderPipelineState> state = open
        ? [metal.compiler
              newRenderPipelineStateBySpecializationWithDescriptor:descriptor
                                                          pipeline:open
                                                             error:&error]
        : [metal.compiler newRenderPipelineStateWithDescriptor:descriptor
                                           compilerTaskOptions:nil
                                                         error:&error];
    if (!state) {
        gpu_report("no pipeline: %s", error.localizedDescription.UTF8String);
    }
    atomic_fetch_add(&compiler.built, 1);

    return state;
}

MTL4LibraryFunctionDescriptor *metal_function(
    id<MTLLibrary> library, NSString *name)
{
    MTL4LibraryFunctionDescriptor *function =
        [MTL4LibraryFunctionDescriptor new];
    function.library = library;
    function.name = name;
    return function;
}

id<MTLComputePipelineState> metal_kernel(NSString *name)
{
    MTL4ComputePipelineDescriptor *descriptor =
        [MTL4ComputePipelineDescriptor new];
    descriptor.computeFunctionDescriptor = metal_function(metal.library, name);

    NSError *error = nil;
    id<MTLComputePipelineState> pipeline =
        [metal.compiler newComputePipelineStateWithDescriptor:descriptor
                                          compilerTaskOptions:nil
                                                        error:&error];
    if (!pipeline) {
        gpu_report("%s", error.description.UTF8String);
    }
    assert(pipeline && "failed to create a kernel");

    return pipeline;
}
