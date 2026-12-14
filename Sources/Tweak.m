#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import "LiquidAlertRuntime.h"
#import "LiquidAlertGlassView.h"

// Layout translated from bilalgursen/liquid-glass GlassDialog (MIT).
typedef void (^LAHandler)(UIAlertAction *);
static char kHandler, kPane, kCapture;
static IMP gFactory, gAppear, gDisappear, gPresent;

@interface LAButton : UIButton
@end
@implementation LAButton
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    [UIView animateWithDuration:0.15 delay:0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction animations:^{
        self.transform = highlighted && !UIAccessibilityIsReduceMotionEnabled() ? CGAffineTransformMakeScale(0.97,0.97) : CGAffineTransformIdentity;
    } completion:nil];
}
@end

@interface LAPane : UIView
@property(nonatomic,weak) UIAlertController *alert;
@property(nonatomic,strong) UIView *card;
@property(nonatomic,strong) UIScrollView *scroll;
@property(nonatomic,strong) LiquidAlertGlassView *glass;
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic,strong) UILabel *body;
@property(nonatomic,copy) NSArray<LAButton *> *buttons;
@property(nonatomic,strong) UIView *dim;
@property(nonatomic) LAConfig config;
@property(nonatomic) BOOL previousHidden;
@property(nonatomic) BOOL closing;
- (instancetype)initWithAlert:(UIAlertController *)alert config:(LAConfig)config frame:(CGRect)frame;
- (void)enter;
- (void)finish:(BOOL)animated;
- (void)choose:(LAButton *)button;
@end

static const CGFloat LACardWidth = 328.0;
static const CGFloat LAButtonHeight = 50.0;
static const CGFloat LAButtonSpacing = 10.0;

