// A Retina display that exists only while this runs.  display <width> <height>
#import <Cocoa/Cocoa.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum;
@property CGSize sizeInMillimeters; @property CGPoint whitePoint, redPrimary, greenPrimary, bluePrimary;
@property(copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned int)w height:(unsigned int)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned int hiDPI; @property(retain) NSArray *modes;
@end
@interface CGVirtualDisplay : NSObject
@property(readonly) unsigned int displayID;
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@end
int main(int argc, char **argv) { @autoreleasepool {
    unsigned w = atoi(argv[1]), h = atoi(argv[2]);
    CGVirtualDisplayDescriptor *d = [CGVirtualDisplayDescriptor new];
    d.queue = dispatch_get_main_queue(); d.name = @"Film"; d.maxPixelsWide = w * 2; d.maxPixelsHigh = h * 2;
    d.sizeInMillimeters = CGSizeMake(600, 600.0 * h / w); d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = 1;
    d.whitePoint = CGPointMake(0.3127, 0.3290); d.redPrimary = CGPointMake(0.64, 0.33); d.greenPrimary = CGPointMake(0.30, 0.60); d.bluePrimary = CGPointMake(0.15, 0.06);
    CGVirtualDisplay *display = [[CGVirtualDisplay alloc] initWithDescriptor:d];
    CGVirtualDisplaySettings *s = [CGVirtualDisplaySettings new]; s.hiDPI = 1;
    s.modes = @[[[CGVirtualDisplayMode alloc] initWithWidth:w * 2 height:h * 2 refreshRate:60], [[CGVirtualDisplayMode alloc] initWithWidth:w height:h refreshRate:60]];
    BOOL ok = [display applySettings:s];
    sleep(2);
    CGDirectDisplayID me = display.displayID;
    NSDictionary *all = @{(__bridge NSString *)kCGDisplayShowDuplicateLowResolutionModes: @YES};
    NSArray *modes = CFBridgingRelease(CGDisplayCopyAllDisplayModes(me, (__bridge CFDictionaryRef)all));
    for (id m in modes) {
        CGDisplayModeRef mode = (__bridge CGDisplayModeRef)m;
        printf("mode %zu x %zu, %zu x %zu pixels\n", CGDisplayModeGetWidth(mode), CGDisplayModeGetHeight(mode), CGDisplayModeGetPixelWidth(mode), CGDisplayModeGetPixelHeight(mode));
        if (CGDisplayModeGetWidth(mode) == w && CGDisplayModeGetPixelWidth(mode) == 2 * w) CGDisplaySetDisplayMode(me, mode, nil);
    }
    // It is the main one, and the old one is beside it.
    CGDirectDisplayID old = CGMainDisplayID(); CGDisplayConfigRef c;
    CGBeginDisplayConfiguration(&c); CGConfigureDisplayOrigin(c, me, 0, 0); if (old != me) CGConfigureDisplayOrigin(c, old, w, 0);
    CGError e = CGCompleteDisplayConfiguration(c, kCGConfigureForSession);
    printf("display %u ok %d main %u error %d\n", me, ok, CGMainDisplayID(), e); fflush(stdout);
    [[NSRunLoop mainRunLoop] run];
} }
