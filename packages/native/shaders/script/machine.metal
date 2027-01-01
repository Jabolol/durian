#pragma METAL fp math_mode(safe)
#pragma METAL fp contract(off)

enum action : uint {
    STOP,
    MOVE,
    PLUS,
    TIMES,
    TIMES_PLUS,
    LEAST,
    MOST,
    CLAMP,
    ROUNDED,
    CURVED,
    COMPARED,
    COMPARED_SIGNED,
    COMPARED_UNSIGNED,
    WHOLE_PLUS,
    WHOLE_MINUS,
    WHOLE_TIMES,
    WHOLE_ABSOLUTE,
    HIGH,
    HIGH_SIGNED,
    BOTH,
    EITHER,
    DIFFERING,
    LEFT,
    RIGHT,
    RIGHT_SIGNED,
    WHOLE_LEAST,
    WHOLE_LEAST_SIGNED,
    WHOLE_MOST,
    WHOLE_MOST_SIGNED,
    TAKEN,
    TAKEN_SIGNED,
    MERGED,
    REVERSED,
    COUNTED,
    LEADING,
    LEADING_SIGNED,
    BOTH_HOLD,
    EITHER_HOLDS,
    ONE_HOLDS,
    REFUSED,
    CHOSEN,
    REAL,
    REAL_SIGNED,
    WHOLE,
    WHOLE_SIGNED,
    UNPACKED,
    PACKED,
    INDEXED,
    LOADED,
    RECEIVED,
    FETCHED,
    GIVEN,
    DISCARDED,
    SAMPLED,
    JUMP,
    SKIP,
    CASE,
};

constant uint MACHINE_REGISTERS = 128;
constant uint MACHINE_BANKS = 10;
constant uint OWN_BANK = 8;
constant uint SUPPORT_BANK = 9;
constant uint BANK_FLAG = 1u << 29;

struct chosen_sampler {
    sampler way;
};

struct machine {
    uint registers[MACHINE_REGISTERS];
    constant uint *banks[MACHINE_BANKS];

    uint read(uint operand) const thread
    {
        uint value = operand & BANK_FLAG
            ? banks[operand >> 16 & 15][operand & 0xffff]
            : registers[operand & (MACHINE_REGISTERS - 1)];
        value &= ~((operand & 1u << 30) << 1);
        return value ^ (operand & 1u << 31);
    }

    float real(uint operand) const thread
    {
        return as_type<float>(read(operand));
    }
};
