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
// The top edge is fixed. Size the card from its content, not the other way around.
typedef struct { double width, height, pitch, first, bottom; } LAActionStrip;
static inline int LAResolveActionStrip(double cardWidth, double top, double extent,
                                        unsigned count, LAActionStrip *out) {
    if (!out || count<2 || count>8 || !isfinite(cardWidth) || !isfinite(top) ||
        !isfinite(extent) || cardWidth<=2*LAButtonSideInset || extent<=0) return 0;
    const double pitch=LAButtonHeight+LAButtonSpacing;
    const double first=top+LAButtonSpacing;
    *out=(LAActionStrip){LAButtonStackWidth(cardWidth),LAButtonHeight,pitch,first,
                         first+(count-1)*pitch+LAButtonHeight+LAButtonSideInset};
    return isfinite(out->bottom);
}
// The native action strip retains its ordering and callbacks. Its hit slots
// cover each pill up to the midpoint of the gap between successive actions.
static inline double LAActionStripTop(LAActionStrip strip) {
    return strip.first-(strip.pitch-strip.height)/2;
}
static inline double LAActionStripHeight(double original, LAActionStrip strip) {
    return fmax(original,strip.bottom);
}
static inline double LAActionStripY(LAActionStrip strip, unsigned index) {
    return strip.first+index*strip.pitch;
}
#endif
