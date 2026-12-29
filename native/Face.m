#import "PortCat.h"

// The app icon uses a 128 × 128 grid. The mark occupies x=25…103, y=28…98.
// Reuse the silhouette in the menu bar, widget and popover without a tile.
void PCHeadPath(CGContextRef c) {
    CGContextMoveToPoint(c, 64, 98);
    CGContextAddCurveToPoint(c, 39, 98, 24, 90, 25, 70);
    CGContextAddCurveToPoint(c, 25.5, 60, 27.5, 40, 31, 31);
    CGContextAddCurveToPoint(c, 32, 28, 35, 27, 38, 29);
    CGContextAddQuadCurveToPoint(c, 45, 33, 52, 41);
    CGContextAddQuadCurveToPoint(c, 64, 38, 76, 41);
    CGContextAddQuadCurveToPoint(c, 83, 33, 90, 29);
    CGContextAddCurveToPoint(c, 93, 27, 96, 28, 97, 31);
    CGContextAddCurveToPoint(c, 100.5, 40, 102.5, 60, 103, 70);
    CGContextAddCurveToPoint(c, 104, 90, 89, 98, 64, 98);
    CGContextClosePath(c);
}

void PCPrompt(CGContextRef c, BOOL onTile) {
    // Snap the horizontal stroke to the pixel grid at the final display scale.
    CGAffineTransform transform = CGContextGetCTM(c);
    CGFloat scale = hypot(transform.a, transform.b);
    if (!scale) return;
    CGFloat weight = MAX(1.25, round(8 * scale)) / scale;
    CGFloat y = (round(78.5 * scale - weight * scale / 2.) / scale) + weight / 2.;
    CGContextSetLineCap(c, kCGLineCapRound);
    CGContextSetLineJoin(c, kCGLineJoinRound);
    CGContextSetLineWidth(c, weight);
    if (onTile) CGContextSetRGBStrokeColor(c, 1, .966, .876, 1);
    CGContextMoveToPoint(c, 45.5, y - 19);
    CGContextAddLineToPoint(c, 57.5, y - 9.5);
    CGContextAddLineToPoint(c, 45.5, y);
    CGContextStrokePath(c);
    if (onTile) CGContextSetRGBStrokeColor(c, 1, .55, .23, 1);
    CGContextMoveToPoint(c, 69, y);
    CGContextAddLineToPoint(c, 84, y);
    CGContextStrokePath(c);
}

void PCMark(CGContextRef c, CGRect bounds, BOOL monochrome) {
    CGContextSaveGState(c);
    CGContextTranslateCTM(c, bounds.origin.x, bounds.origin.y);
    CGContextScaleCTM(c, bounds.size.width / 78., bounds.size.height / 70.);
    CGContextTranslateCTM(c, -25, -28);
    if (monochrome)
        CGContextSetGrayFillColor(c, 0, 1);
    else
        CGContextSetRGBFillColor(c, 1, .45, .045, 1);
    PCHeadPath(c);
    CGContextFillPath(c);
    if (monochrome) CGContextSetBlendMode(c, kCGBlendModeClear);
    CGContextSetRGBStrokeColor(c, .09, .085, .14, 1);
    PCPrompt(c, NO);
    CGContextRestoreGState(c);
}

NSImage *PCStatusIcon(void) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(18, 16)
                                    flipped:YES
                             drawingHandler:^BOOL(NSRect bounds) {
                                 PCMark(NSGraphicsContext.currentContext.CGContext, bounds, YES);
                                 return YES;
                             }];
    image.template = YES;
    return image;
}
