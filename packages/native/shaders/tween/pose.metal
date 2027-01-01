struct pose {
    float3x3 turn;
    float3 offset;
    bool rigid;
};

struct motion {
    float3 before;
    float3 now;
    bool usable;
};

static float3 lengths_of(float3x3 turn)
{
    return float3(length(turn[0]), length(turn[1]), length(turn[2]));
}

static float3 corners_of(float3x3 turn)
{
    return float3(
        dot(turn[0], turn[1]), dot(turn[1], turn[2]), dot(turn[2], turn[0]));
}

static pose pose_at(device const uint4 *rows)
{
    float4 x = as_type<float4>(rows[0]);
    float4 y = as_type<float4>(rows[1]);
    float4 z = as_type<float4>(rows[2]);
    float3x3 turn = float3x3(x.xyz, y.xyz, z.xyz);
    return {
        .turn = turn,
        .offset = float3(x.w, y.w, z.w),
        .rigid = all(abs(lengths_of(turn) - 1) < 0.01f)
            && all(abs(corners_of(turn)) < 0.01f),
    };
}

static float3 eye_of(pose view)
{
    return -(view.turn * view.offset);
}

static bool is_square(float3x3 turn)
{
    float3 lengths = lengths_of(turn);
    return all(lengths > 0)
        && all(abs(corners_of(turn)) < 0.02f * lengths * lengths.yzx);
}

static float reach(float4 row, float3 eye)
{
    return row.w + dot(row.xyz, eye);
}

static bool meets_eye(float4 before, float4 now, motion eye)
{
    float error = 4e-6f * length(now.xyz) * length(eye.now) + 1e-4f;
    return eye.usable
        && abs(reach(before, eye.before) - reach(now, eye.now)) < error;
}

static float4 turn_halfway(float4 before, float4 now, motion eye)
{
    float first = length(before.xyz);
    float last = length(now.xyz);
    if (dot(before.xyz, now.xyz) < first * last / 2) {
        return now;
    }

    float4 middle = (before + now) / 2;
    middle.xyz *= (first + last) / 2 / length(middle.xyz);
    if (meets_eye(before, now, eye)) {
        float3 place = (eye.before + eye.now) / 2;
        middle.w = (reach(before, eye.before) + reach(now, eye.now)) / 2
            - dot(middle.xyz, place);
    }
    return middle;
}

static float4 to_world(float4 row, pose view)
{
    return float4(view.turn * row.xyz, reach(row, view.offset));
}
