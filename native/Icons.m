#import "Views.h"

static void circle(CGContextRef c, CGFloat x, CGFloat y, CGFloat r) {
    CGContextFillEllipseInRect(c, CGRectMake(x - r, y - r, r * 2, r * 2));
}

static NSColor *rgb(unsigned code) {
    return [NSColor colorWithSRGBRed:(code >> 16) / 255.0
                               green:((code >> 8) & 255) / 255.0
                                blue:(code & 255) / 255.0
                               alpha:1];
}

static void polygon(CGContextRef c, NSColor *color, const CGPoint *points, size_t n) {
    [color setFill];
    CGContextBeginPath(c);
    CGContextAddLines(c, points, n);
    CGContextClosePath(c);
    CGContextFillPath(c);
}
#define polygonFill(c, color, ...)                                                                         \
    do {                                                                                                   \
        const CGPoint pp[] = {__VA_ARGS__};                                                                \
        polygon(c, color, pp, sizeof(pp) / sizeof(*pp));                                                   \
    } while (0)

static void line(CGContextRef c, CGFloat x1, CGFloat y1, CGFloat x2, CGFloat y2) {
    CGContextMoveToPoint(c, x1, y1);
    CGContextAddLineToPoint(c, x2, y2);
    CGContextStrokePath(c);
}

static void eyes(CGContextRef c, CGFloat x1, CGFloat x2, CGFloat y, CGFloat radius) {
    [rgb(0x282429) setFill];
    circle(c, x1, y, radius);
    circle(c, x2, y, radius);
}

static void crab(CGContextRef c) {
    [rgb(0xed511b) setStroke];
    CGContextSetLineWidth(c, 1.9);
    for (int side = 0; side < 2; side++) {
        CGContextSaveGState(c);
        if (side) {
            CGContextTranslateCTM(c, 36, 0);
            CGContextScaleCTM(c, -1, 1);
        }
        for (int j = 0; j < 3; j++) {
            CGContextMoveToPoint(c, 13 + j, 21);
            CGContextAddQuadCurveToPoint(c, 7 + 3 * j, 19 + j, 5 + 3.4 * j, 24 + j * 1.8);
            CGContextStrokePath(c);
        }
        [rgb(0xf85418) setFill];
        CGContextMoveToPoint(c, 11, 17.5);
        CGContextAddCurveToPoint(c, 5, 19, 2, 13.8, 7, 8);
        CGContextAddQuadCurveToPoint(c, 7, 13, 9, 12);
        CGContextAddQuadCurveToPoint(c, 9, 10, 10, 9);
        CGContextAddCurveToPoint(c, 14, 12, 12, 15, 11, 17.5);
        CGContextFillPath(c);
        line(c, 10, 16, 12, 20);
        CGContextRestoreGState(c);
    }
    [rgb(0xff6528) setFill];
    CGContextFillEllipseInRect(c, CGRectMake(9.5, 15.5, 17, 9.5));
    [rgb(0xff6120) setFill];
    circle(c, 15.4, 15.9, 2.8);
    circle(c, 20.6, 15.9, 2.8);
    eyes(c, 15.4, 20.6, 15.6, 1.45);
}

static void elephant(CGContextRef c) {
    NSBezierPath *p = [NSBezierPath bezierPath];
    [p moveToPoint:NSMakePoint(18, 7.4)];
    [p curveToPoint:NSMakePoint(8, 23.8) controlPoint1:NSMakePoint(1, 3) controlPoint2:NSMakePoint(4, 17)];
    [p curveToPoint:NSMakePoint(15.5, 24.5)
        controlPoint1:NSMakePoint(11, 28)
        controlPoint2:NSMakePoint(12, 22)];
    [p curveToPoint:NSMakePoint(22, 25)
        controlPoint1:NSMakePoint(16, 33)
        controlPoint2:NSMakePoint(21, 34)];
    [p curveToPoint:NSMakePoint(28, 22)
        controlPoint1:NSMakePoint(27, 27)
        controlPoint2:NSMakePoint(30, 23)];
    [p lineToPoint:NSMakePoint(26.8, 21.3)];
    [p curveToPoint:NSMakePoint(18, 7.4) controlPoint1:NSMakePoint(36, 6) controlPoint2:NSMakePoint(27, 4)];
    [rgb(0x32658c) setFill];
    [p fill];
    [NSColor.whiteColor setStroke];
    [NSColor.whiteColor setFill];
    CGContextSetLineWidth(c, 1.1);
    CGContextMoveToPoint(c, 11, 21);
    CGContextAddCurveToPoint(c, 6, 4.8, 23, 5, 25.5, 15);
    CGContextAddCurveToPoint(c, 21, 13, 22.8, 21, 26, 21.5);
    CGContextAddQuadCurveToPoint(c, 26, 23, 22, 22.4);
    CGContextAddLineToPoint(c, 20.8, 27.5);
    CGContextStrokePath(c);
    CGContextMoveToPoint(c, 11.5, 15.5);
    CGContextAddCurveToPoint(c, 17, 13, 18, 18.5, 13, 21);
    CGContextAddQuadCurveToPoint(c, 17.3, 20.2, 17.5, 26.5);
    CGContextStrokePath(c);
    circle(c, 14, 17, .85);
    circle(c, 23.8, 16.3, .75);
}

