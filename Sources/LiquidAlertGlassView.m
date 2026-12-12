#import "LiquidAlertGlassView.h"
#import "LiquidAlertRuntime.h"
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <simd/simd.h>

typedef struct {
    simd_float2 viewSize;
    simd_float2 screenSize;
    simd_float2 originInScreen;
    float scale;
    float cornerRadius;
    float blurRadius;
    float tintStrength;
    float frostMix;
    float frostEdge;
    float saturation;
    float bendDepth;
    float bendCurve;
    float isDark;
} LAMetalUniforms;

// C99 前置声明
static id<MTLDevice> LASharedMetalDevice(void);
static id<MTLCommandQueue> LASharedCommandQueue(void);
static id<MTLRenderPipelineState> LASharedPipelineState(void);
static id<MTLTexture> LATextureFromUIImage(UIImage *image, id<MTLDevice> device);
static UIImage *LACaptureBackdropImageExcludingView(UIView *excludedView, CGSize *outScreenSize);

static id<MTLDevice> LASharedMetalDevice(void) {
    static id<MTLDevice> device = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        device = MTLCreateSystemDefaultDevice();
    });
    return device;
}

static id<MTLCommandQueue> LASharedCommandQueue(void) {
    static id<MTLCommandQueue> queue = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        id<MTLDevice> dev = LASharedMetalDevice();
        if (dev) {
            queue = [dev newCommandQueue];
        }
    });
    return queue;
}

static id<MTLRenderPipelineState> LASharedPipelineState(void) {
    static id<MTLRenderPipelineState> pipeline = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        id<MTLDevice> dev = LASharedMetalDevice();
        if (!dev) return;

        id<MTLLibrary> lib = nil;
        NSString *bundlePath = LAResolveResourcesBundlePath();
        if (bundlePath.length > 0) {
            NSString *metallibPath = [bundlePath stringByAppendingPathComponent:@"LiquidAlert.metallib"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:metallibPath]) {
                NSURL *url = [NSURL fileURLWithPath:metallibPath];
                NSError *err = nil;
                lib = [dev newLibraryWithURL:url error:&err];
            }
        }
        if (!lib) return;

        id<MTLFunction> vertFn = [lib newFunctionWithName:@"la_glass_vertex"];
        id<MTLFunction> fragFn = [lib newFunctionWithName:@"la_glass_fragment"];
        if (!vertFn || !fragFn) return;

        MTLRenderPipelineDescriptor *desc = [[MTLRenderPipelineDescriptor alloc] init];
        desc.vertexFunction = vertFn;
        desc.fragmentFunction = fragFn;
        desc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        desc.colorAttachments[0].blendingEnabled = YES;
        desc.colorAttachments[0].rgbBlendOperation = MTLBlendOperationAdd;
        desc.colorAttachments[0].alphaBlendOperation = MTLBlendOperationAdd;
        desc.colorAttachments[0].sourceRGBBlendFactor = MTLBlendFactorSourceAlpha;
        desc.colorAttachments[0].destinationRGBBlendFactor = MTLBlendFactorOneMinusSourceAlpha;
        desc.colorAttachments[0].sourceAlphaBlendFactor = MTLBlendFactorOne;
        desc.colorAttachments[0].destinationAlphaBlendFactor = MTLBlendFactorOneMinusSourceAlpha;

        NSError *pipeErr = nil;
        pipeline = [dev newRenderPipelineStateWithDescriptor:desc error:&pipeErr];
    });
    return pipeline;
}

