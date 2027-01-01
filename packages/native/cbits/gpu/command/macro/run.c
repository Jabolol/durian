#include "gpu/command/macro/macro.h"

#define STEP_LIMIT 1000000

enum assign {
    ASSIGN_FETCH,
    ASSIGN_MOVE,
    ASSIGN_MOVE_ADDRESS,
    ASSIGN_FETCH_SEND,
    ASSIGN_MOVE_SEND,
    ASSIGN_FETCH_ADDRESS,
    ASSIGN_MOVE_ADDRESS_FETCH_SEND,
    ASSIGN_MOVE_ADDRESS_SEND_HIGH,
};

enum branch {
    BRANCH_NOT_ZERO = 1,
    BRANCH_AT_ONCE = 2,
};

struct machine {
    struct channel *channel;
    uint32_t registers[8];
    uint32_t next;
    uint32_t address;
    uint32_t step;
    bool carry;
};

static uint32_t add(
    struct machine *machine, uint32_t first, uint32_t second, uint32_t carry)
{
    uint64_t sum = (uint64_t) first + second + carry;
    machine->carry = sum >> 32;
    return (uint32_t) sum;
}

static uint32_t compute(
    struct machine *machine, const struct macro_operation *operation)
{
    uint32_t first = machine->registers[operation->first];
    uint32_t second = machine->registers[operation->second];
    uint32_t sum = first + (uint32_t) operation->immediate;
    uint32_t shift = operation->shift;
    uint32_t mask = operation->mask;
    uint32_t position = operation->position;
    switch (operation->kind) {
        case KIND_ADD: return sum;
        case KIND_INSERT:
            return (first & ~(mask << position))
                | (second >> shift & mask) << position;
        case KIND_SHIFT_IN: return (second >> (first & 31) & mask) << position;
        case KIND_SHIFT_OUT: return (second >> shift & mask) << (first & 31);
        case KIND_READ:
            return machine->channel->registers[ENGINE_THREED][sum & 0xfff];
        case KIND_ALU_ADD: return add(machine, first, second, 0);
        case KIND_ALU_ADD_CARRY:
            return add(machine, first, second, machine->carry);
        case KIND_ALU_SUBTRACT: return add(machine, first, ~second, 1);
        case KIND_ALU_SUBTRACT_BORROW:
            return add(machine, first, ~second, machine->carry);
        case KIND_ALU_XOR: return first ^ second;
        case KIND_ALU_OR: return first | second;
        case KIND_ALU_AND: return first & second;
        case KIND_ALU_CLEAR: return first & ~second;
        case KIND_ALU_NAND: return ~(first & second);
        default: return 0;
    }
}

static uint32_t fetch(struct machine *machine)
{
    const struct macro_memory *macros = &machine->channel->macros;
    return machine->next < macros->count ? macros->parameters[machine->next++]
                                         : 0;
}

static void send(struct machine *machine, uint32_t value)
{
    uint32_t method = machine->address;
    machine->address = (method + machine->step) & 0xfff;
    threed_write(machine->channel, method, value);
}

static uint32_t set_address(struct machine *machine, uint32_t value)
{
    machine->address = bits(value, 0, 12);
    machine->step = bits(value, 12, 6);
    return value;
}

static void assign(struct machine *machine,
    const struct macro_operation *operation, uint32_t value)
{
    uint32_t *target = &machine->registers[operation->target];
    switch ((enum assign) operation->assign) {
        case ASSIGN_FETCH: *target = fetch(machine); break;
        case ASSIGN_MOVE: *target = value; break;
        case ASSIGN_MOVE_ADDRESS: *target = set_address(machine, value); break;
        case ASSIGN_FETCH_SEND:
            *target = fetch(machine);
            send(machine, value);
            break;
        case ASSIGN_MOVE_SEND:
            *target = value;
            send(machine, value);
            break;
        case ASSIGN_FETCH_ADDRESS:
            *target = fetch(machine);
            set_address(machine, value);
            break;
        case ASSIGN_MOVE_ADDRESS_FETCH_SEND:
            *target = set_address(machine, value);
            send(machine, fetch(machine));
            break;
        case ASSIGN_MOVE_ADDRESS_SEND_HIGH:
            *target = set_address(machine, value);
            send(machine, bits(value, 12, 6));
            break;
    }
    machine->registers[0] = 0;
}

void macro_run(struct channel *channel, uint32_t index)
{
    struct machine machine = {.channel = channel};
    machine.registers[1] = fetch(&machine);

    uint32_t at = channel->macros.start[index];
    uint32_t next = at + 1;
    bool leaving = false;
    for (uint32_t steps = 0; steps < STEP_LIMIT; steps++) {
        const struct macro_operation *operation =
            &channel->macros.code[at % MACRO_WORDS];
        uint32_t after = next + 1;
        bool jumps = false;
        if (operation->kind != KIND_BRANCH) {
            assign(&machine, operation, compute(&machine, operation));
        } else if ((machine.registers[operation->first] != 0)
            == (operation->assign & BRANCH_NOT_ZERO)) {
            after = at + (uint32_t) operation->immediate;
            jumps = true;
            if (operation->assign & BRANCH_AT_ONCE) {
                at = after;
                next = after + 1;
                continue;
            }
        }
        if (leaving) {
            return;
        }

        leaving = operation->exit && !jumps;
        at = next;
        next = after;
    }

    gpu_report("macro %u does not end", index);
}
