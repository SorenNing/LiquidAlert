#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "LiquidAlertConfig.h"
#import "LiquidAlertRuntime.h"
#import "LiquidAlertGlassView.h"

static const void *kLAGlassViewKey = &kLAGlassViewKey;
static const void *kLAStyledKey = &kLAStyledKey;
static const void *kLAAnimatedOnceKey = &kLAAnimatedOnceKey;
static const void *kLAActionPillLayerKey = &kLAActionPillLayerKey;
static const void *kLAActionStyleKey = &kLAActionStyleKey;

static IMP gOrigAlertViewWillAppear = NULL;
static IMP gOrigAlertViewDidAppear = NULL;
static IMP gOrigAlertViewDidLayout = NULL;
static IMP gOrigAlertViewWillDisappear = NULL;
static IMP gOrigGroupLayoutSubviews = NULL;
static IMP gOrigActionSetHighlighted = NULL;

// C99 前置声明
static BOOL LAIsTargetAlertController(UIAlertController *ac);
static BOOL LAViewIsDark(UIView *view);
static UIView *LAFindMainDialogContainer(UIView *rootView);
static void LAHideNativeBackdropAndSeparators(UIView *view, UIView *glassView, NSInteger depth);
static void LACollectActionViews(UIView *view, NSMutableArray<UIView *> *outViews, NSInteger depth);
static UILabel *LAFindFirstLabelInView(UIView *view, NSInteger depth);
static void LAStyleActionView(UIView *actionView, UIAlertActionStyle style, BOOL isOnlyOrPreferred, LAConfig cfg, BOOL dark);
static void LAApplyLiquidAlertAppearance(UIAlertController *ac, BOOL triggerBackdropCapture);
static void LAPlayEntranceSpring(UIView *containerView, LAConfig cfg);
static void LAPlayExitAnimation(UIView *containerView, LAConfig cfg);
static void LAAlertViewWillAppear(id self, SEL _cmd, BOOL animated);
static void LAAlertViewDidAppear(id self, SEL _cmd, BOOL animated);
static void LAAlertViewDidLayoutSubviews(id self, SEL _cmd);
static void LAAlertViewWillDisappear(id self, SEL _cmd, BOOL animated);
static void LAGroupLayoutSubviews(id self, SEL _cmd);
static void LAActionSetHighlighted(id self, SEL _cmd, BOOL highlighted);
static void LAInstallHooksOnce(void);

static BOOL LAIsTargetAlertController(UIAlertController *ac) {
    if (![ac isKindOfClass:[UIAlertController class]]) return NO;
    // 仅处理居中系统弹窗（UIAlertControllerStyleAlert），不改动底部 ActionSheet 或气泡
    return ac.preferredStyle == UIAlertControllerStyleAlert;
}

static BOOL LAViewIsDark(UIView *view) {
    if (@available(iOS 13.0, *)) {
        return view.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    }
    return NO;
}

static UIView *LAFindMainDialogContainer(UIView *rootView) {
    if (!rootView) return nil;
    // 在 _UIAlertControllerView 内查找承载标题与按钮的主内容圆角容器（通常是 _UIInterfaceActionGroupView 或其直接父容器）
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:rootView];
    UIView *best = nil;
    while (queue.count > 0) {
        UIView *cur = queue.firstObject;
        [queue removeObjectAtIndex:0];
        NSString *clsName = NSStringFromClass([cur class]);
        if ([clsName containsString:@"InterfaceActionGroupView"] ||
            [clsName containsString:@"AlertControllerInterfaceActionGroupView"]) {
            if (cur.superview && cur.superview != rootView) {
                return cur.superview;
            }
            return cur;
        }
        if (cur != rootView && cur.layer.cornerRadius >= 10.0 && CGRectGetWidth(cur.bounds) > 180.0) {
            if (!best) best = cur;
        }
        for (UIView *sub in cur.subviews) {
            [queue addObject:sub];
        }
    }
    return best ?: rootView;
}

