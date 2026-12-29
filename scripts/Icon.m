// Produce every size from vector geometry. The 16 pt version has a bolder
// prompt and skips rim lighting so its silhouette survives at native scale.
#import "PortCat.h"

static void tile(CGContextRef c, CGFloat i) {
    CGContextMoveToPoint(c, 64, 11 + i);
    for (int j = 0; j < 4; j++) {
        CGContextAddLineToPoint(c, 83, 11 + i);
        CGContextAddCurveToPoint(c, 96, 11 + i, 102.5 - i * .7, 11.1 + i, 109.5 - i * .7, 18.5 + i * .7);
        CGContextAddCurveToPoint(c, 116.9 - i, 25.5 + i * .7, 117 - i, 32, 117 - i, 45);
        CGContextAddLineToPoint(c, 117 - i, 64);
        CGContextTranslateCTM(c, 128, 0);
        CGContextRotateCTM(c, M_PI_2);
    }
    CGContextClosePath(c);
}

// Generate a smooth ramp in device rows without random dither. Each row
// stays uniform inside the shape and the 1024 px PNG compresses efficiently.
static void shade(CGContextRef c, unsigned a, unsigned b, CGFloat top, CGFloat bottom, int size) {
    CGContextSaveGState(c);
    CGContextClip(c);
    CGContextSetShouldAntialias(c, false);
    CGFloat step = 128. / size;
    for (int y = 0; y < size; y++) {
        CGFloat t = MIN(1, MAX(0, ((y + .5) * step - top) / (bottom - top)));
        CGFloat start = (1. - t) / 255., end = t / 255.;
        CGContextSetRGBFillColor(c, (a >> 16) * start + (b >> 16) * end,
                                 ((a >> 8) & 255) * start + ((b >> 8) & 255) * end,
                                 (a & 255) * start + (b & 255) * end, 1);
        CGContextFillRect(c, CGRectMake(0, y * step, 128, step));
    }
    CGContextRestoreGState(c);
}

static void appIcon(CGContextRef c, int size) {
    if (size >= 64) {
        CGContextSaveGState(c);
        CGContextTranslateCTM(c, 0, 1.4);
        tile(c, 0);
        CGContextSetGrayFillColor(c, 0, .19);
        CGContextFillPath(c);
        CGContextRestoreGState(c);
    }
    tile(c, 0);
    shade(c, 0xffad39, 0xff5809, 11, 116, size);
    if (size >= 64) {
        tile(c, .6);
        CGContextSetRGBStrokeColor(c, .8, .22, .01, .52);
        CGContextSetLineWidth(c, 1.1);
        CGContextStrokePath(c);
        tile(c, 1.65);
        CGContextSetGrayStrokeColor(c, 1, .26);
        CGContextSetLineWidth(c, 1.2);
        CGContextStrokePath(c);
        CGContextSaveGState(c);
        CGContextTranslateCTM(c, 0, 2);
        PCHeadPath(c);
        CGContextSetRGBFillColor(c, .51, .14, 0, .3);
        CGContextFillPath(c);
        CGContextRestoreGState(c);
    }
    PCHeadPath(c);
    shade(c, 0x353546, 0x12121d, 30, 96, size);
    if (size >= 64) {
        PCHeadPath(c);
        CGContextSetGrayStrokeColor(c, 1, .18);
        CGContextSetLineWidth(c, .85);
        CGContextStrokePath(c);
    }
    PCPrompt(c, YES);
}

static NSData *icon(int size, BOOL markOnly) {
    NSBitmapImageRep *bitmap = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil
                                                                       pixelsWide:size
                                                                       pixelsHigh:size
                                                                    bitsPerSample:8
                                                                  samplesPerPixel:4
                                                                         hasAlpha:YES
                                                                         isPlanar:NO
                                                                   colorSpaceName:NSDeviceRGBColorSpace
                                                                      bytesPerRow:0
                                                                     bitsPerPixel:0];
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:bitmap];
    CGContextRef c = context.CGContext;
    CGContextTranslateCTM(c, 0, size);
    CGContextScaleCTM(c, size / 128., -size / 128.);
    if (markOnly)
        PCMark(c, CGRectMake(0, 6.4, 128, 115.2), NO);
    else
        appIcon(c, size);
    return [bitmap representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) return 1;
        if (![icon(64, YES) writeToFile:@(argv[2]) atomically:YES]) return 2;
        for (int size = 16; size <= 512; size *= 2) {
            if (size == 64) continue;
            for (int scale = 1; scale <= 2; scale++) {
                @autoreleasepool {
                    NSString *file = [NSString stringWithFormat:@"%s/icon_%dx%d%@.png", argv[1], size, size,
                                                                scale == 1 ? @"" : @"@2x"];
                    if (![icon(size * scale, NO) writeToFile:file atomically:YES]) return 2;
                }
            }
        }
    }
}
