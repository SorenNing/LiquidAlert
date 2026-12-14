/*
 * Metal specialization of liquid-glass engine.ts (ce60ac1), GlassCard/GlassDialog.
 * Copyright (c) 2026 Bilal Abdullah Gürşen
 *
 * Permission is hereby granted, free of charge, to any person obtaining a copy
 * of this software and associated documentation files (the "Software"), to deal
 * in the Software without restriction, including without limitation the rights
 * to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
 * copies of the Software, and to permit persons to whom the Software is
 * furnished to do so, subject to the following conditions:
 *
 * The above copyright notice and this permission notice shall be included in all
 * copies or substantial portions of the Software.
 *
 * THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
 * IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
 * FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
 * AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
 * LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
 * OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
 * SOFTWARE.
 */
#include <metal_stdlib>
using namespace metal;

// Keep layout in sync with LAMetalUniforms in LiquidAlertGlassView.m. Logical
// coordinates are points; texture origin is top-left (no WebGL upload flip).
struct LAGlassUniforms {
    float2 halfSize;
    float2 pointPerPixel;
    float2 centerPixel;
    float2 backdropOriginUV;
    float2 backdropXUV;
    float2 backdropYUV;
    float2 radial;
    float backdropScale;
    float renderScale;
    float cornerRadius;
    float blurRadius;
    float tintStrength;
    float frostMix;
    float frostEdge;
    float saturation;
    float bendDepth;
    float bendCurve;
    float isDark;
    float frostTexel;
};
static_assert(sizeof(LAGlassUniforms) == 104, "glass uniforms ABI");

struct LAVertexOut { float4 position [[position]]; };

vertex LAVertexOut la_glass_vertex(uint vid [[vertex_id]]) {
    constexpr float2 pos[3] = {float2(-1, -1), float2(3, -1), float2(-1, 3)};
    return {float4(pos[vid], 0.0, 1.0)};
}

static float la_round_rect_sdf(float2 p, constant LAGlassUniforms &u) {
    float2 q = abs(p) - u.halfSize + u.cornerRadius;
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - u.cornerRadius;
}

static float radialRatio(float d, constant LAGlassUniforms &u) {
    return saturate(1.0f - abs(d) / (min(u.halfSize.x, u.halfSize.y) * max(0.05f, u.bendDepth)));
}

static float2 radialBend(float2 q, float d, constant LAGlassUniforms &u) {
    // GLSL's reversed smoothstep(1.5, -0.5, d), without undefined edge ordering.
    float k = pow(radialRatio(d, u), u.bendCurve) * (1.0f - smoothstep(-0.5f, 1.5f, d));
    return -q / max(length(q), 1e-4f) * k * u.radial;
}

static float3 backdrop(texture2d<float> tex, float2 q, float lod, constant LAGlassUniforms &u) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear, mip_filter::linear);
    float2 uv = u.backdropOriginUV + u.backdropXUV * q.x + u.backdropYUV * q.y;
    return tex.sample(s, clamp(uv, float2(0.0005f), float2(0.9995f)), level(lod)).rgb;
}

// engine.ts frostedRadial: bend each golden-angle Gaussian tap separately,
// discard taps outside the pane, and sample a mip spanning nearby taps.
static float3 la_sample_frosted(texture2d<float> tex, float2 q, float dq, constant LAGlassUniforms &u) {
    float sigma = u.blurRadius * mix(1.0f, u.frostEdge, pow(radialRatio(dq, u), 1.3f));
    float lod = max(log2(sigma * 0.8f * u.backdropScale) - 0.5f, 0.0f);
    float3 sum = float3(0.0);
    float total = 0.0;
    for (int i = 0; i < 32; ++i) {
        float f = float(i) + 0.5f;
        float r = sqrt(f / 32.0f) * 2.5f;
        constexpr float GOLDEN_ANGLE = 2.39996323f;
        float a = f * GOLDEN_ANGLE;
        float2 t = q + (r * sigma) * float2(cos(a), sin(a));
        float dt = la_round_rect_sdf(t, u);
        if (dt <= 0.0f) {
            float w = exp(-0.5f * r * r);
            sum += backdrop(tex, t + radialBend(t, dt, u), lod, u) * w;
            total += w;
        }
    }
    return total > 1e-4f ? sum / total : backdrop(tex, q + radialBend(q, dq, u), lod, u);
}

fragment float4 la_glass_frost(LAVertexOut in [[stage_in]],
                               texture2d<float> back [[texture(0)]],
                               constant LAGlassUniforms &u [[buffer(0)]]) {
    float2 local = (in.position.xy * u.frostTexel - u.centerPixel) * u.pointPerPixel;
    float dist = la_round_rect_sdf(local, u);
    if (dist >= 1.0f + 2.0f * u.frostTexel / u.renderScale) return float4(0.0);
    return float4(la_sample_frosted(back, local, dist, u), 1.0);
}

fragment float4 la_glass_fragment(LAVertexOut in [[stage_in]],
                                  texture2d<float> back [[texture(0)]],
                                  texture2d<float> frostPic [[texture(1)]],
                                  constant LAGlassUniforms &u [[buffer(0)]]) {
    float2 local = (in.position.xy - u.centerPixel) * u.pointPerPixel;
    float dist = la_round_rect_sdf(local, u);
    float aa = max(fwidth(dist), 1e-4f);
    float mask = 1.0f - smoothstep(-aa, aa, dist);
    if (mask <= 0.0f) return float4(0.0);

    // Card has no dispersion. Render scale follows upstream's 2x DPR cap;
    // translate lod to the actual backdrop density (e.g. after a resize).
    float sharpLod = max(log2(max(u.halfSize.y * 2.0f, 1.0f) / 120.0f * u.backdropScale / 2.27f), 0.0f);
    float3 glass = backdrop(back, local + radialBend(local, dist, u), sharpLod, u);
    if (u.blurRadius > 0.0f && dist < 1.0f) {
        float deep = 0.0;
        float3 frost = float3(0.0);
        if (u.frostTexel >= 2.0f) {
            float band = 4.0f * u.frostTexel / u.renderScale;
            deep = 1.0f - smoothstep(-band, -0.5f * band, dist);
            if (deep > 0.0f) {
                constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
                float2 size = float2(frostPic.get_width(), frostPic.get_height());
                frost = frostPic.sample(s, in.position.xy / (u.frostTexel * size), level(0.0f)).rgb;
            }
        }
        if (deep < 1.0f) frost = mix(la_sample_frosted(back, local, dist, u), frost, deep);
        glass = mix(glass, frost, u.frostMix);
    }

    // Card's light is 0, so there is no visible sheen, caustic, inner shading or mirror.
    float luma = dot(glass, float3(0.2126f, 0.7152f, 0.0722f));
    glass = max(mix(float3(luma), glass, u.saturation), float3(0.0));
    glass = mix(glass, float3(1.0f - u.isDark), u.tintStrength);
    float line = smoothstep(-0.80f - aa, -0.80f + aa, dist);
    glass = mix(glass, float3(u.isDark), line * mix(0.08f, 0.79f, u.isDark));
    // Dark GlassCard outline inherited by GlassDialog.
    float outline = smoothstep(-0.10f - aa, -0.10f + aa, dist);
    glass *= 1.0f - 0.17f * u.isDark * outline;
    return float4(saturate(glass) * mask, mask); // premultiplied, as in engine.ts
}