void PCBadge(NSString *runtime, NSRect rect) {
    CGContextRef c = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, rect.origin.x, rect.origin.y);
    CGContextScaleCTM(c, rect.size.width / 36., rect.size.height / 36.);
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    NSRect bounds = NSMakeRect(0, 0, 36, 36);
    if ([runtime isEqual:@"Vite"]) {
        PCFill(bounds, 10, [rgb(0x9256f5) colorWithAlphaComponent:.13]);
        polygonFill(c, rgb(0x8e5df8), {5.6, 10.4}, {18, 12.6}, {30, 10.4}, {18, 31.5});
        polygonFill(c, rgb(0x60a2ff), {5.6, 10.4}, {16, 12.2}, {17.6, 29.5});
        polygonFill(c, rgb(0xffc91b), {18, 8}, {26, 5}, {22.5, 14.8}, {26, 14}, {15, 28}, {17, 18},
                    {13, 19});
    } else if ([runtime isEqual:@"Next.js"]) {
        PCFill(bounds, 10, [PCInk() colorWithAlphaComponent:.07]);
        [NSColor.blackColor setFill];
        circle(c, 18, 18, 12.5);
        [NSColor.whiteColor setStroke];
        CGContextSetLineWidth(c, 1.9);
        line(c, 13, 23, 13, 13);
        line(c, 13, 13, 25, 27);
        line(c, 22, 13, 22, 18.5);
    } else if ([runtime isEqual:@"Rust"]) {
        PCFill(bounds, 10, [rgb(0xf55627) colorWithAlphaComponent:.13]);
        crab(c);
    } else if ([runtime isEqual:@"PostgreSQL"]) {
        PCFill(bounds, 10, [rgb(0x3989ea) colorWithAlphaComponent:.14]);
        elephant(c);
    } else if ([runtime isEqual:@"Redis"] || [runtime isEqual:@"Valkey"]) {
        PCFill(bounds, 10, [rgb(0xf74421) colorWithAlphaComponent:.12]);
        for (int i = 2; i >= 0; i--) {
            CGFloat y = 12 + i * 5;
            polygonFill(c, rgb(0xc72e19), {6, y}, {18, y - 5}, {30, y}, {30, y + 3}, {18, y + 8},
                        {6, y + 3});
            polygonFill(c, rgb(0xf34920), {6, y}, {18, y - 5}, {30, y}, {18, y + 5});
            if (i) {
                [NSColor.whiteColor setStroke];
                CGContextSetLineWidth(c, 1.15);
                line(c, 6, y - 2, 18, y + 3);
                line(c, 18, y + 3, 30, y - 2);
            }
        }
        polygonFill(c, NSColor.whiteColor, {18, 9}, {19, 11}, {22, 11.5}, {20, 12.5}, {20, 14}, {18, 13.2},
                    {15.6, 14}, {16, 12.6}, {14, 11.5}, {17, 11});
    } else if ([runtime isEqual:@"Python"] || [runtime isEqual:@"Django"] || [runtime isEqual:@"Flask"] ||
               [runtime isEqual:@"Uvicorn"]) {
        PCFill(bounds, 10, [rgb(0x3084d1) colorWithAlphaComponent:.12]);
        for (int i = 0; i < 2; i++) {
            NSColor *fill = rgb(i ? 0xffc226 : 0x327bb7);
            PCFill(NSMakeRect(12, 6.5, 12, 11), 3, fill);
            PCFill(NSMakeRect(6, 12, 12, 11), 3.5, fill);
            PCFill(NSMakeRect(11, 17.5, 7, 6), 2.5, [NSColor.whiteColor colorWithAlphaComponent:1]);
            [NSColor.whiteColor setFill];
            circle(c, 15, 9.5, 1);
            NSRectFill(NSMakeRect(12, 11, 6, 1));
            CGContextTranslateCTM(c, 36, 36);
            CGContextScaleCTM(c, -1, -1);
        }
    } else if ([runtime isEqual:@"Astro"]) {
        PCFill(bounds, 10, [rgb(0xf55432) colorWithAlphaComponent:.12]);
        polygonFill(c, PCInk(), {7, 24}, {14.7, 6}, {21.3, 6}, {29, 24}, {22, 21}, {18, 12}, {14, 21});
        polygonFill(c, rgb(0xff5624), {12, 23}, {18, 24.4}, {24, 23}, {19, 31}, {18, 28}, {15, 27});
    } else if ([runtime isEqual:@"Node.js"] || [runtime isEqual:@"Nuxt"]) {
        PCFill(bounds, 10, [rgb(0x36aa55) colorWithAlphaComponent:.12]);
        polygonFill(c, rgb(0x46a457), {18, 5}, {29, 11.5}, {29, 24.5}, {18, 31}, {7, 24.5}, {7, 11.5});
        polygonFill(c, rgb(0x66bc5d), {18, 5}, {29, 11.5}, {18, 31}, {7, 24.5});
        [NSColor.whiteColor setStroke];
        CGContextSetLineWidth(c, 2);
        line(c, 14, 22, 14, 14);
        line(c, 14, 14, 22, 22);
        line(c, 22, 22, 22, 14);
    } else {
        NSString *symbol = @"terminal";
        NSColor *ink = NSColor.systemIndigoColor;
        if ([runtime isEqual:@"MySQL"] || [runtime isEqual:@"MongoDB"] || [runtime isEqual:@"MariaDB"]) {
            symbol = @"cylinder.split.1x2.fill";
            ink = NSColor.systemTealColor;
        } else if ([runtime isEqual:@"Go"]) {
            symbol = @"hare.fill";
            ink = NSColor.systemCyanColor;
        } else if ([runtime isEqual:@"Java"]) {
            symbol = @"cup.and.saucer.fill";
            ink = NSColor.systemOrangeColor;
        } else if ([runtime isEqual:@"Ruby"] || [runtime isEqual:@"Rails"]) {
            symbol = @"diamond.fill";
            ink = NSColor.systemRedColor;
        } else if ([runtime isEqual:@"Ollama"]) {
            symbol = @"brain";
            ink = PCInk();
        }
        PCFill(bounds, 10, [ink colorWithAlphaComponent:.11]);
        PCSymbol(symbol, bounds, 18, ink);
    }
    CGContextRestoreGState(c);
}

