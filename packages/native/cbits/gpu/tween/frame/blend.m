#import "gpu/tween/frame/frame.h"

static void pair_blocks(const struct drawn *now)
{
    const struct drawn *before = now->before;
    for (uint32_t i = 0; before && i < now->use_count; i++) {
        struct constants *block = now->uses[i].block;
        if (!block->before || (block->guessed && !now->guessed)) {
            block->before = before->uses[i].block;
            block->guessed = now->guessed;
        }
    }
}

static void blend_blocks(struct frame *frame)
{
    struct constants *camera = frame->blocks;
    for (uint32_t i = 1; i < frame->block_count; i++) {
        camera =
            frame->blocks[i].uses > camera->uses ? &frame->blocks[i] : camera;
    }
    if (frame->block_count) {
        chunks_add(camera);
    }
    for (uint32_t i = 0; i < frame->block_count; i++) {
        if (&frame->blocks[i] != camera) {
            chunks_add(&frame->blocks[i]);
        }
    }
}

void frames_encode(void)
{
    struct frame *frame = frames.now;
    for (uint32_t i = 0; i < frame->draw_count; i++) {
        struct drawn *drawn = &frame->draws[i];
        if (drawn->last) {
            uint32_t like =
                find(frames.before->draw_table, FRAME_TABLE, drawn->key)
                    ->place;
            if (like) {
                family_pair(drawn, &frames.before->draws[like - 1]);
            }
        }
        pair_blocks(drawn);
    }
    blend_blocks(frame);

    for (uint32_t i = 0; i < frame->use_count; i++) {
        const struct use *use = &frame->uses[i];
        if (use->block->made) {
            packets.list[use->packet].segment.address = use->block->made;
        }
    }
    chunks_encode();
}
