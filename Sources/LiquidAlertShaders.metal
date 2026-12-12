#include <metal_stdlib>
using namespace metal;

// 1:1 移植自 bilalgursen/liquid-glass (GlassDialog + engine.ts FRAGMENT)
struct LAGlassUniforms {
    float2 viewSize;       // 视图逻辑尺寸 (pt)
    float2 screenSize;     // 屏幕逻辑尺寸 (pt)
    float2 originInScreen; // 视图左上角在屏幕中的坐标 (pt)
    float  scale;          // UIScreen.scale (2.0 / 3.0)
    float  cornerRadius;   // 弹窗圆角 (默认 38.0 pt)
    float  blurRadius;     // 磨砂模糊半径 (默认 10.25 pt)
    float  tintStrength;   // 着染浓度 (默认 0.60)
    float  frostMix;       // 磨砂与锐利折射混合比 (默认 0.89，11% 穿透)
    float  frostEdge;      // 边缘磨砂加厚系数 (默认 1.15)
    float  saturation;     // 饱和度增强 (默认 1.50)
    float  bendDepth;      // 边缘折射带宽系数 (默认 0.70)
    float  bendCurve;      // 折射陡峭度 (默认 12.0)
    float  isDark;         // 0.0 浅色 / 1.0 深色
};

