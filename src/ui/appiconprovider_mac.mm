#include "appiconprovider.h"

#import <AppKit/AppKit.h>

QImage macAppIcon(const QString &bundleId, int side)
{
    @autoreleasepool {
        NSURL *url = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:bundleId.toNSString()];
        NSImage *icon = url ? [NSWorkspace.sharedWorkspace iconForFile:url.path] : nil;
        if (!icon)
            return {};
        QImage image(side, side, QImage::Format_RGBA8888_Premultiplied);
        image.fill(Qt::transparent);
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        CGContextRef context = CGBitmapContextCreate(image.bits(), side, side, 8, image.bytesPerLine(), space,
                                                     uint32_t(kCGImageAlphaPremultipliedLast));
        CGColorSpaceRelease(space);
        if (!context)
            return {};
        CGRect rect = CGRectMake(0, 0, side, side);
        CGContextSetInterpolationQuality(context, kCGInterpolationHigh);
        if (CGImageRef picture = [icon CGImageForProposedRect:&rect context:nil hints:nil])
            CGContextDrawImage(context, CGRectMake(0, 0, side, side), picture);
        CGContextRelease(context);
        return image;
    }
}
