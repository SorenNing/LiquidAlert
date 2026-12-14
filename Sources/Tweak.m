#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <stdlib.h>
#import <string.h>
#import "LiquidAlertRuntime.h"
#import "LiquidAlertGlassView.h"

// Layout translated from bilalgursen/liquid-glass GlassDialog (MIT).
static char kPane, kCapture;
static IMP gPresent, gWillAppear, gWillDisappear, gDidDisappear;

// Private UIKit bridge: reject unknown ABIs instead of imitating an action callback.
static SEL LANativeActionSelector(UIAlertController *alert) {
    SEL selector=sel_registerName("_dismissAnimated:triggeringAction:");
    if (![alert respondsToSelector:selector]) return NULL;
    NSMethodSignature *signature=[alert methodSignatureForSelector:selector];
    if (signature.numberOfArguments!=4 || strcmp(signature.methodReturnType,"v")) return NULL;
    const char *animated=[signature getArgumentTypeAtIndex:2];
    const char *action=[signature getArgumentTypeAtIndex:3];
    return (animated[0]=='B' || animated[0]=='c') && action[0]=='@' ? selector : NULL;
}

@interface LAButton : UIButton
@property(nonatomic,weak) UIAlertAction *nativeAction;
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
@property(nonatomic) LAConfig config;
@property(nonatomic,weak) UIView *nativeRoot;
@property(nonatomic,strong) CALayer *nativeMask;
@property(nonatomic) BOOL nativeWasInteractive;
@property(nonatomic) SEL nativeAction;
@property(nonatomic) BOOL closing;
- (instancetype)initWithAlert:(UIAlertController *)alert config:(LAConfig)config frame:(CGRect)frame;
- (void)enter;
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
        button.nativeAction=action;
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
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    CAKeyframeAnimation *motion=[CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
    const double points[]={0,.094,.303,.54,.752,.914,1.02,1.076,1.094,1.089,1.07,1.048,1.027,1.011,1,.993,.991,.991,.993,.995,1};
    NSMutableArray *values=[NSMutableArray new];
    for (NSUInteger i=0;i<sizeof(points)/sizeof(points[0]);i++) [values addObject:@(0.92+0.08*points[i])];
    motion.values=values; motion.duration=0.60;
    [self.card.layer addAnimation:motion forKey:@"la.scale"];
}

- (void)choose:(LAButton *)button {
    UIAlertController *alert=self.alert;
    if (self.closing || !alert.presentingViewController || alert.isBeingDismissed) return;
    UIAlertAction *action=button.nativeAction;
    if (!action.enabled || [alert.actions indexOfObjectIdenticalTo:action]==NSNotFound) return;
    self.closing=YES;
    ((void(*)(id,SEL,BOOL,UIAlertAction *))objc_msgSend)(alert,self.nativeAction,YES,action);
}

- (BOOL)accessibilityPerformEscape {
    for (LAButton *button in self.buttons) {
        if (button.nativeAction.enabled && button.nativeAction.style==UIAlertActionStyleCancel) {
            [self choose:button]; return YES;
        }
    }
    return NO;
}
@end

// Only the concrete UIKit class is eligible. Do not style alert subclasses,
// action sheets, keyboard alerts, or accessibility modes that need stock UI.
static BOOL LAEligible(UIAlertController *alert, LAConfig config) {
    if (object_getClass(alert)!=objc_getClass("UIAlertController") || !config.enabled || !config.capsuleButtons ||
        alert.preferredStyle!=UIAlertControllerStyleAlert || alert.textFields.count || !alert.actions.count) return NO;
    if (UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsReduceTransparencyEnabled() ||
        UIContentSizeCategoryIsAccessibilityCategory(alert.traitCollection.preferredContentSizeCategory)) return NO;
    for (UIAlertAction *action in alert.actions) if (!action.title.length) return NO;
    return YES;
}

