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
static inline double LAButtonStackRowY(double first, unsigned row) {
    return first+row*(LAButtonHeight+LAButtonSpacing);
}
static inline double LAButtonStackBottom(double first, unsigned count) {
    return count ? LAButtonStackRowY(first,count-1)+LAButtonHeight+LAButtonSideInset : first;
}
static inline double LALocationCardHeight(double original, double mapBottom, unsigned count) {
    return fmax(original,LAButtonStackBottom(mapBottom+LAButtonSpacing,count));
}
#endif