struct LAVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex LAVertexOut la_glass_vertex(uint vid [[vertex_id]]) {
    constexpr float2 pos[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    LAVertexOut out;
    out.position = float4(pos[vid], 0.0, 1.0);
    // Metal 纹理坐标原点在左上角
    out.uv = float2((pos[vid].x + 1.0) * 0.5, 1.0 - (pos[vid].y + 1.0) * 0.5);
    return out;
}

static inline float la_round_rect_sdf(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

static inline float la_bevel_height(float dist, float bevel) {
    float t = clamp(-dist / max(bevel, 1.0), 0.0, 1.0);
    return sqrt(max(1.0 - (1.0 - t) * (1.0 - t), 0.0));
}

static inline float2 la_pt_to_screen_uv(float2 ptInView, constant LAGlassUniforms &u) {
    float2 screenPt = u.originInScreen + ptInView;
    float2 uv = screenPt / max(u.screenSize, float2(1.0));
    return clamp(uv, float2(0.001), float2(0.999));
}

static inline float3 la_sample_frosted(
    texture2d<float> backTex,
    sampler s,
    float2 ptInView,
    float sigmaPt,
    constant LAGlassUniforms &u
) {
    if (sigmaPt <= 0.05) {
        return backTex.sample(s, la_pt_to_screen_uv(ptInView, u)).rgb;
    }
    float3 sum = float3(0.0);
    float total = 0.0;
    // 32-tap 黄金角螺旋高斯采样（对齐 engine.ts frosted()）
    constexpr float GOLDEN_ANGLE = 2.39996323;
    for (int i = 0; i < 32; i++) {
        float f = float(i) + 0.5;
        float r = sqrt(f / 32.0) * 2.5 * sigmaPt;
        float a = f * GOLDEN_ANGLE;
        float w = exp(-0.5 * (r * r) / (sigmaPt * sigmaPt));
        float2 offset = r * float2(cos(a), sin(a));
        sum += backTex.sample(s, la_pt_to_screen_uv(ptInView + offset, u)).rgb * w;
        total += w;
    }
    return sum / max(total, 1e-4);
}

static inline float3 la_sample_bent(
    texture2d<float> backTex,
    sampler s,
    float2 ptInView,
    float2 bendPt,
    float split,
    constant LAGlassUniforms &u
) {
    float r = backTex.sample(s, la_pt_to_screen_uv(ptInView + bendPt * (1.0 + split), u)).r;
    float g = backTex.sample(s, la_pt_to_screen_uv(ptInView + bendPt, u)).g;
    float b = backTex.sample(s, la_pt_to_screen_uv(ptInView + bendPt * (1.0 - split), u)).b;
    return float3(r, g, b);
}

fragment float4 la_glass_fragment(
    LAVertexOut in [[stage_in]],
    texture2d<float> backTex [[texture(0)]],
    constant LAGlassUniforms &u [[buffer(0)]]
) {
    constexpr sampler linSampler(coord::normalized, address::clamp_to_edge, filter::linear);

    float2 halfSize = u.viewSize * 0.5;
    float2 ptInView = in.uv * u.viewSize;
    float2 local = ptInView - halfSize;

    float radius = min(u.cornerRadius, min(halfSize.x, halfSize.y));
    float dist = la_round_rect_sdf(local, halfSize, radius);

    // 1px 抗锯齿圆角遮罩
    float aa = 1.0 / max(u.scale, 1.0);
    float mask = 1.0 - smoothstep(-aa, aa, dist);
    if (mask <= 0.001) {
        return float4(0.0);
    }

    // 边缘斜角与法线
    float bevel = min(min(halfSize.x, halfSize.y) * 0.55, 42.0);
    float edgeBand = 0.35 * max(0.05, u.bendDepth);
    float edge = 1.0 - smoothstep(0.0, bevel * edgeBand, -dist);

    float eps = 1.25;
    float2 dir = normalize(float2(
        la_round_rect_sdf(local + float2(eps, 0.0), halfSize, radius) - dist,
        la_round_rect_sdf(local + float2(0.0, eps), halfSize, radius) - dist
    ) + 1e-5);

    float h = la_bevel_height(dist, bevel);
    float2 hGrad = float2(
        la_bevel_height(la_round_rect_sdf(local + float2(eps, 0.0), halfSize, radius), bevel) - h,
        la_bevel_height(la_round_rect_sdf(local + float2(0.0, eps), halfSize, radius), bevel) - h
    ) / eps;
    float3 normal = normalize(float3(-hGrad * 24.0, 1.0));

    // 边缘向内折射（GlassDialog: bendDepth=0.7, bendCurve=12）
    float refractStrength = min(bevel * 0.72, 26.0) * u.bendDepth;
    float2 bendPt = -dir * refractStrength * pow(clamp(edge, 0.0, 1.0), max(u.bendCurve, 0.5));
    float split = 0.08 * edge;

    // 11% 锐利折射底图 + 89% 黄金角磨砂（边缘略厚 frostEdge=1.15）
    float localSigma = u.blurRadius * mix(1.0, u.frostEdge, pow(clamp(edge, 0.0, 1.0), 1.3));
    float3 sharpCol = la_sample_bent(backTex, linSampler, ptInView, bendPt, split, u);
    float3 frostCol = la_sample_frosted(backTex, linSampler, ptInView + bendPt, localSigma, u);
    float3 glass = mix(sharpCol, frostCol, clamp(u.frostMix, 0.0, 1.0));

    // 饱和度增强（saturation = 1.5）
    float luma = dot(glass, float3(0.2126, 0.7152, 0.0722));
    glass = max(mix(float3(luma), glass, u.saturation), float3(0.0));

    // 浅色白 / 深色纯黑着染（tint = 0.6）
    float3 tintColor = mix(float3(1.0, 1.0, 1.0), float3(0.06, 0.06, 0.07), u.isDark);
    glass = mix(glass, tintColor, clamp(u.tintStrength, 0.0, 0.95));

    // 柔和内阴影与边缘微折射立体感
    float up = clamp(-dir.y, 0.0, 1.0);
    float left = clamp(-dir.x, 0.0, 1.0);
    float right = clamp(dir.x, 0.0, 1.0);
    float down = clamp(dir.y, 0.0, 1.0);

    float innerBand = smoothstep(bevel * -0.22, bevel * -0.02, dist);
    float innerShade = innerBand * (up * 0.55 + left * 0.35 + right * 0.25 + down * 0.15) * mix(0.06, 0.14, u.isDark);
    glass *= (1.0 - innerShade);

    // 顶部/左下菲涅尔光泽（液态玻璃高光反射）
    float fresnel = pow(clamp(1.0 - normal.z, 0.0, 1.0), 4.0);
    float topSheen = smoothstep(bevel * -0.55, 0.0, dist) * (up * 0.65 + left * 0.25 + down * 0.20);
    glass += float3(1.0) * (fresnel * 0.14 + topSheen * mix(0.16, 0.10, u.isDark));

    // 0.3px 精细边缘亮线（GlassDialog: 浅色黑 0.08 / 深色白 0.79）
    float borderW = max(0.45 / max(u.scale, 1.0), 0.30);
    float borderLine = 1.0 - smoothstep(0.0, borderW * 1.8, abs(dist + borderW * 1.1));
    float3 borderColor = mix(float3(0.0, 0.0, 0.0), float3(1.0, 1.0, 1.0), u.isDark);
    float borderAlpha = mix(0.08, 0.42, u.isDark);
    // 顶边与底边附加一抹柔和白高光增强玻璃厚度感
    float rimHighlight = (1.0 - smoothstep(0.0, 1.35, abs(dist + 0.85))) * (up * 0.55 + down * 0.35 + left * 0.20 + right * 0.20);
    glass = mix(glass, borderColor, clamp(borderLine * borderAlpha, 0.0, 1.0));
    glass += float3(1.0) * rimHighlight * mix(0.32, 0.22, u.isDark);

    return float4(clamp(glass, float3(0.0), float3(1.0)), mask);
}
