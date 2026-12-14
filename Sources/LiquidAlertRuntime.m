#import "LiquidAlertRuntime.h"
#import <dlfcn.h>
#import <notify.h>
#import <os/lock.h>

static os_unfair_lock gConfigLock = OS_UNFAIR_LOCK_INIT;
static BOOL gConfigLoaded = NO;
static LAConfig gCachedConfig;

// C99 前置声明
static LAConfig LADefaultConfig(void);
static float LAClampFloat(float v, float lo, float hi);
static void LAApplyDictToConfig(NSDictionary *dict, LAConfig *cfg);
static NSDictionary *LAReadPrefsDictionary(void);
static void LAApplyLibSandyOnce(void);

static LAConfig LADefaultConfig(void) {
    LAConfig cfg;
    cfg.enabled = LA_DEFAULT_ENABLED;
    cfg.desktopAppearance = LA_DEFAULT_DESKTOP_APPEARANCE;
    cfg.springMotion = LA_DEFAULT_SPRING_MOTION;
    cfg.capsuleButtons = LA_DEFAULT_CAPSULE_BUTTONS;
    cfg.destructiveFill = LA_DEFAULT_DESTRUCTIVE_FILL;
    cfg.blurRadius = LA_DEFAULT_BLUR_RADIUS;
    cfg.tintStrength = LA_DEFAULT_TINT_STRENGTH;
    cfg.bendDepth = LA_DEFAULT_BEND_DEPTH;
    cfg.cornerRadius = LA_DEFAULT_CORNER_RADIUS;
    return cfg;
}

