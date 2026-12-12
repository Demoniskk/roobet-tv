#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Passes a Siri Remote press on to the page as one finger touch, so clicks also work inside game iframes.
@interface TouchInjector : NSObject

@property (nonatomic, readonly) BOOL isDown;

- (void)beginAt:(CGPoint)windowPoint inView:(UIView *)view;
- (void)moveTo:(CGPoint)windowPoint;
- (void)end;
- (void)cancel;

@end

NS_ASSUME_NONNULL_END
