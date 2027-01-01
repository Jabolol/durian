static bool4 is_real(uint4 value)
{
    uint4 exponent = extract_bits(value, 23, 8);
    return (value << 1) == 0 || (exponent > 63 && exponent < 191);
}

static bool is_turned(float3 before, float3 now)
{
    float first = length(before);
    float last = length(now);
    return min(first, last) > 0 && abs(first - last) <= last / 8;
}

static uint4 halfway(
    uint4 older, uint4 before, uint4 now, motion eye, bool light)
{
    float4 start = as_type<float4>(before);
    float4 end = as_type<float4>(now);
    bool4 usable = is_real(before) && is_real(now);
    bool2 pointer = before.yw == now.yw && now.yw != 0 && now.yw < 0x100;
    usable.xz = usable.xz && !pointer;

    float4 middle = (start + end) / 2;
    bool turned = all(usable.xyz) && is_turned(start.xyz, end.xyz)
        && (!light || (usable.w && meets_eye(start, end, eye)));
    if (turned) {
        middle = turn_halfway(
            select(0, start, usable), select(0, end, usable), eye);
    }

    float4 drift = start - as_type<float4>(older);
    float4 jump = end - start - drift;
    float4 whole = round(jump);
    bool4 even = !usable || abs(jump - whole) < 0.01f;
    bool4 wrapped =
        is_real(older) && whole != 0 && abs(drift) < 0.25f && all(even);
    middle = select(middle, end - drift / 2, wrapped);
    return select(now, as_type<uint4>(middle), usable);
}

static float largest_step(
    device const uint4 *before, device const uint4 *now, uint count)
{
    float largest = 0;
    for (uint i = 0; i < count; i++) {
        bool4 usable = is_real(before[i]) && is_real(now[i]);
        float4 start = select(0, as_type<float4>(before[i]), usable);
        float4 end = select(0, as_type<float4>(now[i]), usable);
        float size = length(start) + length(end) + 1e-3f;
        largest = max(largest, distance(start, end) / size);
    }

    return largest;
}

static bool is_other(constant tween_chunk &start)
{
    if (!start.guessed || !start.older) {
        return start.guessed;
    }

    float last = largest_step(start.older, start.before, start.known);
    float next = largest_step(start.before, start.now, start.known);
    return next > 4 * last + 0.01f;
}

static bool is_far(float3 older, float3 before, float3 now)
{
    return distance(now, before + (before - older)) > 8;
}

static bool is_elsewhere(constant tween_chunk &start)
{
    device const uint4 *older = start.older ? start.older : start.before;
    if (start.known >= 3) {
        pose first = pose_at(start.before);
        pose last = pose_at(start.now);
        if (is_square(first.turn) && is_square(last.turn)) {
            return is_far(pose_at(older).offset, first.offset, last.offset);
        }
    }

    for (uint i = 0; i < start.known; i++) {
        float3 first = as_type<float4>(start.before[i]).xyz;
        float3 last = as_type<float4>(start.now[i]).xyz;
        if (all(is_real(start.before[i]) && is_real(start.now[i]))
            && min(length(first), length(last)) > 50
            && is_far(as_type<float4>(older[i]).xyz, first, last)) {
            return true;
        }
    }

    return false;
}

static uint4 blend(constant tween_chunk *chunks, uint2 at, uint4 now)
{
    constant tween_chunk &chunk = chunks[at.y];
    constant tween_chunk &start = chunks[at.y - chunk.place];
    if (at.x >= chunk.known) {
        return now;
    }

    uint4 before = chunk.before[at.x];
    uint4 older = chunk.older ? chunk.older[at.x] : before;
    if (all(older == now) || all(before == now) || is_cut(*chunks)
        || is_other(start)
        || (at.y > chunks->rows / 16 && !chunk.light && is_elsewhere(start))) {
        return now;
    }

    float4 first = as_type<float4>(before);
    float4 last = as_type<float4>(now);
    uint4 made;
    if (all(is_real(before) && is_real(now))
        && (move_with_view(&start, first, last, made)
            || move_with_view(chunks, first, last, made))) {
        return made;
    }

    float3 eye = eye_of(pose_at(chunks->now));
    bool light = chunk.light || is_camera_row(chunks, last, eye);
    return halfway(older, before, now, eye_motion(start), light);
}

kernel void tween(constant tween_chunk *chunks [[buffer(0)]],
    uint2 at [[thread_position_in_grid]])
{
    constant tween_chunk &chunk = chunks[at.y];
    if (at.x >= chunk.count) {
        return;
    }

    uint4 now = chunk.now[at.x];
    chunk.kept[at.x] = now;
    if (chunk.made) {
        chunk.made[at.x] = blend(chunks, at, now);
    }
}
