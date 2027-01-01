using planar_set = array<texture2d<float>, 24>;
using layered_set = array<texture2d_array<float>, 8>;
using shadow_set = array<depth2d<float>, 6>;
using layered_shadow_set = array<depth2d_array<float>, 4>;
using solid_set = array<texture3d<float>, 4>;
using cubic_set = array<texturecube<float>, 6>;
using layered_cubic_set = array<texturecube_array<float>, 6>;
using multiple_set = array<texture2d_ms<float>, 4>;

struct question {
    uint query;
    float3 at;
    uint layer;
    float reference;
    float level;
    uint sharp;
    int3 moves;
};

template <typename P>
static float4 planar(P picture, sampler way, question q)
{
    float2 at = q.at.xy;
    int2 moves = q.moves.xy;
    switch (q.query) {
        case 0: return picture.sample(way, at, moves);
        case 1: return picture.sample(way, at, level(q.level), moves);
        case 2: return picture.sample(way, at, bias(q.level), moves);
        case 3: return picture.gather(way, at, moves, component::x);
        case 4: return picture.gather(way, at, moves, component::y);
        case 5: return picture.gather(way, at, moves, component::z);
        case 6: return picture.gather(way, at, moves, component::w);
        case 7:
            return float4(picture.calculate_clamped_lod(way, at),
                picture.calculate_unclamped_lod(way, at), 0, 0);
        case 8:
            return as_type<float4>(uint4(picture.get_width(q.sharp),
                picture.get_height(q.sharp), 1, picture.get_num_mip_levels()));
        default: return picture.read(as_type<uint2>(at), q.sharp);
    }
}

template <typename P>
static float4 layered(P picture, sampler way, question q)
{
    float2 at = q.at.xy;
    int2 moves = q.moves.xy;
    switch (q.query) {
        case 0: return picture.sample(way, at, q.layer, moves);
        case 1: return picture.sample(way, at, q.layer, level(q.level), moves);
        case 2: return picture.sample(way, at, q.layer, bias(q.level), moves);
        case 3: return picture.gather(way, at, q.layer, moves, component::x);
        case 4: return picture.gather(way, at, q.layer, moves, component::y);
        case 5: return picture.gather(way, at, q.layer, moves, component::z);
        case 6: return picture.gather(way, at, q.layer, moves, component::w);
        case 7:
            return float4(picture.calculate_clamped_lod(way, at),
                picture.calculate_unclamped_lod(way, at), 0, 0);
        case 8:
            return as_type<float4>(
                uint4(picture.get_width(q.sharp), picture.get_height(q.sharp),
                    picture.get_array_size(), picture.get_num_mip_levels()));
        default: return picture.read(as_type<uint2>(at), q.layer, q.sharp);
    }
}

template <typename P>
static float4 solid(P picture, sampler way, question q)
{
    switch (q.query) {
        case 0: return picture.sample(way, q.at, q.moves);
        case 1: return picture.sample(way, q.at, level(q.level), q.moves);
        case 2: return picture.sample(way, q.at, bias(q.level), q.moves);
        case 7:
            return float4(picture.calculate_clamped_lod(way, q.at),
                picture.calculate_unclamped_lod(way, q.at), 0, 0);
        case 8:
            return as_type<float4>(
                uint4(picture.get_width(q.sharp), picture.get_height(q.sharp),
                    picture.get_depth(q.sharp), picture.get_num_mip_levels()));
        default: return picture.read(as_type<uint3>(q.at), q.sharp);
    }
}

static float4 cubic(texturecube<float> picture, sampler way, question q)
{
    switch (q.query) {
        case 0: return picture.sample(way, q.at);
        case 1: return picture.sample(way, q.at, level(q.level));
        case 2: return picture.sample(way, q.at, bias(q.level));
        case 7:
            return float4(picture.calculate_clamped_lod(way, q.at),
                picture.calculate_unclamped_lod(way, q.at), 0, 0);
        default:
            return as_type<float4>(uint4(picture.get_width(q.sharp),
                picture.get_height(q.sharp), 1, picture.get_num_mip_levels()));
    }
}

static float4 layered_cubic(
    texturecube_array<float> picture, sampler way, question q)
{
    switch (q.query) {
        case 0: return picture.sample(way, q.at, q.layer);
        case 1: return picture.sample(way, q.at, q.layer, level(q.level));
        case 2: return picture.sample(way, q.at, q.layer, bias(q.level));
        case 7:
            return float4(picture.calculate_clamped_lod(way, q.at),
                picture.calculate_unclamped_lod(way, q.at), 0, 0);
        default:
            return as_type<float4>(uint4(picture.get_width(q.sharp),
                picture.get_height(q.sharp), 6 * picture.get_array_size(),
                picture.get_num_mip_levels()));
    }
}

static float shadow(depth2d<float> picture, sampler way, question q)
{
    float2 at = q.at.xy;
    int2 moves = q.moves.xy;
    switch (q.query) {
        case 0: return picture.sample_compare(way, at, q.reference, moves);
        case 1:
            return picture.sample_compare(
                way, at, q.reference, level(q.level), moves);
        default:
            return picture.sample_compare(
                way, at, q.reference, bias(q.level), moves);
    }
}

static float layered_shadow(
    depth2d_array<float> picture, sampler way, question q)
{
    float2 at = q.at.xy;
    int2 moves = q.moves.xy;
    switch (q.query) {
        case 0:
            return picture.sample_compare(
                way, at, q.layer, q.reference, moves);
        case 1:
            return picture.sample_compare(
                way, at, q.layer, q.reference, level(q.level), moves);
        default:
            return picture.sample_compare(
                way, at, q.layer, q.reference, bias(q.level), moves);
    }
}

static float4 multiple(texture2d_ms<float> picture, question q)
{
    if (q.query == 8) {
        return as_type<float4>(
            uint4(picture.get_width(), picture.get_height(), 1, 1));
    }
    return picture.read(as_type<uint2>(q.at.xy), q.sharp);
}

static float4 look(planar_set planars, layered_set layereds,
    shadow_set shadows, layered_shadow_set layered_shadows, solid_set solids,
    cubic_set cubics, layered_cubic_set layered_cubics, multiple_set multiples,
    constant chosen_sampler *filters, uint form, uint places, question q)
{
    uint place = places & 0xff;
    sampler way = filters[places >> 8].way;
    switch (form & 7) {
        case 0: return planar(planars[place], way, q);
        case 1: return layered(layereds[place - 24], way, q);
        case 2: return shadow(shadows[place - 32], way, q);
        case 3: return layered_shadow(layered_shadows[place - 38], way, q);
        case 4: return solid(solids[place - 42], way, q);
        case 5: return cubic(cubics[place - 46], way, q);
        case 6: return layered_cubic(layered_cubics[place - 52], way, q);
        default: return multiple(multiples[place - 58], q);
    }
}

static question ask(
    thread const machine &self, constant uint4 *row, uint detail)
{
    question q;
    q.query = detail >> 3 & 15;
    q.at =
        float3(self.real(row[0].z), self.real(row[0].w), self.real(row[1].x));
    q.layer = self.read(row[1].y);
    q.reference = self.real(row[1].z);
    q.sharp = self.read(row[1].w);
    q.level = as_type<float>(q.sharp);
    q.moves = 0;
    if (detail & 128) {
        q.moves = int3(
            self.read(row[2].x), self.read(row[2].y), self.read(row[2].z));
    }
    return q;
}
