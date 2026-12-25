// Blood 0.0.23 pkg/ui/mac/ui_types.h. Keep the host text and image layouts in sync.
#import <AppKit/AppKit.h>
#import <simd/simd.h>

typedef struct {
    simd_float4 rect, clip;
    uint32_t offset, length;
    uint16_t size;
    uint8_t face, align, rgba[4];
    simd_float2 shift;
    float loose, fade;
} Label;
typedef struct {
    simd_float4 rect, clip, uv;
    uint16_t tint[4];
    uint32_t image, flags;
} Image;
static_assert(sizeof(Label) == 64 && offsetof(Label, shift) == 48);
static_assert(sizeof(Image) == 64 && offsetof(Image, image) == 56);

uint64_t blood_ui_image(uint64_t, uint64_t, const uint8_t *, uint64_t, uint64_t, uint64_t);

static NSFont *face(uint8_t slot, CGFloat size) {
    switch (slot) {
        case 1: return [NSFont systemFontOfSize:size weight:NSFontWeightMedium];
        case 2: return [NSFont systemFontOfSize:size weight:NSFontWeightSemibold];
        case 3: return [NSFont boldSystemFontOfSize:size];
        case 4: return [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
        case 6: return [NSFont monospacedDigitSystemFontOfSize:size weight:NSFontWeightRegular];
        case 16: return [NSFont fontWithName:@"NewYork-Regular" size:size] ?: [NSFont fontWithName:@"Georgia" size:size];
        default: return [NSFont systemFontOfSize:size];
    }
}

// Use a single texture for the frame. The normal image pass retains clip indices,
// overlay ordering and animation positions without depending on the glyph pipeline.
uint64_t leech_text_image(uint64_t host, uint64_t previous, const Label *labels, uint64_t count,
                          const uint8_t *text, uint64_t length, Image *images, uint64_t capacity) {
#if !defined(__x86_64__)
    if (!getenv("LEECH_TEST_APPKIT_TEXT")) return UINT64_MAX;
#endif
    if (!count || count > capacity) return 0;
    @autoreleasepool {
        const int width = 4096;
        // A wide window can fit a label longer than half the texture width.
        int scale = 2;
        for (uint64_t i = 0; i < count; i++) {
            if (labels[i].rect.z > (width - 2) / 2) scale = 1;
        }
        int x = 1, y = 1, row = 0;
        for (uint64_t i = 0; i < count; i++) {
            const Label *r = labels + i;
            Image *im = images + i;
            if ((uint64_t)r->offset + r->length > length || !isfinite(r->rect.z) ||
                !isfinite(r->rect.w) || r->rect.z > 8192 || r->rect.w > 8192) return 0;
            int w = (int)ceilf(fmaxf(1, r->rect.z * scale));
            int h = (int)ceilf(fmaxf(1, r->rect.w * scale));
            if (w > width - 2) return 0;
            if (x + w >= width) { x = 1; y += row + 2; row = 0; }
            if (y + h >= 4096) return 0;
            im->uv = (simd_float4){x, y, x + w, y + h};
            im->rect = r->rect;
            im->rect.xy += r->shift;
            im->flags = r->align & 128 ? 4 : 0;
            if (r->align & 64) {
                uint32_t clip[2];
                memcpy(clip, &r->clip, sizeof clip);
                if (clip[0] != UINT32_MAX) {
                    if (clip[0] >= 16384) return 0;
                    im->flags |= 32 | (clip[0] << 16);
                }
                if (r->align & 8) im->flags |= (clip[1] & 255) << 8;
            } else im->clip = r->clip;
            x += w + 2;
            row = MAX(row, h);
        }
        int height = y + row + 1;
        NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
            pixelsWide:width pixelsHigh:height bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES
            isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:width*4 bitsPerPixel:32];
        if (!bitmap) return 0;
        NSGraphicsContext *gc = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
        if (!gc) return 0;
        [NSGraphicsContext saveGraphicsState];
        NSGraphicsContext.currentContext = gc;
        CGContextRef ctx = gc.CGContext;
        CGContextClearRect(ctx, CGRectMake(0, 0, width, height));
        CGContextScaleCTM(ctx, scale, scale);
        for (uint64_t i = 0; i < count; i++) {
            const Label *r = labels + i;
            simd_float4 uv = images[i].uv;
            images[i].uv /= (simd_float4){width,height,width,height};
            if (!r->size || !r->length || !r->rgba[3]) continue;
            NSString *str = [[NSString alloc] initWithBytes:text+r->offset length:r->length encoding:NSUTF8StringEncoding];
            NSFont *font = face(r->face, r->size / 16.0);
            if (!str || !font) continue;
            NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
            style.alignment = (r->align & 3) == 1 ? NSTextAlignmentCenter :
                (r->align & 3) == 2 ? NSTextAlignmentRight : NSTextAlignmentLeft;
            style.lineBreakMode = NSLineBreakByTruncatingTail;
            NSColor *color = [NSColor colorWithSRGBRed:r->rgba[0]/255.0 green:r->rgba[1]/255.0
                blue:r->rgba[2]/255.0 alpha:r->rgba[3]/255.0];
            NSRect box = NSMakeRect(uv.x/scale, (height-uv.w)/scale, (uv.z-uv.x)/scale, (uv.w-uv.y)/scale);
            CGContextSaveGState(ctx);
            CGContextClipToRect(ctx, box);
            // A substitute font can have wider advances than the measured face.
            CGFloat measured = [str sizeWithAttributes:@{NSFontAttributeName:font}].width;
            if (measured > box.size.width && measured < box.size.width * 1.3) {
                CGContextTranslateCTM(ctx, box.origin.x, 0);
                CGContextScaleCTM(ctx, box.size.width / measured, 1);
                box.origin.x = 0;
                box.size.width = measured + 1;
            }
            CGFloat line = ceil(font.ascender - font.descender + font.leading);
            box.origin.y += (box.size.height - line) * 0.5;
            box.size.height = line;
            [str drawInRect:box withAttributes:@{NSFontAttributeName:font, NSForegroundColorAttributeName:color,
                                               NSParagraphStyleAttributeName:style}];
            CGContextRestoreGState(ctx);
        }
        [NSGraphicsContext restoreGraphicsState];
        // Blood expects straight RGBA. AppKit draws premultiplied RGBA.
        uint8_t *pixels = bitmap.bitmapData;
        for (size_t i = 0; i < (size_t)width * height * 4; i += 4) {
            unsigned a = pixels[i+3];
            if (a && a < 255) for (int c = 0; c < 3; c++) pixels[i+c] = MIN(255, pixels[i+c]*255u/a);
        }
        uint64_t id = blood_ui_image(host, previous, pixels, width*height*4, width, height);
        if (id) for (uint64_t i = 0; i < count; i++) images[i].image = (uint32_t)id;
        return id;
    }
}
