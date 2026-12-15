#ifndef LA_BUTTON_GEOMETRY_H
#define LA_BUTTON_GEOMETRY_H
#include <math.h>

// In points, in the card's coordinate space, independent of title/stock row width.
static const double LAButtonHeight = 50.0;
static const double LAButtonSpacing = 10.0;
static const double LAButtonSideInset = 14.0;

static inline double LAButtonStackWidth(double cardWidth) {
    return cardWidth-2*LAButtonSideInset;
}
// Native location controls form equal slots. A 44pt pitch cannot accommodate
// a 50pt fill; use the same 10pt gap without crossing a neighboring target.
typedef struct { double width, height, pitch, first; } LAActionStrip;
static inline int LAResolveActionStrip(double cardWidth, double top, double extent,
                                        unsigned count, LAActionStrip *out) {
    if (!out || count<2 || count>8 || !isfinite(cardWidth) || !isfinite(top) ||
        !isfinite(extent) || cardWidth<=2*LAButtonSideInset || extent<=0) return 0;
    double pitch=extent/count;
    if (pitch<=LAButtonSpacing) return 0;
    double height=fmin(LAButtonHeight,pitch-LAButtonSpacing);
    *out=(LAActionStrip){LAButtonStackWidth(cardWidth),height,pitch,top+(pitch-height)/2};
    return 1;
}
static inline double LAActionStripY(LAActionStrip strip, unsigned index) {
    return strip.first+index*strip.pitch;
}
#endif
