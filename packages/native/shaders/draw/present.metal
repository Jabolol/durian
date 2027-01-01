struct present_vertex {
    float4 position [[position]];
    float2 coordinate;
};

struct present_parameters {
    float4 target;
    float2 origin;
    float2 along_x;
    float2 along_y;
};

vertex present_vertex present_corner(uint index [[vertex_id]],
    constant present_parameters &parameters [[buffer(0)]])
{
    float2 corner = float2(index & 1, index >> 1);
    present_vertex out;
    out.position = float4(
        mix(parameters.target.xy, parameters.target.zw, corner), 0.0, 1.0);
    out.coordinate = parameters.origin + corner.x * parameters.along_x
        + corner.y * parameters.along_y;
    return out;
}

static float4 tap(
    texture2d<float> image, sampler smooth, float2 coordinate, float weight)
{
    return float4(image.sample(smooth, coordinate, level(0)).rgb, 1) * weight;
}

static float3 sharp_sample(
    texture2d<float> image, sampler smooth, float2 coordinate)
{
    float2 size = float2(image.get_width(), image.get_height());
    float2 at = coordinate * size;
    float2 texel = floor(at - 0.5f) + 0.5f;
    float2 part = at - texel;
    float2 first = part * (part * (1 - part / 2) - 0.5f);
    float2 second = 1 + part * part * (1.5f * part - 2.5f);
    float2 third = part * (0.5f + part * (2 - 1.5f * part));
    float2 last = part * part * (part - 1) / 2;
    float2 inner = second + third;

    float2 low = (texel - 1) / size;
    float2 middle = (texel + third / inner) / size;
    float2 high = (texel + 2) / size;
    float4 color = tap(image, smooth, middle, inner.x * inner.y)
        + tap(image, smooth, float2(low.x, middle.y), first.x * inner.y)
        + tap(image, smooth, float2(high.x, middle.y), last.x * inner.y)
        + tap(image, smooth, float2(middle.x, low.y), inner.x * first.y)
        + tap(image, smooth, float2(middle.x, high.y), inner.x * last.y);
    return saturate(color.rgb / color.a);
}

kernel void present(constant present_parameters &parameters [[buffer(0)]],
    texture2d<float> image [[texture(0)]],
    texture2d<float, access::write> screen [[texture(1)]],
    sampler smooth [[sampler(0)]], uint2 place [[thread_position_in_grid]])
{
    float2 size = float2(screen.get_width(), screen.get_height());
    float2 at = (float2(place) + 0.5f) / size * float2(2, -2) + float2(-1, 1);
    float2 corner = (at - parameters.target.xy)
        / (parameters.target.zw - parameters.target.xy);
    float2 coordinate = parameters.origin + corner.x * parameters.along_x
        + corner.y * parameters.along_y;
    bool inside = all(corner >= 0) && all(corner <= 1);
    float3 color = inside ? sharp_sample(image, smooth, coordinate) : 0;
    screen.write(float4(color, 1), place);
}

fragment float4 blit_pixel(present_vertex in [[stage_in]],
    texture2d<float> image [[texture(0)]], sampler chosen [[sampler(0)]])
{
    return image.sample(chosen, in.coordinate, level(0));
}
