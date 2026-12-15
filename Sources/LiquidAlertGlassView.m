/* GlassPlatter rim port; Theseus Copyright 2025 Vadim Drobinin. Apache-2.0.
 * Adapted for LiquidAlert's fixed-radius rounded rectangles; see NOTICE-GlassPlatter.
 */
#import "LiquidAlertGlassView.h"
#import "LAGlassPlatterMath.h"
#import <QuartzCore/QuartzCore.h>
#import <stdlib.h>

UIBlurEffect *LAGlassPlatterMaterial(BOOL dark) {
    return [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight];
}

@interface LAGlassPlatterFill ()
@property(nonatomic,weak) UIVisualEffectView *view;
@property(nonatomic,strong) UIViewPropertyAnimator *animator;
@property(nonatomic) CGFloat transparency;
@property(nonatomic) BOOL dark;
@end

@implementation LAGlassPlatterFill
- (void)applyToView:(UIVisualEffectView *)view dark:(BOOL)dark transparency:(CGFloat)transparency {
    if (self.view==view && self.dark==dark && self.transparency==transparency) return;
    [self.animator stopAnimation:YES];
    self.animator=nil;
    self.view=view;
    self.dark=dark;
    self.transparency=transparency;
    if (transparency<=0) {
        view.effect=LAGlassPlatterMaterial(dark);
        return;
    }
    view.effect=nil;
    if (transparency>=100) return;
    // Interpolate the UIKit effect, not the alpha of a view hierarchy.
    __weak UIVisualEffectView *weakView=view;
    UIViewPropertyAnimator *animator=[[UIViewPropertyAnimator alloc] initWithDuration:1 curve:UIViewAnimationCurveLinear animations:^{
        weakView.effect=LAGlassPlatterMaterial(dark);
    }];
    animator.scrubsLinearly=YES;
    [animator startAnimation];
    [animator pauseAnimation];
    animator.fractionComplete=1-transparency/100.0;
    self.animator=animator;
}
- (void)dealloc {
    [_animator stopAnimation:YES];
}
@end

static CGImageRef __attribute__((cf_returns_retained)) LAGPMakeImage(const uint8_t *pixels, size_t w, size_t h, CGColorSpaceRef space) {
    CFDataRef data=CFDataCreate(kCFAllocatorDefault,pixels,(CFIndex)(w*h*4));
    if (!data) return NULL;
    CGDataProviderRef provider=CGDataProviderCreateWithCFData(data);
    CGImageRef image=provider ? CGImageCreate(w,h,8,32,w*4,space,kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst,
                                               provider,NULL,false,kCGRenderingIntentDefault) : NULL;
    if (provider) CGDataProviderRelease(provider);
    CFRelease(data);
    return image;
}

static NSArray *LAGPRimImages(CGSize size, CGRect body, CGFloat radius, CGFloat scale, BOOL dark, CGFloat shadeGain, CGFloat glowGain, NSString *key) {
    static NSCache<NSString *,NSArray *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once,^{ cache=[NSCache new]; cache.totalCostLimit=12*1024*1024; cache.countLimit=16; });
    NSArray *cached=[cache objectForKey:key];
    if (cached) return cached;
    if (size.width*scale>3072 || size.height*scale>3072) return nil;
    const size_t w=(size_t)llround(size.width*scale), h=(size_t)llround(size.height*scale);
    if (!w || !h || w*h>2000000) return nil;
    uint8_t *shade=calloc(w*h,4), *glow=calloc(w*h,4);
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    if (!shade || !glow || !space) { free(shade); free(glow); if (space) CGColorSpaceRelease(space); return nil; }
    const double cx=CGRectGetMidX(body)*scale, cy=CGRectGetMidY(body)*scale;
    const double hw=body.size.width*scale/2, hh=body.size.height*scale/2, r=radius*scale;
    for (size_t y=0;y<h;y++) {
        const double dy=(double)y+0.5-cy;
        for (size_t x=0;x<w;x++) {
            const double dx=(double)x+0.5-cx;
            if (fabs(dx)<hw-fmax(r,128) && fabs(dy)<hh-fmax(r,128)) continue;
            LAGPRimBytes p=LAGPSampleRim(LAGPRim(dx,dy,hw,hh,r),dark);
            size_t index=(y*w+x)*4;
            shade[index+3]=LAGPBoostByte(p.shade,shadeGain);
            glow[index]=glow[index+1]=glow[index+2]=glow[index+3]=LAGPBoostByte(p.glow,glowGain);
        }
    }
    CGImageRef a=LAGPMakeImage(shade,w,h,space), b=LAGPMakeImage(glow,w,h,space);
    CGColorSpaceRelease(space);
    free(shade); free(glow);
    NSArray *images=(a && b) ? @[(__bridge id)a,(__bridge id)b] : nil;
    if (images) [cache setObject:images forKey:key cost:w*h*8];
    if (a) CGImageRelease(a);
    if (b) CGImageRelease(b);
    return images;
}

@interface LAGlassPlatterChrome ()
@property(nonatomic,strong) CALayer *shade;
@property(nonatomic,strong) CALayer *glow;
@property(nonatomic,strong) CALayer *shadow;
@property(nonatomic,copy) NSString *key;
@end

@implementation LAGlassPlatterChrome
- (instancetype)init {
    if (!(self=[super init])) return nil;
    _shade=[CALayer layer]; _glow=[CALayer layer]; _shadow=[CALayer layer];
    _glow.compositingFilter=@"plusL";
    _shadow.shadowColor=UIColor.blackColor.CGColor;
    _shadow.shadowOffset=CGSizeMake(0,LA_GP_SHADOW_OFFSET);
    _shadow.shadowRadius=LA_GP_SHADOW_SIGMA;
    return self;
}

