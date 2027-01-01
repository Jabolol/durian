struct tween_chunk {
    device const uint4 *now;
    device const uint4 *before;
    device const uint4 *older;
    device uint4 *kept;
    device uint4 *made;
    uint count;
    uint place;
    uint guessed;
    uint rows;
    uint light;
    uint known;
};

static motion eye_motion(constant tween_chunk &start)
{
    if (start.known < 3) {
        return {.usable = false};
    }

    pose before = pose_at(start.before);
    pose now = pose_at(start.now);
    motion eye = {eye_of(before), eye_of(now), before.rigid && now.rigid};
    eye.usable = eye.usable
        && distance(eye.before, eye.now) < distance(before.offset, now.offset);
    return eye;
}

static bool is_cut(constant tween_chunk &camera)
{
    if (camera.known < 3 || !camera.older) {
        return false;
    }

    pose older = pose_at(camera.older);
    pose before = pose_at(camera.before);
    pose now = pose_at(camera.now);
    if (!older.rigid || !before.rigid || !now.rigid) {
        return false;
    }

    float3 turns = float3(dot(before.turn[0], now.turn[0]),
        dot(before.turn[1], now.turn[1]), dot(before.turn[2], now.turn[2]));
    float last = distance(eye_of(older), eye_of(before));
    float next = distance(eye_of(before), eye_of(now));
    return any(turns < 0.966f) || next > 4 * last + 30;
}

static float4 to_view(float4 row, constant tween_chunk *camera, motion eye)
{
    float4 rows[3];
    for (uint i = 0; i < 3; i++) {
        rows[i] = turn_halfway(as_type<float4>(camera->before[i]),
            as_type<float4>(camera->now[i]), eye);
    }
    float3 turned = row.xyz * float3x3(rows[0].xyz, rows[1].xyz, rows[2].xyz);
    float3 offset = float3(rows[0].w, rows[1].w, rows[2].w);
    return float4(turned, row.w - dot(turned, offset));
}

static bool is_camera_row(constant tween_chunk *camera, float4 row, float3 eye)
{
    float size = length(row.xyz);
    float error = 1e-3f * size;
    for (uint i = 0; size > 0 && i < camera->rows; i++) {
        float4 other = as_type<float4>(camera[i / 16].now[i % 16]);
        if (all(abs(row.xyz - other.xyz) < error)
            && abs(row.w - other.w) < error * (length(eye) + 1)) {
            return true;
        }
    }

    return false;
}

static bool move_with_view(constant tween_chunk *camera, float4 before,
    float4 now, thread uint4 &made)
{
    if (!camera->made || camera->known < 3 || length(now.xyz) == 0) {
        return false;
    }

    pose start = pose_at(camera->before);
    pose end = pose_at(camera->now);
    motion eye = {eye_of(start), eye_of(end), true};
    float4 last = to_world(now, end);
    if (!start.rigid || !end.rigid || !is_camera_row(camera, last, eye.now)) {
        return false;
    }

    float4 middle = (to_world(before, start) + last) / 2;
    made = as_type<uint4>(to_view(middle, camera, eye));
    return true;
}