static id<MTLTexture> LATextureFromUIImage(UIImage *image, id<MTLDevice> device) {
    if (!image || !device) return nil;
    CGImageRef cgImg = image.CGImage;
    if (!cgImg) return nil;

    size_t width = CGImageGetWidth(cgImg);
    size_t height = CGImageGetHeight(cgImg);
    if (width == 0 || height == 0) return nil;

    // 限制抓屏纹理最大边长 1024px，兼顾清晰度与瞬时上传速度
    size_t maxDim = 1024;
    if (width > maxDim || height > maxDim) {
        double ratio = (double)maxDim / (double)(width > height ? width : height);
        width = (size_t)MAX(1.0, floor((double)width * ratio));
        height = (size_t)MAX(1.0, floor((double)height * ratio));
    }

    size_t bytesPerRow = width * 4;
    void *rawData = calloc(height, bytesPerRow);
    if (!rawData) return nil;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGBitmapInfo bitmapInfo = kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst;
    CGContextRef ctx = CGBitmapContextCreate(rawData, width, height, 8, bytesPerRow, cs, bitmapInfo);
    CGColorSpaceRelease(cs);
    if (!ctx) {
        free(rawData);
        return nil;
    }

    CGContextSetInterpolationQuality(ctx, kCGInterpolationMedium);
    CGContextDrawImage(ctx, CGRectMake(0, 0, width, height), cgImg);
    CGContextRelease(ctx);

    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                  width:width
                                                                                 height:height
                                                                              mipmapped:NO];
    td.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> tex = [device newTextureWithDescriptor:td];
    if (tex) {
        MTLRegion region = MTLRegionMake2D(0, 0, width, height);
        [tex replaceRegion:region mipmapLevel:0 withBytes:rawData bytesPerRow:bytesPerRow];
    }
    free(rawData);
    return tex;
}

static UIImage *LACaptureBackdropImageExcludingView(UIView *excludedView, CGSize *outScreenSize) {
    UIWindow *alertWindow = excludedView.window;
    UIScreen *screen = alertWindow.screen ?: [UIScreen mainScreen];
    CGRect bounds = screen.bounds;
    if (outScreenSize) {
        *outScreenSize = bounds.size;
    }
    if (bounds.size.width < 1.0 || bounds.size.height < 1.0) return nil;

    // 收集同一屏幕中位于弹窗窗口下方（或弹窗窗口本身但临时隐藏弹窗）的可见窗口
    NSMutableArray<UIWindow *> *windows = [NSMutableArray array];
    if (@available(iOS 13.0, *)) {
        UIWindowScene *scene = alertWindow.windowScene;
        if (scene) {
            for (UIWindow *w in scene.windows) {
                if (!w.hidden && w.alpha > 0.01) {
                    [windows addObject:w];
                }
            }
        }
    }
    if (windows.count == 0) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (!w.hidden && w.alpha > 0.01) {
                [windows addObject:w];
            }
        }
#pragma clang diagnostic pop
    }
    if (windows.count == 0 && alertWindow) {
        [windows addObject:alertWindow];
    }

    [windows sortUsingComparator:^NSComparisonResult(UIWindow *a, UIWindow *b) {
        if (a.windowLevel < b.windowLevel) return NSOrderedAscending;
        if (a.windowLevel > b.windowLevel) return NSOrderedDescending;
        return NSOrderedSame;
    }];

    // 临时隐藏弹窗自身及其压暗遮罩（只为采到纯净的背景画面）
    BOOL prevHidden = excludedView.hidden;
    UIView *dimSibling = nil;
    BOOL prevDimHidden = NO;
    if (excludedView.superview) {
        for (UIView *sub in excludedView.superview.subviews) {
            if (sub != excludedView && !sub.hidden && sub.alpha > 0.01 &&
                CGRectGetWidth(sub.bounds) >= bounds.size.width * 0.9 &&
                CGRectGetHeight(sub.bounds) >= bounds.size.height * 0.9) {
                dimSibling = sub;
                prevDimHidden = sub.hidden;
                sub.hidden = YES;
                break;
            }
        }
    }
    excludedView.hidden = YES;

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0; // 1x 抓屏 + 32-tap 高斯磨砂，兼顾性能与平滑度
    fmt.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bounds.size format:fmt];
    UIImage *img = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [[UIColor systemBackgroundColor] setFill];
        [ctx fillRect:bounds];
        for (UIWindow *w in windows) {
            if (alertWindow && w.windowLevel > alertWindow.windowLevel) continue;
            [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:NO];
        }
    }];

    excludedView.hidden = prevHidden;
    if (dimSibling) {
        dimSibling.hidden = prevDimHidden;
    }
    return img;
}

