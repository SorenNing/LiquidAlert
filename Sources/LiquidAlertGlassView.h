#ifndef LIQUID_ALERT_GLASS_VIEW_H
#define LIQUID_ALERT_GLASS_VIEW_H

#import <UIKit/UIKit.h>
#import "LiquidAlertConfig.h"

@interface LiquidAlertGlassView : UIView

- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config;
- (void)applyConfig:(LAConfig)config;
// Main thread, before presenting the alert or adding the dim/overlay. Keep this
// instance for display. Captures only the supplied presenting window, not other windows.
- (BOOL)captureBackdropFromWindow:(UIWindow *)window;
@property(nonatomic,strong,readonly) UIImage *capturedBackdrop;
- (BOOL)hasCaptureForWindow:(UIWindow *)window;

// Legacy entry point: redraws an existing capture; never takes a post-presentation snapshot.
- (void)refreshBackdropFromHostView:(UIView *)alertRootView;

@end

#endif /* LIQUID_ALERT_GLASS_VIEW_H */
