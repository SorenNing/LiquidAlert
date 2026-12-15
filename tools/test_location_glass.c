#include "LALocationGlassMath.h"
#include "LAButtonGeometry.h"
#include <assert.h>
#include <stdio.h>

static int near(double a, double b) { return fabs(a-b)<1e-8; }

int main(void) {
    // The iPhone 16,2 capture: 430 pt safe width, 270 pt native card.
    double center=215, width=LALocationGlassWidth(center,270,0,430,1,328);
    assert(near(width,328));
    assert(near((center-135)-(center-width/2),29));
    assert(near((center+width/2)-(center+135),29));
    assert(near(LALocationGlassWidth(160,270,0,320,1,328),288));
    assert(near(LALocationGlassWidth(200,270,0,430,1,328),328));
    assert(near(LALocationGlassWidth(150,270,0,430,1,328),270));
    assert(near(LALocationGlassWidth(215,216,0,430,.8,328),262.4));
    assert(near(LALocationGlassWidth(215,340,0,430,1,328),340));
    assert(near(LALocationGlassWidth(NAN,270,0,430,1,328),270));
    assert(near(LALocationGlassWidth(215,270,0,430,0,328),270));
    // 270 pt stock UI, three 44 pt rows. Card grows only below the map.
    double mapBottom=274, original=mapBottom+3*44;
    double height=LALocationCardHeight(original,mapBottom,3);
    assert(near(LAButtonStackWidth(width),300) && near(LAButtonHeight,50));
    assert(near(LAButtonSideInset,14) && near(LAButtonSpacing,10));
    assert(near(height,468) && near(height-original,62));
    for (unsigned row=0;row<3;row++) {
        double y=LAButtonStackRowY(mapBottom+LAButtonSpacing,row);
        assert(near(y,284+60*row));
        assert(y+LAButtonHeight<=height-14);
    }
    assert(near(LALocationCardHeight(height,mapBottom,3),height));
    assert(near(LALocationCardHeight(500,mapBottom,3),500));
    assert(near(LAButtonStackWidth(288),260));
    puts("LOCATION_GLASS_MATH_OK 300x50 r25 gap10 inset14 delta+62");
    return 0;
}
