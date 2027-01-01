vertex partner script_vertex(uint vertex_index [[vertex_id]],
    uint instance [[instance_id]], uint first [[base_instance]],
    constant uint *c0 [[buffer(0)]], constant uint *c1 [[buffer(1)]],
    constant uint *c2 [[buffer(2)]], constant uint *c3 [[buffer(3)]],
    constant uint *c4 [[buffer(4)]], constant uint *c5 [[buffer(5)]],
    constant uint *c6 [[buffer(6)]], constant uint *c7 [[buffer(7)]],
    constant float4 *support [[buffer(8)]],
    constant chosen_sampler *filters [[buffer(9)]],
    device uchar *ram [[buffer(10)]], constant uint *pages [[buffer(11)]],
    constant uint4 *fetches [[buffer(12)]],
    constant uint4 *script [[buffer(13)]], planar_set planars [[texture(0)]],
    layered_set layereds [[texture(24)]], shadow_set shadows [[texture(32)]],
    layered_shadow_set layered_shadows [[texture(38)]],
    solid_set solids [[texture(42)]], cubic_set cubics [[texture(46)]],
    layered_cubic_set layered_cubics [[texture(52)]],
    multiple_set multiples [[texture(58)]])
{
    machine self;
    constant uint *banks[] = {c0, c1, c2, c3, c4, c5, c6, c7,
        (constant uint *) script, (constant uint *) support};
    for (uint i = 0; i < MACHINE_BANKS; i++) {
        self.banks[i] = banks[i];
    }
    stage at = {script, filters, fetches, ram, pages, vertex_index,
        instance - first, first, false};
    partner out = {};
    uint results[80] = {};
    results[27] = as_type<uint>(support[2].y);
    results[31] = as_type<uint>(1.0f);
    play<false>(at, self, planars, layereds, shadows, layered_shadows, solids,
        cubics, layered_cubics, multiples, out, results);

    thread float4 *slots = (thread float4 *) results;
    float4 place = slots[7];
    float depth = place.z == place.w ? place.w * support[0].z
                                     : (place.z + place.w) * 0.5f;
    out.position = float4(place.xy * support[0].xy, depth, place.w);
    out.size = slots[6].w;
    out.a8p = slots[8];
    out.a9p = slots[9];
    out.a10p = slots[10];
    out.a11p = slots[11];
    out.a12p = slots[12];
    out.a13p = slots[13];
    out.a14p = slots[14];
    out.a15p = slots[15];
    out.a16p = slots[16];
    out.a17p = slots[17];
    out.a18p = slots[18];
    out.a19p = slots[19];
    out.a8l = slots[8] * place.w;
    out.a9l = slots[9] * place.w;
    out.a10l = slots[10] * place.w;
    out.a11l = slots[11] * place.w;
    out.a12l = slots[12] * place.w;
    out.a13l = slots[13] * place.w;
    out.a14l = slots[14] * place.w;
    out.a15l = slots[15] * place.w;
    return out;
}

struct shaded {
    float4 colors0 [[color(0), function_constant(script_floats)]];
    int4 ints0 [[color(0), function_constant(script_ints)]];
    uint4 uints0 [[color(0), function_constant(script_uints)]];
    float4 colors1 [[color(1)]];
    float4 colors2 [[color(2)]];
    float4 colors3 [[color(3)]];
    float4 colors4 [[color(4)]];
    float4 colors5 [[color(5)]];
    float4 colors6 [[color(6)]];
    float4 colors7 [[color(7)]];
    float depth [[depth(any), function_constant(script_depth)]];
};

fragment shaded script_fragment(partner in [[stage_in]],
    bool front [[front_facing]], constant uint *c0 [[buffer(0)]],
    constant uint *c1 [[buffer(1)]], constant uint *c2 [[buffer(2)]],
    constant uint *c3 [[buffer(3)]], constant uint *c4 [[buffer(4)]],
    constant uint *c5 [[buffer(5)]], constant uint *c6 [[buffer(6)]],
    constant uint *c7 [[buffer(7)]], constant float4 *support [[buffer(8)]],
    constant chosen_sampler *filters [[buffer(9)]],
    device uchar *ram [[buffer(10)]], constant uint *pages [[buffer(11)]],
    constant uint4 *script [[buffer(13)]], planar_set planars [[texture(0)]],
    layered_set layereds [[texture(24)]], shadow_set shadows [[texture(32)]],
    layered_shadow_set layered_shadows [[texture(38)]],
    solid_set solids [[texture(42)]], cubic_set cubics [[texture(46)]],
    layered_cubic_set layered_cubics [[texture(52)]],
    multiple_set multiples [[texture(58)]])
{
    machine self;
    constant uint *banks[] = {c0, c1, c2, c3, c4, c5, c6, c7,
        (constant uint *) script, (constant uint *) support};
    for (uint i = 0; i < MACHINE_BANKS; i++) {
        self.banks[i] = banks[i];
    }
    stage at = {script, filters, nullptr, ram, pages, 0, 0, 0, front};
    partner given = in;
    given.position.xy = in.position.xy * support[1].xy + support[1].zw;
    uint results[36];
    play<true>(at, self, planars, layereds, shadows, layered_shadows, solids,
        cubics, layered_cubics, multiples, given, results);

    thread float4 *slots = (thread float4 *) results;
    shaded out;
    if (script_floats) {
        out.colors0 = slots[0];
    }
    if (script_ints) {
        out.ints0 = as_type<int4>(slots[0]);
    }
    if (script_uints) {
        out.uints0 = as_type<uint4>(slots[0]);
    }
    out.colors1 = slots[1];
    out.colors2 = slots[2];
    out.colors3 = slots[3];
    out.colors4 = slots[4];
    out.colors5 = slots[5];
    out.colors6 = slots[6];
    out.colors7 = slots[7];
    if (script_depth) {
        out.depth = slots[8].x;
    }
    return out;
}
