#import "LiquidAlertGlassView.h"
#import "LiquidAlertRuntime.h"
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <simd/simd.h>

// Keep layout in sync with LAGlassUniforms in LiquidAlertShaders.metal.
typedef struct {
    simd_float2 halfSize;
    simd_float2 pointPerPixel;
    simd_float2 centerPixel;
    simd_float2 backdropOriginUV;
    simd_float2 backdropXUV;
    simd_float2 backdropYUV;
    simd_float2 radial;
    float backdropScale;
    float renderScale;
    float cornerRadius;
    float blurRadius;
    float tintStrength;
    float frostMix;
    float frostEdge;
    float saturation;
    float bendDepth;
    float bendCurve;
    float isDark;
    float frostTexel;
} LAMetalUniforms;
_Static_assert(sizeof(LAMetalUniforms) == 104, "glass uniforms ABI");

static id<MTLDevice> LASharedMetalDevice(void) {
    static id<MTLDevice> device;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ device = MTLCreateSystemDefaultDevice(); });
    return device;
}

static id<MTLCommandQueue> LASharedCommandQueue(void) {
    static id<MTLCommandQueue> queue;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ queue = [LASharedMetalDevice() newCommandQueue]; });
    return queue;
}

static id<MTLLibrary> LASharedLibrary(void) {
    static id<MTLLibrary> library;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *bundle = LAResolveResourcesBundlePath();
        if (bundle.length == 0) return;
        NSURL *url = [NSURL fileURLWithPath:[bundle stringByAppendingPathComponent:@"LiquidAlert.metallib"]];
        library = [LASharedMetalDevice() newLibraryWithURL:url error:NULL];
    });
    return library;
}

static id<MTLRenderPipelineState> LAMakePipeline(NSString *fragment) {
    id<MTLLibrary> library = LASharedLibrary();
    id<MTLFunction> vertex = [library newFunctionWithName:@"la_glass_vertex"];
    id<MTLFunction> frag = [library newFunctionWithName:fragment];
    if (!vertex || !frag) return nil;
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    desc.vertexFunction = vertex;
    desc.fragmentFunction = frag;
    desc.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
    // Neither pass blends: the final fragment already writes premultiplied RGBA.
    return [LASharedMetalDevice() newRenderPipelineStateWithDescriptor:desc error:NULL];
}

static id<MTLRenderPipelineState> LAMaterialPipeline(void) {
    static id<MTLRenderPipelineState> pipeline;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ pipeline = LAMakePipeline(@"la_glass_fragment"); });
    return pipeline;
}

static id<MTLRenderPipelineState> LAFrostPipeline(void) {
    static id<MTLRenderPipelineState> pipeline;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ pipeline = LAMakePipeline(@"la_glass_frost"); });
    return pipeline;
}

static CGFloat LARenderScale(UIWindow *window) {
    // engine.ts caps devicePixelRatio at 2.
    return MIN(2.0, (window.screen ?: UIScreen.mainScreen).scale);
}

static id<MTLTexture> LATextureFromImage(UIImage *image) {
    CGImageRef cgImage = image.CGImage;
    if (!cgImage) return nil;
    size_t w = CGImageGetWidth(cgImage), h = CGImageGetHeight(cgImage);
    if (!w || !h) return nil;
    size_t stride = w * 4;
    CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, stride, cs,
                                            kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGColorSpaceRelease(cs);
    if (!ctx) return nil;
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cgImage);

    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                   width:w height:h mipmapped:YES];
    desc.usage = MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModeShared;
    id<MTLTexture> texture = [LASharedMetalDevice() newTextureWithDescriptor:desc];
    if (texture) {
        [texture replaceRegion:MTLRegionMake2D(0, 0, w, h) mipmapLevel:0
                     withBytes:CGBitmapContextGetData(ctx) bytesPerRow:stride];
    }
    CGContextRelease(ctx);
    if (!texture) return nil;

    id<MTLCommandBuffer> command = [LASharedCommandQueue() commandBuffer];
    id<MTLBlitCommandEncoder> blit = [command blitCommandEncoder];
    if (!blit) return nil;
    [blit generateMipmapsForTexture:texture];
    [blit endEncoding];
    [command commit]; // Same serial queue as both render passes.
    return texture;
}

static MTLRenderPassDescriptor *LARenderPass(id<MTLTexture> texture) {
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionClear;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 0);
    return pass;
}