- (void)detach {
    [self.shade removeFromSuperlayer];
    [self.glow removeFromSuperlayer];
    [self.shadow removeFromSuperlayer];
}

- (void)dealloc {
    // No UIKit calls; owned decorative layers must not survive the styling state.
    [_shade removeFromSuperlayer]; [_glow removeFromSuperlayer]; [_shadow removeFromSuperlayer];
}

- (void)applyToView:(UIView *)view body:(CGRect)body radius:(CGFloat)radius dark:(BOOL)dark config:(LAConfig)config {
    if (CGRectIsEmpty(body) || CGRectIsInfinite(body) || !isfinite(radius)) { [self detach]; return; }
    UIWindow *window=view.window;
    CGFloat scale=MIN(3,MAX(1,view.traitCollection.displayScale ?: (window.screen.scale ?: UIScreen.mainScreen.scale)));
    CGRect frame=CGRectInset(body,-2,-2);
    if (window) {
        CGRect mapped=[view convertRect:frame toView:window];
        if (fabs(mapped.size.width-frame.size.width)<0.01 && fabs(mapped.size.height-frame.size.height)<0.01) {
            CGFloat x=floor(CGRectGetMinX(mapped)*scale)/scale, y=floor(CGRectGetMinY(mapped)*scale)/scale;
            frame=CGRectMake(frame.origin.x+x-mapped.origin.x,frame.origin.y+y-mapped.origin.y,
                             ceil(CGRectGetMaxX(mapped)*scale)/scale-x,ceil(CGRectGetMaxY(mapped)*scale)/scale-y);
        }
    }
    CGRect local=CGRectOffset(body,-frame.origin.x,-frame.origin.y);
    NSString *key=[NSString stringWithFormat:@"%.3f/%.3f/%.3f/%.3f/%.3f/%.3f/%.3f/%.3f/%d/%.3f/%.3f",
                   frame.size.width,frame.size.height,local.origin.x,local.origin.y,local.size.width,local.size.height,radius,scale,dark,config.rimShade,config.rimGlow];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (self.shadow.superlayer!=view.layer) [view.layer insertSublayer:self.shadow atIndex:0];
    if (self.shade.superlayer!=view.layer) [view.layer addSublayer:self.shade];
    if (self.glow.superlayer!=view.layer) [view.layer addSublayer:self.glow];
    self.shade.frame=self.glow.frame=frame;
    self.shadow.shadowOpacity=LA_GP_SHADOW_OPACITY*config.cardShadow;
    if (![self.key isEqualToString:key]) {
        NSArray *images=(config.rimGlow>0 || config.rimShade>0) ?
            LAGPRimImages(frame.size,local,radius,scale,dark,config.rimShade,config.rimGlow,key) : nil;
        self.shade.contents=images.count==2 ? images[0] : nil;
        self.glow.contents=images.count==2 ? images[1] : nil;
        self.shade.contentsScale=self.glow.contentsScale=scale;
        self.key=key;
    }
    if (!CGRectEqualToRect(self.shadow.frame,body) || self.shadow.cornerRadius!=radius) {
        self.shadow.frame=body;
        self.shadow.cornerRadius=radius;
        self.shadow.shadowPath=[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero,body.size} cornerRadius:radius].CGPath;
    }
    [CATransaction commit];
}
@end

@interface LiquidAlertGlassView ()
@property(nonatomic,strong) UIVisualEffectView *platter;
@property(nonatomic,strong) LAGlassPlatterChrome *chrome;
@property(nonatomic) LAConfig appearance;
@property(nonatomic,strong) LAGlassPlatterFill *fill;
@end

@implementation LiquidAlertGlassView
- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config {
    if (!(self=[super initWithFrame:frame])) return nil;
    self.userInteractionEnabled=NO;
    self.opaque=NO;
    _appearance=config;
    _platter=[[UIVisualEffectView alloc] initWithEffect:nil];
    _fill=[LAGlassPlatterFill new];
    _platter.userInteractionEnabled=NO;
    _platter.clipsToBounds=YES;
    [self addSubview:_platter];
    _chrome=[LAGlassPlatterChrome new];
    return self;
}

- (void)updateAppearance:(LAConfig)config {
    LAConfig old=self.appearance;
    if (old.cornerRadius==config.cornerRadius && old.rimGlow==config.rimGlow &&
        old.rimShade==config.rimShade && old.cardShadow==config.cardShadow &&
        old.glassTransparency==config.glassTransparency) return;
    self.appearance=config;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (CGRectIsEmpty(self.bounds)) return;
    CGRect shell=CGRectInset(self.bounds,LA_GP_SIDE_INSET,-LA_GP_OUTSET);
    CGRect body=CGRectInset(shell,LA_GP_BODY_INSET,LA_GP_BODY_INSET);
    if (CGRectIsEmpty(body)) return;
    CGFloat radius=LAGPRadius(body.size.width,body.size.height,self.appearance.cornerRadius);
    BOOL dark=self.traitCollection.userInterfaceStyle==UIUserInterfaceStyleDark;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.fill applyToView:self.platter dark:dark transparency:self.appearance.glassTransparency];
    self.platter.frame=body;
    self.platter.layer.cornerRadius=radius;
    [self.chrome applyToView:self body:body radius:radius dark:dark config:self.appearance];
    [CATransaction commit];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self setNeedsLayout];
}
@end
