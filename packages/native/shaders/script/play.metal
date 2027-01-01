constant bool script_depth [[function_constant(0)]];
constant bool script_discards [[function_constant(1)]];
constant uint script_kind [[function_constant(2)]];
constant bool script_floats = script_kind == 0;
constant bool script_ints = script_kind == 1;
constant bool script_uints = script_kind == 2;

struct stage {
    constant uint4 *script;
    constant chosen_sampler *filters;
    constant uint4 *fetches;
    device uchar *ram;
    constant uint *pages;
    uint vertex_index;
    uint instance;
    uint first;
    bool front;
};

static float4 carried(thread const partner &in, uint group)
{
    switch (group) {
        case 8: return in.a8p;
        case 9: return in.a9p;
        case 10: return in.a10p;
        case 11: return in.a11p;
        case 12: return in.a12p;
        case 13: return in.a13p;
        case 14: return in.a14p;
        case 15: return in.a15p;
        case 16: return in.a16p;
        case 17: return in.a17p;
        case 18: return in.a18p;
        case 19: return in.a19p;
        case 40: return in.a8l * in.position.w;
        case 41: return in.a9l * in.position.w;
        case 42: return in.a10l * in.position.w;
        case 43: return in.a11l * in.position.w;
        case 44: return in.a12l * in.position.w;
        case 45: return in.a13l * in.position.w;
        case 46: return in.a14l * in.position.w;
        case 47: return in.a15l * in.position.w;
        default: return in.position;
    }
}

static uint received(
    thread const stage &at, thread const partner &in, uint source)
{
    if (source >= 256) {
        return attribute(at.fetches, source - 256, at.vertex_index,
            at.instance, at.first, at.ram);
    }
    if (source >= 32) {
        return as_type<uint>(carried(in, source >> 2)[source & 3]);
    }
    switch (source) {
        case 0: return at.vertex_index;
        case 1: return at.instance;
        case 6: return at.front;
        default: return as_type<uint>(in.position[source - 2]);
    }
}

template <bool PIXEL, uint SLOTS>
static void play(thread const stage &at, thread machine &self,
    planar_set planars, layered_set layereds, shadow_set shadows,
    layered_shadow_set layered_shadows, solid_set solids, cubic_set cubics,
    layered_cubic_set layered_cubics, multiple_set multiples,
    thread const partner &in, thread uint (&results)[SLOTS])
{
    uint place = 0;
    while (true) {
        if (PIXEL && place != quad_min(place)) {
            continue;
        }

        constant uint4 *row = at.script + place++;
        uint4 line = *row;
        uint action = line.x & 0xff;
        uint target = line.x >> 8 & 0xfff;
        uint detail = line.x >> 20;
        uint a = self.read(line.y);
        switch (action) {
            case STOP: return;
            case SKIP: place = a ? place : line.z; continue;
            case CASE: place = a == line.z ? line.w : place; continue;
            case JUMP: place = line.y; continue;
            case GIVEN: results[detail] = a; continue;
            case DISCARDED:
                if constexpr (PIXEL) {
                    if (script_discards && a) {
                        discard_fragment();
                    }
                }
                continue;
            case RECEIVED:
                self.registers[target] = received(at, in, detail);
                continue;
            case INDEXED:
                self.registers[target] = self.banks[detail][(a & 4095) << 2
                    | (self.read(line.z) & 3)];
                continue;
            case LOADED: {
                uint4 found =
                    load(a, self.read(line.z), detail, at.ram, at.pages);
                for (uint i = 0; i < detail; i++) {
                    self.registers[target + i] = found[i];
                }
                continue;
            }
            case SAMPLED: {
                uint4 found = as_type<uint4>(look(planars, layereds, shadows,
                    layered_shadows, solids, cubics, layered_cubics, multiples,
                    at.filters, detail, line.y, ask(self, row, detail)));
                place += detail & 128 ? 2 : 1;
                uint form = detail & 7;
                self.registers[target] = found.x;
                if (form != 2 && form != 3) {
                    self.registers[target + 1] = found.y;
                    self.registers[target + 2] = found.z;
                    self.registers[target + 3] = found.w;
                }
                continue;
            }
            default:
                self.registers[target] = calculate(
                    action, detail, a, self.read(line.z), self.read(line.w));
        }
    }
}
