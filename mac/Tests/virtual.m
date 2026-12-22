#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
@interface CGVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(unsigned)w height:(unsigned)h refreshRate:(double)r;
@end
@interface CGVirtualDisplaySettings : NSObject
@property unsigned hiDPI; @property(retain) NSArray *modes;
@end
@interface CGVirtualDisplayDescriptor : NSObject
@property(retain) dispatch_queue_t queue; @property(retain) NSString *name;
@property unsigned maxPixelsWide, maxPixelsHigh, productID, vendorID, serialNum; @property CGSize sizeInMillimeters;
@end
@interface CGVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(id)d; - (BOOL)applySettings:(id)s; @property(readonly) unsigned displayID;
@end
int main(void){ @autoreleasepool {
  CGVirtualDisplayDescriptor *d=[NSClassFromString(@"CGVirtualDisplayDescriptor") new];
  d.queue=dispatch_get_main_queue(); d.name=@"Retina"; d.maxPixelsWide=2880; d.maxPixelsHigh=1800; d.sizeInMillimeters=CGSizeMake(300,190);
  d.productID=0x1234; d.vendorID=0x3456; d.serialNum=1;
  CGVirtualDisplay *v=[[NSClassFromString(@"CGVirtualDisplay") alloc] initWithDescriptor:d];
  CGVirtualDisplaySettings *s=[NSClassFromString(@"CGVirtualDisplaySettings") new];
  s.hiDPI=1; s.modes=@[[[NSClassFromString(@"CGVirtualDisplayMode") alloc] initWithWidth:1440 height:900 refreshRate:60]];
  BOOL ok=[v applySettings:s];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
  CGDirectDisplayID old=CGMainDisplayID(); CGDisplayConfigRef c;
  CGBeginDisplayConfiguration(&c); CGConfigureDisplayOrigin(c,v.displayID,0,0); CGConfigureDisplayOrigin(c,old,1440,0);
  CGError e=CGCompleteDisplayConfiguration(c,kCGConfigureForSession);
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2]];
  CGDisplayModeRef m=CGDisplayCopyDisplayMode(CGMainDisplayID());
  printf("PASS? virtual ok=%d id=%u err=%d main=%u mode %zux%zu px %zux%zu\n",ok,v.displayID,e,CGMainDisplayID(),CGDisplayModeGetWidth(m),CGDisplayModeGetHeight(m),CGDisplayModeGetPixelWidth(m),CGDisplayModeGetPixelHeight(m)); fflush(stdout);
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:240]];
}}
