#pragma once

#import "gpu/stream/packet.h"

void tween_create(void);
void tween_note(const struct packet *packet);
void tween_break(void);
void tween_replay(bool drawn);
id<MTLTexture> tween_texture(id<MTLTexture> texture);
