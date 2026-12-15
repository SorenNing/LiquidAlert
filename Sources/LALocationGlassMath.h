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
// A fixed-width surface can stay centered or pinned to either edge when
// its parent grows. Never treat a small overlay as the map. The two spans
// are in the same parent coordinates (including a nonzero bounds origin).
static inline int LAResolveMapSurface(LAMapSpan child, LAMapSpan parent, double stockWidth,
                                      double topDelta, double heightDelta, LAMapSpan *out) {
    if (!out || !isfinite(stockWidth) || stockWidth<120 || !isfinite(child.x) || !isfinite(parent.x) ||
        !isfinite(child.width) || !isfinite(parent.width) || child.width<120 || parent.width<120 ||
        !(fabs(topDelta)<=1 && fabs(heightDelta)<=1) || fabs(parent.width-stockWidth)>64) return 0;
    if (fabs(child.width-stockWidth)>1 && fabs(child.width-parent.width)>1) return 0;
    double gap=parent.width-child.width, offset=child.x-parent.x;
    if (fmin(fabs(offset),fmin(fabs(offset-gap),fabs(offset-gap/2)))>1) return 0;
    *out=parent;
    return 1;
}

// Both rectangles are in host coordinates. A screen-sized service canvas
// need only cover the viewport, not have the same origin or dimensions.
static inline int LARemoteMapCovers(LAMapSpan canvas, LAMapSpan viewport,
                                    double top, double height, double y, double h) {
    if (!isfinite(canvas.x) || !isfinite(canvas.width) || !isfinite(viewport.x) ||
        !isfinite(viewport.width) || !isfinite(top) || !isfinite(height) ||
        !isfinite(y) || !isfinite(h) || viewport.width<120 || h<60 ||
        canvas.width<120 || height<60) return 0;
    double left=viewport.x-canvas.x, above=y-top;
    return left>=-.5 && above>=-.5 && canvas.width-left>=viewport.width-.5 &&
           height-above>=h-.5;
}
#endif