static void LAHideNativeBackdropAndSeparators(UIView *view, UIView *glassView, NSInteger depth) {
    if (!view || view == glassView || depth > 14) return;
    NSString *clsName = NSStringFromClass([view class]);

    // 隐藏原生毛玻璃背景层
    if ([view isKindOfClass:[UIVisualEffectView class]] ||
        [clsName containsString:@"BackdropView"] ||
        [clsName containsString:@"PlatterView"] ||
        [clsName containsString:@"GroupBackgroundView"]) {
        view.alpha = 0.0;
        view.hidden = YES;
        return;
    }

    // 隐藏原生弹窗细分割线
    if ([clsName containsString:@"Separator"] || [clsName containsString:@"Divider"]) {
        view.alpha = 0.0;
        view.hidden = YES;
        return;
    }
    CGRect b = view.bounds;
    if ((b.size.height > 0.0 && b.size.height <= 1.5 && b.size.width > 40.0) ||
        (b.size.width > 0.0 && b.size.width <= 1.5 && b.size.height > 20.0)) {
        if (view.subviews.count == 0 && ![view isKindOfClass:[UILabel class]] && ![view isKindOfClass:[UIImageView class]]) {
            view.alpha = 0.0;
            view.hidden = YES;
            return;
        }
    }

    // 清除中间容器自带实底色，透出底层液态玻璃
    if (![view isKindOfClass:[UILabel class]] &&
        ![view isKindOfClass:[UITextField class]] &&
        ![view isKindOfClass:[UIImageView class]] &&
        ![clsName containsString:@"TextField"]) {
        if (view.backgroundColor && ![view.backgroundColor isEqual:[UIColor clearColor]]) {
            view.backgroundColor = [UIColor clearColor];
        }
    }

    for (UIView *sub in view.subviews) {
        LAHideNativeBackdropAndSeparators(sub, glassView, depth + 1);
    }
}

static void LACollectActionViews(UIView *view, NSMutableArray<UIView *> *outViews, NSInteger depth) {
    if (!view || depth > 14) return;
    NSString *clsName = NSStringFromClass([view class]);
    if ([clsName isEqualToString:@"_UIAlertControllerActionView"] ||
        [clsName containsString:@"InterfaceActionCustomViewRepresentationView"] ||
        (![clsName containsString:@"InterfaceActionRepresentationsSequenceView"] &&
         ([clsName containsString:@"AlertControllerActionView"] || [clsName containsString:@"InterfaceActionView"]))) {
        if (CGRectGetWidth(view.bounds) > 40.0 && CGRectGetHeight(view.bounds) >= 30.0) {
            [outViews addObject:view];
            return;
        }
    }
    for (UIView *sub in view.subviews) {
        LACollectActionViews(sub, outViews, depth + 1);
    }
}

static UILabel *LAFindFirstLabelInView(UIView *view, NSInteger depth) {
    if (!view || depth > 8) return nil;
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *lbl = (UILabel *)view;
        if (lbl.text.length > 0 || lbl.attributedText.length > 0) return lbl;
    }
    for (UIView *sub in view.subviews) {
        UILabel *found = LAFindFirstLabelInView(sub, depth + 1);
        if (found) return found;
    }
    return nil;
}

