struct transfer_side {
    ulong address;
    ulong slice;
    uint pitch;
    uint tiled;
    uint host;
    uint block_height;
    uint block_depth;
    uint gobs;
    uint x;
    uint y;
    uint z;
    uint padding;
};

struct transfer_parameters {
    transfer_side source;
    transfer_side target;
    uint unit;
    uint component_bytes;
    uint source_components;
    uint target_components;
    uint map;
    uint constants[2];
    uint padding;
};

struct guest {
    device const uint *pages;
    ulong ram;
};

static ulong translate(guest memory, ulong address)
{
    uint page = memory.pages[address >> 16];
    return page == 0xffffffff
        ? 0
        : memory.ram + (ulong(page) << 12) + (address & 0xffff);
}

static ulong locate(
    constant transfer_side &side, guest memory, uint byte, uint line)
{
    uint3 at = uint3(side.x + byte, side.y + line, side.z);
    ulong address = side.address;
    if (!side.tiled) {
        address += ulong(at.y) * side.pitch + at.x;
        return side.host ? address : translate(memory, address);
    }

    address += (at.z >> side.block_depth) * side.slice;
    address +=
        block_offset(at, side.gobs, side.block_height, side.block_depth);
    return translate(memory, address);
}

template <typename T>
static void move(ulong target, ulong source)
{
    if (target) {
        *reinterpret_cast<device T *>(target) =
            source ? *reinterpret_cast<device const T *>(source) : T(0);
    }
}

kernel void transfer_units(device const uint *pages [[buffer(0)]],
    device uchar *ram [[buffer(1)]],
    constant transfer_parameters &parameters [[buffer(2)]],
    uint2 at [[thread_position_in_grid]])
{
    guest memory = {pages, ulong(ram)};
    uint byte = at.x * parameters.unit;
    ulong source = locate(parameters.source, memory, byte, at.y);
    ulong target = locate(parameters.target, memory, byte, at.y);
    switch (parameters.unit) {
        case 16: move<uint4>(target, source); break;
        case 4: move<uint>(target, source); break;
        default: move<uchar>(target, source); break;
    }
}

kernel void transfer_components(device const uint *pages [[buffer(0)]],
    device uchar *ram [[buffer(1)]],
    constant transfer_parameters &parameters [[buffer(2)]],
    uint2 at [[thread_position_in_grid]])
{
    guest memory = {pages, ulong(ram)};
    uint size = parameters.component_bytes;
    uint source = at.x * size * parameters.source_components;
    uint target = at.x * size * parameters.target_components;
    for (uint i = 0; i < parameters.target_components; i++) {
        uint from = parameters.map >> (4 * i) & 7;
        for (uint j = 0; j < size && from < 6; j++) {
            ulong to =
                locate(parameters.target, memory, target + i * size + j, at.y);
            if (from < 4) {
                move<uchar>(to,
                    locate(parameters.source, memory, source + from * size + j,
                        at.y));
            } else if (to) {
                *reinterpret_cast<device uchar *>(to) =
                    uchar(parameters.constants[from - 4] >> (8 * j));
            }
        }
    }
}
