static float curve(uint kind, float x)
{
    switch (kind) {
        case 0: return precise::cos(x);
        case 1: return precise::sin(x);
        case 2: return fast::exp2(x);
        case 3: return fast::log2(x);
        case 4: return 1.0f / x;
        case 5: return fast::rsqrt(x);
        default: return fast::sqrt(x);
    }
}

static float rounded(uint mode, float x)
{
    switch (mode) {
        case 0: return fast::rint(x);
        case 1: return fast::floor(x);
        case 2: return fast::ceil(x);
        default: return fast::trunc(x);
    }
}

template <typename T>
static uint related(uint relation, T x, T y)
{
    uint found = select(select(select(8u, 4u, x > y), 2u, x == y), 1u, x < y);
    return (relation & found) != 0;
}

static uint calculate(uint action, uint detail, uint a, uint b, uint c)
{
    float x = as_type<float>(a);
    float y = as_type<float>(b);
    switch (action) {
        case PLUS: return as_type<uint>(x + y);
        case TIMES: return as_type<uint>(x * y);
        case TIMES_PLUS: return as_type<uint>(fma(x, y, as_type<float>(c)));
        case LEAST: return as_type<uint>(fast::fmin(x, y));
        case MOST: return as_type<uint>(fast::fmax(x, y));
        case CLAMP: return as_type<uint>(fast::saturate(x));
        case ROUNDED: return as_type<uint>(rounded(detail, x));
        case CURVED: return as_type<uint>(curve(detail, x));
        case COMPARED: return related(detail, x, y);
        case COMPARED_SIGNED: return related(detail, int(a), int(b));
        case COMPARED_UNSIGNED: return related(detail, a, b);
        case WHOLE_PLUS: return a + b;
        case WHOLE_MINUS: return a - b;
        case WHOLE_TIMES: return a * b;
        case WHOLE_ABSOLUTE: return abs(int(a));
        case HIGH: return mulhi(a, b);
        case HIGH_SIGNED: return mulhi(int(a), int(b));
        case BOTH: return a & b;
        case EITHER: return a | b;
        case DIFFERING: return a ^ b;
        case LEFT: return a << (b & 31);
        case RIGHT: return a >> (b & 31);
        case RIGHT_SIGNED: return int(a) >> (b & 31);
        case WHOLE_LEAST: return min(a, b);
        case WHOLE_LEAST_SIGNED: return min(int(a), int(b));
        case WHOLE_MOST: return max(a, b);
        case WHOLE_MOST_SIGNED: return max(int(a), int(b));
        case TAKEN: return extract_bits(a, b, c);
        case TAKEN_SIGNED: return extract_bits(int(a), b, c);
        case MERGED: return (a & 0xffff) | b << 16;
        case REVERSED: return reverse_bits(a);
        case COUNTED: return popcount(a);
        case LEADING: return 31 - clz(a);
        case LEADING_SIGNED: return 31 - clz(a ^ uint(int(a) >> 31));
        case BOTH_HOLD: return a && b;
        case EITHER_HOLDS: return a || b;
        case ONE_HOLDS: return (a != 0) != (b != 0);
        case REFUSED: return a == 0;
        case CHOSEN: return a ? b : c;
        case REAL: return as_type<uint>(float(a));
        case REAL_SIGNED: return as_type<uint>(float(int(a)));
        case WHOLE: return uint(x);
        case WHOLE_SIGNED: return int(x);
        case UNPACKED: return as_type<uint>(float(as_type<half2>(a)[detail]));
        case PACKED: return as_type<uint>(half2(float2(x, y)));
        default: return a;
    }
}
