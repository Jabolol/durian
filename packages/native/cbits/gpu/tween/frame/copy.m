#import "gpu/tween/frame/frame.h"

#define COPY_DISTANCE 0x4000

static uint64_t distance(uint64_t first, uint64_t second)
{
    return first > second ? first - second : second - first;
}

uint64_t copy_distance(const struct family *now, const struct family *before)
{
    uint64_t shortest = UINT64_MAX;
    uint32_t at = 0;
    for (uint32_t i = 0; i < now->count; i++) {
        uint64_t address = now->members[i].address;
        while (at < before->count && before->members[at].address < address) {
            at++;
        }
        for (uint32_t j = at ? at - 1 : 0; j < before->count && j <= at; j++) {
            uint64_t apart = distance(before->members[j].address, address);
            shortest = apart && apart < shortest ? apart : shortest;
        }
    }

    return shortest;
}

static bool is_copy(
    const struct drawn *now, const struct drawn *before, const uint64_t *steps)
{
    for (uint32_t use = 0; use < now->use_count; use++) {
        uint64_t from = distance(
            now->uses[use].block->address, before->uses[use].block->address);
        if (from && from != steps[use]) {
            return false;
        }
    }

    return true;
}

static bool pair_near(struct member *now, struct family *before,
    uint32_t first, uint64_t apart, const uint64_t *steps)
{
    for (uint32_t i = first; i < before->count
        && before->members[i].address <= now->address + apart;
        i++) {
        struct member *member = &before->members[i];
        if (!member->taken && is_copy(now->draw, member->draw, steps)) {
            now->draw->before = member->draw;
            member->taken = true;
            return true;
        }
    }

    return false;
}

bool copies_pair(
    struct family *now, struct family *before, uint32_t use, uint64_t *steps)
{
    uint64_t apart = steps[use];
    if (apart >= COPY_DISTANCE
        || now->members[0].address > before->members[before->count - 1].address
        || before->members[0].address > now->members[now->count - 1].address) {
        return false;
    }

    uint32_t count = 0;
    uint32_t first = 0;
    for (uint32_t i = 0; i < now->count; i++) {
        struct member *member = &now->members[i];
        while (first < before->count
            && before->members[first].address + apart < member->address) {
            first++;
        }
        count += pair_near(member, before, first, apart, steps);
    }

    return count > now->count / 2;
}