static void LAStyleActionView(UIView *actionView, UIAlertActionStyle style, BOOL isPrimaryBlue, LAConfig cfg, BOOL dark) {
    if (!actionView || !cfg.capsuleButtons) return;

    CGRect bounds = actionView.bounds;
    if (CGRectGetWidth(bounds) < 20.0 || CGRectGetHeight(bounds) < 20.0) return;

    // 按钮胶囊内缩，留出精致呼吸感，圆角严格等于胶囊半高
    CGFloat insetX = 8.0;
    CGFloat insetY = 4.0;
    CGRect pillRect = CGRectInset(bounds, insetX, insetY);
    if (CGRectGetHeight(pillRect) < 28.0) {
        pillRect = CGRectInset(bounds, 4.0, 2.0);
    }
    CGFloat pillRadius = CGRectGetHeight(pillRect) * 0.5;

    CALayer *pillLayer = objc_getAssociatedObject(actionView, kLAActionPillLayerKey);
    if (!pillLayer) {
        pillLayer = [CALayer layer];
        [actionView.layer insertSublayer:pillLayer atIndex:0];
        objc_setAssociatedObject(actionView, kLAActionPillLayerKey, pillLayer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    UIColor *fillColor = nil;
    UIColor *textColor = nil;
    UIColor *borderColor = nil;

    if (style == UIAlertActionStyleDestructive) {
        if (cfg.destructiveFill) {
            // 贴合截图「删除 App」：iOS 系统红胶囊 + 纯白文字
            fillColor = dark
                ? [UIColor colorWithRed:1.00 green:0.27 blue:0.23 alpha:0.92]
                : [UIColor colorWithRed:0.98 green:0.32 blue:0.33 alpha:0.92];
            textColor = [UIColor whiteColor];
            borderColor = [UIColor colorWithWhite:1.0 alpha:0.18];
        } else {
            // GlassDialog 原版破坏性样式：柔和半透灰底 + iOS 26 红字
            fillColor = dark
                ? [UIColor colorWithWhite:1.0 alpha:0.12]
                : [UIColor colorWithWhite:0.0 alpha:0.08];
            textColor = dark
                ? [UIColor colorWithRed:1.00 green:0.26 blue:0.27 alpha:1.0]
                : [UIColor colorWithRed:1.00 green:0.22 blue:0.24 alpha:1.0];
            borderColor = [UIColor colorWithWhite:dark ? 1.0 : 0.0 alpha:0.10];
        }
    } else if (isPrimaryBlue) {
        // 贴合截图「取消」/ 主按钮：iOS 26 系统蓝胶囊（#0088FF / #0091FF）+ 纯白文字
        fillColor = dark
            ? [UIColor colorWithRed:0.00 green:0.57 blue:1.00 alpha:0.94]
            : [UIColor colorWithRed:0.00 green:0.53 blue:1.00 alpha:0.94];
        textColor = [UIColor whiteColor];
        borderColor = [UIColor colorWithWhite:1.0 alpha:0.20];
    } else {
        // 贴合截图「从主屏幕移除」/ 常规选项：半透磨砂胶囊 + 细亮描边
        fillColor = dark
            ? [UIColor colorWithWhite:1.0 alpha:0.14]
            : [UIColor colorWithWhite:0.0 alpha:0.10];
        textColor = dark ? [UIColor whiteColor] : [UIColor colorWithWhite:0.08 alpha:1.0];
        borderColor = dark
            ? [UIColor colorWithWhite:1.0 alpha:0.22]
            : [UIColor colorWithWhite:1.0 alpha:0.45];
    }

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    pillLayer.frame = pillRect;
    pillLayer.cornerRadius = pillRadius;
    pillLayer.cornerCurve = kCACornerCurveContinuous;
    pillLayer.backgroundColor = fillColor.CGColor;
    pillLayer.borderWidth = 0.5;
    pillLayer.borderColor = borderColor.CGColor;
    [CATransaction commit];

    objc_setAssociatedObject(actionView, kLAActionStyleKey, @(style), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    UILabel *label = LAFindFirstLabelInView(actionView, 0);
    if (label) {
        label.textColor = textColor;
        if (style == UIAlertActionStyleDestructive || isPrimaryBlue) {
            label.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
        } else {
            label.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
        }
    }
}

static void LAApplyLiquidAlertAppearance(UIAlertController *ac, BOOL triggerBackdropCapture) {
    if (!LAIsTargetAlertController(ac)) return;
    LAConfig cfg = LAGetConfig();
    if (!cfg.enabled) return;

    UIView *rootView = ac.view;
    if (!rootView) return;

    UIView *container = LAFindMainDialogContainer(rootView);
    if (!container || CGRectGetWidth(container.bounds) < 20.0 || CGRectGetHeight(container.bounds) < 20.0) {
        return;
    }

    LiquidAlertGlassView *glass = objc_getAssociatedObject(container, kLAGlassViewKey);
    if (!glass) {
        glass = [[LiquidAlertGlassView alloc] initWithFrame:container.bounds config:cfg];
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [container insertSubview:glass atIndex:0];
        objc_setAssociatedObject(container, kLAGlassViewKey, glass, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        [glass applyConfig:cfg];
        if (!CGRectEqualToRect(glass.frame, container.bounds)) {
            glass.frame = container.bounds;
        }
        if (container.subviews.firstObject != glass) {
            [container sendSubviewToBack:glass];
        }
    }

    // 同步弹窗外框连续同心圆角（GlassDialog: 38pt），不裁掉外投影
    container.clipsToBounds = NO;
    container.backgroundColor = [UIColor clearColor];
    container.layer.cornerRadius = cfg.cornerRadius;
    container.layer.cornerCurve = kCACornerCurveContinuous;

    // 隐藏原生毛玻璃底与细分割线
    LAHideNativeBackdropAndSeparators(container, glass, 0);

    // 胶囊重塑所有按钮
    if (cfg.capsuleButtons) {
        NSMutableArray<UIView *> *actionViews = [NSMutableArray array];
        LACollectActionViews(container, actionViews, 0);
        NSArray<UIAlertAction *> *actions = ac.actions;
        BOOL dark = LAViewIsDark(container);

        // 优先按标题匹配 UIAlertAction，防止顺序与视觉排布（如 Cancel 置底）不一致
        for (NSUInteger i = 0; i < actionViews.count; i++) {
            UIView *av = actionViews[i];
            UILabel *lbl = LAFindFirstLabelInView(av, 0);
            NSString *lblText = lbl.text;
            UIAlertAction *matched = nil;
            if (lblText.length > 0) {
                for (UIAlertAction *act in actions) {
                    if ([act.title isEqualToString:lblText]) {
                        matched = act;
                        break;
                    }
                }
            }
            if (!matched && i < actions.count) {
                matched = actions[i];
            }
            UIAlertActionStyle style = matched ? matched.style : UIAlertActionStyleDefault;
            BOOL isPrimaryBlue = (matched && (matched == ac.preferredAction || style == UIAlertActionStyleCancel));
            if (actions.count == 1 && style == UIAlertActionStyleDefault) {
                isPrimaryBlue = YES;
            }
            LAStyleActionView(av, style, isPrimaryBlue, cfg, dark);
        }
    }

    objc_setAssociatedObject(ac, kLAStyledKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (triggerBackdropCapture && container.window) {
        [glass refreshBackdropFromHostView:rootView];
    }
}

static void LAPlayEntranceSpring(UIView *containerView, LAConfig cfg) {
    if (!containerView || !cfg.springMotion) return;
    if (UIAccessibilityIsReduceMotionEnabled()) return;

    // 对齐 GlassDialog: scale 0.92 -> 1.094 -> 1.0 (omega=16, zeta=0.6 -> stiffness=256, damping=19.2)
    CASpringAnimation *scaleAnim = [CASpringAnimation animationWithKeyPath:@"transform.scale"];
    scaleAnim.fromValue = @(0.92);
    scaleAnim.toValue = @(1.0);
    scaleAnim.mass = 1.0;
    scaleAnim.stiffness = 256.0;
    scaleAnim.damping = 19.2;
    scaleAnim.initialVelocity = 0.0;
    scaleAnim.duration = MIN(scaleAnim.settlingDuration, 0.65);

    CABasicAnimation *fadeAnim = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fadeAnim.fromValue = @(0.0);
    fadeAnim.toValue = @(1.0);
    fadeAnim.duration = 0.20;
    fadeAnim.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseOut];

    [containerView.layer addAnimation:scaleAnim forKey:@"la_dialog_spring_in"];
    [containerView.layer addAnimation:fadeAnim forKey:@"la_dialog_fade_in"];
}

static void LAPlayExitAnimation(UIView *containerView, LAConfig cfg) {
    if (!containerView || !cfg.springMotion) return;
    if (UIAccessibilityIsReduceMotionEnabled()) return;

    // 对齐 GlassDialog: scale 1.0 -> 0.97 + fade out (0.15s)
    [UIView animateWithDuration:0.15
                          delay:0.0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        containerView.transform = CGAffineTransformMakeScale(0.97, 0.97);
        containerView.alpha = 0.0;
    } completion:nil];
}

static void LAAlertViewWillAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigAlertViewWillAppear) {
        ((void (*)(id, SEL, BOOL))gOrigAlertViewWillAppear)(self, _cmd, animated);
    }
    UIAlertController *ac = (UIAlertController *)self;
    if (!LAIsTargetAlertController(ac)) return;
    LAConfig cfg = LAGetConfig();
    if (!cfg.enabled) return;

    LAApplyLiquidAlertAppearance(ac, NO);

    if (animated && !objc_getAssociatedObject(ac, kLAAnimatedOnceKey)) {
        objc_setAssociatedObject(ac, kLAAnimatedOnceKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UIView *container = LAFindMainDialogContainer(ac.view);
        LAPlayEntranceSpring(container, cfg);
    }
}

static void LAAlertViewDidAppear(id self, SEL _cmd, BOOL animated) {
    if (gOrigAlertViewDidAppear) {
        ((void (*)(id, SEL, BOOL))gOrigAlertViewDidAppear)(self, _cmd, animated);
    }
    UIAlertController *ac = (UIAlertController *)self;
    if (!LAIsTargetAlertController(ac)) return;
    LAApplyLiquidAlertAppearance(ac, YES);
}

static void LAAlertViewDidLayoutSubviews(id self, SEL _cmd) {
    if (gOrigAlertViewDidLayout) {
        ((void (*)(id, SEL))gOrigAlertViewDidLayout)(self, _cmd);
    }
    UIAlertController *ac = (UIAlertController *)self;
    if (!LAIsTargetAlertController(ac)) return;
    BOOL styled = [objc_getAssociatedObject(ac, kLAStyledKey) boolValue];
    LAApplyLiquidAlertAppearance(ac, !styled);
}

static void LAAlertViewWillDisappear(id self, SEL _cmd, BOOL animated) {
    UIAlertController *ac = (UIAlertController *)self;
    if (animated && LAIsTargetAlertController(ac)) {
        LAConfig cfg = LAGetConfig();
        if (cfg.enabled) {
            UIView *container = LAFindMainDialogContainer(ac.view);
            LAPlayExitAnimation(container, cfg);
        }
    }
    if (gOrigAlertViewWillDisappear) {
        ((void (*)(id, SEL, BOOL))gOrigAlertViewWillDisappear)(self, _cmd, animated);
    }
}

static void LAGroupLayoutSubviews(id self, SEL _cmd) {
    if (gOrigGroupLayoutSubviews) {
        ((void (*)(id, SEL))gOrigGroupLayoutSubviews)(self, _cmd);
    }
    UIView *view = (UIView *)self;
    UIView *parent = view.superview;
    LiquidAlertGlassView *glass = objc_getAssociatedObject(parent ?: view, kLAGlassViewKey);
    if (glass) {
        LAHideNativeBackdropAndSeparators(parent ?: view, glass, 0);
    }
}

static void LAActionSetHighlighted(id self, SEL _cmd, BOOL highlighted) {
    if (gOrigActionSetHighlighted) {
        ((void (*)(id, SEL, BOOL))gOrigActionSetHighlighted)(self, _cmd, highlighted);
    }
    UIView *actionView = (UIView *)self;
    CALayer *pillLayer = objc_getAssociatedObject(actionView, kLAActionPillLayerKey);
    if (!pillLayer) return;

    // 胶囊按压轻缩放反馈（对齐 GlassDialog active:scale-[0.97]）
    [UIView animateWithDuration:0.14
                          delay:0.0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        actionView.transform = highlighted
            ? CGAffineTransformMakeScale(0.97, 0.97)
            : CGAffineTransformIdentity;
        pillLayer.opacity = highlighted ? 0.82f : 1.0f;
    } completion:nil];
}

static void LASwizzleMethod(Class cls, SEL sel, IMP replacement, IMP *origOut) {
    if (!cls || !sel || !replacement || !origOut) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    *origOut = method_getImplementation(m);
    if (*origOut == replacement) return;
    class_replaceMethod(cls, sel, replacement, method_getTypeEncoding(m));
}

static void LAInstallHooksOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // 严格使用纯 C objc_getClass，避免构造期触发 UIKit +initialize 死锁
        Class alertCls = objc_getClass("UIAlertController");
        if (alertCls) {
            LASwizzleMethod(alertCls, @selector(viewWillAppear:), (IMP)LAAlertViewWillAppear, &gOrigAlertViewWillAppear);
            LASwizzleMethod(alertCls, @selector(viewDidAppear:), (IMP)LAAlertViewDidAppear, &gOrigAlertViewDidAppear);
            LASwizzleMethod(alertCls, @selector(viewDidLayoutSubviews), (IMP)LAAlertViewDidLayoutSubviews, &gOrigAlertViewDidLayout);
            LASwizzleMethod(alertCls, @selector(viewWillDisappear:), (IMP)LAAlertViewWillDisappear, &gOrigAlertViewWillDisappear);
        }

        Class groupCls = objc_getClass("_UIAlertControllerInterfaceActionGroupView");
        if (!groupCls) groupCls = objc_getClass("_UIInterfaceActionGroupView");
        if (groupCls) {
            LASwizzleMethod(groupCls, @selector(layoutSubviews), (IMP)LAGroupLayoutSubviews, &gOrigGroupLayoutSubviews);
        }

        Class actionCls = objc_getClass("_UIAlertControllerActionView");
        if (actionCls) {
            LASwizzleMethod(actionCls, @selector(setHighlighted:), (IMP)LAActionSetHighlighted, &gOrigActionSetHighlighted);
        }
    });
}

__attribute__((constructor))
static void LiquidAlertInit(void) {
    @autoreleasepool {
        LAInstallHooksOnce();
    }
}