static void LAPresent(UIViewController *self, SEL sel, UIViewController *target, BOOL animated, void (^completion)(void)) {
    // Capture only the app view below the alert, never a frame containing the native dialog.
    if (NSThread.isMainThread && object_getClass(target)==objc_getClass("UIAlertController") && !self.presentedViewController) {
        UIWindow *window=self.viewIfLoaded.window;
        UIAlertController *alert=(UIAlertController *)target;
        LAConfig config=LAGetConfig();
        if (window && LAEligible(alert,config) && LANativeActionSelector(alert)) {
            LiquidAlertGlassView *glass=[[LiquidAlertGlassView alloc] initWithFrame:CGRectZero config:config];
            if ([glass captureBackdropFromWindow:window]) objc_setAssociatedObject(alert,&kCapture,glass,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    // Always present the original controller exactly once.
    ((void(*)(id,SEL,UIViewController *,BOOL,void(^)(void)))gPresent)(self,sel,target,animated,completion);
}

static void LAWillAppear(UIAlertController *alert, SEL sel, BOOL animated) {
    ((void(*)(id,SEL,BOOL))gWillAppear)(alert,sel,animated);
    if (!NSThread.isMainThread || object_getClass(alert)!=objc_getClass("UIAlertController") || objc_getAssociatedObject(alert,&kPane)) return;
    LiquidAlertGlassView *glass=objc_getAssociatedObject(alert,&kCapture);
    objc_setAssociatedObject(alert,&kCapture,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    LAConfig config=LAGetConfig();
    if (!LAEligible(alert,config)) return;
    SEL nativeAction=LANativeActionSelector(alert);
    if (!nativeAction) return;

    // Make a single decision before the first frame. If UIKit has not supplied
    // a usable container, keep this presentation native; never patch it in later.
    UIView *root=alert.viewIfLoaded;
    UIView *container=alert.presentationController.containerView;
    if (!root || !container || !alert.presentingViewController || root==container ||
        [container isKindOfClass:UIWindow.class] || CGRectIsEmpty(container.bounds) || root.layer.mask) return;
    // UIKit may insert the root after viewWillAppear. A detached root is fine;
    // a root already attached to an unrelated hierarchy is not.
    if (root.superview && ![root isDescendantOfView:container]) return;

    if (![glass hasCaptureForWindow:container.window]) glass=[[LiquidAlertGlassView alloc] initWithFrame:CGRectZero config:config];
    LAPane *pane=[[LAPane alloc] initWithAlert:alert config:config frame:container.bounds];
    if (!glass || !pane) return;
    [glass applyConfig:config];
    pane.glass=glass;
    [pane.card insertSubview:glass atIndex:0];
    pane.nativeAction=nativeAction;
    pane.nativeRoot=root;
    pane.nativeMask=[CALayer layer]; // Transparent mask; keep the UIKit view attached and visible to UIKit.
    pane.nativeMask.frame=root.bounds;
    pane.nativeWasInteractive=root.userInteractionEnabled;
    [container addSubview:pane];
    if (pane.superview!=container) return;
    objc_setAssociatedObject(alert,&kPane,pane,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    root.layer.mask=pane.nativeMask;
    root.userInteractionEnabled=NO;
    [CATransaction commit];
    [pane layoutIfNeeded];
    if (animated) [pane enter];
}

static void LAWillDisappear(UIAlertController *alert, SEL sel, BOOL animated) {
    ((void(*)(id,SEL,BOOL))gWillDisappear)(alert,sel,animated);
    LAPane *pane=objc_getAssociatedObject(alert,&kPane);
    if (!pane) return;
    id<UIViewControllerTransitionCoordinator> coordinator=alert.transitionCoordinator;
    if (!animated || !coordinator) return;
    [coordinator animateAlongsideTransition:^(__unused id<UIViewControllerTransitionCoordinatorContext> ctx) {
        pane.alpha=0;
    } completion:^(id<UIViewControllerTransitionCoordinatorContext> ctx) {
        if (ctx.isCancelled) { pane.alpha=1; pane.closing=NO; }
    }];
}

static void LADidDisappear(UIAlertController *alert, SEL sel, BOOL animated) {
    ((void(*)(id,SEL,BOOL))gDidDisappear)(alert,sel,animated);
    LAPane *pane=objc_getAssociatedObject(alert,&kPane);
    if (!pane) return;
    [pane removeFromSuperview];
    UIView *root=pane.nativeRoot;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (root.layer.mask==pane.nativeMask) root.layer.mask=nil;
    root.userInteractionEnabled=pane.nativeWasInteractive;
    [CATransaction commit];
    objc_setAssociatedObject(alert,&kPane,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static IMP LAReplace(Class cls, SEL sel, IMP replacement) {
    Method m=class_getInstanceMethod(cls,sel);
    if (!m) return NULL;
    IMP original=method_getImplementation(m);
    class_replaceMethod(cls,sel,replacement,method_getTypeEncoding(m));
    return original;
}

__attribute__((constructor)) static void LiquidAlertInit(void) {
    const char *process=getprogname();
    if (!process || strcmp(process,"SpringBoard")==0) return;
    @autoreleasepool {
        NSBundle *bundle=NSBundle.mainBundle;
        if (![bundle.bundlePath.pathExtension isEqualToString:@"app"] ||
            [bundle.bundleIdentifier isEqualToString:@"com.apple.springboard"]) return;
    }
    static dispatch_once_t once;
    dispatch_once(&once,^{
        Class alert=objc_getClass("UIAlertController");
        Class controller=objc_getClass("UIViewController");
        if (!alert || !controller || !class_getInstanceMethod(alert,sel_registerName("_dismissAnimated:triggeringAction:"))) return;
        SEL appear=@selector(viewWillAppear:), leaving=@selector(viewWillDisappear:), left=@selector(viewDidDisappear:);
        SEL present=@selector(presentViewController:animated:completion:);
        if (!class_getInstanceMethod(alert,appear) || !class_getInstanceMethod(alert,leaving) ||
            !class_getInstanceMethod(alert,left) || !class_getInstanceMethod(controller,present)) return;
        gWillAppear=LAReplace(alert,appear,(IMP)LAWillAppear);
        gWillDisappear=LAReplace(alert,leaving,(IMP)LAWillDisappear);
        gDidDisappear=LAReplace(alert,left,(IMP)LADidDisappear);
        gPresent=LAReplace(controller,present,(IMP)LAPresent);
    });
}
