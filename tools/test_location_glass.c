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
    // 430pt phone, card 328 x 392, the native map ends at y=260.
    assert(LAResolveActionStrip(width,260,132,3,&strip));
    assert(near(strip.width,300) && near(strip.height,50) && near(strip.pitch,60));
    assert(near((width-strip.width)/2,14) && near(strip.first,270));
    assert(near(strip.bottom,454) && near(LAActionStripHeight(392,strip)-392,62));
    assert(near(LAActionStripHeight(454,strip),454) && near(LAActionStripHeight(480,strip),480));
    // Native map spans [29,299] in card coordinates; buttons span [14,314].
    LAMapSpan native={29,270}, pill={14,strip.width}, result={0,0};
    assert(LAResolveMapSpan(native,pill,&result));
    assert(near(result.width,300) && near(native.x-result.x,15));
    assert(near(result.x+result.width-native.x-native.width,15));
    assert(near(result.x,14) && near(width-result.width-result.x,14));
    assert(!LAMapSpanEqual(result,native));
    // Screen-sized remote canvas vs. a cropped viewport. Vary the unobserved
    // height and origin; do not assume a particular service anchor.
    LAMapSpan full={0,430}, viewport={center-result.width/2,result.width};
    assert(near(viewport.x,65) && near(viewport.width,300));
    assert(LARemoteMapCovers(full,viewport,0,932,319,180));
    assert(LARemoteMapCovers((LAMapSpan){-65,430},(LAMapSpan){0,300},-319,932,0,180));
    assert(LARemoteMapCovers(viewport,viewport,0,180,0,180));
    assert(!LARemoteMapCovers((LAMapSpan){80,270},viewport,0,180,0,180));
    assert(!LARemoteMapCovers((LAMapSpan){66,430},viewport,0,180,0,180));
    assert(!LARemoteMapCovers((LAMapSpan){-66,430},viewport,0,180,0,180));
    assert(!LARemoteMapCovers(full,viewport,1,932,0,180));
    assert(!LARemoteMapCovers(full,viewport,-2,181,0,180));
    assert(!LARemoteMapCovers(full,viewport,0,179,0,180));
    assert(!LARemoteMapCovers(full,viewport,NAN,932,0,180));
    assert(!LARemoteMapCovers((LAMapSpan){0,INFINITY},viewport,0,932,0,180));
    for (int x=-140; x<=10; ++x) for (int y=-760; y<=10; ++y) {
        int covered=LARemoteMapCovers((LAMapSpan){x,430},(LAMapSpan){0,300},y,932,0,180);
        assert(covered==(x>=-130 && x<=0 && y>=-752 && y<=0));
    }
    puts("REMOTE_MAP_OK 270 -> 300 inside 430, all four edges + 116421 origin pairs");
    // Local full-height children may need a separate frame adjustment.
    LAMapSpan inner, wide={0,300};
    for (int shift=-10;shift<=10;shift++) for (int delta=-10;delta<=30;delta++) {
        LAMapSpan parent={shift,270+delta};
        for (int anchor=0;anchor<=2;anchor++) {
            LAMapSpan child={shift+anchor*delta*.5,270};
            for (int pass=0;pass<32;pass++) {
                assert(LAResolveMapSurface(child,parent,270,0,0,&inner));
                assert(LAMapSpanEqual(inner,parent));
                child=inner;
            }
        }
    }
    assert(!LAResolveMapSurface((LAMapSpan){0,100},wide,270,0,0,&inner));
    assert(!LAResolveMapSurface((LAMapSpan){0,180},wide,270,0,0,&inner));
    assert(!LAResolveMapSurface((LAMapSpan){8,270},wide,270,0,0,&inner));
    assert(!LAResolveMapSurface((LAMapSpan){15,270},wide,270,0,-150,&inner));
    assert(!LAResolveMapSurface(wide,wide,270,NAN,0,&inner));
    assert(!LAResolveMapSurface(wide,wide,270,0,0,NULL));
    puts("MAP_SURFACE_OK 2583 anchored layouts x32; offsets, overlays and invalid geometry rejected");
    for (int pass=0;pass<32;pass++) {
        assert(LAResolveMapSpan(result,pill,&result) && LAMapSpanEqual(result,pill));
    }
    // Walk all supported glass widths and converted parent origins, including negative X.
    for (int card=288;card<=328;card++) for (int shift=-100;shift<=100;shift++) {
        LAMapSpan host={shift+(card-270)/2.0,270};
        LAMapSpan row={shift+LAButtonSideInset,LAButtonStackWidth(card)};
        assert(LAResolveMapSpan(host,row,&result));
        assert(near(result.x-shift,14) && near(shift+card-result.x-result.width,14));
        assert(near(result.x+result.width/2,host.x+host.width/2));
    }
    assert(!LAResolveMapSpan(native,(LAMapSpan){NAN,300},&result));
    assert(!LAResolveMapSpan(native,(LAMapSpan){29,300},&result));
    assert(!LAResolveMapSpan(native,(LAMapSpan){-10,348},&result));
    assert(!LAResolveMapSpan(native,pill,NULL));
    puts("LOCATION_MAP_SPAN_OK 270 -> 300, +15 each edge, 14 pt inset; 8241 layouts and 32 repeats");
    assert(near(strip.bottom-LAActionStripY(strip,2)-strip.height,14));
    // Final 328 x 454 card on the 430 x 932 display, not the inset safe-area center.
    double x=LACenteredOrigin(0,430,width), y=LACenteredOrigin(0,932,strip.bottom);
    assert(near(x,51) && near(y,239) && near(y+strip.bottom/2,466));
    assert(near(y+LAActionStripY(strip,2)+25,654));
    assert(near(LACenteredOrigin(-24,844,480),158));
    assert(near(LACenteredOrigin(0,932,480),226));
    assert(LANativeActionSlot(44,132,3)==-1 && LANativeActionSlot(NAN,132,3)==-1);
    assert(LAConfirmedActionSlot(2,3,3)==2 && LAConfirmedActionSlot(-1,3,3)==2);
    assert(LAConfirmedActionSlot(-1,5,3)==1 && LAConfirmedActionSlot(0,6,3)==0);
    assert(LAConfirmedActionSlot(-1,1,3)==-1 && LAConfirmedActionSlot(1,3,3)==-1);
    assert(LAConfirmedActionSlot(3,3,3)==-1 && LAConfirmedActionSlot(-1,7,3)==-1);
    puts("LOCATION_CENTER_OK (215,466), native denial center y=654, ambiguous rows rejected");
    assert(!LAResolveActionStrip(width,NAN,132,3,&strip));
    assert(!LAResolveActionStrip(width,260,0,3,&strip));
    for (unsigned n=2;n<=8;n++) for (unsigned h=36;h<=72;h++) {
        assert(LAResolveActionStrip(288,260,n*h,n,&strip) && near(strip.width,260));
        assert(near(strip.height,50) && near(strip.pitch-strip.height,10));
        double sy=strip.pitch/h;
        for (unsigned i=0;i<n;i++) {
            double centerY=LAActionStripY(strip,i)+25;
            assert(near(centerY,LAActionStripTop(strip)+sy*(i+.5)*h));
            assert(near((centerY-LAActionStripTop(strip))/sy,(i+.5)*h));
            assert(near(17*sy*(1/sy),17));
        }
    }
    puts("LOCATION_GLASS_MATH_OK 392 -> 454 (+62), 300x50, gap 10, bottom 14");
    return 0;
}
