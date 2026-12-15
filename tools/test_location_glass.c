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
    LAActionStrip strip;
    // The capture has three 44pt rows, and no modification of their native centers.
    assert(LAResolveActionStrip(width,260,132,3,&strip));
    assert(near(strip.width,300) && near(strip.height,34));
    assert(near((width-strip.width)/2,14));
    for (unsigned i=0;i<3;i++) {
        double y=LAActionStripY(strip,i);
        assert(near(y+strip.height/2,282+44*i));
        assert(y>=260 && y+strip.height<=392);
        if (i) assert(near(y-LAActionStripY(strip,i-1)-strip.height,10));
    }
    assert(LAResolveActionStrip(width,260,180,3,&strip) && near(strip.height,50));
    assert(!LAResolveActionStrip(width,NAN,132,3,&strip));
    assert(!LAResolveActionStrip(width,260,0,3,&strip));
    for (unsigned n=2;n<=8;n++) for (unsigned h=36;h<=72;h++) {
        assert(LAResolveActionStrip(288,10,n*h,n,&strip) && near(strip.width,260));
        assert(strip.height>0 && strip.height<=50 && strip.pitch-strip.height>=10);
        assert(near(LAActionStripY(strip,n-1)+strip.height/2,10+(n-.5)*h));
    }
    puts("LOCATION_GLASS_MATH_OK fixed 300pt width, 3 native centers, 10pt gap");
    return 0;
}