@interface LiquidAlertGlassView ()
@property (nonatomic, assign) LAConfig config;
@property (nonatomic, strong) CAMetalLayer *metalLayer;
@property (nonatomic, strong) UIVisualEffectView *fallbackBlurView;
@property (nonatomic, strong) UIView *fallbackTintView;
@property (nonatomic, strong) id<MTLTexture> backdropTexture;
@property (nonatomic, assign) CGSize capturedScreenSize;
@property (nonatomic, assign) CGSize lastRenderedSize;
@property (nonatomic, assign) BOOL lastRenderedDark;
@property (nonatomic, weak) UIView *hostAlertView;
@end

@implementation LiquidAlertGlassView

- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config {
    self = [super initWithFrame:frame];
    if (self) {
        _config = config;
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];
        self.clipsToBounds = NO;

        // 兜底系统磨砂层（在 Metal 纹理尚未就绪或无 Metal 时提供平滑视觉）
        UIBlurEffect *blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
        _fallbackBlurView = [[UIVisualEffectView alloc] initWithEffect:blur];
        _fallbackBlurView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _fallbackBlurView.frame = self.bounds;
        _fallbackBlurView.layer.cornerRadius = config.cornerRadius;
        _fallbackBlurView.layer.cornerCurve = kCACornerCurveContinuous;
        _fallbackBlurView.layer.masksToBounds = YES;
        [self addSubview:_fallbackBlurView];

        _fallbackTintView = [[UIView alloc] initWithFrame:self.bounds];
        _fallbackTintView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_fallbackBlurView.contentView addSubview:_fallbackTintView];

        // Metal 液态折射层
        id<MTLDevice> dev = LASharedMetalDevice();
        id<MTLRenderPipelineState> pipe = LASharedPipelineState();
        if (dev && pipe) {
            _metalLayer = [CAMetalLayer layer];
            _metalLayer.device = dev;
            _metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
            _metalLayer.framebufferOnly = YES;
            _metalLayer.opaque = NO;
            _metalLayer.contentsScale = [UIScreen mainScreen].scale;
            _metalLayer.frame = self.bounds;
            [self.layer addSublayer:_metalLayer];
        }

        [self updateShadowAndFallbackAppearance];
    }
    return self;
}

- (BOOL)isDarkMode {
    if (@available(iOS 13.0, *)) {
        return self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
    }
    return NO;
}

- (void)updateShadowAndFallbackAppearance {
    BOOL dark = [self isDarkMode];
    CGFloat radius = self.config.cornerRadius;

    self.fallbackBlurView.layer.cornerRadius = radius;
    self.fallbackTintView.backgroundColor = dark
        ? [UIColor colorWithWhite:0.04 alpha:self.config.tintStrength * 0.55]
        : [UIColor colorWithWhite:1.0 alpha:self.config.tintStrength * 0.65];

    self.fallbackBlurView.layer.borderWidth = 0.5;
    self.fallbackBlurView.layer.borderColor = dark
        ? [UIColor colorWithWhite:1.0 alpha:0.32].CGColor
        : [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;

    // 柔和深投影（对齐 GlassDialog: 0 28px 70px rgba(0,0,0,0.16)）
    self.layer.shadowColor = [UIColor blackColor].CGColor;
    self.layer.shadowOpacity = dark ? 0.42f : 0.18f;
    self.layer.shadowRadius = 26.0;
    self.layer.shadowOffset = CGSizeMake(0.0, 12.0);
    if (CGRectGetWidth(self.bounds) > 1.0 && CGRectGetHeight(self.bounds) > 1.0) {
        self.layer.shadowPath = [UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:radius].CGPath;
    }
}

- (void)applyConfig:(LAConfig)config {
    self.config = config;
    [self updateShadowAndFallbackAppearance];
    [self renderMetalFrameIfPossible];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.fallbackBlurView.frame = self.bounds;
    if (self.metalLayer) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        self.metalLayer.frame = self.bounds;
        CGFloat scale = self.window.screen.scale ?: [UIScreen mainScreen].scale;
        self.metalLayer.contentsScale = scale;
        self.metalLayer.drawableSize = CGSizeMake(
            MAX(1.0, round(CGRectGetWidth(self.bounds) * scale)),
            MAX(1.0, round(CGRectGetHeight(self.bounds) * scale))
        );
        [CATransaction commit];
    }
    [self updateShadowAndFallbackAppearance];

    BOOL dark = [self isDarkMode];
    if (!CGSizeEqualToSize(self.lastRenderedSize, self.bounds.size) || self.lastRenderedDark != dark) {
        [self renderMetalFrameIfPossible];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (@available(iOS 13.0, *)) {
        if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
            [self updateShadowAndFallbackAppearance];
            [self renderMetalFrameIfPossible];
        }
    }
}