static float LAClampFloat(float v, float lo, float hi) {
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static void LAApplyDictToConfig(NSDictionary *dict, LAConfig *cfg) {
    if (![dict isKindOfClass:[NSDictionary class]] || !cfg) return;
    id v = nil;
    if ((v = dict[LA_KEY_ENABLED]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->enabled = [v boolValue];
    }
    if ((v = dict[LA_KEY_DESKTOP_APPEARANCE]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->desktopAppearance = [v boolValue];
    }
    if ((v = dict[LA_KEY_SPRING_MOTION]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->springMotion = [v boolValue];
    }
    if ((v = dict[LA_KEY_CAPSULE_BUTTONS]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->capsuleButtons = [v boolValue];
    }
    if ((v = dict[LA_KEY_DESTRUCTIVE_FILL]) != nil && [v respondsToSelector:@selector(boolValue)]) {
        cfg->destructiveFill = [v boolValue];
    }
    if ((v = dict[LA_KEY_BLUR_RADIUS]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->blurRadius = LAClampFloat([v floatValue], 0.0f, 24.0f);
    }
    if ((v = dict[LA_KEY_TINT_STRENGTH]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->tintStrength = LAClampFloat([v floatValue], 0.0f, 1.0f);
    }
    if ((v = dict[LA_KEY_BEND_DEPTH]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->bendDepth = LAClampFloat([v floatValue], 0.0f, 1.5f);
    }
    if ((v = dict[LA_KEY_CORNER_RADIUS]) != nil && [v respondsToSelector:@selector(floatValue)]) {
        cfg->cornerRadius = LAClampFloat([v floatValue], 18.0f, 44.0f);
    }
}

static void LAApplyLibSandyOnce(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        typedef int (*libSandyApplyProfileFn)(const char *);
        void *handle = dlopen("@rpath/libsandy.dylib", RTLD_LAZY);
        if (!handle) handle = dlopen("/var/jb/usr/lib/libsandy.dylib", RTLD_LAZY);
        if (!handle) handle = dlopen("/usr/lib/libsandy.dylib", RTLD_LAZY);
        if (handle) {
            libSandyApplyProfileFn fn = (libSandyApplyProfileFn)dlsym(handle, "libSandy_applyProfile");
            if (fn) {
                fn("LiquidAlert_ReadConfig");
            }
        }
    });
}

static NSDictionary *LAReadPrefsDictionary(void) {
    LAApplyLibSandyOnce();

    // 1. 优先读跨进程 Accessibility 原子快照（沙盒内 App 最稳）
    NSDictionary *snap = [NSDictionary dictionaryWithContentsOfFile:LA_SNAPSHOT_PATH];
    if ([snap isKindOfClass:[NSDictionary class]] && snap.count > 0) {
        return snap;
    }

    // 2. 回退 CFPreferences
    CFStringRef domain = (__bridge CFStringRef)LA_PREFS_DOMAIN;
    CFPreferencesAppSynchronize(domain);
    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        CFDictionaryRef cfDict = CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFRelease(keys);
        if (cfDict) {
            return (__bridge_transfer NSDictionary *)cfDict;
        }
    }

    // 3. 回退常见路径 plist
    NSArray<NSString *> *paths = @[
        @"/var/mobile/Library/Preferences/com.ning.liquidalert.plist",
        @"/var/jb/var/mobile/Library/Preferences/com.ning.liquidalert.plist"
    ];
    for (NSString *p in paths) {
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:p];
        if ([d isKindOfClass:[NSDictionary class]] && d.count > 0) {
            return d;
        }
    }
    return nil;
}

void LAReloadConfig(void) {
    LAConfig fresh = LADefaultConfig();
    NSDictionary *dict = LAReadPrefsDictionary();
    if (dict) {
        LAApplyDictToConfig(dict, &fresh);
    }
    os_unfair_lock_lock(&gConfigLock);
    gCachedConfig = fresh;
    gConfigLoaded = YES;
    os_unfair_lock_unlock(&gConfigLock);
}

LAConfig LAGetConfig(void) {
    static dispatch_once_t notifyOnce;
    dispatch_once(&notifyOnce, ^{
        int token = 0;
        notify_register_dispatch(LA_NOTIFY_CHANGED, &token, dispatch_get_main_queue(), ^(int t) {
            (void)t;
            LAReloadConfig();
        });
    });

    os_unfair_lock_lock(&gConfigLock);
    BOOL loaded = gConfigLoaded;
    LAConfig cfg = gCachedConfig;
    os_unfair_lock_unlock(&gConfigLock);

    if (!loaded) {
        LAReloadConfig();
        os_unfair_lock_lock(&gConfigLock);
        cfg = gCachedConfig;
        os_unfair_lock_unlock(&gConfigLock);
    }
    return cfg;
}

void LAWriteConfigSnapshot(NSDictionary *dict) {
    if (![dict isKindOfClass:[NSDictionary class]]) return;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:dict
                                                              format:NSPropertyListBinaryFormat_v1_0
                                                             options:0
                                                               error:nil];
    if (data.length > 0) {
        NSString *dir = [LA_SNAPSHOT_PATH stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:dir
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:nil];
        [data writeToFile:LA_SNAPSHOT_PATH atomically:YES];
    }
}

static NSString *LAFindResourceBundleAtRoot(NSString *root) {
    NSString *folder = [root stringByAppendingPathComponent:@"Library/Application Support/LiquidAlert/LiquidAlertResources.bundle"];
    NSString *metal = [folder stringByAppendingPathComponent:@"LiquidAlert.metallib"];
    return [[NSFileManager defaultManager] isReadableFileAtPath:metal] ? folder : nil;
}

NSString *LAResolveResourcesBundlePath(void) {
    static NSString *cachedPath = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        Dl_info info;
        if (dladdr((const void *)&LAResolveResourcesBundlePath, &info) && info.dli_fname) {
            NSString *image = [NSString stringWithUTF8String:info.dli_fname];
            if (image.length) {
                // RootHide can report the loader alias or the relocated physical image.
                for (NSString *path in @[image, image.stringByResolvingSymlinksInPath]) {
                    NSString *parent = [path stringByDeletingLastPathComponent];
                    for (NSString *suffix in @[@"/usr/lib/TweakInject", @"/Library/MobileSubstrate/DynamicLibraries"]) {
                        if (![parent hasSuffix:suffix]) continue;
                        NSString *root = [parent substringToIndex:parent.length - suffix.length];
                        cachedPath = LAFindResourceBundleAtRoot(root.length ? root : @"/");
                        if (cachedPath) return;
                    }
                }
            }
        }
        for (NSString *root in @[@"/var/jb", @"/"]) {
            cachedPath = LAFindResourceBundleAtRoot(root);
            if (cachedPath) return;
        }
    });
    return cachedPath;
}
