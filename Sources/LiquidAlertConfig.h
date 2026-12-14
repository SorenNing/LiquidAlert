#ifndef LIQUID_ALERT_CONFIG_H
#define LIQUID_ALERT_CONFIG_H

#import <Foundation/Foundation.h>

#define LA_BUNDLE_ID          @"com.ning.liquidalert"
#define LA_PREFS_DOMAIN       @"com.ning.liquidalert"
#define LA_NOTIFY_CHANGED     "com.ning.liquidalert/changed"
#define LA_SNAPSHOT_PATH      @"/var/mobile/Library/Accessibility/com.ning.liquidalert.plist"

#define LA_KEY_ENABLED            @"Enabled"
#define LA_KEY_SPRING_MOTION      @"SpringMotion"
#define LA_KEY_CAPSULE_BUTTONS    @"CapsuleButtons"
#define LA_KEY_DESTRUCTIVE_FILL   @"DestructiveFill"
#define LA_KEY_CORNER_RADIUS      @"CornerRadius"

#define LA_DEFAULT_ENABLED          YES
#define LA_DEFAULT_SPRING_MOTION    YES
#define LA_DEFAULT_CAPSULE_BUTTONS  YES
#define LA_DEFAULT_DESTRUCTIVE_FILL NO
#define LA_DEFAULT_CORNER_RADIUS    34.0f
#define LA_DEFAULT_DIM_ALPHA        0.30f

#define LA_KEY_DESKTOP_APPEARANCE @"DesktopAppearance"
#define LA_DEFAULT_DESKTOP_APPEARANCE NO
#define LA_KEY_DESKTOP_DIAGNOSTICS @"DesktopDiagnostics"
#define LA_DEFAULT_DESKTOP_DIAGNOSTICS NO

typedef struct {
    BOOL enabled;
    BOOL desktopAppearance;
    BOOL desktopDiagnostics;
    BOOL springMotion;
    BOOL capsuleButtons;
    BOOL destructiveFill;
    float cornerRadius;
} LAConfig;

#endif /* LIQUID_ALERT_CONFIG_H */