- (void)refreshBackdropFromHostView:(UIView *)alertRootView {
    self.hostAlertView = alertRootView;
    if (!self.metalLayer) return;

    id<MTLDevice> dev = LASharedMetalDevice();
    if (!dev) return;

    CGSize screenSize = CGSizeZero;
    UIImage *bg = LACaptureBackdropImageExcludingView(alertRootView ?: self, &screenSize);
    if (!bg) return;

    id<MTLTexture> tex = LATextureFromUIImage(bg, dev);
    if (tex) {
        self.backdropTexture = tex;
        self.capturedScreenSize = screenSize;
        [self renderMetalFrameIfPossible];
    }
}

- (void)renderMetalFrameIfPossible {
    if (!self.metalLayer || !self.backdropTexture) {
        self.fallbackBlurView.hidden = NO;
        return;
    }
    if (CGRectGetWidth(self.bounds) < 2.0 || CGRectGetHeight(self.bounds) < 2.0) return;

    id<MTLRenderPipelineState> pipe = LASharedPipelineState();
    id<MTLCommandQueue> queue = LASharedCommandQueue();
    if (!pipe || !queue) {
        self.fallbackBlurView.hidden = NO;
        return;
    }

    id<CAMetalDrawable> drawable = [self.metalLayer nextDrawable];
    if (!drawable) return;

    UIWindow *win = self.window;
    CGRect frameInWin = win ? [self convertRect:self.bounds toView:win] : self.frame;
    CGSize screenSize = self.capturedScreenSize;
    if (screenSize.width < 1.0 || screenSize.height < 1.0) {
        screenSize = (win.screen ?: [UIScreen mainScreen]).bounds.size;
    }

    CGFloat scale = (win.screen ?: [UIScreen mainScreen]).scale;
    BOOL dark = [self isDarkMode];

    LAMetalUniforms u;
    u.viewSize = (simd_float2){ (float)CGRectGetWidth(self.bounds), (float)CGRectGetHeight(self.bounds) };
    u.screenSize = (simd_float2){ (float)screenSize.width, (float)screenSize.height };
    u.originInScreen = (simd_float2){ (float)CGRectGetMinX(frameInWin), (float)CGRectGetMinY(frameInWin) };
    u.scale = (float)scale;
    u.cornerRadius = self.config.cornerRadius;
    u.blurRadius = self.config.blurRadius;
    u.tintStrength = self.config.tintStrength;
    u.frostMix = LA_DEFAULT_FROST_MIX;
    u.frostEdge = LA_DEFAULT_FROST_EDGE;
    u.saturation = LA_DEFAULT_SATURATION;
    u.bendDepth = self.config.bendDepth;
    u.bendCurve = LA_DEFAULT_BEND_CURVE;
    u.isDark = dark ? 1.0f : 0.0f;

    MTLRenderPassDescriptor *rpd = [MTLRenderPassDescriptor renderPassDescriptor];
    rpd.colorAttachments[0].texture = drawable.texture;
    rpd.colorAttachments[0].loadAction = MTLLoadActionClear;
    rpd.colorAttachments[0].storeAction = MTLStoreActionStore;
    rpd.colorAttachments[0].clearColor = MTLClearColorMake(0.0, 0.0, 0.0, 0.0);

    id<MTLCommandBuffer> cmd = [queue commandBuffer];
    id<MTLRenderCommandEncoder> enc = [cmd renderCommandEncoderWithDescriptor:rpd];
    [enc setRenderPipelineState:pipe];
    [enc setFragmentTexture:self.backdropTexture atIndex:0];
    [enc setFragmentBytes:&u length:sizeof(u) atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [enc endEncoding];

    [cmd presentDrawable:drawable];
    [cmd commit];

    self.lastRenderedSize = self.bounds.size;
    self.lastRenderedDark = dark;
    // Metal 帧渲染成功后隐藏兜底毛玻璃，露出纯净液态玻璃折射
    self.fallbackBlurView.hidden = YES;
}

@end
