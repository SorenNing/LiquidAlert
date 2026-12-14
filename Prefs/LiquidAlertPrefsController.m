#import "LiquidAlertPrefsHeaders.h"
#import "../Sources/LiquidAlertConfig.h"
#import "../Sources/LiquidAlertRuntime.h"
#import <notify.h>

@interface LiquidAlertPrefsController : PSListController
@end

// C99 前置声明
static NSMutableDictionary *LALoadMutablePrefs(void);
static void LASaveAndBroadcastPrefs(NSDictionary *dict);

static NSMutableDictionary *LALoadMutablePrefs(void) {
    NSMutableDictionary *dict = [NSMutableDictionary dictionary];
    CFStringRef domain = (__bridge CFStringRef)LA_PREFS_DOMAIN;
    CFPreferencesAppSynchronize(domain);
    CFArrayRef keys = CFPreferencesCopyKeyList(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (keys) {
        CFDictionaryRef existing = CFPreferencesCopyMultiple(keys, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        CFRelease(keys);
        if (existing) {
            [dict addEntriesFromDictionary:(__bridge_transfer NSDictionary *)existing];
        }
    }
    return dict;
}

static void LASaveAndBroadcastPrefs(NSDictionary *dict) {
    CFStringRef domain = (__bridge CFStringRef)LA_PREFS_DOMAIN;
    for (NSString *k in dict) {
        CFPreferencesSetAppValue((__bridge CFStringRef)k, (__bridge CFPropertyListRef)dict[k], domain);
    }
    CFPreferencesAppSynchronize(domain);
    LAWriteConfigSnapshot(dict);
    notify_post(LA_NOTIFY_CHANGED);
}

@implementation LiquidAlertPrefsController

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (id)readPreferenceValue:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return [specifier propertyForKey:@"default"];
    NSDictionary *dict = LALoadMutablePrefs();
    id value = dict[key];
    return value ?: [specifier propertyForKey:@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier *)specifier {
    NSString *key = [specifier propertyForKey:@"key"];
    if (!key) return;
    NSMutableDictionary *dict = LALoadMutablePrefs();
    if (value) {
        dict[key] = value;
    } else {
        [dict removeObjectForKey:key];
    }
    LASaveAndBroadcastPrefs(dict);
}

- (void)previewAlert:(PSSpecifier *)specifier {
    (void)specifier;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"移除“示例 App”？"
                                                                   message:@"“从主屏幕移除”会将 App 保留在 App 资源库中。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除 App"
                                              style:UIAlertActionStyleDestructive
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"从主屏幕移除"
                                              style:UIAlertActionStyleDefault
                                            handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消"
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)previewInput:(PSSpecifier *)specifier {
    (void)specifier;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"输入框预览"
                                                                   message:@"保留系统键盘与原生输入。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) { field.placeholder=@"示例文字"; }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)resetDefaults:(PSSpecifier *)specifier {
    (void)specifier;
    NSDictionary *defaults = @{
        LA_KEY_ENABLED: @(LA_DEFAULT_ENABLED),
        LA_KEY_DESKTOP_APPEARANCE: @(LA_DEFAULT_DESKTOP_APPEARANCE),
        LA_KEY_SPRING_MOTION: @(LA_DEFAULT_SPRING_MOTION),
        LA_KEY_CAPSULE_BUTTONS: @(LA_DEFAULT_CAPSULE_BUTTONS),
        LA_KEY_DESTRUCTIVE_FILL: @(LA_DEFAULT_DESTRUCTIVE_FILL),
        LA_KEY_BLUR_RADIUS: @(LA_DEFAULT_BLUR_RADIUS),
        LA_KEY_TINT_STRENGTH: @(LA_DEFAULT_TINT_STRENGTH),
        LA_KEY_BEND_DEPTH: @(LA_DEFAULT_BEND_DEPTH),
        LA_KEY_CORNER_RADIUS: @(LA_DEFAULT_CORNER_RADIUS)
    };
    LASaveAndBroadcastPrefs(defaults);
    [self reloadSpecifiers];
}

@end
