// Realsky — Metal Shading Language source for the sky renderer.
// Compiled at runtime with `device.makeLibrary(source:options:)` (no Xcode / metal CLI needed).

enum SkyShaderSource {
    static let code: String = #"""
#include <metal_stdlib>
using namespace metal;

constant float PI_F  = 3.14159265358979;
constant float DEG_F = 0.0174532925199433;

// ---------------------------------------------------------------- uniforms

struct BGU {
    float4 view;      // canvasRect x, y, w, h (normalized, origin bottom-left)
    float4 px;        // view px w, h, canvas px per deg (x), canvas px per deg (y)
    float4 facing;    // facing azimuth, hemisphere sign, pxScale, azimuth span (deg)
    float4 sun;       // alt, az (rad), glow, disc radius (deg)
    float4 sunColor;  // rgb, disc intensity
    float4 moon;      // alt, az (rad), illumination, disc radius (deg)
    float4 moonLight; // bright-limb dir x, y (screen), cos i, sin i
    float4 moonColor; // rgb, opacity
    float4 gc;        // galactic center xyz, milky way strength
    float4 gnp;       // galactic north pole xyz, moon halo strength
    float4 expo;      // sun key, moon key, sun floor, moon floor
    float4 night;     // nightness, nightDim, city lights, moon disc brightness
    float4 grade0;    // saturation, contrast, lift, exposure bias
    float4 grade1;    // tint rgb, mono amount
    float4 grade2;    // periwinkle, warm boost, sun-up glow factor, twilight saturation
    float4 horizon;   // style A, style B, mix, day depth
    float4 weather0;  // low, mid, high cloud, total cover
    float4 weather1;  // precipitation 0..1, snow, fog, cloud time (s)
};

struct OVU {
    float4 view;      // canvasRect
    float4 px;        // view px w, h, canvas px per deg x, y
    float4 facing;    // facing azimuth, hemisphere, pxScale, time
    float4 stars;     // limit magnitude, brightness, twinkle amount, interpolation t
    float4 moon;      // moon canvas x, y, disc radius (deg), planet opacity
    float4 horizon;   // style A, style B, mix, constellation opacity
    float4 grade;     // saturation, mono, planet brightness, 0
    float4 metA;      // meteor head xy, tail xy (view px, y up)
    float4 metP;      // meteor alpha, 0, width px, 0
    float4 weather0;
    float4 weather1;
    float4 sunInfo;   // sun alt, az, precipitation brightness, azimuth span (deg)
};

struct LUTU {
    float4 p;         // sun altitude (rad), output scale, lut width, lut height
};

// ---------------------------------------------------------------- helpers

inline float wrapPi(float a) { return a - 2.0 * PI_F * floor((a + PI_F) / (2.0 * PI_F)); }
inline float luma(float3 c) { return dot(c, float3(0.2126, 0.7152, 0.0722)); }

inline float hash11(float p) { p = fract(p * 0.1031); p *= p + 33.33; p *= p + p; return fract(p); }
inline float hash21(float2 p) {
    float3 p3 = fract(float3(p.x, p.y, p.x) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
inline float hash31(float3 p) {
    p = fract(p * 0.1031);
    p += dot(p, p.zyx + 31.32);
    return fract((p.x + p.y) * p.z);
}
inline float noise1(float x) {
    float i = floor(x); float f = x - i;
    float u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    return mix(hash11(i), hash11(i + 1.0), u);
}
inline float noise2(float2 x) {
    float2 i = floor(x); float2 f = x - i;
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i), b = hash21(i + float2(1, 0)), c = hash21(i + float2(0, 1)), d = hash21(i + float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
inline float noise3(float3 x) {
    float3 i = floor(x); float3 f = x - i;
    float3 u = f * f * (3.0 - 2.0 * f);
    float n000 = hash31(i), n100 = hash31(i + float3(1,0,0)), n010 = hash31(i + float3(0,1,0)), n110 = hash31(i + float3(1,1,0));
    float n001 = hash31(i + float3(0,0,1)), n101 = hash31(i + float3(1,0,1)), n011 = hash31(i + float3(0,1,1)), n111 = hash31(i + float3(1,1,1));
    return mix(mix(mix(n000, n100, u.x), mix(n010, n110, u.x), u.y),
               mix(mix(n001, n101, u.x), mix(n011, n111, u.x), u.y), u.z);
}
float fbm1(float x, int oct) {
    float s = 0.0, a = 0.5, n = 0.0;
    for (int i = 0; i < oct; i++) { s += a * noise1(x); n += a; x = x * 2.03 + 17.1; a *= 0.5; }
    return s / n;
}
float ridge1(float x, int oct) {
    float s = 0.0, a = 0.5, n = 0.0;
    for (int i = 0; i < oct; i++) {
        float v = 1.0 - abs(2.0 * noise1(x) - 1.0);
        s += a * v * v; n += a; x = x * 2.11 + 3.7; a *= 0.40;
    }
    return s / n;
}
float fbm2(float2 p, int oct) {
    float s = 0.0, a = 0.5, n = 0.0;
    for (int i = 0; i < oct; i++) { s += a * noise2(p); n += a; p = p * 2.03 + float2(5.2, 1.3); a *= 0.5; }
    return s / n;
}
float fbm3(float3 p, int oct) {
    float s = 0.0, a = 0.5, n = 0.0;
    for (int i = 0; i < oct; i++) { s += a * noise3(p); n += a; p = p * 2.02 + float3(1.7, 9.2, 3.1); a *= 0.5; }
    return s / n;
}
inline float ign(float2 p) { return fract(52.9829189 * fract(dot(p, float2(0.06711056, 0.00583715)))); }

inline float3 linearToSrgb(float3 c) {
    c = clamp(c, 0.0, 1.0);
    float3 lo = c * 12.92;
    float3 hi = 1.055 * pow(c, float3(1.0 / 2.4)) - 0.055;
    return select(hi, lo, c <= 0.0031308);
}

inline float2 projectCanvas(float alt, float az, float facingAz, float spanDeg) {
    return float2(0.5 + wrapPi(az - facingAz) / (spanDeg * DEG_F), (alt / DEG_F + 8.0) / 83.0);
}

inline float airmass(float altDeg) {
    float h = max(altDeg, -0.8);
    return 1.0 / (sin(h * DEG_F) + 0.50572 * pow(h + 6.07995, -1.6364));
}

// ---------------------------------------------------------------- fullscreen triangle

struct FSOut { float4 pos [[position]]; };

vertex FSOut fs_vert(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    FSOut o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return o;
}

// ---------------------------------------------------------------- atmosphere LUT (single scattering + ms approx)

constant float RG = 6360.0;
constant float RT = 6460.0;
constant float3 BETA_R = float3(5.802e-3, 13.558e-3, 33.1e-3);
constant float BETA_MS = 4.0e-3;
constant float BETA_ME = 4.5e-3;
constant float3 BETA_O = float3(0.650e-3, 1.881e-3, 0.085e-3);

inline float3 atmoDensity(float h) {
    h = max(h, 0.0);
    return float3(exp(-h / 8.0), exp(-h / 1.25), max(0.0, 1.0 - abs(h - 25.0) / 15.0));
}
inline float3 atmoExtinction(float3 d) { return BETA_R * d.x + BETA_ME * d.y + BETA_O * d.z; }

inline float sphereExit(float3 o, float3 dir, float R) {
    float b = dot(o, dir);
    float c = dot(o, o) - R * R;
    float disc = b * b - c;
    if (disc < 0.0) return 0.0;
    return -b + sqrt(disc);
}

float3 sunTransmittance(float3 p, float3 s) {
    float ps = dot(p, s);
    float rmin = (ps < 0.0) ? length(p - ps * s) : length(p);
    float shadow = smoothstep(-8.0, 14.0, rmin - RG);
    if (shadow <= 0.0) return float3(0.0);
    float tmax = sphereExit(p, s, RT);
    const int N = 20;
    float3 od = float3(0.0);
    float tprev = 0.0;
    for (int i = 0; i < N; i++) {
        float f = float(i + 1) / float(N);
        float t1 = tmax * f * f;
        float dt = t1 - tprev;
        float3 q = p + s * (tprev + 0.5 * dt);
        tprev = t1;
        od += atmoExtinction(atmoDensity(length(q) - RG)) * dt;
    }
    return exp(-od) * shadow;
}

fragment float4 lut_frag(FSOut in [[stage_in]], constant LUTU& U [[buffer(0)]]) {
    float u = in.pos.x / U.p.z;
    float v = in.pos.y / U.p.w;
    float alt = v * v * (0.5 * PI_F);
    float raz = u * PI_F;
    float3 vd = float3(cos(alt) * sin(raz), cos(alt) * cos(raz), sin(alt));
    float sa = U.p.x;
    float3 s = float3(0.0, cos(sa), sin(sa));
    float3 o = float3(0.0, 0.0, RG + 0.25);
    float tmax = sphereExit(o, vd, RT);
    float mu = dot(vd, s);
    float pr = 3.0 / (16.0 * PI_F) * (1.0 + mu * mu);
    const float g = 0.74;
    float pm = 3.0 / (8.0 * PI_F) * ((1.0 - g * g) * (1.0 + mu * mu)) / ((2.0 + g * g) * pow(1.0 + g * g - 2.0 * g * mu, 1.5));
    const int N = 64;
    float3 L = float3(0.0), od = float3(0.0);
    float tprev = 0.0;
    for (int i = 0; i < N; i++) {
        float f = float(i + 1) / float(N);
        float t1 = tmax * f * f;
        float dt = t1 - tprev;
        float tm = tprev + 0.5 * dt;
        tprev = t1;
        float3 p = o + vd * tm;
        float r = length(p);
        float3 d = atmoDensity(r - RG);
        float3 ext = atmoExtinction(d);
        float3 Tv = exp(-(od + ext * 0.5 * dt));
        od += ext * dt;
        float3 Ts = sunTransmittance(p, s);
        float mus = dot(p / r, s);
        float3 sR = BETA_R * d.x;
        float sM = BETA_MS * d.y;
        // cheap multiple-scattering term: isotropic, bluish, decays through twilight
        float ms = 0.55 * smoothstep(-0.22, 0.30, mus) * (0.35 + 0.65 * smoothstep(-0.05, 0.5, mus));
        // inside the Earth's shadow the multiple-scattered light is weaker too (very soft edge,
        // so the shadow/Belt-of-Venus boundary never reads as a hard line)
        float ps = dot(p, s);
        float rmin = (ps < 0.0) ? length(p - ps * s) : r;
        ms *= mix(0.05, 1.0, smoothstep(-80.0, 30.0, rmin - RG));
        float3 msCol = float3(0.84, 0.86, 1.0);
        float3 inS = Ts * (sR * pr + sM * pm * 0.7) + (sR + sM) * msCol * ms / (4.0 * PI_F);
        L += Tv * inS * dt;
    }
    return float4(L * U.p.y, 1.0);
}

// ---------------------------------------------------------------- sky helpers

inline float3 lutSample(texture2d<float> lut, float alt, float relAz) {
    constexpr sampler ls(filter::linear, address::clamp_to_edge);
    float v = sqrt(clamp(alt / (0.5 * PI_F), 0.0, 1.0));
    float u = clamp(abs(wrapPi(relAz)) / PI_F, 0.0, 1.0);
    return lut.sample(ls, float2(u, v)).rgb;
}

struct SkyCtx {
    float expS; float expM; float sunAz; float moonAz; float cityGlow;
};

float3 skyRadiance(texture2d<float> sl, texture2d<float> ml, float alt, float az, SkyCtx k) {
    float a = max(alt, 0.0);
    float3 c = lutSample(sl, a, az - k.sunAz) * k.expS;
    float3 mc = lutSample(ml, max(a, 7.0 * DEG_F), az - k.moonAz) * k.expM;
    c += mix(mc, luma(mc) * float3(0.55, 0.78, 1.45), 0.55);
    float h = a / (0.5 * PI_F);
    float3 zen = float3(0.0016, 0.0029, 0.0090);
    float3 hor = float3(0.0058, 0.0086, 0.0205);
    c += mix(hor, zen, pow(h, 0.42));
    c += float3(1.0, 0.60, 0.34) * k.cityGlow * exp(-a / (6.0 * DEG_F));
    return c;
}

// soft highlight limiter for the scattered sky so the sun disc keeps its punch
inline float3 skyLimit(float3 c) {
    float L = luma(c);
    if (L <= 0.45) return c;
    float Lm = 0.45 + 0.55 * (1.0 - exp(-(L - 0.45) / 0.55));
    return c * (Lm / L);
}

float3 milkyWay(float3 d, float3 gc, float3 gnp) {
    float3 gy = normalize(cross(gnp, gc));
    float3 g = float3(dot(d, gc), dot(d, gy), dot(d, gnp));
    float b = asin(clamp(g.z, -1.0, 1.0));
    float l = atan2(g.y, g.x);
    float cl = 0.5 + 0.5 * cos(l);
    float width = 0.085 + 0.075 * cl;
    float band = exp(-(b * b) / (width * width));
    float halo = exp(-(b * b) / (3.0 * width * width)) * 0.18;
    float bulge = exp(-(l * l) / (0.30 * 0.30) - (b * b) / (0.15 * 0.15));
    if (band + halo + bulge < 0.004) return float3(0.0);   // far from the band: skip the noise
    float3 ga = float3(g.x * 5.0, g.y * 5.0, g.z * 13.0);          // structures stretched along the plane
    float clumps = fbm3(ga, 4);
    float fine = fbm3(g * 38.0 + 3.0, 2);
    // a luminous band: bright soft core, wide glow, gentle star-cloud texture
    float ridge = exp(-(b * b) / (0.30 * width * width));
    float along = 0.40 + 0.60 * pow(cl, 1.3);
    float intensity = (band * 0.85 + ridge * 0.55 + halo * 1.6) * along * (0.78 + 0.44 * clumps) + bulge * 0.70;
    intensity *= 0.88 + 0.24 * fine;
    // fine dark dust lanes, only inside the bright core
    float lane = fbm3(float3(g.x * 13.0, g.y * 13.0, g.z * 34.0) + float3(4.1, 1.3, 7.7), 3);
    float rift = exp(-pow((b - 0.012) / 0.028, 2.0)) * smoothstep(-0.25, 0.05, l) * smoothstep(1.55, 1.05, l);
    float dust = smoothstep(0.60, 0.80, lane) * ridge;
    intensity *= 1.0 - 0.30 * clamp(dust + rift * (0.3 + 0.5 * lane), 0.0, 1.0);
    float3 cool = float3(0.68, 0.80, 1.0);
    float3 warm = float3(1.0, 0.93, 0.84);
    return mix(cool, warm, clamp(bulge * 1.1 + 0.12 * cl * cl, 0.0, 1.0)) * intensity;
}

float mare(float2 p, float2 c, float2 r) { return smoothstep(1.15, 0.45, length((p - c) / r)); }

float moonAlbedo(float2 p) {
    float m = 0.0;
    m += mare(p, float2(-0.55, 0.10), float2(0.30, 0.45));  // Oceanus Procellarum
    m += mare(p, float2(-0.30, 0.43), float2(0.25, 0.21));  // Imbrium
    m += mare(p, float2( 0.17, 0.42), float2(0.15, 0.13));  // Serenitatis
    m += mare(p, float2( 0.33, 0.14), float2(0.19, 0.15));  // Tranquillitatis
    m += mare(p, float2( 0.67, 0.30), float2(0.10, 0.09));  // Crisium
    m += mare(p, float2( 0.55, -0.10), float2(0.11, 0.14)); // Fecunditatis
    m += mare(p, float2( 0.36, -0.27), float2(0.08, 0.08)); // Nectaris
    m += mare(p, float2(-0.17, -0.30), float2(0.15, 0.12)); // Nubium
    m += mare(p, float2(-0.47, -0.38), float2(0.08, 0.08)); // Humorum
    m += mare(p, float2( 0.02, 0.64), float2(0.28, 0.06));  // Frigoris
    float n = fbm2(p * 3.5 + 7.0, 4);
    m = clamp(m * (0.65 + 0.7 * n), 0.0, 1.0);
    float craters = fbm2(p * 15.0 + 2.0, 3);
    float alb = 1.0 - 0.40 * m;
    alb *= 0.90 + 0.16 * craters;
    float2 ty = p - float2(-0.12, -0.70);
    alb += 0.22 * exp(-dot(ty, ty) / 0.0025);
    return alb;
}

// ---------------------------------------------------------------- clouds

constant float2 CLOUD_WIND = float2(0.00022, 0.00009);   // cloud-plane units per second (very slow drift)

// deck: 0…1 how close total cover is to overcast (adds a continuous stratus deck to the low layer)
// lod 1 = fewer octaves (self-shadow probe)
float cloudDensity(int layer, float2 p, float cov, float deck, int lod) {
    if (layer == 0) {            // low: soft cumulus / stratus
        float2 q = p * 0.55;
        float2 w = float2(fbm2(q + 3.1, 3 - lod), fbm2(q + 7.7, 3 - lod));
        float n = fbm2(q + (w - 0.5) * 1.1, 5 - 2 * lod);
        float thr = mix(0.70, 0.12, cov);
        return max(smoothstep(thr, thr + 0.30, n), deck * min(1.0, 0.92 + 0.25 * n));
    }
    if (layer == 1) {            // mid: altocumulus patches
        float n = fbm2(p * 1.6 + 17.0, 4 - lod);
        float big = noise2(p * 0.45 + 11.0);
        n *= 0.55 + 0.65 * big;
        float thr = mix(0.64, 0.18, cov);
        return smoothstep(thr, thr + 0.18, n) * 0.90;
    }
    // high: cirrus wisps, stretched along a fixed wind direction
    float2 r = float2(p.x * 0.9553 - p.y * 0.2955, p.x * 0.2955 + p.y * 0.9553);
    float2 q = float2(r.x * 0.45, r.y * 1.5);
    float2 wq = float2(fbm2(q * 0.7 + 1.7, 3 - lod), fbm2(q * 0.7 + 8.3, 3 - lod));
    q += (wq - 0.5) * 2.2;
    float n = fbm2(q, 4 - lod) * 0.75 + fbm2(float2(q.x * 0.5, q.y * 4.0) + 5.0, 2) * 0.35;
    float thr = mix(0.82, 0.45, cov);
    return smoothstep(thr, thr + 0.22, n) * 0.55;
}

inline float cloudHeight(int layer) { return (layer == 0) ? 1.0 : ((layer == 1) ? 2.6 : 7.0); }

// Cloud texture space: (arc length along the horizon circle, ground distance) on a flat cloud
// deck. Locally this matches the plane's own metric (so shapes shrink toward the horizon with
// perspective) but never swirls around the zenith; the horizontal radius is clamped so clouds
// near the top of the screen are not smeared sideways.
inline float2 cloudPlane(float alt, float az, int layer, float t, float az0) {
    float H = cloudHeight(layer);
    float D = H / max(tan(alt), 0.035);
    float Dh = sqrt(D * D + 0.6 * H * H);
    return float2(wrapPi(az - az0) * Dh, D) + CLOUD_WIND * t * (1.0 + 0.5 * float(layer));
}

// density with the far field merged into a soft horizon bank
inline float deckAmount(float total) { return smoothstep(0.75, 0.95, total); }

float cloudLayerAt(int layer, float alt, float altDeg, float az, float az0, float cov, float deck, float t, thread float2 &p) {
    p = cloudPlane(max(alt, 0.004), az, layer, t, az0);
    float hb = smoothstep(1.0, 9.0, altDeg);
    float d = (hb > 0.0) ? cloudDensity(layer, p, cov, deck, 0) : 0.0;
    d = mix(max(cov * 0.72, deck), d, hb);
    return d * max(smoothstep(-6.0, 1.0, altDeg), deck);
}

inline float layerOpacity(int layer) { return (layer == 0) ? 0.96 : ((layer == 1) ? 0.85 : 0.55); }

// total cloud opacity in a direction (used to hide stars)
float cloudOpacity(float alt, float az, float az0, float4 w0, float t) {
    float a = 0.0;
    float altDeg = alt / DEG_F;
    float deck = deckAmount(w0.w);
    for (int layer = 0; layer < 3 && a < 0.99; layer++) {
        float cov = w0[layer];
        float dk = (layer == 0) ? deck : 0.0;
        if (cov < 0.01 && dk < 0.01) continue;
        float2 p;
        float d = cloudLayerAt(layer, alt, altDeg, az, az0, cov, dk, t, p);
        a = 1.0 - (1.0 - a) * (1.0 - d * mix(layerOpacity(layer), 1.0, dk));
    }
    return a;
}

// ---------------------------------------------------------------- landscape

float hillsLayer(float u, int i) {
    if (i == 0) return 0.10 + 2.2 * fbm1(u / 21.0 + 11.3, 4);
    if (i == 1) return -1.7 + 2.9 * fbm1(u / 14.0 + 47.9, 4);
    return -3.9 + 3.4 * fbm1(u / 10.0 + 83.1, 4);
}
float mountainsLayer(float u, int i) {
    if (i == 0) return -0.5 + 4.4 * ridge1(u / 17.0 + 5.7, 4);
    if (i == 1) return -1.5 + 3.2 * ridge1(u / 11.0 + 21.4, 4);
    return -3.8 + 3.0 * fbm1(u / 8.0 + 63.2, 4);
}

float cityLayerH(float u, int layer, thread float &id, thread float &cellX, thread float &cw) {
    cw = (layer == 0) ? 0.62 : 1.04;
    float uu = u + ((layer == 0) ? 37.3 : 0.0);
    float i = floor(uu / cw);
    id = i + ((layer == 0) ? 5000.0 : 0.0);
    cellX = uu / cw - i;
    float h = hash11(id * 1.731 + 0.37);
    float env = smoothstep(0.25, 0.75, fbm1(u / 24.0 + 3.3, 3));
    float H;
    if (layer == 0) H = -0.6 + (0.5 + 1.5 * env) * (0.30 + 0.70 * h);
    else            H = -3.0 + (1.2 + 2.6 * env) * (0.20 + 0.80 * h * h);
    if (hash11(id * 3.17 + 1.1) > 0.86) H += ((layer == 0) ? 0.6 : 1.1) * (0.3 + env);
    float inset = 0.04 + 0.10 * hash11(id * 7.7 + 0.2);
    if (cellX < inset || cellX > 1.0 - inset * 0.5) H = min(H, (layer == 0) ? -0.2 : -2.0);
    if (hash11(id * 5.3 + 2.0) < 0.07) H = (layer == 0) ? -0.5 : -2.8;
    return H;
}

float windowLight(float altDeg, float H, float id, float cellX, float cw, float lights) {
    float below = H - altDeg;
    if (below < 0.14 || lights <= 0.0) return 0.0;
    float ncol = max(2.0, floor(cw / 0.21));
    float cx = cellX * ncol;
    float col = floor(cx); float fx = cx - col;
    float ry = below / 0.30;
    float row = floor(ry); float fy = ry - row;
    float mx = smoothstep(0.18, 0.34, fx) * smoothstep(0.82, 0.66, fx);
    float my = smoothstep(0.22, 0.36, fy) * smoothstep(0.80, 0.66, fy);
    float occupancy = 0.03 + 0.30 * pow(hash11(id * 9.1 + 0.3), 2.0);
    occupancy *= 0.45 + 0.55 * smoothstep(-6.5, -2.5, altDeg);   // calmer near the bottom (Dock area)
    float r = hash21(float2(col + id * 13.0, row + id * 0.37));
    float on = step(r, lights * occupancy);
    return mx * my * on * (0.45 + 0.55 * hash21(float2(row * 1.3, col + id * 2.1)));
}

float silhouetteTop(float u, int style) {
    if (style == 1) return max(hillsLayer(u, 0), max(hillsLayer(u, 1), hillsLayer(u, 2)));
    if (style == 2) return max(mountainsLayer(u, 0), max(mountainsLayer(u, 1), mountainsLayer(u, 2)));
    if (style == 4) {
        float id, cx, cw;
        float a = cityLayerH(u, 0, id, cx, cw);
        float b = cityLayerH(u, 1, id, cx, cw);
        return max(a, b);
    }
    if (style == 3) return -0.08;
    return 0.0;
}

struct LandCtx {
    float3 haze;     // sky just above the horizon (this azimuth)
    float3 amb;      // sky higher up (ambient tint)
    float3 glitCol;  // glitter light colour * strength
    float glitU;     // glitter source x (landscape units, deg)
    float glitAlt;   // source altitude (deg)
    float lights;    // window lit fraction
    float lightsVis; // window brightness
    float pxX; float pxY;
};

float4 landLayers(int style, float u, float altDeg, LandCtx L) {
    float3 acc = float3(0.0); float cov = 0.0;
    for (int i = 0; i < 3; i++) {
        float h = (style == 1) ? hillsLayer(u, i) : mountainsLayer(u, i);
        float a = clamp((h - altDeg) * L.pxY + 0.5, 0.0, 1.0);
        if (a > 0.0) {
            float depth = (i == 0) ? 0.42 : ((i == 1) ? 0.68 : 0.90);
            float below = h - altDeg;
            float3 dark = L.amb * 0.085 + L.haze * 0.035;
            float3 lc = mix(L.haze * 0.93, dark, depth);
            // valley mist: lower parts of the farther ridges fade into haze
            lc = mix(lc, L.haze * 0.9, (1.0 - depth) * 0.35 * smoothstep(0.2, 2.5, below));
            lc *= 1.0 - 0.20 * depth * smoothstep(0.0, 5.0, below);
            acc = lc * a + acc * (1.0 - a);
            cov = a + cov * (1.0 - a);
        }
    }
    return float4(acc, cov);
}

float4 landCity(float u, float altDeg, LandCtx L) {
    float3 acc = float3(0.0); float cov = 0.0;
    const int SS = 4;
    float du = 1.0 / L.pxX;
    for (int layer = 0; layer < 2; layer++) {
        float3 lacc = float3(0.0); float lcov = 0.0;
        for (int s = 0; s < SS; s++) {
            float us = u + du * ((float(s) + 0.5) / float(SS) - 0.5);
            float id, cx, cw;
            float H = cityLayerH(us, layer, id, cx, cw);
            float a = clamp((H - altDeg) * L.pxY + 0.5, 0.0, 1.0);
            float depth = (layer == 0) ? 0.58 : 0.90;
            float3 dark = L.amb * 0.075 + L.haze * 0.03;
            float3 bc = mix(L.haze * 0.92, dark, depth);
            float w = windowLight(altDeg, H, id, cx, cw, L.lights);
            float3 wc = mix(float3(1.0, 0.66, 0.36), float3(0.78, 0.86, 1.0), step(0.83, hash11(id * 2.3 + 0.1)));
            bc += wc * w * ((layer == 0) ? 0.28 : 0.60) * L.lightsVis;
            lacc += bc * a; lcov += a;
        }
        lacc /= float(SS); lcov /= float(SS);
        acc = lacc + acc * (1.0 - lcov);
        cov = lcov + cov * (1.0 - lcov);
    }
    return float4(acc, cov);
}

float4 landSea(float u, float altDeg, float az, LandCtx L, texture2d<float> sl, texture2d<float> ml, SkyCtx k) {
    const float horizonAlt = -0.08;
    float cov = clamp((horizonAlt - altDeg) * L.pxY + 0.5, 0.0, 1.0);
    if (cov <= 0.0) return float4(0.0);
    float depth = max(horizonAlt - altDeg, 0.0);
    float dT = clamp(depth / 8.0, 0.0, 1.0);
    float Z = 1.0 / (depth + 0.05);
    // perspective waves, faded where they would alias near the horizon
    float2 wp = float2(u * Z * 0.35, Z * 2.4);
    float wv = fbm2(wp, 3) * 2.0 - 1.0;
    float waveAmp = smoothstep(0.05, 0.9, depth);
    float altR = depth * 1.05 + 0.25 + wv * waveAmp * (0.25 + depth * 0.35);
    float3 refl = skyRadiance(sl, ml, max(altR, 0.0) * DEG_F, az, k);
    float g = depth * DEG_F;
    float F = 0.02 + 0.98 * pow(1.0 - sin(g + 0.004), 5.0);
    float3 body = L.amb * 0.04 + L.haze * 0.02;
    float3 c = mix(body, refl * 0.78, F);
    c *= 1.0 - 0.25 * smoothstep(0.0, 6.0, depth);
    c *= 1.0 + 0.10 * wv * waveAmp;
    // glitter path under the sun / moon
    float dx = u - L.glitU;
    float width = (0.30 + 3.0 * dT) * (0.55 + max(L.glitAlt, 0.0) / 9.0);
    float core = exp(-dx * dx / (width * width));
    float sp = noise2(float2(u * Z * 1.7, Z * 11.0));
    float aaF = smoothstep(0.03, 0.5, depth);
    float sparkle = mix(1.0, pow(sp, 5.0) * 7.0, aaF);
    float glit = core * (0.30 + 0.70 * sparkle) * (1.0 - 0.6 * dT);
    c += L.glitCol * glit;
    return float4(c * cov, cov);
}

float4 landscapeFor(int style, float u, float altDeg, float az, LandCtx L, texture2d<float> sl, texture2d<float> ml, SkyCtx k) {
    if (style == 1 || style == 2) return landLayers(style, u, altDeg, L);
    if (style == 3) return landSea(u, altDeg, az, L, sl, ml, k);
    if (style == 4) return landCity(u, altDeg, L);
    return float4(0.0);
}

// ---------------------------------------------------------------- grading

float3 gradeColor(float3 lin, float4 g0, float4 g1, float4 g2) {
    lin = max(lin * g0.w, 0.0);
    // hue-preserving tone curve on luminance, then roll overexposed colours toward white
    float L = luma(lin);
    float Lc = (L > 0.8) ? 0.8 + log(1.0 + (L - 0.8) * 1.4) / 1.4 : L;   // gentle highlight compression
    float Lt = 1.0 - exp(-Lc);
    float3 t = lin * (Lt / max(L, 1e-6));
    float m = max(t.r, max(t.g, t.b));
    if (m > 1.0) { t = mix(t / m, float3(1.0), (1.0 - 1.0 / m) * 0.75); }
    t = mix(t, float3(1.0), smoothstep(1.2, 3.4, Lc) * 0.85);   // very bright light (sun core) burns to white
    float3 g = linearToSrgb(t);
    float blueness = clamp((g.b - max(g.r, g.g)) * 2.5, 0.0, 1.0);
    g.r += g2.x * blueness * 0.11 * g.b;
    g.g += g2.x * blueness * 0.02 * g.b;
    float l = luma(g);
    float warmness = clamp((g.r - g.b) * 1.6, 0.0, 1.0);
    float sat = g0.x * (1.0 + g2.y * warmness) * (1.0 + g2.w);
    g = max(mix(float3(l), g, sat), 0.0);
    float3 gc = (g - 0.42) * g0.y + 0.42;
    g = mix(g, gc, smoothstep(0.02, 0.30, l));
    g = g + g0.z * (1.0 - g) * smoothstep(0.0, 0.25, l);
    g *= g1.rgb;
    float3 monoTint = float3(0.90, 0.95, 1.06);
    g = mix(g, luma(g) * monoTint, g1.w);
    return g;
}

// ---------------------------------------------------------------- background pass

fragment float4 bg_frag(FSOut in [[stage_in]], constant BGU& U [[buffer(0)]],
                        texture2d<float> sunLut [[texture(0)]], texture2d<float> moonLut [[texture(1)]]) {
    constexpr sampler ls(filter::linear, address::clamp_to_edge);
    float2 pix = in.pos.xy;
    float2 uv = float2(pix.x / U.px.x, 1.0 - pix.y / U.px.y);
    float2 c = U.view.xy + uv * U.view.zw;
    float span = U.facing.w;                       // azimuth span; landscape units stay canvas-based (200/width)
    float u = c.x * 200.0;
    float az = U.facing.x + (c.x - 0.5) * span * DEG_F;
    float altDeg = -8.0 + c.y * 83.0;
    float alt = altDeg * DEG_F;
    float pxX = U.px.z, pxY = U.px.w;
    float2 canvasPx = float2(U.px.x / U.view.z, U.px.y / U.view.w);

    float sunAlt = U.sun.x, sunAz = U.sun.y;
    float sunAltDeg = sunAlt / DEG_F;
    float moonAlt = U.moon.x, moonAz = U.moon.y;
    float moonAltDeg = moonAlt / DEG_F;

    float refV = 0.5773503;  // sqrt(30/90)
    float3 refS = sunLut.sample(ls, float2(0.5, refV)).rgb;
    float3 refM = moonLut.sample(ls, float2(0.5, refV)).rgb;
    SkyCtx k;
    k.expS = U.expo.x / max(luma(refS), U.expo.z);
    k.expM = U.expo.y / max(luma(refM), U.expo.w);
    k.sunAz = sunAz; k.moonAz = moonAz;
    float styleA = U.horizon.x, styleB = U.horizon.y, hmix = U.horizon.z;
    float cityW = ((styleA == 4.0) ? (1.0 - hmix) : 0.0) + ((styleB == 4.0) ? hmix : 0.0);
    k.cityGlow = cityW * 0.012 * U.night.x;

    float3 col;
    if (altDeg < 0.0) {
        // below the horizon (no landscape): a soft haze that keeps the sky's hue, darkening gently downward
        float d = clamp(-altDeg / 8.0, 0.0, 1.0);
        float3 h0 = skyLimit(skyRadiance(sunLut, moonLut, 0.0, az, k));
        float3 hUp = skyLimit(skyRadiance(sunLut, moonLut, 12.0 * DEG_F, az, k));
        float3 tinted = hUp * (luma(h0) / max(luma(hUp), 1e-6));
        col = mix(h0, tinted, 0.8 * smoothstep(0.0, 1.0, d)) * mix(1.0, 0.84, d * (2.0 - d));
    } else {
        col = skyLimit(skyRadiance(sunLut, moonLut, alt, az, k));
    }
    // daytime: the low haze keeps the sky's own hue (no yellow-grey stripe at the horizon)
    float dayHaze = smoothstep(8.0, 25.0, sunAltDeg) * smoothstep(24.0, 1.0, altDeg);
    if (dayHaze > 0.0) {
        float3 hUp = skyLimit(skyRadiance(sunLut, moonLut, 12.0 * DEG_F, az, k));
        float3 pale = mix(hUp, float3(luma(hUp)), 0.35) * (luma(col) / max(luma(hUp), 1e-6));
        col = mix(col, pale, 0.9 * dayHaze);
    }

    // overcast / rain: flatter, greyer, dimmer sky
    float overcast = smoothstep(0.7, 1.0, U.weather0.w);
    float gloom = clamp(overcast + 0.5 * U.weather1.x, 0.0, 1.0);
    col = mix(col, luma(col) * float3(0.93, 0.96, 1.02), 0.72 * gloom) * (1.0 - 0.28 * gloom);
    float3 dir = float3(cos(alt) * sin(az), cos(alt) * cos(az), sin(alt));
    float horizonClip = smoothstep(-0.2, 0.2, altDeg);

    // Milky Way
    float moonCover = 0.0;
    float2 moonC = float2(0.5 + wrapPi(moonAz - U.facing.x) / (span * DEG_F), (moonAltDeg + 8.0) / 83.0);
    float2 dM = (c - moonC) * canvasPx;
    float moonRpx = U.moon.w * pxY;
    float moonR = length(dM) / moonRpx;
    if (U.moonColor.w > 0.001) moonCover = clamp((1.0 - moonR) * moonRpx + 0.5, 0.0, 1.0) * U.moonColor.w;
    if (U.gc.w > 0.0005 && altDeg > -0.5) {
        float X = airmass(max(altDeg, 0.0));
        float ext = exp(-0.18 * (X - 1.0)) * smoothstep(-0.5, 6.0, altDeg);
        float3 mwc = milkyWay(dir, U.gc.xyz, U.gnp.xyz);
        col += mwc * U.gc.w * ext * (1.0 - moonCover);
        // star dust: tiny unresolved stars, denser where the band is bright
        float cellSize = 3.0 * U.facing.z;
        float2 cell = floor(pix / cellSize);
        float hsh = hash21(cell + 0.5);
        float dens = clamp(luma(mwc) * 0.75, 0.0, 0.6);
        if (hsh < dens) {
            float2 sp = (cell + 0.15 + 0.7 * float2(hash21(cell + 7.1), hash21(cell + 3.3))) * cellSize;
            float r = length(pix - sp) / (0.55 * U.facing.z);
            float b = hash21(cell + 9.7);
            col += float3(0.85, 0.90, 1.0) * exp(-r * r) * U.gc.w * 3.0 * ext * b * b * (1.0 - moonCover);
        }
    }

    // Sun: disc + layered bloom
    float2 sunC = float2(0.5 + wrapPi(sunAz - U.facing.x) / (span * DEG_F), (sunAltDeg + 8.0) / 83.0);
    float2 dS = (c - sunC) * canvasPx / pxY;
    float rS = length(dS);
    float sunUp = smoothstep(-4.0, 0.3, sunAltDeg);
    float3 sunBloom = float3(0.0);
    if (sunUp > 0.0 && U.sun.z > 0.0) {
        float hz = smoothstep(24.0, 0.0, sunAltDeg);
        float R = U.sun.w;
        float3 sc = U.sunColor.rgb;
        // Bloom is built in display space and screen-blended after grading, so the tone curve
        // cannot flatten it: a bright core, a warm wide halo, and a glow that spreads along the
        // horizon when the sun is low.
        float3 scD = linearToSrgb(sc / max(max(sc.r, max(sc.g, sc.b)), 1e-4));
        float3 coreC = mix(float3(1.0, 0.97, 0.90), scD, 0.25 + 0.45 * hz);
        float3 haloC = mix(float3(1.0, 0.93, 0.80), scD * float3(1.0, 0.90, 0.80), 0.35 + 0.65 * hz);
        float2 dA = float2(dS.x * mix(1.0, 0.55, hz), dS.y * mix(1.0, 1.2, hz));
        float rA = length(dA);
        float wideR = mix(4.5, 9.0, hz);                    // visible halo ≈ 8–12 % (noon) … 15–25 % (low) of height
        float corona = 0.85 * exp(-pow(rS / (R * 2.0), 1.5));
        float inner = 0.38 * exp(-rS / (R * 5.0));
        float wide = mix(0.24, 0.40, hz) * exp(-rA / wideR);
        float veil = mix(0.08, 0.18, hz) * exp(-rA / (wideR * 2.8));
        float hband = 0.30 * hz * hz * exp(-abs(altDeg - max(sunAltDeg, 0.0)) / 2.5) * exp(-abs(dS.x) / 30.0);
        float3 bloom = coreC * (corona + inner) + haloC * (wide + veil + hband);
        bloom *= U.sun.z * sunUp * U.grade2.z * mix(1.0, horizonClip, 0.4) * (1.0 - 0.85 * overcast);
        sunBloom = bloom;
        float disc = clamp((R - rS) * pxY + 0.5, 0.0, 1.0);
        if (disc > 0.0) {
            float q = clamp(rS / R, 0.0, 1.0);
            float mu = sqrt(max(0.0, 1.0 - q * q));
            float limb = 0.62 + 0.38 * mu;
            float3 dcol = mix(sc, float3(1.0, 0.94, 0.82), 0.30 + 0.55 * smoothstep(-0.5, 8.0, sunAltDeg));
            dcol = mix(sc, dcol, limb);   // warmer limb
            col += dcol * U.sunColor.w * limb * disc * horizonClip * smoothstep(-1.0, 0.0, sunAltDeg + R);
        }
    }

    // Moon: halo, phase, maria, earthshine
    if (U.moonColor.w > 0.001 && moonAltDeg > -3.0) {
        float illum = U.moon.z;
        float rDeg = length(dM) / pxY;
        float halo = (0.075 * exp(-rDeg / 1.1) + 0.03 * exp(-rDeg / 4.5) + 0.010 * exp(-rDeg / 14.0)) * pow(illum, 1.6);
        col += U.moonColor.rgb * halo * U.gnp.w * U.moonColor.w * mix(1.0, horizonClip, 0.7);
        if (moonR < 1.2) {
            // squared: coverage is blended in linear light, a plain ramp looks jagged on a bright disc
            float cov = clamp((1.0 - moonR) * moonRpx / 1.6 + 0.5, 0.0, 1.0);
            cov *= cov;
            if (cov > 0.0) {
                float2 p = dM / moonRpx;
                float r2 = min(dot(p, p), 1.0);
                float3 n = float3(p, sqrt(max(0.0, 1.0 - r2)));
                float3 Ld = float3(U.moonLight.x * U.moonLight.w, U.moonLight.y * U.moonLight.w, U.moonLight.z);
                float ndl = dot(n, Ld);
                float lit = smoothstep(-0.035, 0.07, ndl);
                float lsr = max(ndl, 0.0) / (max(ndl, 0.0) + n.z + 1e-3) * 2.0;
                float shade = lit * (0.30 + 0.70 * clamp(lsr, 0.0, 1.25));
                float alb = moonAlbedo(p * U.facing.y);
                float earth = 0.06 * pow(1.0 - illum, 4.0) * U.night.x * U.night.x;
                float3 mcol = U.moonColor.rgb * U.night.w * alb * (shade + earth * (1.0 - lit) * float3(0.80, 0.88, 1.05));
                col += mcol * cov * horizonClip * U.moonColor.w;
            }
        }
    }

    // Clouds (weather)
    float cloudA = 0.0;
    if (U.weather0.w > 0.005) {
        float t = U.weather1.w;
        float3 ambHi = skyLimit(skyRadiance(sunLut, moonLut, 35.0 * DEG_F, az, k));
        float3 ambLo = skyLimit(skyRadiance(sunLut, moonLut, 3.0 * DEG_F, az, k));
        ambHi = mix(ambHi, luma(ambHi) * float3(0.93, 0.96, 1.02), 0.72 * gloom) * (1.0 - 0.28 * gloom);
        ambLo = mix(ambLo, luma(ambLo) * float3(0.93, 0.96, 1.02), 0.72 * gloom) * (1.0 - 0.28 * gloom);
        float3 sunDir = float3(cos(sunAlt) * sin(sunAz), cos(sunAlt) * cos(sunAz), sin(sunAlt));
        float3 moonDir = float3(cos(moonAlt) * sin(moonAz), cos(moonAlt) * cos(moonAz), sin(moonAlt));
        float cosS = max(dot(dir, sunDir), 0.0);
        float cosM = max(dot(dir, moonDir), 0.0);
        float2 toSun = normalize(float2(wrapPi(sunAz - az) * 1.5, 0.4 + smoothstep(60.0, 5.0, sunAltDeg)));
        float nightK = U.night.x;
        float moonK = 0.10 * pow(U.moon.z, 1.5) * smoothstep(-2.0, 10.0, moonAltDeg) * U.moonColor.w * nightK;
        float deck = deckAmount(U.weather0.w);
        // front to back (low → high) so a closed deck skips the layers above it
        float3 acc = float3(0.0);
        float T = 1.0;
        for (int layer = 0; layer < 3 && T > 0.01; layer++) {
            float cov = U.weather0[layer];
            float dk = (layer == 0) ? deck : 0.0;
            if (cov < 0.01 && dk < 0.01) continue;
            float2 p;
            float d = cloudLayerAt(layer, alt, altDeg, az, U.facing.x, cov, dk, t, p);
            if (d < 0.003) continue;
            float hb = smoothstep(1.0, 9.0, altDeg);
            float d2 = (hb > 0.0 && layer < 2) ? cloudDensity(layer, p + toSun * (0.22 + 0.2 * float(layer)), cov, dk, 1) : d;
            float selfShadow = 1.0 - 0.75 * d2 * hb;
            // thick cores are darker underneath, thin edges stay bright (silver lining when backlit)
            float body = smoothstep(0.25, 1.0, d) * ((layer == 2) ? 0.15 : 0.45);
            // clouds keep catching sunlight after sunset, high ones longest (pink/orange cirrus)
            float dep = (layer == 0) ? 1.5 : ((layer == 1) ? 3.5 : 7.0);
            float lit = smoothstep(-dep, 1.5, sunAltDeg);
            float3 sunL = U.sunColor.rgb;
            sunL = mix(sunL, float3(1.0, 0.45, 0.50), smoothstep(0.5, -dep, sunAltDeg));
            float sI = mix(1.55, 0.95, smoothstep(0.0, 25.0, sunAltDeg)) * (1.0 - 0.75 * overcast);
            float ph = 0.50 + 0.8 * pow(cosS, 6.0) + 1.8 * pow(cosS, 40.0) * (1.0 - 0.8 * d);
            float3 sunPart = sunL * sI * lit * selfShadow * ph * (1.0 - body);
            float3 amb = mix(ambHi, ambLo, 0.35);
            amb = mix(amb, float3(luma(amb)) * float3(0.97, 0.98, 1.0), 0.8 * overcast);     // diffuse grey under a deck
            amb = mix(amb, luma(amb) * float3(0.55, 0.68, 1.0), 0.5 * nightK);     // night clouds: deep navy
            float3 ambPart = amb * (0.70 + 0.25 * (1.0 - d)) * (1.0 - 0.6 * body) * mix(1.0, 0.50, nightK);
            float3 moonPart = U.moonColor.rgb * float3(0.85, 0.92, 1.0) * moonK * (0.25 + 1.8 * pow(cosM, 10.0)) * (1.0 - 0.6 * d);
            float lowK = smoothstep(12.0, 0.5, altDeg);
            float3 cityTint = mix(float3(0.72, 0.79, 0.92), float3(1.0, 0.76, 0.58), 0.6 * lowK);
            float3 cityPart = (layer == 0) ? cityTint * k.cityGlow * (2.0 + 4.0 * lowK) : float3(0.0);
            float3 cc = ambPart + sunPart + moonPart + cityPart;
            cc *= 1.0 - ((layer == 0) ? 0.38 : 0.18) * U.weather0.w * U.weather0.w * (0.5 + 0.5 * d);
            float a = d * mix(layerOpacity(layer), 1.0, dk);
            acc += T * a * cc;
            T *= 1.0 - a;
        }
        col = col * T + acc;
        cloudA = 1.0 - T;
    }
    sunBloom *= 1.0 - 0.6 * cloudA;

    // Horizon landscape
    if ((styleA > 0.5 || styleB > 0.5) && altDeg < 4.6) {   // landscapes never rise above ~4.5°
        LandCtx L;
        L.haze = skyLimit(skyRadiance(sunLut, moonLut, 0.8 * DEG_F, az, k));   // limited: no hot spot on the land under the sun
        L.amb = skyRadiance(sunLut, moonLut, 38.0 * DEG_F, az, k);
        L.pxX = pxX; L.pxY = pxY;
        L.lights = U.night.z;
        L.lightsVis = 0.55 + 0.45 * U.night.x;
        // glitter source: sun when up, otherwise the moon
        float glitAmt = 0.0; float3 gcol = float3(0.0); float gaz = sunAz; float galt = sunAltDeg;
        if (sunAltDeg > -0.6) {
            glitAmt = smoothstep(-0.6, 0.6, sunAltDeg) * smoothstep(38.0, 4.0, sunAltDeg) * U.sun.z;
            gcol = U.sunColor.rgb * (0.7 + 1.6 * smoothstep(12.0, 1.0, sunAltDeg));
        } else if (moonAltDeg > -0.5 && U.moonColor.w > 0.0) {
            gaz = moonAz; galt = moonAltDeg;
            glitAmt = smoothstep(-0.5, 1.0, moonAltDeg) * smoothstep(40.0, 5.0, moonAltDeg) * U.night.x * U.moonColor.w * pow(U.moon.z, 1.2);
            gcol = U.moonColor.rgb * 0.38;
        }
        L.glitCol = gcol * glitAmt;
        L.glitU = (0.5 + wrapPi(gaz - U.facing.x) / (span * DEG_F)) * 200.0;
        L.glitAlt = galt;
        float4 la = float4(0.0), lb = float4(0.0);
        if (styleA > 0.5 && hmix < 0.999) la = landscapeFor(int(styleA + 0.5), u, altDeg, az, L, sunLut, moonLut, k);
        if (styleB > 0.5 && hmix > 0.001) lb = landscapeFor(int(styleB + 0.5), u, altDeg, az, L, sunLut, moonLut, k);
        float4 land = la * (1.0 - hmix) + lb * hmix;
        float murk = clamp(max(gloom, U.weather1.z), 0.0, 1.0);
        if (murk > 0.001 && land.a > 0.001) {
            float3 lc = land.rgb / land.a;                       // un-premultiplied land colour
            float Ls = max(luma(col), 1e-5);
            lc = mix(lc, col * (luma(lc) / Ls), 0.6 * murk);     // take the sky's hue
            lc *= mix(1.0, min(1.0, 0.9 * Ls / max(luma(lc), 1e-5)), murk);   // never brighter than the sky
            land.rgb = lc * land.a;
        }
        col = col * (1.0 - land.a) + land.rgb;
        sunBloom *= 1.0 - 0.8 * land.a;
    }

    // fog: milky haze low in the sky (and over the land)
    if (U.weather1.z > 0.001) {
        float3 fh = skyLimit(skyRadiance(sunLut, moonLut, 2.0 * DEG_F, az, k));
        float3 fc = mix(fh, luma(fh) * float3(0.97, 0.98, 1.0), 0.55) * 1.05;
        float fa = U.weather1.z * ((altDeg < 0.0) ? 0.80 : 0.85 * exp(-altDeg / 6.0) + 0.10);
        col = mix(col, fc, clamp(fa, 0.0, 0.9));
    }

    // eye-comfort dimming at night
    col *= 1.0 - 0.6 * U.night.y * U.night.x;

    float3 g = gradeColor(col, U.grade0, U.grade1, U.grade2);
    // deep daytime blue: richer, darker sky, darkest overhead, softly darker toward the edges.
    // Applied before the sun bloom is screen-blended so the sun itself stays bright.
    float dd = U.horizon.w;
    if (dd > 0.001) {
        float l = luma(g);
        g = max(mix(float3(l), g, 1.0 + 0.30 * dd), 0.0);
        g = pow(g, float3(1.0 + 0.75 * dd));
        float up = smoothstep(-0.05, 1.0, c.y);
        g *= mix(1.0, 0.58, dd * up * up) * (1.0 - 0.08 * dd);
        float2 vq = (c - 0.5) * float2(1.0, 0.85);
        g *= 1.0 - 0.28 * dd * smoothstep(0.30, 0.80, length(vq));
    }
    sunBloom = mix(sunBloom, float3(luma(sunBloom)), U.grade1.w) * (1.0 - 0.6 * U.night.y * U.night.x);
    g = 1.0 - (1.0 - g) * (1.0 - clamp(sunBloom, 0.0, 1.0));
    float n = ign(pix) + hash21(pix * 0.731 + 0.37) - 1.0;
    g += n / 255.0;
    return float4(clamp(g, 0.0, 1.0), 1.0);
}

// ---------------------------------------------------------------- composite

fragment float4 comp_frag(FSOut in [[stage_in]], texture2d<float> cache [[texture(0)]]) {
    return cache.read(uint2(in.pos.xy));
}

// ---------------------------------------------------------------- overlay helpers

float horizonTop(float u, constant OVU& U) {
    int s = int(((U.horizon.z < 0.5) ? U.horizon.x : U.horizon.y) + 0.5);
    return silhouetteTop(u, s);
}

float3 bvColor(float bv) {
    bv = clamp(bv, -0.4, 2.0);
    float3 c0 = float3(0.62, 0.74, 1.00);
    float3 c1 = float3(0.80, 0.87, 1.00);
    float3 c2 = float3(1.00, 0.97, 0.92);
    float3 c3 = float3(1.00, 0.86, 0.68);
    float3 c4 = float3(1.00, 0.72, 0.48);
    if (bv < 0.0) return mix(c0, c1, (bv + 0.4) / 0.4);
    if (bv < 0.5) return mix(c1, c2, bv / 0.5);
    if (bv < 1.0) return mix(c2, c3, (bv - 0.5) / 0.5);
    return mix(c3, c4, clamp((bv - 1.0) / 0.6, 0.0, 1.0));
}

inline float3 gradeOverlay(float3 col, constant OVU& U) {
    float l = luma(col);
    col = mix(float3(l), col, U.grade.x * 1.1);
    return mix(col, l * float3(0.90, 0.95, 1.06), U.grade.y);
}

struct StarV {
    float4 pos [[position]];
    float2 local;
    float3 color;
    float sigma;
    float halo;
    float haloR;
};

inline StarV culledStar() {
    StarV o;
    o.pos = float4(-4.0, -4.0, 0.0, 1.0);
    o.local = float2(0.0); o.color = float3(0.0); o.sigma = 1.0; o.halo = 0.0; o.haloR = 1.0;
    return o;
}

// returns visibility (0..1) of a point for landscape + moon occlusion
float pointVisibility(float2 cpos, float altDeg, constant OVU& U) {
    float top = horizonTop(cpos.x * 200.0, U);
    float vis = smoothstep(top - 0.05, top + 0.30, altDeg);
    float2 canvasPx = float2(U.px.x / U.view.z, U.px.y / U.view.w);
    float dm = length((cpos - U.moon.xy) * canvasPx) / U.px.w;
    vis *= smoothstep(U.moon.z * 1.02, U.moon.z * 1.25, dm);
    return vis;
}

float weatherVisibility(float alt, float az, float altDeg, constant OVU& U) {
    float v = 1.0;
    if (U.weather0.w > 0.005) v *= 1.0 - cloudOpacity(alt, az, U.facing.x, U.weather0, U.weather1.w);
    v *= 1.0 - 0.95 * U.weather1.z * exp(-max(altDeg, 0.0) / 9.0);
    return v;
}

vertex StarV star_vert(uint vid [[vertex_id]], uint iid [[instance_id]],
                       const device float4* cur [[buffer(0)]], const device float4* prev [[buffer(1)]],
                       constant OVU& U [[buffer(2)]]) {
    float4 s = cur[iid];
    float4 p = prev[iid];
    float t = U.stars.w;
    float alt = mix(p.x, s.x, t);
    float az = p.y + wrapPi(s.y - p.y) * t;
    float altDeg = alt / DEG_F;
    if (altDeg < -0.5) return culledStar();
    float2 cpos = projectCanvas(alt, az, U.facing.x, U.sunInfo.w);
    float2 uv = (cpos - U.view.xy) / U.view.zw;
    if (uv.x < -0.01 || uv.x > 1.01 || uv.y < -0.01 || uv.y > 1.01) return culledStar();
    float X = airmass(altDeg);
    float mag = s.z + 0.22 * (X - 1.0);
    float lm = U.stars.x;
    float a = smoothstep(lm + 0.4, lm - 0.9, mag);
    if (a <= 0.002) return culledStar();
    float vis = pointVisibility(cpos, altDeg, U);
    if (vis <= 0.0) return culledStar();
    vis *= weatherVisibility(alt, az, altDeg, U);
    if (vis <= 0.002) return culledStar();
    float sB = clamp((6.8 - mag) / 8.3, 0.0, 1.0);
    float inten = (0.17 + 0.83 * pow(sB, 1.5)) * a * vis * U.stars.y;
    float fi = float(iid);
    float h1 = hash11(fi * 0.137 + 0.5), h2 = hash11(fi * 0.731 + 1.7);
    float amp = U.stars.z * clamp(0.05 + 0.04 * (X - 1.0), 0.0, 0.42);
    float tt = U.facing.w;
    float tw = 0.6 * sin(tt * (2.0 + 3.0 * h1) + h2 * 6.283) + 0.4 * sin(tt * (4.7 + 4.0 * h2) + h1 * 6.283);
    inten *= max(0.0, 1.0 + amp * tw);
    float3 col = bvColor(s.w) * exp(-float3(0.0, 0.045, 0.12) * (X - 1.0));
    col = gradeOverlay(col, U);
    float pxs = U.facing.z;
    float sigma = max(0.72, pxs * (0.40 + 1.05 * pow(sB, 2.2)));
    float halo = smoothstep(0.55, 1.0, sB) * 0.20;
    float haloR = pxs * (1.6 + 3.5 * sB);
    float ext = max(3.2 * sigma, (halo > 0.0) ? 4.0 * haloR : 0.0) + 1.0;
    float2 corner = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    StarV o;
    o.pos = float4(uv * 2.0 - 1.0 + corner * ext * 2.0 / U.px.xy, 0.0, 1.0);
    o.local = corner * ext;
    o.color = col * inten;
    o.sigma = sigma; o.halo = halo; o.haloR = haloR;
    return o;
}

vertex StarV planet_vert(uint vid [[vertex_id]], uint iid [[instance_id]],
                         const device float4* pl [[buffer(0)]], constant OVU& U [[buffer(2)]]) {
    float4 s = pl[iid * 2];
    float4 cc = pl[iid * 2 + 1];
    float altDeg = s.x / DEG_F;
    if (altDeg < -0.5 || U.moon.w <= 0.0) return culledStar();
    float2 cpos = projectCanvas(s.x, s.y, U.facing.x, U.sunInfo.w);
    float2 uv = (cpos - U.view.xy) / U.view.zw;
    if (uv.x < -0.01 || uv.x > 1.01 || uv.y < -0.01 || uv.y > 1.01) return culledStar();
    float X = airmass(altDeg);
    float mag = s.z + 0.22 * (X - 1.0);
    float lm = U.stars.x + 0.6;
    float a = smoothstep(lm + 0.4, lm - 1.0, mag);
    if (a <= 0.002) return culledStar();
    float vis = pointVisibility(cpos, altDeg, U);
    if (vis <= 0.0) return culledStar();
    vis *= weatherVisibility(s.x, s.y, altDeg, U);
    if (vis <= 0.002) return culledStar();
    float sB = clamp((6.8 - mag) / 9.5, 0.0, 1.0);
    float inten = (0.25 + 0.75 * pow(sB, 1.4)) * a * vis * U.moon.w * U.grade.z;
    float3 col = mix(float3(1.0), cc.rgb / max(max(cc.r, max(cc.g, cc.b)), 1e-3), 0.85);
    col *= exp(-float3(0.0, 0.045, 0.12) * (X - 1.0));
    col = gradeOverlay(col, U);
    float pxs = U.facing.z;
    float sigma = max(0.9, pxs * (0.62 + 0.75 * sB));
    float halo = 0.10 + 0.12 * sB;
    float haloR = pxs * (1.8 + 2.6 * sB);
    float ext = max(3.2 * sigma, 4.0 * haloR) + 1.0;
    float2 corner = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    StarV o;
    o.pos = float4(uv * 2.0 - 1.0 + corner * ext * 2.0 / U.px.xy, 0.0, 1.0);
    o.local = corner * ext;
    o.color = col * inten;
    o.sigma = sigma; o.halo = halo; o.haloR = haloR;
    return o;
}

fragment float4 star_frag(StarV in [[stage_in]]) {
    float r2 = dot(in.local, in.local);
    float core = exp(-r2 / (2.0 * in.sigma * in.sigma));
    float halo = in.halo * exp(-sqrt(r2) / in.haloR);
    return float4(in.color * (core + halo), 1.0);
}

// ---------------------------------------------------------------- constellation lines

struct LineV {
    float4 pos [[position]];
    float across;
    float halfW;
    float2 canvas;
    float alpha;
};

inline LineV culledLine() {
    LineV o; o.pos = float4(-4.0, -4.0, 0.0, 1.0); o.across = 0.0; o.halfW = 0.0; o.canvas = float2(0.0); o.alpha = 0.0;
    return o;
}

vertex LineV line_vert(uint vid [[vertex_id]], uint iid [[instance_id]],
                       const device int2* segs [[buffer(0)]], const device float4* cur [[buffer(1)]],
                       const device float4* prev [[buffer(3)]], constant OVU& U [[buffer(2)]],
                       constant uint& starCount [[buffer(4)]]) {
    int2 sg = segs[iid];
    if (sg.x < 0 || sg.y < 0 || uint(sg.x) >= starCount || uint(sg.y) >= starCount) return culledLine();
    float t = U.stars.w;
    float4 sa = cur[sg.x], pa = prev[sg.x];
    float4 sb = cur[sg.y], pb = prev[sg.y];
    float altA = mix(pa.x, sa.x, t), azA = pa.y + wrapPi(sa.y - pa.y) * t;
    float altB = mix(pb.x, sb.x, t), azB = pb.y + wrapPi(sb.y - pb.y) * t;
    if (altA < -0.03 && altB < -0.03) return culledLine();
    float2 ca = projectCanvas(altA, azA, U.facing.x, U.sunInfo.w);
    float2 cb = projectCanvas(altB, azB, U.facing.x, U.sunInfo.w);
    if (abs(ca.x - cb.x) > 0.35) return culledLine();
    float2 canvasPx = float2(U.px.x / U.view.z, U.px.y / U.view.w);
    float2 a = (ca - U.view.xy) * canvasPx;
    float2 b = (cb - U.view.xy) * canvasPx;
    float pxs = U.facing.z;
    float2 d = b - a;
    float len = length(d);
    float gap = 5.5 * pxs;
    if (len < 2.0 * gap + 2.0) return culledLine();
    float2 dir = d / len;
    float2 nrm = float2(-dir.y, dir.x);
    float lineW = 0.85 * pxs;
    float halfW = 0.5 * lineW + 1.0;
    float2 base = (vid & 1) ? (b - dir * gap) : (a + dir * gap);
    float side = (vid & 2) ? 1.0 : -1.0;
    float2 P = base + nrm * side * halfW;
    LineV o;
    o.pos = float4(P / U.px.xy * 2.0 - 1.0, 0.0, 1.0);
    o.across = side * halfW;
    o.halfW = 0.5 * lineW;
    o.canvas = U.view.xy + P / canvasPx;
    float minAlt = min(altA, altB) / DEG_F;
    o.alpha = U.horizon.w * smoothstep(-1.0, 8.0, minAlt);
    return o;
}

fragment float4 line_frag(LineV in [[stage_in]], constant OVU& U [[buffer(0)]]) {
    float a = clamp(in.halfW + 0.5 - abs(in.across), 0.0, 1.0) * in.alpha;
    float altDeg = -8.0 + in.canvas.y * 83.0;
    float top = horizonTop(in.canvas.x * 200.0, U);
    a *= smoothstep(top, top + 0.4, altDeg);
    float3 c = gradeOverlay(float3(0.60, 0.70, 0.92), U);
    return float4(c * a, 1.0);
}

// ---------------------------------------------------------------- rain / snow

struct PrecipV {
    float4 pos [[position]];
    float2 local;      // px, along x = streak axis
    float2 halfSize;
    float alpha;
    float snow;
};

vertex PrecipV precip_vert(uint vid [[vertex_id]], uint iid [[instance_id]], constant OVU& U [[buffer(2)]]) {
    float fi = float(iid);
    float h1 = hash11(fi * 0.713 + 0.11), h2 = hash11(fi * 1.371 + 0.43), h3 = hash11(fi * 2.113 + 0.97);
    float t = U.facing.w;
    float2 px = U.px.xy;
    float pxs = U.facing.z;
    bool snow = U.weather1.y > 0.5;
    float2 center; float2 halfSize; float2 axis; float alpha;
    if (snow) {
        float speed = 0.022 + 0.030 * h2;                       // screen heights per second
        float y = fract(h1 - t * speed);
        float x = fract(h3 + 0.015 * sin(t * (0.5 + h2) + h1 * 6.283));
        center = float2(x, y) * px;
        float r = pxs * (1.6 + 2.8 * h2 * h2);                 // nearer flakes are larger and faster
        halfSize = float2(r * 2.5, r * 2.5);
        axis = float2(1.0, 0.0);
        alpha = 0.45 + 0.45 * h3;
    } else {
        float speed = 0.85 + 0.45 * h2;
        float y = fract(h1 - t * speed);
        float x = fract(h3 + y * 0.05);
        center = float2(x, y) * px;
        float len = px.y * (0.020 + 0.022 * h2);
        halfSize = float2(len * 0.5, pxs * 1.2);
        axis = normalize(float2(-0.05, -1.0));
        alpha = 0.07 + 0.08 * h3;
    }
    float2 nrm = float2(-axis.y, axis.x);
    float2 corner = float2((vid & 1) ? 1.0 : -1.0, (vid & 2) ? 1.0 : -1.0);
    float2 P = center + axis * corner.x * halfSize.x + nrm * corner.y * halfSize.y;
    PrecipV o;
    o.pos = float4(P / px * 2.0 - 1.0, 0.0, 1.0);
    o.local = corner * halfSize;
    o.halfSize = halfSize;
    o.alpha = alpha * U.weather1.x * U.sunInfo.z;
    o.snow = snow ? 1.0 : 0.0;
    return o;
}

fragment float4 precip_frag(PrecipV in [[stage_in]]) {
    float a;
    if (in.snow > 0.5) {
        float r = length(in.local) / (in.halfSize.x * 0.4);
        a = exp(-r * r * 1.5);
    } else {
        float along = abs(in.local.x) / in.halfSize.x;
        float across = abs(in.local.y);
        a = (1.0 - along * along) * clamp(1.0 - across / max(in.halfSize.y * 0.6, 0.5), 0.0, 1.0);
    }
    float3 c = float3(0.80, 0.84, 0.92);
    return float4(c * a * in.alpha, 1.0);
}

// ---------------------------------------------------------------- shooting stars

struct MetV {
    float4 pos [[position]];
    float along;
    float across;
    float len;
    float alpha;
    float2 canvas;
};

vertex MetV meteor_vert(uint vid [[vertex_id]], constant OVU& U [[buffer(2)]]) {
    float4 m = U.metA;
    float alpha = U.metP.x;
    float2 head = m.xy, tail = m.zw;
    float2 d = head - tail;
    float len = length(d);
    MetV o;
    o.pos = float4(-4.0, -4.0, 0.0, 1.0); o.along = 0.0; o.across = 0.0; o.len = 1.0; o.alpha = 0.0; o.canvas = float2(0.0);
    if (alpha <= 0.0 || len < 1.0) return o;
    float2 dir = d / len;
    float2 nrm = float2(-dir.y, dir.x);
    float w = U.metP.z;
    float halfW = w * 3.0 + 1.0;
    bool atHead = (vid & 1) != 0;
    float2 base = atHead ? head + dir * halfW : tail;
    float side = (vid & 2) ? 1.0 : -1.0;
    float2 P = base + nrm * side * halfW;
    o.pos = float4(P / U.px.xy * 2.0 - 1.0, 0.0, 1.0);
    o.along = atHead ? len + halfW : 0.0;
    o.across = side * halfW;
    o.len = len;
    o.alpha = alpha;
    float2 canvasPx = float2(U.px.x / U.view.z, U.px.y / U.view.w);
    o.canvas = U.view.xy + P / canvasPx;
    return o;
}

fragment float4 meteor_frag(MetV in [[stage_in]], constant OVU& U [[buffer(0)]]) {
    float w = U.metP.z;
    float t = clamp(in.along / in.len, 0.0, 1.0);
    float sig = w * (0.35 + 0.45 * t);
    float prof = exp(-(in.across * in.across) / (2.0 * sig * sig));
    float cap = (in.along > in.len) ? exp(-pow(in.along - in.len, 2.0) / (2.0 * sig * sig)) : 1.0;
    float body = pow(t, 2.2) * prof * cap;
    float headGlow = exp(-(pow(in.along - in.len, 2.0) + in.across * in.across) / (2.0 * pow(w * 1.6, 2.0))) * 0.35;
    float a = (body + headGlow) * in.alpha;
    float altDeg = -8.0 + in.canvas.y * 83.0;
    float top = horizonTop(in.canvas.x * 200.0, U);
    a *= smoothstep(top, top + 0.5, altDeg);
    float3 c = mix(float3(0.70, 0.80, 1.0), float3(1.0, 0.97, 0.90), t);
    return float4(gradeOverlay(c, U) * a, 1.0);
}
"""#
}