void PCSleepingCat(CGRect bounds) {
    CGContextRef c = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, bounds.origin.x, bounds.origin.y);
    CGContextScaleCTM(c, bounds.size.width / 132, bounds.size.height / 78);
    [[PCInk() colorWithAlphaComponent:.07] setFill];
    CGContextFillEllipseInRect(c, CGRectMake(8, 65, 116, 10));
    [rgb(0xfa7912) setStroke];
    CGContextSetLineWidth(c, 9);
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextMoveToPoint(c, 83, 63);
    CGContextAddCurveToPoint(c, 111, 72, 121, 51, 112, 46);
    CGContextAddCurveToPoint(c, 109, 43, 106, 48, 108, 49);
    CGContextStrokePath(c);
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, 39, -4);
    CGContextScaleCTM(c, 59. / 78., 53. / 70.);
    CGContextTranslateCTM(c, -25, -28);
    PCHeadPath(c);
    [rgb(0xff7809) setFill];
    CGContextFillPath(c);
    [rgb(0x2b1d1a) setFill];
    circle(c, 48, 67, 6);
    circle(c, 80, 67, 6);
    CGContextRestoreGState(c);
    PCFill(NSMakeRect(29, 31, 72, 36), 5, rgb(0x39414b));
    PCFill(NSMakeRect(30, 32, 70, 34), 4, rgb(0x303641));
    CGContextSetLineWidth(c, 2.8);
    [rgb(0xffa849) setStroke];
    line(c, 55, 43, 61, 49);
    line(c, 61, 49, 55, 55);
    [NSColor.whiteColor setStroke];
    line(c, 66, 55, 75, 55);
    PCFill(NSMakeRect(23, 64, 84, 5), 2.5, rgb(0x838893));
    PCFill(NSMakeRect(56, 64, 18, 2.5), 1.2, rgb(0xc0c4c9));
    [rgb(0xff962e) setFill];
    circle(c, 41, 33, 5.5);
    circle(c, 89, 33, 5.5);
    [rgb(0xf6a334) setStroke];
    CGContextSetLineWidth(c, 2.4);
    line(c, 21, 30, 13, 28);
    line(c, 26, 23, 19, 16);
    CGContextRestoreGState(c);
}
