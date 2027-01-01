#import "gpu/tween/private.h"

uint32_t tween_turn;
bool tween_resting;

static bool broken;

void tween_break(void)
{
    broken = true;
}

void tween_replay(bool drawn)
{
    bool rested = tween_resting;
    tween_resting = !drawn;
    drawn = drawn && !broken && !rested;
    if (drawn) {
        encode_compute();
        twins_encode();
        frames_encode();
        encode_release(encoder.compute);
        encode_end();
    } else {
        frames_forget();
        twins_spoil();
    }

    encoder_swap();
    for (uint32_t i = 0; i < packets.count; i++) {
        const struct packet *packet = &packets.list[i];
        if (drawn || packet->order <= ORDER_SAMPLER) {
            encode_packet(packet);
        } else if (packet->order <= ORDER_DEPTH) {
            CFRelease(packet->object);
        }
    }
    encoder_swap();

    broken = false;
    tween_turn++;
    packets.count = 0;
    frames_advance();
    twins_advance();
}
