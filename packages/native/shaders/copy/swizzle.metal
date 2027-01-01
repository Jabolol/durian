struct swizzle_parameters {
    ulong slice_stride;
    uint block_height;
    uint block_depth;
    uint gobs;
    uint line;
    uint lines;
    uint volume;
};

static ulong block_offset(uint3 at, uint gobs, uint height, uint depth)
{
    ulong block = ulong(at.y >> (3 + height)) * gobs + (at.x >> 6);
    uint gob = (at.z & ((1u << depth) - 1)) << height;
    gob += (at.y >> 3) & ((1u << height) - 1);
    uint inside = (at.x & 0x20) << 3 | (at.y & 6) << 5 | (at.x & 0x10) << 1
        | (at.y & 1) << 4 | (at.x & 15);
    return (block << (9 + height + depth)) + (gob << 9) + inside;
}

static ulong tiled_offset(constant swizzle_parameters &parameters, uint3 at)
{
    uint height = parameters.block_height;
    uint depth = parameters.block_depth;
    ulong slice = at.z * parameters.slice_stride;
    if (parameters.volume) {
        uint rows = (parameters.lines + (8u << height) - 1) >> (3 + height);
        uint blocks = (at.z >> depth) * rows * parameters.gobs;
        slice = ulong(blocks) << (9 + height + depth);
    } else {
        at.z = 0;
    }

    at.x *= 16;
    return slice + block_offset(at, parameters.gobs, height, depth);
}

static ulong linear_index(constant swizzle_parameters &parameters, uint3 at)
{
    return (ulong(at.z) * parameters.lines + at.y) * parameters.line + at.x;
}

kernel void tiled_to_linear(device const uchar *tiled [[buffer(0)]],
    device uint4 *linear [[buffer(1)]],
    constant swizzle_parameters &parameters [[buffer(2)]],
    uint3 at [[thread_position_in_grid]])
{
    linear[linear_index(parameters, at)] =
        *(device const uint4 *) (tiled + tiled_offset(parameters, at));
}

kernel void linear_to_tiled(device uchar *tiled [[buffer(0)]],
    device const uint4 *linear [[buffer(1)]],
    constant swizzle_parameters &parameters [[buffer(2)]],
    uint3 at [[thread_position_in_grid]])
{
    *(device uint4 *) (tiled + tiled_offset(parameters, at)) =
        linear[linear_index(parameters, at)];
}

struct depth_parameters {
    uint packing;
    uint packed_line;
    uint depth_line;
    uint stencil_line;
};

constant uint depth_low_stencil_high = 2;
constant uint depth_high_stencil_low = 3;
constant uint depth_low = 4;
constant float depth_scale = 16777215.0;

kernel void unpack_depth(device const uint *packed [[buffer(0)]],
    device float *depth [[buffer(1)]], device uchar *stencil [[buffer(2)]],
    constant depth_parameters &parameters [[buffer(3)]],
    uint2 at [[thread_position_in_grid]])
{
    uint to = at.y * parameters.depth_line + at.x;
    uint mark = at.y * parameters.stencil_line + at.x;
    if (parameters.packing >= 5) {
        uint from = at.y * parameters.packed_line + at.x * 2;
        depth[to] = as_type<float>(packed[from]);
        stencil[mark] = uchar(packed[from + 1]);
        return;
    }

    uint value = packed[at.y * parameters.packed_line + at.x];
    bool high = parameters.packing == depth_high_stencil_low;
    depth[to] = float(high ? value >> 8 : value & 0xffffff) / depth_scale;
    if (parameters.packing != depth_low) {
        stencil[mark] = uchar(high ? value : value >> 24);
    }
}

kernel void pack_depth(device uint *packed [[buffer(0)]],
    device const float *depth [[buffer(1)]],
    device const uchar *stencil [[buffer(2)]],
    constant depth_parameters &parameters [[buffer(3)]],
    uint2 at [[thread_position_in_grid]])
{
    float value = depth[at.y * parameters.depth_line + at.x];
    uint mark = parameters.packing == depth_low
        ? 0
        : stencil[at.y * parameters.stencil_line + at.x];
    if (parameters.packing >= 5) {
        uint to = at.y * parameters.packed_line + at.x * 2;
        packed[to] = as_type<uint>(value);
        packed[to + 1] = mark;
        return;
    }

    uint fixed = uint(rint(saturate(value) * depth_scale));
    bool high = parameters.packing == depth_high_stencil_low;
    packed[at.y * parameters.packed_line + at.x] =
        high ? fixed << 8 | mark : fixed | mark << 24;
}