@interface LiquidAlertGlassView ()
@property (nonatomic, assign) LAConfig config;
@property (nonatomic, strong) CAMetalLayer *metalLayer;
@property (nonatomic, strong) UIVisualEffectView *fallbackBlurView;
@property (nonatomic, strong) UIView *fallbackTintView;
@property (nonatomic, strong) CALayer *outerShadows;
@property (nonatomic, strong) id<MTLTexture> backdropTexture;
@property (nonatomic, strong) id<MTLTexture> frostTexture;
@property (nonatomic, strong, readwrite) UIImage *capturedBackdrop;
@property (nonatomic, weak) UIWindow *captureWindow;
@property (nonatomic, assign) CGRect captureBounds;
@end

@implementation LiquidAlertGlassView {
    LAMetalUniforms _lastUniforms;
    BOOL _hasFrame;
    NSUInteger _renderGeneration;
}

- (instancetype)initWithFrame:(CGRect)frame config:(LAConfig)config {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    _config = config;
    self.userInteractionEnabled = NO;
    self.opaque = NO;
    self.backgroundColor = UIColor.clearColor;
    self.clipsToBounds = NO;

    _outerShadows = [CALayer layer];
    _outerShadows.mask = [CAShapeLayer layer];
    [self.layer addSublayer:_outerShadows];
    // GlassCard's two box shadows plus GlassDialog's deeper one, outside the pane only.
    const CGFloat offset[] = {16.5, 26.4, 28.0};
    const CGFloat blur[] = {36.0, 55.9, 70.0};
    const float opacity[] = {0.08f, 0.08f, 0.16f};
    for (NSUInteger i = 0; i < 3; ++i) {
        CALayer *shadow = [CALayer layer];
        shadow.shadowColor = UIColor.blackColor.CGColor;
        shadow.shadowOpacity = opacity[i];
        shadow.shadowOffset = CGSizeMake(0, offset[i]);
        shadow.shadowRadius = blur[i] * 0.5; // CSS box-shadow blur to CA radius.
        [_outerShadows addSublayer:shadow];
    }

    _fallbackBlurView = [[UIVisualEffectView alloc] initWithEffect:
                         [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
    _fallbackBlurView.userInteractionEnabled = NO;
    _fallbackBlurView.layer.masksToBounds = YES;
    [self addSubview:_fallbackBlurView];
    _fallbackTintView = [UIView new];
    [_fallbackBlurView.contentView addSubview:_fallbackTintView];

    if (LASharedMetalDevice() && LAMaterialPipeline()) {
        _metalLayer = [CAMetalLayer layer];
        _metalLayer.device = LASharedMetalDevice();
        _metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
        CGColorSpaceRef cs = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        _metalLayer.colorspace = cs;
        CGColorSpaceRelease(cs);
        _metalLayer.framebufferOnly = YES;
        _metalLayer.opaque = NO;
        _metalLayer.hidden = YES;
        [self.layer addSublayer:_metalLayer];
    }
    return self;
}

- (BOOL)isDarkMode {
    return self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

- (CGFloat)paneRadius {
    return MAX(0, MIN(self.config.cornerRadius, MIN(self.bounds.size.width, self.bounds.size.height) / 2.0));
}

- (void)updateAppearance {
    const BOOL dark = [self isDarkMode];
    const CGFloat radius = [self paneRadius];
    self.fallbackBlurView.frame = self.bounds;
    self.fallbackTintView.frame = (CGRect){CGPointZero, self.bounds.size};
    self.fallbackBlurView.layer.cornerRadius = radius;
    self.fallbackBlurView.layer.borderWidth = 0.80;
    self.fallbackBlurView.layer.borderColor = [UIColor colorWithWhite:dark ? 1 : 0 alpha:dark ? 0.79 : 0.08].CGColor;
    self.fallbackTintView.backgroundColor = [UIColor colorWithWhite:dark ? 0 : 1 alpha:self.config.tintStrength];

    CGRect pane = (CGRect){CGPointZero, self.bounds.size};
    self.outerShadows.frame = self.bounds;
    UIBezierPath *shape = [UIBezierPath bezierPathWithRoundedRect:pane cornerRadius:radius];
    for (CALayer *shadow in self.outerShadows.sublayers) {
        shadow.frame = pane;
        shadow.shadowPath = shape.CGPath;
    }
    CAShapeLayer *outerMask = (CAShapeLayer *)self.outerShadows.mask;
    UIBezierPath *ring = [UIBezierPath bezierPathWithRect:CGRectInset(pane, -160, -160)];
    [ring appendPath:shape];
    outerMask.frame = pane;
    outerMask.fillRule = kCAFillRuleEvenOdd;
    outerMask.path = ring.CGPath;
}

- (void)applyConfig:(LAConfig)config {
    self.config = config;
    [self setNeedsLayout];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self updateAppearance];
    [CATransaction commit];
    [self renderMetalFrameIfPossible];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    [self setNeedsLayout];
}

- (BOOL)captureBackdropFromWindow:(UIWindow *)window {
    if (!NSThread.isMainThread || !window || !self.metalLayer || window.hidden ||
        [self isDescendantOfView:window] || CGRectIsEmpty(window.bounds)) return NO;

    CGRect bounds = window.bounds;
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.scale = LARenderScale(window);
    format.opaque = YES;
    format.preferredRange = UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:bounds.size format:format];
    __block BOOL drawn = NO;
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGRect rect = (CGRect){CGPointZero, bounds.size};
        [[UIColor.systemBackgroundColor resolvedColorWithTraitCollection:window.traitCollection] setFill];
        [ctx fillRect:rect];
        drawn = [window drawViewHierarchyInRect:rect afterScreenUpdates:NO];
    }];
    id<MTLTexture> texture = drawn ? LATextureFromImage(image) : nil;
    if (!texture) return NO;
    self.capturedBackdrop = image;
    self.captureWindow = window;
    self.captureBounds = bounds;
    self.backdropTexture = texture;
    _hasFrame = NO;
    [self setNeedsLayout];
    return YES;
}

