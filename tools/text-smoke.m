#import "../packaging/text.m"
#include <assert.h>

static Image images[2];

// Inspect the actual AppKit pixels before the host uploads them to Metal.
uint64_t blood_ui_image(uint64_t host, uint64_t previous, const uint8_t *rgba,
                        uint64_t bytes, uint64_t width, uint64_t height) {
    assert(host == 1 && previous == 7 && bytes == width * height * 4);
    for (int i = 0; i < 2; i++) {
        simd_float4 uv = images[i].uv;
        assert(uv.x >= 0 && uv.y >= 0 && uv.z <= 1 && uv.w <= 1);
        unsigned visible = 0;
        for (int y = ceil(uv.y * height); y < uv.w * height; y++) {
            for (int x = ceil(uv.x * width); x < uv.z * width; x++) {
                const uint8_t *pixel = rgba + (y * width + x) * 4;
                if (pixel[0] > 180 && pixel[3] > 128) visible++;
            }
        }
        assert(visible > 40);
    }
    return previous;
}

int main(void) {
    @autoreleasepool {
#if !defined(__x86_64__)
        setenv("LEECH_TEST_APPKIT_TEXT", "1", 1);
#endif
        const uint8_t text[] = "LeechCleanup";
        Label labels[] = {
            {.rect = {4, 4, 108, 38}, .shift = {2, 1}, .length = 5, .size = 24 * 16,
             .face = 16, .rgba = {255, 255, 255, 255}},
            {.rect = {4, 48, 96, 24}, .offset = 5, .length = 7, .size = 13 * 16,
             .face = 2, .align = 64 | 128 | 1, .rgba = {255, 255, 255, 255}},
        };
        uint32_t clip = 3;
        memcpy(&labels[1].clip, &clip, sizeof clip);
        assert(leech_text_image(1, 7, labels, 2, text, 12, images, 2) == 7);
        assert(images[0].rect.x == 6 && images[0].rect.y == 5);
        assert(images[0].image == 7 && images[1].image == 7);
        assert(images[1].flags == ((3 << 16) | 32 | 4));
        labels[0].rect.z = 2400;
        assert(leech_text_image(1, 7, labels, 2, text, 12, images, 2) == 7);
        assert(leech_text_image(1, 7, labels, 2, text, 11, images, 2) == 0);
        assert(leech_text_image(1, 7, labels, 2, text, 12, images, 1) == 0);
    }
}
