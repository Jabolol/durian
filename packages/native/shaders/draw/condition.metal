struct condition_side {
    ulong value;
    uint first;
    uint last;
};

struct condition_decision {
    condition_side sides[2];
    uint equal;
    uint draw[5];
};

static ulong condition_value(device const ulong *results,
    device const condition_side &side, uint counters)
{
    ulong value = side.value;
    for (uint i = side.first; i != side.last; i++) {
        value += results[i % counters];
    }

    return value;
}

kernel void decide_draws(device const ulong *results [[buffer(0)]],
    device condition_decision *decisions [[buffer(1)]],
    constant uint &counters [[buffer(2)]],
    uint index [[thread_position_in_grid]])
{
    device condition_decision &decision = decisions[index];
    ulong left = condition_value(results, decision.sides[0], counters);
    ulong right = condition_value(results, decision.sides[1], counters);
    if ((left == right) != bool(decision.equal)) {
        decision.draw[1] = 0;
    }
}
