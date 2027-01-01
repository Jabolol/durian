struct partner {
    float4 position [[position, invariant]];
    float size [[point_size]];
    float4 a8p [[user(a8p), center_perspective]];
    float4 a9p [[user(a9p), center_perspective]];
    float4 a10p [[user(a10p), center_perspective]];
    float4 a11p [[user(a11p), center_perspective]];
    float4 a12p [[user(a12p), center_perspective]];
    float4 a13p [[user(a13p), center_perspective]];
    float4 a14p [[user(a14p), center_perspective]];
    float4 a15p [[user(a15p), center_perspective]];
    float4 a16p [[user(a16p), center_perspective]];
    float4 a17p [[user(a17p), center_perspective]];
    float4 a18p [[user(a18p), center_perspective]];
    float4 a19p [[user(a19p), center_perspective]];
    float4 a8l [[user(a8l), center_perspective]];
    float4 a9l [[user(a9l), center_perspective]];
    float4 a10l [[user(a10l), center_perspective]];
    float4 a11l [[user(a11l), center_perspective]];
    float4 a12l [[user(a12l), center_perspective]];
    float4 a13l [[user(a13l), center_perspective]];
    float4 a14l [[user(a14l), center_perspective]];
    float4 a15l [[user(a15l), center_perspective]];
};

vertex partner partner_vertex(uint index [[vertex_id]])
{
    float4 value = float4(index);
    return {value, 1, value, value, value, value, value, value, value, value,
        value, value, value, value, value, value, value, value, value, value,
        value, value};
}

fragment float4 partner_fragment(partner in [[stage_in]])
{
    return in.a8p + in.a9p + in.a10p + in.a11p + in.a12p + in.a13p + in.a14p
        + in.a15p + in.a16p + in.a17p + in.a18p + in.a19p + in.a8l + in.a9l
        + in.a10l + in.a11l + in.a12l + in.a13l + in.a14l + in.a15l;
}
