#ifndef LA_LOCATION_GLASS_MATH_H
#define LA_LOCATION_GLASS_MATH_H
#include <math.h>

// All edges and the returned width are in the same projected coordinates.
// Never shift the platform's center or shrink below its stock width.
static inline double LALocationGlassWidth(double center, double nativeWidth,
                                          double safeMin, double safeMax,
                                          double scale, double preferredWidth) {
    if (!isfinite(center) || !isfinite(nativeWidth) || !isfinite(safeMin) || !isfinite(safeMax) ||
        !isfinite(scale) || !isfinite(preferredWidth) || nativeWidth<=0 || scale<=0 || preferredWidth<=0)
        return nativeWidth;
    double halfRoom=fmin(center-safeMin,safeMax-center)-16*scale;
    return fmax(nativeWidth,fmin(preferredWidth*scale,2*halfRoom));
}
// Map and pill spans must be in the map parent's coordinates. Only the
// horizontal span is ours; UIKit owns the vertical layout on every pass.
typedef struct { double x, width; } LAMapSpan;
static inline int LAMapSpanEqual(LAMapSpan a, LAMapSpan b) {
    return a.width>0 && b.width>0 && fabs(a.x-b.x)<.01 && fabs(a.width-b.width)<.01;
}
static inline int LAResolveMapSpan(LAMapSpan native, LAMapSpan pill, LAMapSpan *out) {
    if (!out || !isfinite(native.x) || !isfinite(native.width) || !isfinite(pill.x) ||
        !isfinite(pill.width) || native.width<120 || pill.width<120 ||
        fabs((pill.x-native.x)+(pill.width-native.width)/2)>4.5 ||
        fabs(pill.width-native.width)>64) return 0;
    *out=pill;
    return 1;
}
#endif
