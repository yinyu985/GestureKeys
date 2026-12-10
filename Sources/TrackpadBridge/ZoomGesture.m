#import <Foundation/Foundation.h>
#import <dlfcn.h>
#import "TrackpadBridge.h"

// Read the same setting as Accessibility > Zoom. Older systems may lack these selectors.
@protocol GKZoomSettings
+ (instancetype)shared;
- (BOOL)trackpadGestureZoomEnabled;
@end

int GKTrackpadZoomEnabled(void) {
    static Class<GKZoomSettings> settings;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (dlopen("/System/Library/PrivateFrameworks/UniversalAccess.framework/UniversalAccess", RTLD_LOCAL | RTLD_LAZY))
            settings = NSClassFromString(@"UAZoomSettings");
    });
    if (![(id)settings respondsToSelector:@selector(shared)]) return -1;
    id<GKZoomSettings> instance = [settings shared];
    if (![(id)instance respondsToSelector:@selector(trackpadGestureZoomEnabled)]) return -1;
    return [instance trackpadGestureZoomEnabled] ? 1 : 0;
}