@implementation LAPane
- (instancetype)initWithAlert:(UIAlertController *)alert config:(LAConfig)config frame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    _alert=alert;
    _config=config;
    self.overrideUserInterfaceStyle=alert.traitCollection.userInterfaceStyle;
    self.autoresizingMask=UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.accessibilityViewIsModal=YES;
    BOOL dark=alert.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    UIColor *ink=dark ? UIColor.whiteColor : [UIColor colorWithWhite:23.0/255 alpha:1];
    _dim=[[UIView alloc] initWithFrame:self.bounds];
    _dim.autoresizingMask=UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _dim.backgroundColor=[UIColor colorWithWhite:0 alpha:0.30];
    [self addSubview:_dim];
    _card=[UIView new];
    [self addSubview:_card];
    _scroll=[UIScrollView new];
    _scroll.contentInsetAdjustmentBehavior=UIScrollViewContentInsetAdjustmentNever;
    _scroll.showsVerticalScrollIndicator=NO;
    [_card addSubview:_scroll];
    _heading=[UILabel new];
    _heading.accessibilityTraits=UIAccessibilityTraitHeader;
    _body=[UILabel new];
    NSArray *labels=@[_heading,_body];
    NSArray *texts=@[alert.title ?: @"",alert.message ?: @""];
    for (NSUInteger i=0;i<labels.count;i++) {
        UILabel *label=labels[i];
        NSMutableParagraphStyle *p=[NSMutableParagraphStyle new];
        p.minimumLineHeight=p.maximumLineHeight=i==0 ? 22 : 20;
        p.lineBreakMode=NSLineBreakByWordWrapping;
        if (i==0) p.alignment=NSTextAlignmentCenter;
        label.numberOfLines=0;
        label.attributedText=[[NSAttributedString alloc] initWithString:texts[i] attributes:@{
            NSFontAttributeName:[UIFont systemFontOfSize:i==0 ? 17 : 15 weight:i==0 ? UIFontWeightSemibold : UIFontWeightRegular],
            NSForegroundColorAttributeName:[ink colorWithAlphaComponent:i==0 ? 1 : 0.70], NSParagraphStyleAttributeName:p }];
        [_scroll addSubview:label];
    }
    // Logical order: cancel first, preferred (or last non-cancel) trailing.
    NSArray<UIAlertAction *> *actions=alert.actions;
    UIAlertAction *primary=alert.preferredAction;
    if (!primary) for (UIAlertAction *action in actions.reverseObjectEnumerator) if (action.style!=UIAlertActionStyleCancel) { primary=action; break; }
    if (primary.style==UIAlertActionStyleCancel) primary=nil;
    NSMutableArray<UIAlertAction *> *ordered=[NSMutableArray new];
    for (UIAlertAction *action in actions) if (action.style==UIAlertActionStyleCancel) [ordered addObject:action];
    for (UIAlertAction *action in actions) if (action.style!=UIAlertActionStyleCancel && action!=primary) [ordered addObject:action];
    if (primary) [ordered addObject:primary];
    NSMutableArray *buttons=[NSMutableArray new];
    for (UIAlertAction *action in ordered) {
        LAButton *button=[LAButton buttonWithType:UIButtonTypeCustom];
        button.tag=(NSInteger)[actions indexOfObjectIdenticalTo:action];
        button.enabled=action.enabled;
        button.alpha=action.enabled ? 1 : 0.4;
        button.titleLabel.font=[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
        button.titleLabel.lineBreakMode=NSLineBreakByTruncatingTail;
        [button setTitle:action.title forState:UIControlStateNormal];
        UIColor *fg=ink;
        button.backgroundColor=[ink colorWithAlphaComponent:0.10];
        if (action.style==UIAlertActionStyleDestructive) {
            UIColor *red=[UIColor colorWithRed:1 green:(dark?66:56)/255.0 blue:(dark?69:60)/255.0 alpha:1];
            fg=config.destructiveFill ? UIColor.whiteColor : red;
            if (config.destructiveFill) button.backgroundColor=red;
        } else if (action==primary) {
            fg=UIColor.whiteColor;
            button.backgroundColor=[UIColor colorWithRed:0 green:(dark?145:136)/255.0 blue:1 alpha:1];
        }
        [button setTitleColor:fg forState:UIControlStateNormal];
        button.layer.cornerRadius=LAButtonHeight/2;
        button.clipsToBounds=YES;
        [button addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [buttons addObject:button];
        [_scroll addSubview:button];
    }
    _buttons=[buttons copy];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe=UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
    CGSize size=safe.size;
    CGFloat w=MIN(LACardWidth,MAX(1,size.width-32));
    CGFloat bodyWidth=MAX(1,w-44), buttonWidth=MAX(1,w-28);
    CGFloat y=23;
    for (UILabel *label in @[self.heading,self.body]) {
        if (!label.attributedText.length) continue;
        if (label==self.body && self.heading.attributedText.length) y+=6;
        CGFloat lineHeight=label==self.heading ? 22 : 20;
        CGFloat h=MAX(lineHeight,ceil([label sizeThatFits:CGSizeMake(bodyWidth,CGFLOAT_MAX)].height));
        label.frame=CGRectMake(22,y,bodyWidth,h);
        y+=h;
    }
    NSUInteger count=self.buttons.count;
    if (count) {
        if (y>23) y+=26;
        CGFloat available=buttonWidth-LAButtonSpacing;
        CGFloat leading=available*0.5;
        BOOL horizontal=count==2;
        if (horizontal) {
            CGFloat a=ceil([self.buttons[0] sizeThatFits:CGSizeMake(CGFLOAT_MAX,LAButtonHeight)].width)+40;
            CGFloat b=ceil([self.buttons[1] sizeThatFits:CGSizeMake(CGFLOAT_MAX,LAButtonHeight)].width)+40;
            if (a+b>available) horizontal=NO;
            else leading=MIN(MAX(leading,a), available-b);
        }
        BOOL rtl=self.effectiveUserInterfaceLayoutDirection==UIUserInterfaceLayoutDirectionRightToLeft;
        for (NSUInteger i=0;i<count;i++) {
            CGFloat x=14, width=buttonWidth, row=y;
            if (horizontal) {
                x+=i==0 ? 0 : leading+LAButtonSpacing;
                width=i==0 ? leading : available-leading;
                if (rtl) x=w-x-width;
            } else row+=(count-1-i)*(LAButtonHeight+LAButtonSpacing);
            self.buttons[i].frame=CGRectMake(x,row,width,LAButtonHeight);
        }
        y+=LAButtonHeight+(horizontal ? 0 : (count-1)*(LAButtonHeight+LAButtonSpacing));
    }
    y+=14;
    CGFloat h=MIN(y,MAX(1,size.height-32));
    self.card.frame=CGRectMake(round(CGRectGetMidX(safe)-w/2), round(CGRectGetMidY(safe)-h/2),w,h);
    self.glass.frame=self.card.bounds;
    self.scroll.frame=self.card.bounds;
    self.scroll.contentSize=CGSizeMake(w,y);
    self.scroll.scrollEnabled=y>h;
    self.scroll.layer.cornerRadius=self.config.cornerRadius;
    self.scroll.clipsToBounds=YES;
}

- (void)enter {
    if (!self.config.springMotion) return;
    CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue=@0; fade.toValue=@1; fade.duration=0.20;
    fade.timingFunction=[CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];
    [self.card.layer addAnimation:fade forKey:@"la.fade"];
    [self.dim.layer addAnimation:fade forKey:@"la.dim"];
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CAKeyframeAnimation *motion=[CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    const double points[]={0,.094,.303,.54,.752,.914,1.02,1.076,1.094,1.089,1.07,1.048,1.027,1.011,1,.993,.991,.991,.993,.995,1};
    NSMutableArray *values=[NSMutableArray new];
    for (NSUInteger i=0;i<sizeof(points)/sizeof(points[0]);i++) [values addObject:@(0.92+0.08*points[i])];
    motion.values=values; motion.duration=0.60;
    [self.card.layer addAnimation:motion forKey:@"la.scale"];
}

- (void)finish:(BOOL)animated {
    self.userInteractionEnabled=NO;
    self.accessibilityElementsHidden=YES;
    if (!animated || !self.config.springMotion) { [self removeFromSuperview]; return; }
    [CATransaction begin];
    [CATransaction setCompletionBlock:^{ [self removeFromSuperview]; }];
    CAMediaTimingFunction *curve=[CAMediaTimingFunction functionWithControlPoints:0.23 :1 :0.32 :1];
    for (UIView *view in @[self.card,self.dim]) {
        CABasicAnimation *fade=[CABasicAnimation animationWithKeyPath:@"opacity"];
        fade.fromValue=@(view.layer.presentationLayer ? view.layer.presentationLayer.opacity : view.layer.opacity);
        fade.toValue=@0; fade.duration=0.15; fade.timingFunction=curve;
        view.layer.opacity=0;
        [view.layer addAnimation:fade forKey:@"la.fadeOut"];
    }
    if (!UIAccessibilityIsReduceMotionEnabled()) {
        CABasicAnimation *scale=[CABasicAnimation animationWithKeyPath:@"transform.scale"];
        scale.fromValue=@1; scale.toValue=@0.97; scale.duration=0.15; scale.timingFunction=curve;
        [self.card.layer addAnimation:scale forKey:@"la.scaleOut"];
    }
    [CATransaction commit];
}

- (void)choose:(LAButton *)button {
    UIAlertController *alert=self.alert;
    NSArray *actions=alert.actions;
    if (self.closing || !alert.presentingViewController || button.tag<0 || (NSUInteger)button.tag>=actions.count) return;
    UIAlertAction *action=actions[(NSUInteger)button.tag];
    if (!action.enabled) return;
    id entry=objc_getAssociatedObject(action,&kHandler);
    if (!entry) return;
    self.closing=YES;
    LAHandler handler=entry==NSNull.null ? nil : (LAHandler)entry;
    [alert dismissViewControllerAnimated:YES completion:^{ if (handler) handler(action); }];
}

- (BOOL)accessibilityPerformEscape {
    NSArray<UIAlertAction *> *actions=self.alert.actions;
    for (LAButton *button in self.buttons) {
        if (button.enabled && (NSUInteger)button.tag<actions.count && [actions[(NSUInteger)button.tag] style]==UIAlertActionStyleCancel) {
            [self choose:button]; return YES;
        }
    }
    return NO;
}
@end

static id LAMakeAction(id self, SEL sel, NSString *title, UIAlertActionStyle style, LAHandler handler) {
    UIAlertAction *action=((id(*)(id,SEL,NSString *,UIAlertActionStyle,LAHandler))gFactory)(self,sel,title,style,handler);
    objc_setAssociatedObject(action,&kHandler,handler ? (id)[handler copy] : NSNull.null,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return action;
}

static BOOL LAEligible(UIAlertController *alert, LAConfig config) {
    if (!config.enabled || !config.capsuleButtons || alert.preferredStyle!=UIAlertControllerStyleAlert || alert.textFields.count || !alert.actions.count) return NO;
    if (UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsReduceTransparencyEnabled() || UIContentSizeCategoryIsAccessibilityCategory(alert.traitCollection.preferredContentSizeCategory)) return NO;
    for (UIAlertAction *action in alert.actions) if (!objc_getAssociatedObject(action,&kHandler) || !action.title.length) return NO;
    return YES;
}

static void LAPresent(UIViewController *self, SEL sel, UIViewController *target, BOOL animated, void (^completion)(void)) {
    if ([target isKindOfClass:[UIAlertController class]]) {
        UIAlertController *alert=(UIAlertController *)target;
        UIWindow *window=self.viewIfLoaded.window;
        if (window && !self.presentedViewController) {
            LAConfig config=LAGetConfig();
            if (LAEligible(alert,config)) {
                LiquidAlertGlassView *glass=[[LiquidAlertGlassView alloc] initWithFrame:CGRectZero config:config];
                if ([glass captureBackdropFromWindow:window]) objc_setAssociatedObject(alert,&kCapture,glass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
    ((void(*)(id,SEL,UIViewController *,BOOL,void(^)(void)))gPresent)(self,sel,target,animated,completion);
}

static void LAAfterAppear(UIAlertController *alert, SEL sel, BOOL animated) {
    ((void(*)(id,SEL,BOOL))gAppear)(alert,sel,animated);
    if (objc_getAssociatedObject(alert,&kPane)) return;
    LiquidAlertGlassView *glass=objc_getAssociatedObject(alert,&kCapture);
    objc_setAssociatedObject(alert,&kCapture,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    LAConfig config=LAGetConfig();
    if (!LAEligible(alert,config)) return;
    UIView *root=alert.view;
    UIWindow *window=root.window;
    if (!window || root==window || !alert.presentingViewController) return;
    // The snapshot is optional. Never use a different window or stale geometry
    // as the live UIKit material's background.
    BOOL useCapture=[glass hasCaptureForWindow:window];
    if (!useCapture) glass=[[LiquidAlertGlassView alloc] initWithFrame:CGRectZero config:config];
    LAPane *pane=[[LAPane alloc] initWithAlert:alert config:config frame:window.bounds];
    if (useCapture) {
        UIImageView *base=[[UIImageView alloc] initWithImage:glass.capturedBackdrop];
        base.frame=pane.bounds;
        base.autoresizingMask=UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [pane insertSubview:base atIndex:0];
    }
    pane.previousHidden=root.hidden;
    [glass applyConfig:config];
    pane.glass=glass;
    glass.userInteractionEnabled=NO;
    [pane.card insertSubview:glass atIndex:0];
    [window addSubview:pane];
    objc_setAssociatedObject(alert,&kPane,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    root.hidden=YES;
    [pane layoutIfNeeded];
    [glass refreshBackdropFromHostView:root];
    if (animated) [pane enter];
}

static void LABeforeDisappear(UIAlertController *alert, SEL sel, BOOL animated) {
    LAPane *pane=objc_getAssociatedObject(alert,&kPane);
    if (pane) {
        [pane finish:animated];
        // Keep the stock card hidden until UIKit's dismissal has completed.
        id<UIViewControllerTransitionCoordinator> transition=alert.transitionCoordinator;
        UIView *root=alert.view;
        BOOL registered=[transition animateAlongsideTransition:nil completion:^(id<UIViewControllerTransitionCoordinatorContext> context) {
            (void)context;
            root.hidden=pane.previousHidden;
        }];
        if (!registered) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3*NSEC_PER_SEC)),dispatch_get_main_queue(),^{
            if (!objc_getAssociatedObject(alert,&kPane)) root.hidden=pane.previousHidden;
        });
        objc_setAssociatedObject(alert,&kPane,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    ((void(*)(id,SEL,BOOL))gDisappear)(alert,sel,animated);
}

static IMP LAReplace(Class cls, SEL sel, IMP replacement) {
    Method m=class_getInstanceMethod(cls,sel);
    if (!m) return NULL;
    IMP original=method_getImplementation(m);
    class_replaceMethod(cls,sel,replacement,method_getTypeEncoding(m));
    return original;
}

__attribute__((constructor)) static void LiquidAlertInit(void) {
    static dispatch_once_t once;
    dispatch_once(&once,^{
        Class alert=objc_getClass("UIAlertController"), action=objc_getClass("UIAlertAction");
        Class controller=objc_getClass("UIViewController");
        if (!alert || !action || !controller) return;
        gFactory=LAReplace(object_getClass(action),@selector(actionWithTitle:style:handler:),(IMP)LAMakeAction);
        gPresent=LAReplace(controller,@selector(presentViewController:animated:completion:),(IMP)LAPresent);
        gAppear=LAReplace(alert,@selector(viewDidAppear:),(IMP)LAAfterAppear);
        gDisappear=LAReplace(alert,@selector(viewWillDisappear:),(IMP)LABeforeDisappear);
    });
}
