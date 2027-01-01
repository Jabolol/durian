#import "gpu/tween/frame/frame.h"

static void list(struct family *family, struct drawn *drawn)
{
    family->count = 0;
    for (; drawn; drawn = drawn->next) {
        family->members[family->count++] = (struct member) {.draw = drawn};
    }
}

static void sort(struct family *family, uint32_t use)
{
    struct member *members = family->members;
    for (uint32_t i = 0; i < family->count; i++) {
        struct member member = members[i];
        member.address = member.draw->uses[use].block->address;
        uint32_t at = i;
        for (; at > 0 && members[at - 1].address > member.address; at--) {
            members[at] = members[at - 1];
        }
        members[at] = member;
    }
}

static uint32_t distinct_addresses(const struct family *family)
{
    uint32_t distinct = 1;
    for (uint32_t i = 1; i < family->count; i++) {
        distinct +=
            family->members[i].address != family->members[i - 1].address;
    }

    return distinct;
}

static void pair_in_order(struct drawn *now, struct drawn *before)
{
    for (; now; now = now->next) {
        now->before = before;
        now->guessed = true;
        before = before ? before->next : NULL;
    }
}

void family_pair(struct drawn *first, struct drawn *first_before)
{
    static struct family now;
    static struct family before;
    if (!first->use_count) {
        return;
    }
    if (!first->next && !first_before->next) {
        first->before = first_before;
        return;
    }

    uint64_t steps[2 * BUFFER_SLOTS];
    uint32_t most = 0;
    uint32_t telling = 0;
    list(&now, first);
    list(&before, first_before);
    for (uint32_t use = 0; use < first->use_count; use++) {
        sort(&now, use);
        sort(&before, use);
        steps[use] = copy_distance(&now, &before);
        uint32_t distinct = distinct_addresses(&now);
        telling = distinct > most ? use : telling;
        most = larger(distinct, most);
    }

    sort(&now, telling);
    sort(&before, telling);
    if (!copies_pair(&now, &before, telling, steps)) {
        pair_in_order(first, now.count == before.count ? first_before : NULL);
    }
}
