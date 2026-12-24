#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface CobyTouchSimulator : NSObject

/// Simulates a complete tap (Began -> hold -> Ended) at the given screen coordinate,
/// ignoring the specified overlay window during hit-testing.
+ (void)simulateTapAtScreenPoint:(CGPoint)screenPoint
                  holdDurationMs:(NSInteger)holdDurationMs
                 excludingWindow:(nullable UIWindow *)overlayWindow
                      completion:(nullable void (^)(BOOL success))completion;

@end

NS_ASSUME_NONNULL_END
