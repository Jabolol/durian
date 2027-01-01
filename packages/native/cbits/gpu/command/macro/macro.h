#pragma once

#include "gpu/draw/state.h"

enum kind {
    KIND_ALU,
    KIND_ADD,
    KIND_INSERT,
    KIND_SHIFT_IN,
    KIND_SHIFT_OUT,
    KIND_READ,
    KIND_BRANCH = 7,
    KIND_ALU_ADD,
    KIND_ALU_ADD_CARRY,
    KIND_ALU_SUBTRACT,
    KIND_ALU_SUBTRACT_BORROW,
    KIND_ALU_XOR = KIND_ALU_ADD + 8,
    KIND_ALU_OR,
    KIND_ALU_AND,
    KIND_ALU_CLEAR,
    KIND_ALU_NAND,
};

void macro_run(struct channel *channel, uint32_t index);
