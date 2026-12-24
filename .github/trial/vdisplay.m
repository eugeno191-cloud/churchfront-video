// A pretend second display (private CoreGraphics API), for the trial run only. SIGUSR1 unplugs it.
#import <Cocoa/Cocoa.h>
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name;
@property unsigned int maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum; @property CGSize sizeInMillimeters;
@property(copy) void (^terminationHandler)(id, id);
@end
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property(retain) NSArray *modes; @property unsigned int hiDPI;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)d;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)s;
@property(readonly) unsigned int displayID;
@end
int main(void) { @autoreleasepool {
  CGVirtualDisplayDescriptor *d = [NSClassFromString(@"CGVirtualDisplayDescriptor") new];
  d.queue = dispatch_get_main_queue(); d.name = @"Pretend ATEM"; d.maxPixelsWide = 1920; d.maxPixelsHigh = 1080;
  d.sizeInMillimeters = CGSizeMake(600, 340); d.productID = 0x1234; d.vendorID = 0x3456; d.serialNum = 1;
  CGVirtualDisplay *v = [[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
  CGVirtualDisplaySettings *s = [NSClassFromString(@"CGVirtualDisplaySettings") new];
  s.hiDPI = 0; s.modes = @[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1920 height:1080 refreshRate:60]];
  BOOL ok = [v applySettings:s];
  [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
  CFUUIDRef u = CGDisplayCreateUUIDFromDisplayID(v.displayID);
  NSString *id = u ? CFBridgingRelease(CFUUIDCreateString(NULL, u)) : @"none";
  [[NSString stringWithFormat:@"%@", id] writeToFile:@"/tmp/display-id" atomically:YES encoding:NSUTF8StringEncoding error:nil];
  fprintf(stderr, "virtual display ok=%d id=%u uuid=%s screens=%lu\n", ok, v.displayID, id.UTF8String, (unsigned long)NSScreen.screens.count);
  [[NSRunLoop mainRunLoop] run];
} }
