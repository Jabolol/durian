#include "gpu/command/maxwell.h"
#import "gpu/shader/pipeline.h"
#import "gpu/texture/format.h"

#define ATTRIBUTE_BYTES 16
#define ATTRIBUTE_USED  (1u << 5)
#define ATTRIBUTE_STILL (1u << 6)

static bool attribute_streams(uint32_t attribute)
{
    return !(attribute & ATTRIBUTE_STILL)
        && (attribute & 0x1f) < VERTEX_BUFFER_COUNT;
}

static void describe_buffer(
    struct pipeline_key *key, const uint32_t *registers, uint32_t buffer)
{
    const uint32_t *layout = registers + THREED_VERTEX_BUFFER + 4 * buffer;
    key->enabled |= bits(layout[0], 12, 1) << buffer;
    key->still |= (uint32_t) !(layout[0] & 0xfff) << buffer;
    if (registers[THREED_VERTEX_INSTANCED + buffer] & 1) {
        key->instanced |= 1u << buffer;
        key->divisors[buffer] = layout[3];
    }
}

void vertex_describe(
    struct pipeline_key *key, const uint32_t *registers, uint32_t used)
{
    for (uint32_t rest = used; rest; rest &= rest - 1) {
        uint32_t index = (uint32_t) __builtin_ctz(rest);
        uint32_t attribute = registers[THREED_ATTRIBUTE + index];
        key->attributes[index] = attribute | ATTRIBUTE_USED;
        if (attribute_streams(attribute)) {
            describe_buffer(key, registers, attribute & 0x1f);
        }
    }
}

static void describe_layout(MTLVertexBufferLayoutDescriptor *layout,
    const struct pipeline_key *key, uint32_t buffer)
{
    bool instanced = key->instanced >> buffer & 1;
    layout.stride = MTLBufferLayoutStrideDynamic;
    layout.stepRate = instanced ? key->divisors[buffer] : 1;
    layout.stepFunction = !layout.stepRate ? MTLVertexStepFunctionConstant
        : instanced                        ? MTLVertexStepFunctionPerInstance
                                           : MTLVertexStepFunctionPerVertex;
}

static void describe_attribute(MTLVertexDescriptor *descriptor,
    const struct pipeline_key *key, uint32_t index)
{
    uint32_t attribute = key->attributes[index];
    uint32_t buffer = attribute & 0x1f;
    MTLVertexFormat format = format_attribute(attribute);
    bool live = attribute_streams(attribute) && key->enabled >> buffer & 1;
    if (format == MTLVertexFormatInvalid) {
        gpu_report("unknown vertex format %#x", attribute);
        format = MTLVertexFormatFloat4;
        live = false;
    }

    uint32_t slot = live ? FIRST_VERTEX_BUFFER - buffer : EMPTY_VERTEX_BUFFER;
    uint32_t offset = live ? bits(attribute, 7, 14) : 0;
    descriptor.attributes[index].format = format;
    descriptor.attributes[index].offset = offset;
    descriptor.attributes[index].bufferIndex = slot;
    if (live && !(key->still >> buffer & 1)) {
        describe_layout(descriptor.layouts[slot], key, buffer);
    } else {
        MTLVertexBufferLayoutDescriptor *layout = descriptor.layouts[slot];
        layout.stride =
            MAX(layout.stride, align_up(offset + ATTRIBUTE_BYTES, 4));
        layout.stepFunction = MTLVertexStepFunctionConstant;
        layout.stepRate = 0;
    }
}

MTLVertexDescriptor *vertex_layout(const struct pipeline_key *key)
{
    MTLVertexDescriptor *descriptor = [MTLVertexDescriptor new];
    for (uint32_t i = 0; i < ATTRIBUTE_COUNT; i++) {
        if (key->attributes[i]) {
            describe_attribute(descriptor, key, i);
        }
    }

    return descriptor;
}
