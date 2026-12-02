#include <metal_stdlib>
using namespace metal;

// Adapted from LiteralCut/CutEffect/CutShaders.metal (Ember Burn),
// extended with tunable parameters and five propagation styles.
struct EmberFrame {
    float2 viewport;
    float2 origin;
    float2 size;
    float elapsed;
    float dark;

    // Style & timing
    int style;            // 0=CenterSeam, 1=CornerIgnition, 2=BottomUpBlaze, 3=EdgeCollapse, 4=FlashDetonation
    int colorMode;        // 0=Adaptive, 1=BlueFlame, 2=WhiteGold, 3=Classic
    float ignitionDelay;  // default 0.00
    float burnDuration;   // default 1.05
    float sparkLife;      // default 0.74
    float smokeLife;      // default 0.84

    // Burn front & glow
    float seamWeight;     // default 0.77
    float noiseScale;     // default 0.12
    float organicAmount;  // default 0.20
    float bandWidth;      // default 0.022
    float coreWidth;      // default 0.008
    float charStrength;   // default 0.42
    float glowIntensity;  // default 0.98

    // Particles
    float riseSpeed;      // default 49.1
    float spread;         // default 28.0
    float swayAmplitude;  // default 10.6
    float sparkSize;      // default 1.20
    float smokeSize;      // default 4.0
    float smokeOpacity;   // default 0.098

    // Bubble accent color (sRGB 0..1) & playful burn origin
    float accentR;
    float accentG;
    float accentB;
    int burnOrigin;       // 0=BottomUp, 1=BottomRight, 2=TopLeft, 3=BottomLeft, 4=TopRight, 6=CircleFireCenter
};

struct EmberVertex {
    float4 position [[position]];
    float2 uv;
    float4 color;
    float crisp;
};

constant float2 emberQuad[6] = { {0,0}, {1,0}, {0,1}, {1,0}, {1,1}, {0,1} };

