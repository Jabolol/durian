#include "gpu/cache.h"
#import "gpu/draw/draw.h"

static struct cache states;

static uint32_t stencil_operation(uint32_t value)
{
    static const uint32_t names[] = {
        [MTLStencilOperationKeep] = 0x1e00,
        [MTLStencilOperationZero] = 0,
        [MTLStencilOperationReplace] = 0x1e01,
        [MTLStencilOperationIncrementClamp] = 0x1e02,
        [MTLStencilOperationDecrementClamp] = 0x1e03,
        [MTLStencilOperationInvert] = 0x150a,
        [MTLStencilOperationIncrementWrap] = 0x8507,
        [MTLStencilOperationDecrementWrap] = 0x8508,
    };
    for (uint32_t i = 0; i < 8; i++) {
        if (value == i + 1 || value == names[i]) {
            return i;
        }
    }

    return MTLStencilOperationKeep;
}

static uint32_t describe_face(uint32_t *face, const uint32_t *registers,
    uint32_t fail, uint32_t read, uint32_t write)
{
    for (uint32_t i = 0; i < 3; i++) {
        face[i] = stencil_operation(registers[fail + i]);
    }
    face[3] = compare_function(registers[fail + 3]);
    return (registers[read] & 0xff) | (registers[write] & 0xff) << 8;
}

static struct depth_key describe_depth(const uint32_t *registers)
{
    struct depth_key key = {.depth = MTLCompareFunctionAlways};
    if (pass.shape.depth && registers[THREED_DEPTH_TEST] & 1) {
        key.depth = compare_function(registers[THREED_DEPTH_FUNCTION])
            | (registers[THREED_DEPTH_WRITE] & 1) << 3;
    }
    if (pass.shape.stencil && registers[THREED_STENCIL_TEST] & 1) {
        uint32_t front =
            describe_face(key.front, registers, THREED_STENCIL_FAIL,
                THREED_STENCIL_READ_MASK, THREED_STENCIL_WRITE_MASK);
        uint32_t back = front;
        memcpy(key.back, key.front, sizeof(key.back));
        if (registers[THREED_STENCIL_TWO_SIDED] & 1) {
            back = describe_face(key.back, registers, THREED_STENCIL_BACK_FAIL,
                THREED_STENCIL_BACK_READ_MASK, THREED_STENCIL_BACK_WRITE_MASK);
        }
        key.depth |= 1u << 4;
        key.masks = front | back << 16;
    }

    return key;
}

static MTLStencilDescriptor *stencil_face(const uint32_t *face, uint32_t masks)
{
    MTLStencilDescriptor *descriptor = [MTLStencilDescriptor new];
    descriptor.stencilFailureOperation = (MTLStencilOperation) face[0];
    descriptor.depthFailureOperation = (MTLStencilOperation) face[1];
    descriptor.depthStencilPassOperation = (MTLStencilOperation) face[2];
    descriptor.stencilCompareFunction = (MTLCompareFunction) face[3];
    descriptor.readMask = masks & 0xff;
    descriptor.writeMask = masks >> 8 & 0xff;
    return descriptor;
}

static id<MTLDepthStencilState> create_state(const struct depth_key *key)
{
    MTLDepthStencilDescriptor *descriptor = [MTLDepthStencilDescriptor new];
    descriptor.depthCompareFunction = (MTLCompareFunction) (key->depth & 7);
    descriptor.depthWriteEnabled = key->depth >> 3 & 1;
    if (key->depth >> 4) {
        descriptor.frontFaceStencil = stencil_face(key->front, key->masks);
        descriptor.backFaceStencil = stencil_face(key->back, key->masks >> 16);
    }
    return [metal.device newDepthStencilStateWithDescriptor:descriptor];
}

id<MTLDepthStencilState> depth_state(const struct depth_key *key)
{
    __strong id *state = cache_slot(&states, key, sizeof(*key));
    *state = *state ? *state : create_state(key);
    return *state;
}

void depth_apply(const uint32_t *registers)
{
    if (is_dirty(GROUP_DEPTH)) {
        struct depth_key key = describe_depth(registers);
        packet_object(ORDER_DEPTH, depth_state(&key));
        if (registers[THREED_DEPTH_BOUNDS_TEST] & 1) {
            gpu_report("the depth bounds test is not supported");
        }
    }
    if (is_dirty(GROUP_DEPTH | GROUP_STENCIL_REFERENCE)) {
        uint32_t front = registers[THREED_STENCIL_REFERENCE] & 0xff;
        uint32_t back = registers[THREED_STENCIL_BACK_REFERENCE] & 0xff;
        bool both = registers[THREED_STENCIL_TWO_SIDED] & 1;
        packet_next(ORDER_STENCIL)->stencil =
            (struct stencil) {front, both ? back : front};
    }
}
