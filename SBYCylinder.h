#import <UIKit/UIKit.h>

// Runs the effect picked in Cylinder Reborn (1.2.0+) on a clock-face switch. Both faces are snapshotted and cut into
// tiles that stand in for Home Screen icons, then handed to Cylinder's own engine frame by frame.
@interface SBYCylinder : NSObject
+ (BOOL)available;
// Returns nil if Cylinder is missing, turned off or its effect fails, so the caller can use the normal animation.
- (instancetype)initWithContainer:(UIView *)container from:(UIView *)from to:(UIView *)to direction:(int)dir;
@property (nonatomic) CGFloat progress;   // 0 = `from` on screen, 1 = `to` on screen
- (void)animateTo:(CGFloat)target completion:(void (^)(void))completion;
- (void)finish;                           // jump to the end, clean up and run the completion
@end