static inline float hash21(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

static inline float valueNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + float2(1.0, 0.0));
    float c = hash21(i + float2(0.0, 1.0));
    float d = hash21(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

static inline float emberBurnThreshold(float2 uv, float2 localPos, float2 size, constant EmberFrame &f) {
    float2 halfSize = size * 0.5;
    float baseDist = 0.0;

    if (f.style == 1) {
        // Corner Ignition: bottom-right corner diagonal crawl across bubble
        float aspect = max(size.x, 1.0) / max(size.y, 1.0);
        float2 d = (uv - float2(0.96, 0.90)) * float2(aspect, 1.0);
        float maxD = length(float2(0.96 * aspect, 0.90));
        baseDist = clamp(length(d) / max(maxD, 0.001), 0.0, 1.0);
    } else if (f.style == 2) {
        // Bottom-Up Blaze: rises from bottom edge with undulating flame tongues
        float tongues = 0.14 * sin(uv.x * 16.0 + 1.1) + 0.08 * cos(uv.x * 29.0);
        baseDist = clamp((1.0 - uv.y) + tongues, 0.0, 1.0);
    } else if (f.style == 3) {
        // Edge-Inward Collapse: perimeter burns inward to the center
        float2 edgeDist = min(uv, 1.0 - uv);
        float normEdge = min(edgeDist.x * 2.0, edgeDist.y * 2.0);
        baseDist = clamp(normEdge, 0.0, 1.0);
    } else if (f.style == 4) {
        // Flash Detonation: radial burst centered on the play button
        float aspect = max(size.x, 1.0) / max(size.y, 1.0);
        float2 d = (uv - float2(0.16, 0.50)) * float2(aspect, 1.0);
        float maxD = length(float2(0.86 * aspect, 0.55));
        baseDist = clamp(length(d) / max(maxD, 0.001), 0.0, 1.0);
    } else if (f.style == 5) {
        // Playful Telegram Fire: smooth bold dancing cartoon flame tongues with configurable origin
        float x = uv.x;
        float t = f.elapsed;
        float aspect = max(size.x, 1.0) / max(size.y, 1.0);
        if (f.burnOrigin == 6) {
            // 6=CircleFireCenter: organic radial fireball blooming out of the 🔥 icon center
            float2 centerUV = float2(min(0.35, 36.0 / max(size.x, 60.0)), 0.50);
            float2 d = (uv - centerUV) * float2(aspect, 1.0);
            float maxD = length(float2((1.0 - centerUV.x) * aspect, 0.52));
            float rawDist = length(d) / max(maxD, 0.001);
            float ang = atan2(d.y, d.x);
            // Damp angular wave near r=0 so initial bloom is a soft fireball rather than a spiky asterisk
            float waveAmp = smoothstep(0.03, 0.28, rawDist);
            float wave = (0.046 * sin(ang * 5.0 + t * 5.2)
                        + 0.022 * cos(ang * 9.0 - t * 6.8)
                        + 0.011 * sin(ang * 13.0 + t * 8.4)) * waveAmp;
            baseDist = clamp(rawDist + wave, 0.0, 1.0);
        } else if (f.burnOrigin >= 1 && f.burnOrigin <= 4) {
            // 1=BottomRight, 2=TopLeft, 3=BottomLeft, 4=TopRight: diagonal organic flame sweep from corner
            float2 corner = (f.burnOrigin == 1) ? float2(0.98, 0.96)
                          : (f.burnOrigin == 2) ? float2(0.02, 0.04)
                          : (f.burnOrigin == 3) ? float2(0.02, 0.96)
                                                : float2(0.98, 0.04);
            float2 d = (uv - corner) * float2(aspect, 1.0);
            float maxD = length(float2(0.98 * aspect, 0.96));
            float rawDist = length(d) / max(maxD, 0.001);
            float ang = atan2(d.y, d.x);
            float waveAmp = smoothstep(0.02, 0.24, rawDist);
            float wave = (0.048 * sin(ang * 7.0 + t * 5.0)
                        + 0.024 * cos(ang * 13.0 - t * 6.8)
                        + 0.012 * sin(ang * 19.0 + t * 8.2)) * waveAmp;
            baseDist = clamp(rawDist + wave, 0.0, 1.0);
        } else {
            // 0=BottomUp: dancing campfire wave with a subtle left-hand lead beneath the 🔥 button
            float wave = 0.068 * sin(x * 16.0 + t * 4.6)
                       + 0.036 * sin(x * 29.0 - t * 6.4 + 1.3)
                       + 0.016 * cos(x * 44.0 + t * 8.2);
            float arch = 0.045 * (1.0 - pow(abs(x - 0.5) * 2.0, 1.5));
            float leftLead = 0.095 * x;
            baseDist = clamp((1.0 - uv.y) * 0.90 + leftLead + wave - arch, 0.0, 1.0);
        }
    } else {
        // 0: Center Seam (original Notes Paper Cut Ember)
        float distFromSeam = abs(localPos.y);
        float maxHalfH = max(halfSize.y, 4.0);
        baseDist = clamp(distFromSeam / maxHalfH, 0.0, 1.0);
    }

    float seamTerm = baseDist * f.seamWeight;

    float ns1 = max(f.noiseScale, 0.01);
    float ns2 = ns1 * (0.58 / 0.22);
    float n1 = valueNoise(localPos * ns1 + float2(3.1, 7.4));
    float n2 = valueNoise(localPos * ns2 + float2(13.7, 2.9));
    float organic = (n1 * 0.6875 + n2 * 0.3125) * f.organicAmount;

    return clamp(seamTerm + organic, 0.02, 0.94);
}

static inline float3 emberHotColor(constant EmberFrame &f, float core) {
    float t = saturate(core * 1.15);
    if (f.colorMode == 0) {
        // Adaptive: derives luminous flame spectrum from the bubble's accent color
        float3 accent = float3(f.accentR, f.accentG, f.accentB);
        float3 outerCol = mix(accent * 0.74, accent, f.dark > 0.5 ? 0.85 : 0.42);
        float3 midCol = mix(accent, float3(0.55, 0.94, 1.0), 0.28);
        midCol = mix(midCol, float3(1.0, 1.0, 1.0), 0.24);
        float3 coreCol = mix(accent, float3(1.0, 1.0, 1.0), 0.90);
        return t < 0.5 ? mix(outerCol, midCol, t * 2.0) : mix(midCol, coreCol, (t - 0.5) * 2.0);
    } else if (f.colorMode == 1) {
        // Blue Flame: Telegram cobalt -> electric cyan -> incandescent ice-white
        float3 outerCol = float3(0.03, 0.42, 0.98);
        float3 midCol = float3(0.20, 0.82, 1.00);
        float3 coreCol = float3(0.94, 0.99, 1.00);
        return t < 0.5 ? mix(outerCol, midCol, t * 2.0) : mix(midCol, coreCol, (t - 0.5) * 2.0);
    } else if (f.colorMode == 2) {
        // White Gold: restrained warm champagne filament -> pure white
        float3 outerCol = float3(0.74, 0.60, 0.38);
        float3 midCol = float3(0.98, 0.90, 0.72);
        float3 coreCol = float3(1.00, 0.99, 0.96);
        return t < 0.5 ? mix(outerCol, midCol, t * 2.0) : mix(midCol, coreCol, (t - 0.5) * 2.0);
    }
    // 3: Classic orange-red ember
    if (f.style == 1) {
        return mix(float3(0.95, 0.24, 0.01), float3(1.0, 0.86, 0.38), saturate(core * 1.1));
    } else if (f.style == 2) {
        return mix(float3(1.0, 0.38, 0.02), float3(1.0, 0.96, 0.62), saturate(core * 1.15));
    } else if (f.style == 3) {
        return mix(float3(0.85, 0.14, 0.02), float3(1.0, 0.72, 0.22), saturate(core * 1.1));
    } else if (f.style == 4) {
        return mix(float3(1.0, 0.52, 0.06), float3(1.0, 0.99, 0.86), saturate(core * 1.25));
    }
    return mix(float3(1.0, 0.34, 0.02), float3(1.0, 0.90, 0.45), saturate(core * 1.1));
}

static inline float3 emberCharColor(constant EmberFrame &f) {
    if (f.colorMode == 0) {
        float3 accent = float3(f.accentR, f.accentG, f.accentB);
        return mix(float3(0.08, 0.13, 0.20), accent * 0.26, 0.50);
    } else if (f.colorMode == 1) {
        return float3(0.06, 0.13, 0.24);
    } else if (f.colorMode == 2) {
        return float3(0.18, 0.17, 0.16);
    }
    return float3(0.07, 0.04, 0.02);
}

static float4 emberPosition(float2 p, float2 viewport) {
    return float4(p.x / viewport.x * 2.0 - 1.0, 1.0 - p.y / viewport.y * 2.0, 0, 1);
}

static inline float emberBurnProgress(float elapsed, float ignitionDelay, float duration, bool playful) {
    float raw = max(0.0, (elapsed - ignitionDelay) / duration);
    if (!playful) {
        return raw;
    }
    if (raw >= 1.0) {
        return 1.0 + (raw - 1.0);
    }
    // Strong ease-out for responsive exit: immediate punch at ignition, smooth decelerating settle.
    float eased = 1.0 - pow(1.0 - raw, 2.35);
    return raw > 0.0 ? (0.015 + eased * 0.985) : 0.0;
}

static inline float emberSparkIgniteTime(float thresh, float ignitionDelay, float duration, bool playful) {
    if (!playful) {
        return ignitionDelay + duration * thresh;
    }
    float eased = saturate((thresh - 0.015) / 0.985);
    float raw = 1.0 - pow(max(0.0, 1.0 - eased), 1.0 / 2.35);
    return ignitionDelay + duration * raw;
}

vertex EmberVertex voiceEmberVertex(uint vid [[vertex_id]], constant EmberFrame &f [[buffer(0)]]) {
    EmberVertex out;
    out.uv = emberQuad[vid];
    out.position = emberPosition(f.origin + out.uv * f.size, f.viewport);
    out.color = float4(1);
    out.crisp = 0.0;
    return out;
}

fragment float4 voiceEmberFragment(
    EmberVertex in [[stage_in]],
    constant EmberFrame &f [[buffer(0)]],
    texture2d<float> image [[texture(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float4 texel = image.sample(s, in.uv);
    float2 local = (in.uv - 0.5) * f.size;
    float duration = max(f.burnDuration, 0.05);
    float burn = emberBurnProgress(f.elapsed, f.ignitionDelay, duration, f.style == 5);
    float thresh = emberBurnThreshold(in.uv, local, f.size, f);
    float delta = thresh - burn;
    float3 baseRgb = texel.rgb / max(texel.a, 0.001);

    if (f.style == 5) {
        // Playful Telegram Fire: crisp 3-tone cel-shaded graphic flame bands, zero dark soot
        float mask = (burn > 0.001 || thresh < 0.0) ? smoothstep(-0.008, 0.008, delta) : 1.0;
        float bw = max(f.bandWidth, 0.010);
        float rimOn = (burn > 0.001 && thresh >= 0.0) ? smoothstep(-0.008, 0.004, delta) : 0.0;
        float outerMask = rimOn * (1.0 - smoothstep(bw * 2.35, bw * 2.85, delta));
        float midMask = rimOn * (1.0 - smoothstep(bw * 1.40, bw * 1.85, delta));
        float innerMask = rimOn * (1.0 - smoothstep(bw * 0.55, bw * 0.92, delta));

        float3 outerCol = emberHotColor(f, 0.0);
        float3 midCol = emberHotColor(f, 0.52);
        float3 innerCol = emberHotColor(f, 1.0);
        if (f.colorMode == 3) {
            outerCol = float3(1.00, 0.28, 0.06); // vivid Telegram 🔥 red-orange
            midCol = float3(1.00, 0.54, 0.04);   // punchy tangerine
            innerCol = float3(1.00, 0.89, 0.24); // sunny yellow tip
        }

        float3 col = baseRgb;
        col = mix(col, outerCol, outerMask * saturate(f.glowIntensity));
        col = mix(col, midCol, midMask * saturate(f.glowIntensity));
        col = mix(col, innerCol, innerMask * saturate(f.glowIntensity));
        float alpha = texel.a * mask;
        return float4(col * alpha, alpha);
    }

    float mask = burn > 0.001 ? smoothstep(-0.010, 0.010, delta) : 1.0;
    float bw = max(f.bandWidth, 0.003);
    float cw = max(f.coreWidth, 0.0015);
    // Keep the ember & char tightly localized to the cut contour so unburned bubble content stays 100% crisp.
    float rimActive = burn > 0.001 ? smoothstep(-0.010, 0.004, delta) : 0.0;
    float band = burn > 0.001 ? exp(-pow((delta - 0.006) / bw, 2.0)) * rimActive : 0.0;
    float core = burn > 0.001 ? exp(-pow((delta - 0.002) / cw, 2.0)) * rimActive : 0.0;
    float charBand = burn > 0.001 ? exp(-pow((delta - bw * 1.45) / max(bw * 0.70, 0.003), 2.0)) * rimActive : 0.0;
    float3 charred = mix(baseRgb, emberCharColor(f), charBand * f.charStrength);
    float3 hot = emberHotColor(f, core);
    float alpha = texel.a * mask;
    return float4(mix(charred, hot, saturate(band * f.glowIntensity)) * alpha, alpha);
}

vertex EmberVertex voiceEmberSparkVertex(
    uint vid [[vertex_id]],
    uint pid [[instance_id]],
    constant EmberFrame &f [[buffer(0)]],
    texture2d<float> image [[texture(0)]]
) {
    constexpr sampler s(filter::linear, address::clamp_to_edge);
    float seed = hash21(float2(pid, 17));
    float2 uv = float2(hash21(float2(pid, 31)), hash21(float2(pid, 73)));
    float2 local = (uv - 0.5) * f.size;
    float duration = max(f.burnDuration, 0.05);
    float thresh = emberBurnThreshold(uv, local, f.size, f);
    bool playful = (f.style == 5);
    float age = f.elapsed - emberSparkIgniteTime(thresh, f.ignitionDelay, duration, playful);
    bool smoke = !playful && (pid % 4 == 0);
    float life = max(smoke ? f.smokeLife : f.sparkLife, 0.05);
    float t = saturate(age / life);
    float drag = (1.0 - exp(-max(age, 0.0) * 1.5)) / 1.5;
    float sway = sin(age * (smoke ? 3.2 : (playful ? 8.5 : 7.0)) + seed * 17.0) * (f.swayAmplitude + seed * f.swayAmplitude * 1.2) * smoothstep(0.0, 0.25, age);

    float2 burstOffset = float2(0.0);
    if (f.style == 4) {
        // Flash Detonation pushes sparks outward radially from play button
        float2 dir = normalize(uv - float2(0.16, 0.50) + float2(0.0001, 0.0));
        burstOffset = dir * (18.0 + seed * 42.0) * drag;
    } else if (f.style == 3) {
        // Edge Collapse pulls sparks gently inward as they rise
        float2 dir = normalize(float2(0.5, 0.5) - uv + float2(0.0001, 0.0));
        burstOffset = dir * (6.0 + seed * 14.0) * drag;
    } else if (playful && f.burnOrigin == 6) {
        // Subtle radial burst outward from the fire emoji center combined with upward buoyancy
        float aspect = max(f.size.x, 1.0) / max(f.size.y, 1.0);
        float2 centerUV = float2(min(0.35, 36.0 / max(f.size.x, 60.0)), 0.50);
        float2 deltaUV = (uv - centerUV) * float2(aspect, 1.0);
        float len = length(deltaUV);
        float2 dir = len > 0.001 ? (deltaUV / len) : float2(cos(seed * 6.283), sin(seed * 6.283));
        burstOffset = dir * (10.0 + seed * 18.0) * drag;
    }

    float2 center = f.origin + uv * f.size + burstOffset + float2(
        sway + (seed - 0.5) * f.spread * drag,
        -(f.riseSpeed + seed * f.riseSpeed * 1.29) * drag - (playful ? 22.0 : 14.0) * age * age
    );

    float2 radiusVec;
    float alpha;
    if (playful) {
        // Bouncy spring pop-in -> crisp shrink-out teardrop droplets
        float popScale = t < 0.18
            ? mix(0.25, 1.22, smoothstep(0.0, 0.18, t))
            : mix(1.22, 0.0, pow((t - 0.18) / 0.82, 0.85));
        float r = max(f.sparkSize, 0.5) * (0.75 + seed * 0.85) * popScale;
        radiusVec = float2(r, r * 1.24);
        alpha = image.sample(s, uv).a * smoothstep(0.0, 0.05, t) * smoothstep(1.0, 0.82, t);
    } else {
        float r = smoke ? mix(max(f.smokeSize * 0.28, 1.5), f.smokeSize, pow(t, 0.75))
                        : mix(f.sparkSize, max(f.sparkSize * 0.28, 0.25), t);
        radiusVec = float2(r, r);
        alpha = image.sample(s, uv).a * smoothstep(0.0, 0.04, t) * pow(1.0 - t, 1.25);
    }

    float3 sparkStart;
    float3 sparkEnd;
    float3 smokeCol;
    if (f.colorMode == 0) {
        float3 accent = float3(f.accentR, f.accentG, f.accentB);
        sparkStart = mix(accent, float3(1.0, 1.0, 1.0), 0.78);
        sparkEnd = mix(accent * 0.85, accent, f.dark > 0.5 ? 0.9 : 0.6);
        smokeCol = f.dark > 0.5 ? mix(float3(0.55, 0.62, 0.70), accent, 0.20)
                                : mix(float3(0.26, 0.33, 0.42), accent, 0.22);
    } else if (f.colorMode == 1) {
        sparkStart = float3(0.88, 0.98, 1.00);
        sparkEnd = float3(0.06, 0.54, 1.00);
        smokeCol = f.dark > 0.5 ? float3(0.55, 0.65, 0.78) : float3(0.22, 0.34, 0.48);
    } else if (f.colorMode == 2) {
        sparkStart = float3(1.00, 0.99, 0.94);
        sparkEnd = float3(0.80, 0.66, 0.42);
        smokeCol = f.dark > 0.5 ? float3(0.62, 0.60, 0.58) : float3(0.32, 0.31, 0.30);
    } else {
        sparkStart = (f.style == 4) ? float3(1.0, 0.98, 0.80) : float3(1.0, 0.88, 0.42);
        sparkEnd = (f.style == 3) ? float3(0.85, 0.14, 0.02) : float3(1.0, 0.36, 0.04);
        smokeCol = f.dark > 0.5 ? float3(0.55, 0.52, 0.50) : float3(0.24, 0.22, 0.21);
    }
    float3 color;
    if (playful && f.colorMode == 3) {
        // Vibrant 3-color Telegram 🔥 graphic droplet palette
        int bucket = int(pid % 3);
        color = (bucket == 0) ? float3(1.00, 0.88, 0.24)
              : (bucket == 1) ? float3(1.00, 0.54, 0.05)
                              : float3(1.00, 0.29, 0.07);
    } else if (playful) {
        int bucket = int(pid % 3);
        color = (bucket == 0) ? sparkStart
              : (bucket == 1) ? mix(sparkStart, sparkEnd, 0.5)
                              : sparkEnd;
    } else {
        color = mix(sparkStart, sparkEnd, min(1.0, t / 0.45));
    }
    if (smoke) {
        color = smokeCol;
        alpha *= f.smokeOpacity;
    }
    EmberVertex out;
    out.uv = emberQuad[vid] * 2.0 - 1.0;
    out.position = emberPosition(center + out.uv * radiusVec, f.viewport);
    out.color = float4(color, alpha);
    out.crisp = playful ? 1.0 : 0.0;
    if (thresh < 0.0 || age <= 0.0 || age >= life) out.position = float4(-2, -2, 0, 1);
    return out;
}

fragment float4 voiceEmberSparkFragment(EmberVertex in [[stage_in]]) {
    if (in.crisp > 0.5) {
        // Crisp anti-aliased cartoon flame teardrop SDF
        float2 p = in.uv;
        p.x *= mix(0.92, 1.48, saturate((-p.y + 0.25) * 0.65));
        float d = length(p);
        float shape = smoothstep(0.96, 0.70, d);
        float alpha = in.color.a * shape;
        return float4(in.color.rgb * alpha, alpha);
    }
    float alpha = in.color.a * exp(-dot(in.uv, in.uv) * 4.2);
    return float4(in.color.rgb * alpha, alpha);
}
