struct clear_parameters {
    float4 color;
    float depth;
    uint layer;
};

struct clear_vertex {
    float4 position [[position]];
    uint layer [[render_target_array_index]];
};

vertex clear_vertex clear_corner(uint index [[vertex_id]],
    constant clear_parameters &parameters [[buffer(0)]])
{
    float2 corner = float2((index & 1) * 4.0 - 1.0, (index >> 1) * 4.0 - 1.0);
    return {float4(corner, parameters.depth, 1.0), parameters.layer};
}

#define CLEAR(NAME, TYPE, INDEX)                             \
    struct NAME##_result_##INDEX {                           \
        TYPE color [[color(INDEX)]];                         \
    };                                                       \
    fragment NAME##_result_##INDEX clear_##NAME##_##INDEX(   \
        constant clear_parameters &parameters [[buffer(0)]]) \
    {                                                        \
        return {as_type<TYPE>(parameters.color)};            \
    }

#define CLEARS(INDEX)           \
    CLEAR(float, float4, INDEX) \
    CLEAR(sint, int4, INDEX)    \
    CLEAR(uint, uint4, INDEX)

CLEARS(0)
CLEARS(1)
CLEARS(2)
CLEARS(3)
CLEARS(4)
CLEARS(5)
CLEARS(6)
CLEARS(7)