- (BOOL)hasCaptureForWindow:(UIWindow *)window {
    return window && self.captureWindow == window && self.capturedBackdrop && CGRectEqualToRect(window.bounds, self.captureBounds);
}

- (void)refreshBackdropFromHostView:(UIView *)alertRootView {
    (void)alertRootView;
    [self setNeedsLayout];
    [self layoutIfNeeded];
}

- (CGPoint)capturePointForLocalPoint:(CGPoint)local {
    UIWindow *window = self.window;
    CGPoint point = [self convertPoint:local toView:window];
    if (window != self.captureWindow) point = [window convertPoint:point toWindow:self.captureWindow];
    return point;
}

- (void)renderMetalFrameIfPossible {
    UIWindow *window = self.window;
    UIWindow *source = self.captureWindow;
    CGSize size = self.bounds.size;
    if (!window || !source || !self.metalLayer || !self.backdropTexture ||
        !CGRectEqualToRect(source.bounds, self.captureBounds) || size.width < 2 || size.height < 2) {
        ++_renderGeneration;
        _hasFrame = NO;
        self.metalLayer.hidden = YES;
        self.fallbackBlurView.hidden = NO;
        return;
    }

    CGFloat scale = LARenderScale(window);
    // Leave room around the SDF silhouette so its antialiasing isn't clipped.
    CGRect frame = CGRectInset(self.bounds, -2, -2);
    NSUInteger width = (NSUInteger)ceil(frame.size.width * scale);
    NSUInteger height = (NSUInteger)ceil(frame.size.height * scale);
    CGFloat cx = CGRectGetMidX(self.bounds), cy = CGRectGetMidY(self.bounds);
    CGPoint c = [self capturePointForLocalPoint:CGPointMake(cx, cy)];
    CGPoint x = [self capturePointForLocalPoint:CGPointMake(cx + 1, cy)];
    CGPoint y = [self capturePointForLocalPoint:CGPointMake(cx, cy + 1)];
    CGRect captured = self.captureBounds;
    CGSize viewport = window.bounds.size;
    LAMetalUniforms u = {
        .halfSize = {size.width * 0.5, size.height * 0.5},
        .pointPerPixel = {frame.size.width / width, frame.size.height / height},
        .centerPixel = {width * 0.5, height * 0.5},
        .backdropOriginUV = {(c.x - captured.origin.x) / captured.size.width, (c.y - captured.origin.y) / captured.size.height},
        .backdropXUV = {(x.x - c.x) / captured.size.width, (x.y - c.y) / captured.size.height},
        .backdropYUV = {(y.x - c.x) / captured.size.width, (y.y - c.y) / captured.size.height},
        .radial = {0.065 * viewport.width, 0.065 * viewport.height},
        .backdropScale = (float)(self.backdropTexture.width / captured.size.width),
        .renderScale = (float)scale,
        .cornerRadius = (float)[self paneRadius],
        .blurRadius = MAX(0.0f, self.config.blurRadius),
        .tintStrength = MIN(1.0f, MAX(0.0f, self.config.tintStrength)),
        .frostMix = LA_DEFAULT_FROST_MIX,
        .frostEdge = LA_DEFAULT_FROST_EDGE,
        .saturation = LA_DEFAULT_SATURATION,
        .bendDepth = self.config.bendDepth,
        .bendCurve = LA_DEFAULT_BEND_CURVE,
        .isDark = [self isDarkMode] ? 1.0f : 0.0f,
    };
    // FROST_PASS in engine.ts: only precompute frost when a large, soft pane benefits.
    id<MTLRenderPipelineState> frostPipe = nil;
    float sigma = u.blurRadius * MIN(1.0f, u.frostEdge) * u.renderScale;
    if (sigma >= 5.0f && size.width * size.height * scale * scale >= 150000) {
        NSUInteger texel = MIN(3, (NSUInteger)floorf(sigma / 2.5f));
        frostPipe = LAFrostPipeline();
        if (texel >= 2 && frostPipe) {
            NSUInteger fw = (width + texel - 1) / texel + 1, fh = (height + texel - 1) / texel + 1;
            if (self.frostTexture.width != fw || self.frostTexture.height != fh) {
                MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                                width:fw height:fh mipmapped:NO];
                desc.storageMode = MTLStorageModePrivate;
                desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
                self.frostTexture = [LASharedMetalDevice() newTextureWithDescriptor:desc];
            }
            if (self.frostTexture) u.frostTexel = (float)texel;
        }
    } else {
        self.frostTexture = nil;
    }
    if (_hasFrame && memcmp(&_lastUniforms, &u, sizeof(u)) == 0 && CGRectEqualToRect(frame, self.metalLayer.frame)) return;

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.metalLayer.frame = frame;
    self.metalLayer.contentsScale = scale;
    self.metalLayer.drawableSize = CGSizeMake(width, height);
    self.metalLayer.hidden = NO;
    [CATransaction commit];

    id<MTLCommandBuffer> command = [LASharedCommandQueue() commandBuffer];
    if (!command) return;
    if (u.frostTexel >= 2.0f) {
        id<MTLRenderCommandEncoder> pre = [command renderCommandEncoderWithDescriptor:LARenderPass(self.frostTexture)];
        if (pre) {
            [pre setRenderPipelineState:frostPipe];
            [pre setFragmentTexture:self.backdropTexture atIndex:0];
            [pre setFragmentBytes:&u length:sizeof(u) atIndex:0];
            [pre drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
            [pre endEncoding];
        } else {
            u.frostTexel = 0;
        }
    }

    id<CAMetalDrawable> drawable = [self.metalLayer nextDrawable];
    if (!drawable) return;
    id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor:LARenderPass(drawable.texture)];
    if (!encoder) return;
    [encoder setRenderPipelineState:LAMaterialPipeline()];
    [encoder setFragmentTexture:self.backdropTexture atIndex:0];
    [encoder setFragmentTexture:(u.frostTexel >= 2.0f ? self.frostTexture : self.backdropTexture) atIndex:1];
    [encoder setFragmentBytes:&u length:sizeof(u) atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];

    _lastUniforms = u;
    _hasFrame = YES;
    NSUInteger generation = ++_renderGeneration;
    __weak LiquidAlertGlassView *weakSelf = self;
    [command addCompletedHandler:^(id<MTLCommandBuffer> completed) {
        BOOL success = completed.status == MTLCommandBufferStatusCompleted;
        dispatch_async(dispatch_get_main_queue(), ^{
            LiquidAlertGlassView *view = weakSelf;
            if (!view || view->_renderGeneration != generation) return;
            view->_hasFrame = success;
            view.fallbackBlurView.hidden = success;
            if (!success) view.metalLayer.hidden = YES;
        });
    }];
    [command presentDrawable:drawable];
    [command commit];
}

@end
