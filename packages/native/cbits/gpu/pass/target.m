#import "gpu/pass/private.h"

#define ROW_BYTES 64

static uint32_t clipped_width(
    const uint32_t *registers, uint32_t width, uint32_t bytes)
{
    uint32_t clip = bits(registers[THREED_SURFACE_CLIP_X], 16, 16);
    bool padded = clip && clip < width
        && align_up((uint64_t) clip * bytes, ROW_BYTES)
            == align_up((uint64_t) width * bytes, ROW_BYTES);
    return padded ? clip : width;
}

bool target_color(
    const uint32_t *registers, uint32_t index, struct image *image)
{
    const uint32_t *target = registers + THREED_COLOR_TARGET + 16 * index;
    *image = image_flat(
        format_color_target(target[4]), target[2], target[3], target[5]);
    image_sample(image, registers[THREED_SAMPLES]);
    uint32_t bytes = image->format.texel.bytes;
    uint32_t third = larger(target[6] & 0xfffffff, 1);
    if (bits(target[5], 12, 1)) {
        image->pitch = target[2];
        image->width = target[2] / larger(bytes, 1);
    } else {
        image->width = clipped_width(registers, image->width, bytes);
        image->depth = bits(target[5], 16, 1) ? third : 1;
        image->layers = bits(target[5], 16, 1) ? 1 : third;
        image->layer_stride = third > 1 ? (uint64_t) target[7] << 2 : 0;
    }

    return image_locate(image, pointer_at(target), target[8] & 0xffff);
}

bool target_depth(const uint32_t *registers, struct image *image)
{
    if (!(registers[THREED_DEPTH_ENABLE] & 1)) {
        return false;
    }

    const uint32_t *target = registers + THREED_DEPTH_TARGET;
    uint32_t layers = registers[THREED_DEPTH_LAYERS];
    *image = image_flat(format_depth_target(target[2]),
        registers[THREED_DEPTH_WIDTH], registers[THREED_DEPTH_HEIGHT],
        target[3]);
    image_sample(image, registers[THREED_SAMPLES]);
    if (!bits(layers, 16, 1) && (layers & 0xffff) > 1) {
        image->layers = layers & 0xffff;
        image->layer_stride = (uint64_t) target[4] << 2;
    }

    return image_locate(
        image, pointer_at(target), registers[THREED_DEPTH_LAYER] & 0xffff);
}
