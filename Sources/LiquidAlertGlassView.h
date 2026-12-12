#ifndef LIQUID_ALERT_GLASS_VIEW_H
#define LIQUID_ALERT_GLASS_VIEW_H

#import <UIKit/UIKit.h>
#import "LiquidAlertConfig.h"

@interface LiquidAlertGlassView : UIView

- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config;
- (void)applyConfig:(LAConfig)config;
- (void)refreshBackdropFromHostView:(UIView *)alertRootView;

@end

#endif /* LIQUID_ALERT_GLASS_VIEW_H */
