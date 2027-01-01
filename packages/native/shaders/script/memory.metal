static uint4 load(
    uint low, uint high, uint words, device uchar *ram, constant uint *pages)
{
    uint page = pages[(high << 16 | low >> 16) & 0xffffff];
    if (page == ~0u) {
        return 0;
    }

    device uint *from =
        (device uint *) (ram + ((ulong) page << 12) + (low & 0xffff));
    uint4 found = 0;
    for (uint i = 0; i < words; i++) {
        found[i] = from[i];
    }
    return found;
}

static uint attribute(constant uint4 *fetches, uint place, uint vertex_index,
    uint instance, uint first, device uchar *ram)
{
    constant uint4 *fetch = fetches + 3 * (place >> 2);
    uint4 layout = fetch[0];
    uint4 format = fetch[1];
    uint part = 8 * (place & 3);
    uint shift = format.x >> part & 255;
    uint width = format.y >> part & 255;
    if (!width) {
        return (place & 3) == 3 ? (format.z < 2 ? 1 : 0x3f800000) : 0;
    }

    uint row = layout.w ? first + instance / layout.w : vertex_index;
    ulong start = as_type<ulong>(layout.xy) + (ulong) layout.z * row;
    shift += uint(start & 3) << 3;
    device uint *words = (device uint *) (ram + (start & ~3ull));
    uint raw = words[shift >> 5] >> (shift & 31);
    uint spare = 32 - width & 31;
    uint top = raw << spare;
    bool negative = 1u << format.z & 0x32;
    uint whole = negative ? uint(int(top) >> spare) : top >> spare;
    if (format.z < 2 || format.z == 6) {
        return whole;
    }
    if (format.z == 2) {
        uint wide = top >> spare << (format.w >> part & 255);
        return as_type<uint>(float(as_type<half>(ushort(wide))));
    }

    float real = float(int(whole)) / as_type<float>(fetch[2][place & 3]);
    return as_type<uint>(format.z == 4 && real < -1 ? -1.0f : real);
}
