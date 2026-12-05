// Generated: lumen/plasma/pixel-wallpaper/contents/shaders/pixel.frag (GLSL 440)
//   glslc -fshader-stage=frag pixel.frag -o pixel.spv && spirv-cross --msl --msl-version 20100 pixel.spv
// plus a full-screen-triangle vertex shader. Compiled at runtime with MTLDevice.makeLibrary(source:),
// because this Mac has no Xcode `metal` compiler. Do not edit by hand; regenerate from pixel.frag.
let wallpaperShaderSource = #"""
#pragma clang diagnostic ignored "-Wmissing-prototypes"

#include <metal_stdlib>
#include <simd/simd.h>

using namespace metal;

// Implementation of the GLSL mod() function, which is slightly different than Metal fmod()
template<typename Tx, typename Ty>
inline Tx mod(Tx x, Ty y)
{
    return x - y * floor(x / y);
}

struct buf
{
    float4x4 qt_Matrix;
    float qt_Opacity;
    float time;
    float2 resolution;
    float2 offset;
    float desktopWidth;
};

struct main0_out
{
    float4 fragColor [[color(0)]];
};

struct main0_in
{
    float2 qt_TexCoord0 [[user(locn0)]];
};

static inline __attribute__((always_inline))
float bayer2(thread float2& a)
{
    a = floor(a);
    return fract(dot(a, float2(0.5, a.y * 0.75)));
}

static inline __attribute__((always_inline))
float bayer(thread const float2& g)
{
    float2 param = g * 0.5;
    float _317 = bayer2(param);
    float2 param_1 = g;
    float _322 = bayer2(param_1);
    return ((_317 * 0.25) + _322) + 0.03125;
}

static inline __attribute__((always_inline))
float3 skyBand(thread const int& i)
{
    if (i <= 0)
    {
        return float3(0.071000002324581146240234375, 0.0430000014603137969970703125, 0.180000007152557373046875);
    }
    if (i == 1)
    {
        return float3(0.114000000059604644775390625, 0.071000002324581146240234375, 0.27799999713897705078125);
    }
    if (i == 2)
    {
        return float3(0.180000007152557373046875, 0.1019999980926513671875, 0.388000011444091796875);
    }
    if (i == 3)
    {
        return float3(0.2899999916553497314453125, 0.1369999945163726806640625, 0.4709999859333038330078125);
    }
    if (i == 4)
    {
        return float3(0.4550000131130218505859375, 0.1879999935626983642578125, 0.4979999959468841552734375);
    }
    if (i == 5)
    {
        return float3(0.689999997615814208984375, 0.27799999713897705078125, 0.477999985218048095703125);
    }
    return float3(0.8780000209808349609375, 0.43900001049041748046875, 0.477999985218048095703125);
}

static inline __attribute__((always_inline))
float hash(thread float2& p)
{
    p = fract(p * float2(123.339996337890625, 456.209991455078125));
    p += float2(dot(p, p + float2(45.31999969482421875)));
    return fract(p.x * p.y);
}

static inline __attribute__((always_inline))
float _noise2(thread const float2& p)
{
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = (f * f) * (float2(3.0) - (f * 2.0));
    float2 param = i;
    float _239 = hash(param);
    float2 param_1 = i + float2(1.0, 0.0);
    float _245 = hash(param_1);
    float2 param_2 = i + float2(0.0, 1.0);
    float _253 = hash(param_2);
    float2 param_3 = i + float2(1.0);
    float _258 = hash(param_3);
    return mix(mix(_239, _245, u.x), mix(_253, _258, u.x), u.y);
}

static inline __attribute__((always_inline))
float fbm2(thread float2& p)
{
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++)
    {
        float2 param = p;
        v += (a * _noise2(param));
        p = (p * 2.0299999713897705078125) + float2(17.0, 9.0);
        a *= 0.5;
    }
    return v;
}

static inline __attribute__((always_inline))
bool cloudAt(thread const float2& g, thread const float& speed, thread const float& scale, thread const float& top, thread const float& bottom, thread const float& H, constant buf& _1832)
{
    bool _2001 = g.y < (H * top);
    bool _2011;
    if (!_2001)
    {
        _2011 = g.y > (H * bottom);
    }
    else
    {
        _2011 = _2001;
    }
    if (_2011)
    {
        return false;
    }
    float edge = smoothstep(H * top, (H * top) + 8.0, g.y) * (1.0 - smoothstep((H * bottom) - 8.0, H * bottom, g.y));
    float2 param = float2((g.x + (_1832.time * speed)) * scale, (g.y * scale) * 2.599999904632568359375);
    float _2057 = fbm2(param);
    float v = _2057;
    return (v * edge) > 0.5299999713897705078125;
}

static inline __attribute__((always_inline))
float hash1(thread const float& n)
{
    return fract(sin(n * 12.98980045318603515625) * 43758.546875);
}

static inline __attribute__((always_inline))
float bitAt(thread const float& mask, thread const float& x)
{
    return mod(floor(mask / exp2(x)), 2.0);
}

static inline __attribute__((always_inline))
float4 spr_bat(thread const float2& p, thread const float& frame)
{
    bool _1549 = p.x < 0.0;
    bool _1556;
    if (!_1549)
    {
        _1556 = p.y < 0.0;
    }
    else
    {
        _1556 = _1549;
    }
    bool _1564;
    if (!_1556)
    {
        _1564 = p.x >= 11.0;
    }
    else
    {
        _1564 = _1556;
    }
    bool _1571;
    if (!_1564)
    {
        _1571 = p.y >= 5.0;
    }
    else
    {
        _1571 = _1564;
    }
    if (_1571)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    float m2 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 0.0)
        {
            m0 = 1105.0;
        }
        if (p.y == 1.0)
        {
            m0 = 1651.0;
        }
        if (p.y == 2.0)
        {
            m0 = 1317.0;
            m1 = 514.0;
            m2 = 80.0;
        }
        if (p.y == 3.0)
        {
            m0 = 762.0;
            m1 = 260.0;
        }
        if (p.y == 4.0)
        {
            m0 = 372.0;
        }
    }
    else
    {
        if (p.y == 0.0)
        {
            m0 = 80.0;
        }
        if (p.y == 1.0)
        {
            m0 = 112.0;
        }
        if (p.y == 2.0)
        {
            m0 = 428.0;
            m2 = 80.0;
        }
        if (p.y == 3.0)
        {
            m0 = 762.0;
            m1 = 260.0;
        }
        if (p.y == 4.0)
        {
            m0 = 1285.0;
            m1 = 514.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.35699999332427978515625, 0.24699999392032623291015625, 0.56099998950958251953125, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.56099998950958251953125, 0.4469999969005584716796875, 0.78799998760223388671875, 1.0);
    }
    float param_4 = m2;
    float param_5 = p.x;
    if (bitAt(param_4, param_5) > 0.5)
    {
        return float4(1.0, 0.3650000095367431640625, 0.4510000050067901611328125, 1.0);
    }
    return float4(0.0);
}

static inline __attribute__((always_inline))
void paint(thread float3& col, thread const float4& s)
{
    if (s.w > 0.5)
    {
        col = s.xyz;
    }
}

static inline __attribute__((always_inline))
float _noise1(thread const float& x)
{
    float i = floor(x);
    float f = fract(x);
    float param = i;
    float param_1 = i + 1.0;
    return mix(hash1(param), hash1(param_1), (f * f) * (3.0 - (2.0 * f)));
}

static inline __attribute__((always_inline))
float range(thread const float& x, thread const float& base, thread const float& height, thread const float& seed)
{
    float param = (x * 0.01200000010430812835693359375) + seed;
    float rolling = _noise1(param);
    float param_1 = (x * 0.0350000001490116119384765625) + (seed * 3.0);
    float peaks = 1.0 - abs((_noise1(param_1) * 2.0) - 1.0);
    return base - (height * ((0.5 * rolling) + (0.5 * peaks)));
}

static inline __attribute__((always_inline))
float4 spr_deer(thread const float2& p, thread const float& frame)
{
    bool _1686 = p.x < 0.0;
    bool _1693;
    if (!_1686)
    {
        _1693 = p.y < 0.0;
    }
    else
    {
        _1693 = _1686;
    }
    bool _1700;
    if (!_1693)
    {
        _1700 = p.x >= 12.0;
    }
    else
    {
        _1700 = _1693;
    }
    bool _1707;
    if (!_1700)
    {
        _1707 = p.y >= 9.0;
    }
    else
    {
        _1707 = _1700;
    }
    if (_1707)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 0.0)
        {
            m1 = 1280.0;
        }
        if (p.y == 1.0)
        {
            m0 = 512.0;
            m1 = 1024.0;
        }
        if (p.y == 2.0)
        {
            m0 = 3584.0;
        }
        if (p.y == 3.0)
        {
            m0 = 768.0;
        }
        if (p.y == 4.0)
        {
            m0 = 1020.0;
        }
        if (p.y == 5.0)
        {
            m0 = 1022.0;
        }
        if (p.y == 6.0)
        {
            m0 = 508.0;
        }
        if (p.y == 7.0)
        {
            m0 = 660.0;
        }
        if (p.y == 8.0)
        {
            m0 = 660.0;
        }
    }
    else
    {
        if (p.y == 4.0)
        {
            m0 = 1020.0;
        }
        if (p.y == 5.0)
        {
            m0 = 2046.0;
        }
        if (p.y == 6.0)
        {
            m0 = 3580.0;
        }
        if (p.y == 7.0)
        {
            m0 = 3220.0;
            m1 = 512.0;
        }
        if (p.y == 8.0)
        {
            m0 = 660.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.0390000008046627044677734375, 0.078000001609325408935546875, 0.1410000026226043701171875, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.114000000059604644775390625, 0.20000000298023223876953125, 0.31400001049041748046875, 1.0);
    }
    return float4(0.0);
}

static inline __attribute__((always_inline))
float groundY(thread const float& x, thread const float& H)
{
    float param = x * 0.014999999664723873138427734375;
    float param_1 = x * 0.0900000035762786865234375;
    return floor(((H * 0.819999992847442626953125) - ((H * 0.0350000001490116119384765625) * _noise1(param))) - (2.0 * _noise1(param_1)));
}

static inline __attribute__((always_inline))
float4 spr_owl(thread const float2& p, thread const float& frame)
{
    bool _1339 = p.x < 0.0;
    bool _1346;
    if (!_1339)
    {
        _1346 = p.y < 0.0;
    }
    else
    {
        _1346 = _1339;
    }
    bool _1353;
    if (!_1346)
    {
        _1353 = p.x >= 7.0;
    }
    else
    {
        _1353 = _1346;
    }
    bool _1360;
    if (!_1353)
    {
        _1360 = p.y >= 9.0;
    }
    else
    {
        _1360 = _1353;
    }
    if (_1360)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    float m2 = 0.0;
    float m3 = 0.0;
    float m4 = 0.0;
    float m5 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 0.0)
        {
            m0 = 65.0;
        }
        if (p.y == 1.0)
        {
            m0 = 127.0;
        }
        if (p.y == 2.0)
        {
            m0 = 73.0;
            m3 = 54.0;
        }
        if (p.y == 3.0)
        {
            m0 = 73.0;
            m3 = 34.0;
            m4 = 20.0;
        }
        if (p.y == 4.0)
        {
            m0 = 119.0;
            m5 = 8.0;
        }
        if (p.y == 5.0)
        {
            m0 = 65.0;
            m1 = 42.0;
            m2 = 20.0;
        }
        if (p.y == 6.0)
        {
            m0 = 65.0;
            m1 = 54.0;
            m2 = 8.0;
        }
        if (p.y == 7.0)
        {
            m0 = 62.0;
        }
        if (p.y == 8.0)
        {
            m5 = 20.0;
        }
    }
    else
    {
        if (p.y == 0.0)
        {
            m0 = 65.0;
        }
        if (p.y == 1.0)
        {
            m0 = 127.0;
        }
        if (p.y == 2.0)
        {
            m0 = 127.0;
        }
        if (p.y == 3.0)
        {
            m0 = 73.0;
            m4 = 54.0;
        }
        if (p.y == 4.0)
        {
            m0 = 119.0;
            m5 = 8.0;
        }
        if (p.y == 5.0)
        {
            m0 = 65.0;
            m1 = 42.0;
            m2 = 20.0;
        }
        if (p.y == 6.0)
        {
            m0 = 65.0;
            m1 = 54.0;
            m2 = 8.0;
        }
        if (p.y == 7.0)
        {
            m0 = 62.0;
        }
        if (p.y == 8.0)
        {
            m5 = 20.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.477999985218048095703125, 0.33700001239776611328125, 0.2199999988079071044921875, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.851000010967254638671875, 0.72500002384185791015625, 0.5490000247955322265625, 1.0);
    }
    float param_4 = m2;
    float param_5 = p.x;
    if (bitAt(param_4, param_5) > 0.5)
    {
        return float4(0.70200002193450927734375, 0.56099998950958251953125, 0.388000011444091796875, 1.0);
    }
    float param_6 = m3;
    float param_7 = p.x;
    if (bitAt(param_6, param_7) > 0.5)
    {
        return float4(1.0, 0.82700002193450927734375, 0.352999985218048095703125, 1.0);
    }
    float param_8 = m4;
    float param_9 = p.x;
    if (bitAt(param_8, param_9) > 0.5)
    {
        return float4(0.1019999980926513671875, 0.063000001013278961181640625, 0.1410000026226043701171875, 1.0);
    }
    float param_10 = m5;
    float param_11 = p.x;
    if (bitAt(param_10, param_11) > 0.5)
    {
        return float4(0.910000026226043701171875, 0.638999998569488525390625, 0.231000006198883056640625, 1.0);
    }
    return float4(0.0);
}

static inline __attribute__((always_inline))
float bladeHeight(thread const float& c)
{
    float param = (c * 1.37000000476837158203125) + 0.5;
    return fast::max(0.0, floor(hash1(param) * 5.0) - 1.0);
}

static inline __attribute__((always_inline))
float hashB(thread float2& p)
{
    p = mod(p, float2(4096.0));
    float3 q = fract(p.xyx * float3(0.103100001811981201171875, 0.10300000011920928955078125, 0.097300000488758087158203125));
    q += float3(dot(q, q.yzx + float3(33.3300018310546875)));
    return fract((q.x + q.y) * q.z);
}

static inline __attribute__((always_inline))
float4 critter(thread const float& xi, thread const float& gy, thread const float& H, thread const float& speed, thread const float& cellW, thread const float& chance, thread const float& seed, thread const float2& size, thread const float& hopHeight, thread const float& hopRate, constant buf& _1832)
{
    float u = xi - (speed * _1832.time);
    float c = floor(u / cellW);
    float param = (c * 1.309999942779541015625) + seed;
    if (hash1(param) > chance)
    {
        return float4(0.0);
    }
    float param_1 = ((c * 1.309999942779541015625) + seed) + 2.0;
    float r = hash1(param_1);
    float param_2 = ((c * 1.309999942779541015625) + seed) + 1.0;
    float start = (c * cellW) + floor(hash1(param_2) * (cellW - size.x));
    float wx = start + floor(speed * _1832.time);
    float _1892;
    if (hopHeight > 0.0)
    {
        _1892 = floor(fast::max(0.0, sin((_1832.time * hopRate) + (r * 6.28299999237060546875))) * hopHeight);
    }
    else
    {
        _1892 = 0.0;
    }
    float hop = _1892;
    float param_3 = wx + floor(size.x * 0.5);
    float param_4 = H;
    float top = (groundY(param_3, param_4) - size.y) - hop;
    float2 p = float2(floor(xi - wx), gy - top);
    bool _1937 = p.x < 0.0;
    bool _1944;
    if (!_1937)
    {
        _1944 = p.y < 0.0;
    }
    else
    {
        _1944 = _1937;
    }
    bool _1953;
    if (!_1944)
    {
        _1953 = p.x >= size.x;
    }
    else
    {
        _1953 = _1944;
    }
    bool _1962;
    if (!_1953)
    {
        _1962 = p.y >= size.y;
    }
    else
    {
        _1962 = _1953;
    }
    if (_1962)
    {
        return float4(0.0);
    }
    if (speed < 0.0)
    {
        p.x = (size.x - 1.0) - p.x;
    }
    return float4(p, 1.0, r + ((hop > 0.0) ? 2.0 : 0.0));
}

static inline __attribute__((always_inline))
float4 spr_fox(thread const float2& p, thread const float& frame)
{
    bool _464 = p.x < 0.0;
    bool _471;
    if (!_464)
    {
        _471 = p.y < 0.0;
    }
    else
    {
        _471 = _464;
    }
    bool _479;
    if (!_471)
    {
        _479 = p.x >= 18.0;
    }
    else
    {
        _479 = _471;
    }
    bool _487;
    if (!_479)
    {
        _487 = p.y >= 8.0;
    }
    else
    {
        _487 = _479;
    }
    if (_487)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    float m2 = 0.0;
    float m3 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 0.0)
        {
            m0 = 81920.0;
        }
        if (p.y == 1.0)
        {
            m0 = 253952.0;
        }
        if (p.y == 2.0)
        {
            m0 = 221184.0;
            m2 = 3.0;
            m3 = 32768.0;
        }
        if (p.y == 3.0)
        {
            m0 = 16366.0;
            m2 = 114689.0;
            m3 = 131072.0;
        }
        if (p.y == 4.0)
        {
            m0 = 8188.0;
            m2 = 24576.0;
        }
        if (p.y == 5.0)
        {
            m0 = 8160.0;
            m1 = 8208.0;
        }
        if (p.y == 6.0)
        {
            m1 = 18504.0;
        }
        if (p.y == 7.0)
        {
            m3 = 33924.0;
        }
    }
    else
    {
        if (p.y == 0.0)
        {
            m0 = 81920.0;
        }
        if (p.y == 1.0)
        {
            m0 = 253952.0;
        }
        if (p.y == 2.0)
        {
            m0 = 221184.0;
            m2 = 3.0;
            m3 = 32768.0;
        }
        if (p.y == 3.0)
        {
            m0 = 16366.0;
            m2 = 114689.0;
            m3 = 131072.0;
        }
        if (p.y == 4.0)
        {
            m0 = 8188.0;
            m2 = 24576.0;
        }
        if (p.y == 5.0)
        {
            m0 = 8160.0;
            m1 = 8208.0;
        }
        if (p.y == 6.0)
        {
            m1 = 6240.0;
        }
        if (p.y == 7.0)
        {
            m3 = 6240.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.910000026226043701171875, 0.4550000131130218505859375, 0.231000006198883056640625, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.658999979496002197265625, 0.2709999978542327880859375, 0.16500000655651092529296875, 1.0);
    }
    float param_4 = m2;
    float param_5 = p.x;
    if (bitAt(param_4, param_5) > 0.5)
    {
        return float4(0.964999973773956298828125, 0.925000011920928955078125, 0.851000010967254638671875, 1.0);
    }
    float param_6 = m3;
    float param_7 = p.x;
    if (bitAt(param_6, param_7) > 0.5)
    {
        return float4(0.1019999980926513671875, 0.063000001013278961181640625, 0.1410000026226043701171875, 1.0);
    }
    return float4(0.0);
}

static inline __attribute__((always_inline))
float4 spr_rabbit(thread const float2& p, thread const float& frame)
{
    bool _656 = p.x < 0.0;
    bool _663;
    if (!_656)
    {
        _663 = p.y < 0.0;
    }
    else
    {
        _663 = _656;
    }
    bool _671;
    if (!_663)
    {
        _671 = p.x >= 10.0;
    }
    else
    {
        _671 = _663;
    }
    bool _678;
    if (!_671)
    {
        _678 = p.y >= 7.0;
    }
    else
    {
        _678 = _671;
    }
    if (_678)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    float m2 = 0.0;
    float m3 = 0.0;
    float m4 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 0.0)
        {
            m1 = 320.0;
        }
        if (p.y == 1.0)
        {
            m0 = 320.0;
        }
        if (p.y == 2.0)
        {
            m0 = 448.0;
        }
        if (p.y == 3.0)
        {
            m0 = 348.0;
            m3 = 128.0;
            m4 = 512.0;
        }
        if (p.y == 4.0)
        {
            m0 = 510.0;
        }
        if (p.y == 5.0)
        {
            m0 = 254.0;
            m1 = 256.0;
            m2 = 1.0;
        }
        if (p.y == 6.0)
        {
            m1 = 396.0;
        }
    }
    else
    {
        if (p.y == 0.0)
        {
            m1 = 640.0;
        }
        if (p.y == 1.0)
        {
            m0 = 320.0;
        }
        if (p.y == 2.0)
        {
            m0 = 224.0;
            m2 = 1.0;
        }
        if (p.y == 3.0)
        {
            m0 = 382.0;
            m2 = 1.0;
            m3 = 128.0;
            m4 = 512.0;
        }
        if (p.y == 4.0)
        {
            m0 = 254.0;
        }
        if (p.y == 5.0)
        {
            m1 = 771.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.862999975681304931640625, 0.82700002193450927734375, 0.94900000095367431640625, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.66299998760223388671875, 0.607999980449676513671875, 0.8159999847412109375, 1.0);
    }
    float param_4 = m2;
    float param_5 = p.x;
    if (bitAt(param_4, param_5) > 0.5)
    {
        return float4(1.0);
    }
    float param_6 = m3;
    float param_7 = p.x;
    if (bitAt(param_6, param_7) > 0.5)
    {
        return float4(0.1019999980926513671875, 0.063000001013278961181640625, 0.1410000026226043701171875, 1.0);
    }
    float param_8 = m4;
    float param_9 = p.x;
    if (bitAt(param_8, param_9) > 0.5)
    {
        return float4(1.0, 0.62000000476837158203125, 0.78799998760223388671875, 1.0);
    }
    return float4(0.0);
}

static inline __attribute__((always_inline))
float4 spr_frog(thread const float2& p, thread const float& frame)
{
    bool _836 = p.x < 0.0;
    bool _843;
    if (!_836)
    {
        _843 = p.y < 0.0;
    }
    else
    {
        _843 = _836;
    }
    bool _850;
    if (!_843)
    {
        _850 = p.x >= 8.0;
    }
    else
    {
        _850 = _843;
    }
    bool _857;
    if (!_850)
    {
        _857 = p.y >= 5.0;
    }
    else
    {
        _857 = _850;
    }
    if (_857)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    float m2 = 0.0;
    float m3 = 0.0;
    float m4 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 0.0)
        {
            m2 = 96.0;
        }
        if (p.y == 1.0)
        {
            m0 = 144.0;
            m2 = 32.0;
            m3 = 64.0;
        }
        if (p.y == 2.0)
        {
            m0 = 254.0;
        }
        if (p.y == 3.0)
        {
            m0 = 155.0;
            m1 = 4.0;
            m4 = 96.0;
        }
        if (p.y == 4.0)
        {
            m1 = 59.0;
        }
    }
    else
    {
        if (p.y == 0.0)
        {
            m2 = 96.0;
        }
        if (p.y == 1.0)
        {
            m0 = 144.0;
            m2 = 32.0;
            m3 = 64.0;
        }
        if (p.y == 2.0)
        {
            m0 = 255.0;
        }
        if (p.y == 3.0)
        {
            m0 = 74.0;
            m1 = 4.0;
            m4 = 48.0;
        }
        if (p.y == 4.0)
        {
            m1 = 129.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.3729999959468841552734375, 0.82700002193450927734375, 0.4199999868869781494140625, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.18400000035762786865234375, 0.56099998950958251953125, 0.2899999916553497314453125, 1.0);
    }
    float param_4 = m2;
    float param_5 = p.x;
    if (bitAt(param_4, param_5) > 0.5)
    {
        return float4(1.0);
    }
    float param_6 = m3;
    float param_7 = p.x;
    if (bitAt(param_6, param_7) > 0.5)
    {
        return float4(0.1019999980926513671875, 0.063000001013278961181640625, 0.1410000026226043701171875, 1.0);
    }
    float param_8 = m4;
    float param_9 = p.x;
    if (bitAt(param_8, param_9) > 0.5)
    {
        return float4(0.84700000286102294921875, 0.94900000095367431640625, 0.54100000858306884765625, 1.0);
    }
    return float4(0.0);
}

static inline __attribute__((always_inline))
float4 spr_snail(thread const float2& p, thread const float& frame)
{
    bool _994 = p.x < 0.0;
    bool _1001;
    if (!_994)
    {
        _1001 = p.y < 0.0;
    }
    else
    {
        _1001 = _994;
    }
    bool _1008;
    if (!_1001)
    {
        _1008 = p.x >= 9.0;
    }
    else
    {
        _1008 = _1001;
    }
    bool _1015;
    if (!_1008)
    {
        _1015 = p.y >= 6.0;
    }
    else
    {
        _1015 = _1008;
    }
    if (_1015)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    float m2 = 0.0;
    float m3 = 0.0;
    float m4 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 0.0)
        {
            m0 = 28.0;
            m4 = 256.0;
        }
        if (p.y == 1.0)
        {
            m0 = 34.0;
            m1 = 28.0;
            m2 = 256.0;
        }
        if (p.y == 2.0)
        {
            m0 = 26.0;
            m1 = 36.0;
            m2 = 128.0;
        }
        if (p.y == 3.0)
        {
            m0 = 38.0;
            m1 = 24.0;
            m2 = 128.0;
        }
        if (p.y == 4.0)
        {
            m2 = 511.0;
        }
        if (p.y == 5.0)
        {
            m3 = 254.0;
        }
    }
    else
    {
        if (p.y == 0.0)
        {
            m0 = 28.0;
            m4 = 128.0;
        }
        if (p.y == 1.0)
        {
            m0 = 34.0;
            m1 = 28.0;
            m2 = 128.0;
        }
        if (p.y == 2.0)
        {
            m0 = 26.0;
            m1 = 36.0;
            m2 = 128.0;
        }
        if (p.y == 3.0)
        {
            m0 = 38.0;
            m1 = 24.0;
            m2 = 128.0;
        }
        if (p.y == 4.0)
        {
            m2 = 255.0;
        }
        if (p.y == 5.0)
        {
            m3 = 255.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.7730000019073486328125, 0.4199999868869781494140625, 0.8389999866485595703125, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.4900000095367431640625, 0.2269999980926513671875, 0.611999988555908203125, 1.0);
    }
    float param_4 = m2;
    float param_5 = p.x;
    if (bitAt(param_4, param_5) > 0.5)
    {
        return float4(0.94900000095367431640625, 0.851000010967254638671875, 0.65100002288818359375, 1.0);
    }
    float param_6 = m3;
    float param_7 = p.x;
    if (bitAt(param_6, param_7) > 0.5)
    {
        return float4(0.78799998760223388671875, 0.658999979496002197265625, 0.45899999141693115234375, 1.0);
    }
    float param_8 = m4;
    float param_9 = p.x;
    if (bitAt(param_8, param_9) > 0.5)
    {
        return float4(0.1019999980926513671875, 0.063000001013278961181640625, 0.1410000026226043701171875, 1.0);
    }
    return float4(0.0);
}

static inline __attribute__((always_inline))
float4 spr_slime(thread const float2& p, thread const float& frame)
{
    bool _1161 = p.x < 0.0;
    bool _1168;
    if (!_1161)
    {
        _1168 = p.y < 0.0;
    }
    else
    {
        _1168 = _1161;
    }
    bool _1176;
    if (!_1168)
    {
        _1176 = p.x >= 12.0;
    }
    else
    {
        _1176 = _1168;
    }
    bool _1183;
    if (!_1176)
    {
        _1183 = p.y >= 8.0;
    }
    else
    {
        _1183 = _1176;
    }
    if (_1183)
    {
        return float4(0.0);
    }
    float m0 = 0.0;
    float m1 = 0.0;
    float m2 = 0.0;
    float m3 = 0.0;
    float m4 = 0.0;
    if (frame < 0.5)
    {
        if (p.y == 1.0)
        {
            m0 = 240.0;
        }
        if (p.y == 2.0)
        {
            m0 = 780.0;
            m1 = 240.0;
        }
        if (p.y == 3.0)
        {
            m0 = 2050.0;
            m1 = 2020.0;
            m2 = 24.0;
        }
        if (p.y == 4.0)
        {
            m0 = 2050.0;
            m1 = 1748.0;
            m2 = 8.0;
            m3 = 288.0;
        }
        if (p.y == 5.0)
        {
            m0 = 2049.0;
            m1 = 1230.0;
            m3 = 288.0;
            m4 = 528.0;
        }
        if (p.y == 6.0)
        {
            m0 = 2049.0;
            m1 = 2046.0;
        }
        if (p.y == 7.0)
        {
            m0 = 2046.0;
        }
    }
    else
    {
        if (p.y == 2.0)
        {
            m0 = 240.0;
        }
        if (p.y == 3.0)
        {
            m0 = 780.0;
            m1 = 240.0;
        }
        if (p.y == 4.0)
        {
            m0 = 2050.0;
            m1 = 1748.0;
            m2 = 8.0;
            m3 = 288.0;
        }
        if (p.y == 5.0)
        {
            m0 = 1.0;
            m1 = 3274.0;
            m2 = 4.0;
            m3 = 288.0;
            m4 = 528.0;
        }
        if (p.y == 6.0)
        {
            m0 = 2049.0;
            m1 = 2046.0;
        }
        if (p.y == 7.0)
        {
            m0 = 4095.0;
        }
    }
    float param = m0;
    float param_1 = p.x;
    if (bitAt(param, param_1) > 0.5)
    {
        return float4(0.05099999904632568359375, 0.0309999994933605194091796875, 0.12899999320507049560546875, 1.0);
    }
    float param_2 = m1;
    float param_3 = p.x;
    if (bitAt(param_2, param_3) > 0.5)
    {
        return float4(0.4199999868869781494140625, 0.310000002384185791015625, 0.84700000286102294921875, 1.0);
    }
    float param_4 = m2;
    float param_5 = p.x;
    if (bitAt(param_4, param_5) > 0.5)
    {
        return float4(0.913999974727630615234375, 0.885999977588653564453125, 1.0, 1.0);
    }
    float param_6 = m3;
    float param_7 = p.x;
    if (bitAt(param_6, param_7) > 0.5)
    {
        return float4(0.05099999904632568359375, 0.0309999994933605194091796875, 0.12899999320507049560546875, 1.0);
    }
    float param_8 = m4;
    float param_9 = p.x;
    if (bitAt(param_8, param_9) > 0.5)
    {
        return float4(1.0, 0.477999985218048095703125, 0.77600002288818359375, 1.0);
    }
    return float4(0.0);
}

fragment main0_out main0(main0_in in [[stage_in]], constant buf& _1832 [[buffer(0)]])
{
    main0_out out = {};
    float2 g = floor(in.qt_TexCoord0 * _1832.resolution) + _1832.offset;
    float H = _1832.resolution.y;
    float2 param = g;
    float th = bayer(param);
    float tick = floor(_1832.time * 4.0);
    float s = fast::clamp(g.y / (H * 0.7400000095367431640625), 0.0, 1.0) * 6.0;
    int band = int(floor(s));
    int _2107;
    if (fract(s) > th)
    {
        _2107 = band + 1;
    }
    else
    {
        _2107 = band;
    }
    int param_1 = _2107;
    float3 col = skyBand(param_1);
    if (g.y < (H * 0.62000000476837158203125))
    {
        float2 param_2 = g;
        float _2127 = hash(param_2);
        float h = _2127;
        if (h > 0.995500028133392333984375)
        {
            float2 param_3 = g + float2(3.099999904632568359375);
            float _2140 = hash(param_3);
            bool on = fract(_2140 + (tick * 0.12999999523162841796875)) > 0.20000000298023223876953125;
            if (on)
            {
                float2 param_4 = g + float2(1.7000000476837158203125);
                float _2155 = hash(param_4);
                col = select(float3(1.0, 0.964999973773956298828125, 0.834999978542327880859375), float3(0.658999979496002197265625, 0.9409999847412109375, 1.0), bool3(_2155 > 0.699999988079071044921875));
            }
        }
        float2 cell = floor(g / float2(9.0));
        float2 param_5 = cell + float2(11.0);
        float _2174 = hash(param_5);
        if (_2174 > 0.930000007152557373046875)
        {
            float2 c = (cell * 9.0) + float2(4.0);
            float2 d = abs(g - c);
            float2 param_6 = cell;
            float _2192 = hash(param_6);
            float arm = (fract(_2192 + (tick * 0.070000000298023223876953125)) > 0.5) ? 2.0 : 1.0;
            bool _2202 = d.x == 0.0;
            bool _2209;
            if (_2202)
            {
                _2209 = d.y <= arm;
            }
            else
            {
                _2209 = _2202;
            }
            bool _2223;
            if (!_2209)
            {
                bool _2215 = d.y == 0.0;
                bool _2222;
                if (_2215)
                {
                    _2222 = d.x <= arm;
                }
                else
                {
                    _2222 = _2215;
                }
                _2223 = _2222;
            }
            else
            {
                _2223 = _2209;
            }
            if (_2223)
            {
                col = float3(1.0, 0.964999973773956298828125, 0.834999978542327880859375);
            }
        }
    }
    float3 _2314;
    for (int k = 0; k < 2; k++)
    {
        float speed = (k == 0) ? 1.2999999523162841796875 : 2.400000095367431640625;
        float scale = (k == 0) ? 0.017999999225139617919921875 : 0.026000000536441802978515625;
        float top = (k == 0) ? 0.07999999821186065673828125 : 0.300000011920928955078125;
        float bottom = (k == 0) ? 0.2800000011920928955078125 : 0.4799999892711639404296875;
        float2 gk = g + float2(float(k) * 977.0, 0.0);
        float2 param_7 = gk;
        float param_8 = speed;
        float param_9 = scale;
        float param_10 = top;
        float param_11 = bottom;
        float param_12 = H;
        if (cloudAt(param_7, param_8, param_9, param_10, param_11, param_12, _1832))
        {
            float2 param_13 = gk + float2(0.0, 2.0);
            float param_14 = speed;
            float param_15 = scale;
            float param_16 = top;
            float param_17 = bottom;
            float param_18 = H;
            bool below = cloudAt(param_13, param_14, param_15, param_16, param_17, param_18, _1832);
            float2 param_19 = gk - float2(0.0, 2.0);
            float param_20 = speed;
            float param_21 = scale;
            float param_22 = top;
            float param_23 = bottom;
            float param_24 = H;
            bool above = cloudAt(param_19, param_20, param_21, param_22, param_23, param_24, _1832);
            if (!below)
            {
                _2314 = float3(0.35699999332427978515625, 0.24699999392032623291015625, 0.56099998950958251953125);
            }
            else
            {
                _2314 = select(float3(0.545000016689300537109375, 0.4199999868869781494140625, 0.749000012874603271484375), float3(0.78799998760223388671875, 0.6549999713897705078125, 0.910000026226043701171875), bool3(!above));
            }
            col = _2314;
        }
    }
    float2 moonC = float2(floor(_1832.desktopWidth * 0.7200000286102294921875), floor(H * 0.17000000178813934326171875));
    float R = floor(H * 0.085000000894069671630859375);
    float md = length((g + float2(0.5)) - moonC);
    bool _2356 = md >= R;
    bool _2363;
    if (_2356)
    {
        _2363 = md < (R + 7.0);
    }
    else
    {
        _2363 = _2356;
    }
    bool _2375;
    if (_2363)
    {
        _2375 = ((((R + 7.0) - md) / 7.0) * 0.800000011920928955078125) > th;
    }
    else
    {
        _2375 = _2363;
    }
    if (_2375)
    {
        col = mix(col, float3(0.310000002384185791015625, 0.20000000298023223876953125, 0.519999980926513671875), float3(0.800000011920928955078125));
    }
    if (md < R)
    {
        col = float3(0.9570000171661376953125, 0.90600001811981201171875, 0.757000029087066650390625);
        float limb = length(((g + float2(0.5)) - moonC) + float2(R * 0.25, R * 0.25)) / R;
        if (limb > (1.0499999523162841796875 + (th * 0.20000000298023223876953125)))
        {
            col = float3(0.808000028133392333984375, 0.717999994754791259765625, 0.552999973297119140625);
        }
        for (int i = 0; i < 4; i++)
        {
            float fi = float(i);
            float param_25 = fi + 1.0;
            float param_26 = fi + 7.0;
            float2 cpos = moonC + floor((float2(hash1(param_25) - 0.5, hash1(param_26) - 0.5) * R) * 1.10000002384185791015625);
            float param_27 = fi + 3.0;
            float cr = 2.0 + floor((hash1(param_27) * R) * 0.180000007152557373046875);
            float cd = length((g + float2(0.5)) - cpos);
            if (cd < cr)
            {
                col = float3(0.808000028133392333984375, 0.717999994754791259765625, 0.552999973297119140625);
            }
            else
            {
                bool _2475 = cd < (cr + 1.0);
                bool _2483;
                if (_2475)
                {
                    _2483 = g.y < cpos.y;
                }
                else
                {
                    _2483 = _2475;
                }
                if (_2483)
                {
                    col = float3(0.97850000858306884765625, 0.953000009059906005859375, 0.8784999847412109375);
                }
            }
        }
    }
    float slot = floor(_1832.time / 9.0);
    float p = fract(_1832.time / 9.0) * 6.0;
    bool _2504 = p < 1.0;
    bool _2513;
    if (_2504)
    {
        float2 param_28 = float2(slot, 3.2999999523162841796875);
        float _2511 = hash(param_28);
        _2513 = _2511 > 0.300000011920928955078125;
    }
    else
    {
        _2513 = _2504;
    }
    if (_2513)
    {
        float2 param_29 = float2(slot, 1.10000002384185791015625);
        float _2524 = hash(param_29);
        float2 param_30 = float2(slot, 2.2000000476837158203125);
        float _2533 = hash(param_30);
        float2 start = float2(_1832.offset.x + (_1832.resolution.x * _2524), H * (0.0500000007450580596923828125 + (0.20000000298023223876953125 * _2533)));
        float2 param_31 = float2(slot, 4.400000095367431640625);
        float _2543 = hash(param_31);
        float dirx = (_2543 > 0.5) ? 1.0 : (-1.0);
        float2 head = floor(start + (((float2(dirx, 0.5) * p) * H) * 0.5));
        for (int i_1 = 0; i_1 < 10; i_1++)
        {
            float2 tp = head - floor(float2(dirx, 0.5) * float(i_1));
            if (all(g == tp))
            {
                col = mix(float3(1.0, 0.964999973773956298828125, 0.834999978542327880859375), col, float3(float(i_1) / 10.0));
            }
        }
    }
    float period = 40.0;
    float trip = floor(_1832.time / period);
    float tt = mod(_1832.time, period);
    float2 param_32 = float2(trip, 7.69999980926513671875);
    float _2609 = hash(param_32);
    float dir = (_2609 > 0.5) ? 1.0 : (-1.0);
    float span = _1832.desktopWidth + 160.0;
    float lead = (tt * (span / 26.0)) - 80.0;
    float2 param_33 = float2(trip, 8.80000019073486328125);
    float _2630 = hash(param_33);
    float baseY = H * (0.119999997317790985107421875 + (0.2199999988079071044921875 * _2630));
    for (int i_2 = 0; i_2 < 6; i_2++)
    {
        float fi_1 = float(i_2);
        float param_34 = fi_1 + trip;
        float bx = (lead - (fi_1 * 14.0)) - floor(hash1(param_34) * 10.0);
        if (dir < 0.0)
        {
            bx = _1832.desktopWidth - bx;
        }
        float param_35 = (fi_1 * 3.0) + trip;
        float by = ((baseY + floor(sin((_1832.time * 2.099999904632568359375) + (fi_1 * 1.7000000476837158203125)) * 4.0)) + floor(hash1(param_35) * 16.0)) - 8.0;
        float2 bp = g - floor(float2(bx, by));
        if (dir < 0.0)
        {
            bp.x = 10.0 - bp.x;
        }
        float2 param_36 = bp;
        float param_37 = mod(floor((_1832.time * 7.0) + (fi_1 * 1.2999999523162841796875)), 2.0);
        float3 param_38 = col;
        float4 param_39 = spr_bat(param_36, param_37);
        paint(param_38, param_39);
        col = param_38;
    }
    float xf = g.x + (_1832.time * 0.60000002384185791015625);
    float param_40 = xf;
    float param_41 = H * 0.62000000476837158203125;
    float param_42 = H * 0.300000011920928955078125;
    float param_43 = 2.0;
    float far = range(param_40, param_41, param_42, param_43);
    if (g.y >= floor(far))
    {
        float depth = g.y - floor(far);
        col = select(float3(0.16500000655651092529296875, 0.1019999980926513671875, 0.333000004291534423828125), float3(0.122000001370906829833984375, 0.078000001609325408935546875, 0.25499999523162841796875), bool3((depth / (H * 0.25)) > (th + 0.3499999940395355224609375)));
        float snow = fast::max(0.0, (H * 0.5) - far) * 0.449999988079071044921875;
        if (depth < (snow - (th * 3.0)))
        {
            col = float3(0.811999976634979248046875, 0.768999993801116943359375, 1.0);
        }
        else
        {
            if ((depth < (snow + 1.0)) && (th < 0.300000011920928955078125))
            {
                col = float3(0.552999973297119140625, 0.4939999878406524658203125, 0.783999979496002197265625);
            }
        }
    }
    float xm = g.x + (_1832.time * 1.60000002384185791015625);
    float param_44 = xm;
    float param_45 = H * 0.7400000095367431640625;
    float param_46 = H * 0.14000000059604644775390625;
    float param_47 = 7.0;
    float mid = range(param_44, param_45, param_46, param_47);
    if (g.y >= floor(mid))
    {
        col = select(float3(0.105999998748302459716796875, 0.16500000655651092529296875, 0.2899999916553497314453125), float3(0.17599999904632568359375, 0.2899999916553497314453125, 0.41600000858306884765625), bool3((g.y - floor(mid)) < 2.0));
    }
    float c_1 = floor(xm / 230.0);
    float param_48 = c_1 + 140.0;
    if (hash1(param_48) > 0.449999988079071044921875)
    {
        float param_49 = c_1 + 141.0;
        float dx0 = ((c_1 * 230.0) + 20.0) + floor(hash1(param_49) * 180.0);
        float param_50 = dx0 + 6.0;
        float param_51 = H * 0.7400000095367431640625;
        float param_52 = H * 0.14000000059604644775390625;
        float param_53 = 7.0;
        float foot = floor(range(param_50, param_51, param_52, param_53)) + 1.0;
        float2 dp = float2(floor(xm) - dx0, g.y - (foot - 9.0));
        float param_54 = c_1 + 142.0;
        if (hash1(param_54) > 0.5)
        {
            dp.x = 11.0 - dp.x;
        }
        float param_55 = c_1 + 143.0;
        float up = (fract((_1832.time / 11.0) + hash1(param_55)) < 0.300000011920928955078125) ? 0.0 : 1.0;
        float2 param_56 = dp;
        float param_57 = up;
        float3 param_58 = col;
        float4 param_59 = spr_deer(param_56, param_57);
        paint(param_58, param_59);
        col = param_58;
    }
    float xn = g.x + (_1832.time * 3.2000000476837158203125);
    float xi = floor(xn);
    float param_60 = xi;
    float param_61 = H;
    float ground = groundY(param_60, param_61);
    float cellW = 13.0;
    for (int k_1 = -1; k_1 <= 1; k_1++)
    {
        float c_2 = floor(xn / cellW) + float(k_1);
        float param_62 = c_2;
        if (hash1(param_62) > 0.4199999868869781494140625)
        {
            float param_63 = c_2 + 9.0;
            float cx = ((c_2 * cellW) + 6.0) + floor((hash1(param_63) - 0.5) * 6.0);
            float param_64 = c_2 + 4.0;
            float height = 16.0 + floor(hash1(param_64) * 26.0);
            float param_65 = cx;
            float param_66 = H;
            float base = groundY(param_65, param_66) + 1.0;
            float top_1 = base - height;
            float dy = g.y - top_1;
            float halfW = floor((dy * 0.2800000011920928955078125) + (mod(dy, 7.0) * 0.449999988079071044921875));
            bool _3019 = dy >= 0.0;
            bool _3027;
            if (_3019)
            {
                _3027 = g.y < (base - 3.0);
            }
            else
            {
                _3027 = _3019;
            }
            bool _3036;
            if (_3027)
            {
                _3036 = abs(xn - cx) <= halfW;
            }
            else
            {
                _3036 = _3027;
            }
            if (_3036)
            {
                col = float3(0.05900000035762786865234375, 0.122000001370906829833984375, 0.180000007152557373046875);
            }
            bool _3045 = g.y >= (base - 4.0);
            bool _3052;
            if (_3045)
            {
                _3052 = g.y <= base;
            }
            else
            {
                _3052 = _3045;
            }
            bool _3060;
            if (_3052)
            {
                _3060 = abs(xn - cx) < 1.0;
            }
            else
            {
                _3060 = _3052;
            }
            if (_3060)
            {
                col = float3(0.05900000035762786865234375, 0.122000001370906829833984375, 0.180000007152557373046875);
            }
            float param_67 = c_2 + 20.0;
            if (hash1(param_67) > 0.86000001430511474609375)
            {
                float2 op = float2(floor(xn) - (cx - 3.0), g.y - (top_1 - 6.0));
                float param_68 = c_2 + 21.0;
                float blink = float(fract((_1832.time * 0.25) + hash1(param_68)) < 0.0500000007450580596923828125);
                float2 param_69 = op;
                float param_70 = blink;
                float3 param_71 = col;
                float4 param_72 = spr_owl(param_69, param_70);
                paint(param_71, param_72);
                col = param_71;
            }
        }
    }
    float lean = floor((sin((_1832.time * 1.39999997615814208984375) - (xi * 0.0599999986588954925537109375)) * 1.39999997615814208984375) + 0.5);
    float up_1 = ground - g.y;
    if ((up_1 >= 1.0) && (up_1 <= 4.0))
    {
        float _3136;
        if (up_1 <= 1.0)
        {
            float param_73 = xi;
            _3136 = bladeHeight(param_73);
        }
        else
        {
            float param_74 = xi - fast::clamp(lean, -1.0, 1.0);
            _3136 = bladeHeight(param_74);
        }
        float bh = _3136;
        if (up_1 <= bh)
        {
            col = select(float3(0.17299999296665191650390625, 0.477999985218048095703125, 0.352999985218048095703125), float3(0.3729999959468841552734375, 0.749000012874603271484375, 0.477999985218048095703125), bool3(up_1 == bh));
        }
    }
    float3 _3273;
    for (int k_2 = -1; k_2 <= 1; k_2++)
    {
        float c_3 = floor(xi / 11.0) + float(k_2);
        float param_75 = c_3 + 50.0;
        if (hash1(param_75) > 0.5)
        {
            float param_76 = c_3 + 51.0;
            float fx = ((c_3 * 11.0) + 2.0) + floor(hash1(param_76) * 7.0);
            float param_77 = fx;
            float param_78 = H;
            float fb = groundY(param_77, param_78);
            float param_79 = c_3 + 52.0;
            float sh = 2.0 + floor(hash1(param_79) * 3.0);
            float hy = (fb - sh) - 2.0;
            float hx = fx + fast::clamp(lean, -1.0, 1.0);
            bool _3225 = xi == fx;
            bool _3234;
            if (_3225)
            {
                _3234 = g.y >= (fb - sh);
            }
            else
            {
                _3234 = _3225;
            }
            bool _3241;
            if (_3234)
            {
                _3241 = g.y < fb;
            }
            else
            {
                _3241 = _3234;
            }
            if (_3241)
            {
                col = float3(0.114000000059604644775390625, 0.310000002384185791015625, 0.2669999897480010986328125);
            }
            float2 d_1 = float2(xi - hx, g.y - hy);
            float man = abs(d_1.x) + abs(d_1.y);
            float param_80 = c_3 + 53.0;
            float pick = hash1(param_80);
            if (pick > 0.660000026226043701171875)
            {
                _3273 = float3(1.0, 0.477999985218048095703125, 0.77600002288818359375);
            }
            else
            {
                _3273 = select(float3(1.0, 0.834999978542327880859375, 0.352999985218048095703125), float3(0.3689999878406524658203125, 0.902000010013580322265625, 1.0), bool3(pick > 0.3300000131130218505859375));
            }
            float3 petal = _3273;
            if (man == 1.0)
            {
                col = petal;
            }
            if (man == 0.0)
            {
                col = select(float3(1.0, 0.834999978542327880859375, 0.352999985218048095703125), float3(0.976000010967254638671875, 0.910000026226043701171875, 0.800000011920928955078125), bool3((pick > 0.3300000131130218505859375) && (pick <= 0.660000026226043701171875)));
            }
        }
    }
    for (int k_3 = -1; k_3 <= 1; k_3++)
    {
        float c_4 = floor(xi / 43.0) + float(k_3);
        float param_81 = c_4 + 70.0;
        if (hash1(param_81) > 0.550000011920928955078125)
        {
            float param_82 = c_4 + 71.0;
            float mx = ((c_4 * 43.0) + 4.0) + floor(hash1(param_82) * 34.0);
            float param_83 = mx;
            float param_84 = H;
            float mb = groundY(param_83, param_84);
            float dx = xi - mx;
            float row = mb - g.y;
            bool _3364 = (row == 1.0) || (row == 2.0);
            bool _3370;
            if (_3364)
            {
                _3370 = abs(dx) <= 1.0;
            }
            else
            {
                _3370 = _3364;
            }
            if (_3370)
            {
                col = select(float3(0.976000010967254638671875, 0.910000026226043701171875, 0.800000011920928955078125), float3(0.78079998493194580078125, 0.727999985218048095703125, 0.63999998569488525390625), bool3((abs(dx) == 1.0) && (row == 1.0)));
            }
            bool _3386 = row == 3.0;
            bool _3392;
            if (_3386)
            {
                _3392 = abs(dx) <= 3.0;
            }
            else
            {
                _3392 = _3386;
            }
            if (_3392)
            {
                col = float3(0.587999999523162841796875, 0.13300000131130218505859375, 0.259000003337860107421875);
            }
            bool _3400 = row == 4.0;
            bool _3406;
            if (_3400)
            {
                _3406 = abs(dx) <= 3.0;
            }
            else
            {
                _3406 = _3400;
            }
            if (_3406)
            {
                col = select(float3(0.885999977588653564453125, 0.24699999392032623291015625, 0.3409999907016754150390625), float3(0.976000010967254638671875, 0.910000026226043701171875, 0.800000011920928955078125), bool3((dx == (-2.0)) || (dx == 2.0)));
            }
            bool _3420 = row == 5.0;
            bool _3426;
            if (_3420)
            {
                _3426 = abs(dx) <= 2.0;
            }
            else
            {
                _3426 = _3420;
            }
            if (_3426)
            {
                col = select(float3(0.885999977588653564453125, 0.24699999392032623291015625, 0.3409999907016754150390625), float3(0.976000010967254638671875, 0.910000026226043701171875, 0.800000011920928955078125), bool3(dx == 0.0));
            }
            bool _3434 = row == 6.0;
            bool _3440;
            if (_3434)
            {
                _3440 = abs(dx) <= 1.0;
            }
            else
            {
                _3440 = _3434;
            }
            if (_3440)
            {
                col = float3(0.885999977588653564453125, 0.24699999392032623291015625, 0.3409999907016754150390625);
            }
        }
    }
    float depth_1 = g.y - ground;
    if (depth_1 >= 0.0)
    {
        float param_85 = floor(xi / 2.0) + 7.0;
        float grassDepth = 4.0 + floor(hash1(param_85) * 3.0);
        if (depth_1 == 0.0)
        {
            col = float3(0.3729999959468841552734375, 0.749000012874603271484375, 0.477999985218048095703125);
        }
        else
        {
            if (depth_1 < 3.0)
            {
                col = float3(0.17299999296665191650390625, 0.477999985218048095703125, 0.352999985218048095703125);
            }
            else
            {
                if (depth_1 < grassDepth)
                {
                    col = float3(0.114000000059604644775390625, 0.310000002384185791015625, 0.2669999897480010986328125);
                }
                else
                {
                    float t = depth_1 / fast::max(1.0, H - ground);
                    col = float3(0.23499999940395355224609375, 0.1410000026226043701171875, 0.25499999523162841796875);
                    if (depth_1 == grassDepth)
                    {
                        col = float3(0.15299999713897705078125, 0.0900000035762786865234375, 0.18400000035762786865234375);
                    }
                    if (t > (0.4000000059604644775390625 + ((th - 0.5) * 0.3499999940395355224609375)))
                    {
                        col = float3(0.15299999713897705078125, 0.0900000035762786865234375, 0.18400000035762786865234375);
                    }
                    if (t > (0.7799999713897705078125 + ((th - 0.5) * 0.300000011920928955078125)))
                    {
                        col = float3(0.07500000298023223876953125, 0.0430000014603137969970703125, 0.105999998748302459716796875);
                    }
                    bool _3519 = depth_1 > (grassDepth + 1.0);
                    bool _3532;
                    if (_3519)
                    {
                        float2 param_86 = float2(xi, g.y) + float2(13.0);
                        float _3529 = hashB(param_86);
                        _3532 = _3529 > 0.98500001430511474609375;
                    }
                    else
                    {
                        _3532 = _3519;
                    }
                    if (_3532)
                    {
                        col = float3(0.333000004291534423828125, 0.21199999749660491943359375, 0.333000004291534423828125);
                    }
                    float2 q = float2(xi, g.y);
                    float2 sc = floor(q / float2(15.0, 9.0));
                    for (int j = 0; j < 4; j++)
                    {
                        float2 cell_1 = sc - float2(float(j - ((j / 2) * 2)), float(j / 2));
                        float2 param_87 = cell_1 + float2(31.0);
                        float _3574 = hashB(param_87);
                        if (_3574 > 0.62000000476837158203125)
                        {
                            float2 param_88 = cell_1 + float2(32.0);
                            float _3584 = hashB(param_88);
                            float rx = 2.5 + floor(_3584 * 2.5);
                            float2 r = float2(rx, fast::max(2.2000000476837158203125, rx * 0.7200000286102294921875));
                            float2 param_89 = cell_1 + float2(34.0);
                            float _3601 = hashB(param_89);
                            float2 param_90 = cell_1 + float2(35.0);
                            float _3610 = hashB(param_90);
                            float2 cen = (cell_1 * float2(15.0, 9.0)) + float2(5.0 + floor(_3601 * 5.0), 4.0 + floor(_3610 * 2.0));
                            float2 d_2 = ((q + float2(0.5)) - cen) / r;
                            float e = length(d_2);
                            bool _3628 = e < 1.0;
                            bool _3643;
                            if (_3628)
                            {
                                float param_91 = cen.x;
                                float param_92 = H;
                                _3643 = (cen.y - groundY(param_91, param_92)) > (grassDepth + 4.0);
                            }
                            else
                            {
                                _3643 = _3628;
                            }
                            if (_3643)
                            {
                                col = float3(0.352999985218048095703125, 0.2899999916553497314453125, 0.4309999942779541015625);
                                bool _3651 = d_2.y < (-0.3499999940395355224609375);
                                bool _3657;
                                if (_3651)
                                {
                                    _3657 = d_2.x < 0.449999988079071044921875;
                                }
                                else
                                {
                                    _3657 = _3651;
                                }
                                if (_3657)
                                {
                                    col = float3(0.54100000858306884765625, 0.4709999859333038330078125, 0.658999979496002197265625);
                                }
                                bool _3662 = e > 0.7799999713897705078125;
                                bool _3669;
                                if (_3662)
                                {
                                    _3669 = d_2.y > (-0.20000000298023223876953125);
                                }
                                else
                                {
                                    _3669 = _3662;
                                }
                                if (_3669)
                                {
                                    col = float3(0.1019999980926513671875, 0.063000001013278961181640625, 0.1410000026226043701171875);
                                }
                            }
                        }
                    }
                    float2 gc = floor(q / float2(37.0, 13.0));
                    float2 param_93 = gc + float2(90.0);
                    float _3686 = hash(param_93);
                    if (_3686 > 0.7200000286102294921875)
                    {
                        float2 param_94 = gc + float2(91.0);
                        float _3698 = hash(param_94);
                        float2 param_95 = gc + float2(92.0);
                        float _3708 = hash(param_95);
                        float2 gp = (gc * float2(37.0, 13.0)) + float2(6.0 + floor(_3698 * 25.0), 4.0 + floor(_3708 * 5.0));
                        float2 d_3 = q - gp;
                        float man_1 = abs(d_3.x) + abs(d_3.y);
                        bool _3727 = man_1 <= 2.0;
                        bool _3742;
                        if (_3727)
                        {
                            float param_96 = gp.x;
                            float param_97 = H;
                            _3742 = (gp.y - groundY(param_96, param_97)) > (grassDepth + 5.0);
                        }
                        else
                        {
                            _3742 = _3727;
                        }
                        if (_3742)
                        {
                            bool _3747 = d_3.y < 0.0;
                            bool _3760;
                            if (!_3747)
                            {
                                bool _3753 = d_3.y == 0.0;
                                bool _3759;
                                if (_3753)
                                {
                                    _3759 = d_3.x < 0.0;
                                }
                                else
                                {
                                    _3759 = _3753;
                                }
                                _3760 = _3759;
                            }
                            else
                            {
                                _3760 = _3747;
                            }
                            col = select(float3(0.208000004291534423828125, 0.72200000286102294921875, 0.8780000209808349609375), float3(0.658999979496002197265625, 0.9409999847412109375, 1.0), bool3(_3760));
                            bool _3767 = man_1 == 0.0;
                            bool _3782;
                            if (_3767)
                            {
                                float2 param_98 = gc + float2(93.0);
                                float _3778 = hash(param_98);
                                _3782 = fract((_1832.time * 0.3499999940395355224609375) + _3778) < 0.119999997317790985107421875;
                            }
                            else
                            {
                                _3782 = _3767;
                            }
                            if (_3782)
                            {
                                col = float3(1.0);
                            }
                            bool _3787 = man_1 == 2.0;
                            bool _3793;
                            if (_3787)
                            {
                                _3793 = d_3.y > 0.0;
                            }
                            else
                            {
                                _3793 = _3787;
                            }
                            if (_3793)
                            {
                                col = float3(0.1550000011920928955078125, 0.3925000131130218505859375, 0.509500026702880859375);
                            }
                        }
                        float2 param_99 = gc + float2(93.0);
                        float _3807 = hash(param_99);
                        bool _3813 = (fract((_1832.time * 0.3499999940395355224609375) + _3807) < 0.119999997317790985107421875) && (man_1 == 3.0);
                        bool _3826;
                        if (_3813)
                        {
                            bool _3818 = d_3.x == 0.0;
                            bool _3825;
                            if (!_3818)
                            {
                                _3825 = d_3.y == 0.0;
                            }
                            else
                            {
                                _3825 = _3818;
                            }
                            _3826 = _3825;
                        }
                        else
                        {
                            _3826 = _3813;
                        }
                        if (_3826)
                        {
                            col = float3(0.658999979496002197265625, 0.9409999847412109375, 1.0);
                        }
                    }
                }
            }
        }
    }
    float param_100 = xn;
    float param_101 = g.y;
    float param_102 = H;
    float param_103 = 9.0;
    float param_104 = 520.0;
    float param_105 = 0.550000011920928955078125;
    float param_106 = 300.0;
    float2 param_107 = float2(18.0, 8.0);
    float param_108 = 0.0;
    float param_109 = 0.0;
    float4 k_4 = critter(param_100, param_101, param_102, param_103, param_104, param_105, param_106, param_107, param_108, param_109, _1832);
    if (k_4.z > 0.5)
    {
        float2 param_110 = k_4.xy;
        float param_111 = mod(floor(_1832.time * 6.0), 2.0);
        float3 param_112 = col;
        float4 param_113 = spr_fox(param_110, param_111);
        paint(param_112, param_113);
        col = param_112;
    }
    float param_114 = xn;
    float param_115 = g.y;
    float param_116 = H;
    float param_117 = -7.0;
    float param_118 = 610.0;
    float param_119 = 0.449999988079071044921875;
    float param_120 = 310.0;
    float2 param_121 = float2(18.0, 8.0);
    float param_122 = 0.0;
    float param_123 = 0.0;
    k_4 = critter(param_114, param_115, param_116, param_117, param_118, param_119, param_120, param_121, param_122, param_123, _1832);
    if (k_4.z > 0.5)
    {
        float2 param_124 = k_4.xy;
        float param_125 = mod(floor(_1832.time * 5.0), 2.0);
        float3 param_126 = col;
        float4 param_127 = spr_fox(param_124, param_125);
        paint(param_126, param_127);
        col = param_126;
    }
    float param_128 = xn;
    float param_129 = g.y;
    float param_130 = H;
    float param_131 = 5.0;
    float param_132 = 260.0;
    float param_133 = 0.60000002384185791015625;
    float param_134 = 320.0;
    float2 param_135 = float2(10.0, 7.0);
    float param_136 = 5.0;
    float param_137 = 4.5;
    k_4 = critter(param_128, param_129, param_130, param_131, param_132, param_133, param_134, param_135, param_136, param_137, _1832);
    if (k_4.z > 0.5)
    {
        float2 param_138 = k_4.xy;
        float param_139 = float(k_4.w > 1.5);
        float3 param_140 = col;
        float4 param_141 = spr_rabbit(param_138, param_139);
        paint(param_140, param_141);
        col = param_140;
    }
    float param_142 = xn;
    float param_143 = g.y;
    float param_144 = H;
    float param_145 = -4.0;
    float param_146 = 330.0;
    float param_147 = 0.5;
    float param_148 = 330.0;
    float2 param_149 = float2(10.0, 7.0);
    float param_150 = 4.0;
    float param_151 = 5.0;
    k_4 = critter(param_142, param_143, param_144, param_145, param_146, param_147, param_148, param_149, param_150, param_151, _1832);
    if (k_4.z > 0.5)
    {
        float2 param_152 = k_4.xy;
        float param_153 = float(k_4.w > 1.5);
        float3 param_154 = col;
        float4 param_155 = spr_rabbit(param_152, param_153);
        paint(param_154, param_155);
        col = param_154;
    }
    float param_156 = xn;
    float param_157 = g.y;
    float param_158 = H;
    float param_159 = 1.5;
    float param_160 = 190.0;
    float param_161 = 0.5;
    float param_162 = 340.0;
    float2 param_163 = float2(8.0, 5.0);
    float param_164 = 3.0;
    float param_165 = 3.0;
    k_4 = critter(param_156, param_157, param_158, param_159, param_160, param_161, param_162, param_163, param_164, param_165, _1832);
    if (k_4.z > 0.5)
    {
        float2 param_166 = k_4.xy;
        float param_167 = float(k_4.w > 1.5);
        float3 param_168 = col;
        float4 param_169 = spr_frog(param_166, param_167);
        paint(param_168, param_169);
        col = param_168;
    }
    float param_170 = xn;
    float param_171 = g.y;
    float param_172 = H;
    float param_173 = 0.60000002384185791015625;
    float param_174 = 170.0;
    float param_175 = 0.449999988079071044921875;
    float param_176 = 350.0;
    float2 param_177 = float2(9.0, 6.0);
    float param_178 = 0.0;
    float param_179 = 0.0;
    k_4 = critter(param_170, param_171, param_172, param_173, param_174, param_175, param_176, param_177, param_178, param_179, _1832);
    if (k_4.z > 0.5)
    {
        float2 param_180 = k_4.xy;
        float param_181 = mod(floor(_1832.time * 1.5), 2.0);
        float3 param_182 = col;
        float4 param_183 = spr_snail(param_180, param_181);
        paint(param_182, param_183);
        col = param_182;
    }
    float param_184 = xn;
    float param_185 = g.y;
    float param_186 = H;
    float param_187 = -3.0;
    float param_188 = 700.0;
    float param_189 = 0.60000002384185791015625;
    float param_190 = 360.0;
    float2 param_191 = float2(12.0, 8.0);
    float param_192 = 6.0;
    float param_193 = 3.5;
    k_4 = critter(param_184, param_185, param_186, param_187, param_188, param_189, param_190, param_191, param_192, param_193, _1832);
    if (k_4.z > 0.5)
    {
        float2 param_194 = k_4.xy;
        float param_195 = (k_4.w > 1.5) ? 0.0 : 1.0;
        float3 param_196 = col;
        float4 param_197 = spr_slime(param_194, param_195);
        paint(param_196, param_197);
        col = param_196;
    }
    float2 fc = floor(g / float2(40.0, 26.0));
    bool _4103 = (fc.y * 26.0) > (H * 0.550000011920928955078125);
    bool _4113;
    if (_4103)
    {
        _4113 = (fc.y * 26.0) < (H * 0.89999997615814208984375);
    }
    else
    {
        _4113 = _4103;
    }
    if (_4113)
    {
        float2 param_198 = fc + float2(21.0);
        float _4121 = hash(param_198);
        float h_1 = _4121;
        if (h_1 > 0.449999988079071044921875)
        {
            float2 pos = ((fc * float2(40.0, 26.0)) + float2(20.0, 13.0)) + floor(float2(sin((_1832.time * 0.60000002384185791015625) + (h_1 * 40.0)) * 13.0, cos((_1832.time * 0.800000011920928955078125) + (h_1 * 17.0)) * 8.0));
            float blink_1 = sin((_1832.time * 2.2000000476837158203125) + (h_1 * 30.0));
            if (blink_1 > (-0.20000000298023223876953125))
            {
                if (all(g == pos))
                {
                    col = float3(1.0, 0.893999993801116943359375, 0.4199999868869781494140625);
                }
                else
                {
                    bool _4176 = length(g - pos) < 2.5;
                    bool _4184;
                    if (_4176)
                    {
                        _4184 = th < (0.3499999940395355224609375 * (blink_1 + 0.20000000298023223876953125));
                    }
                    else
                    {
                        _4184 = _4176;
                    }
                    if (_4184)
                    {
                        col = mix(col, float3(1.0, 0.893999993801116943359375, 0.4199999868869781494140625), float3(0.449999988079071044921875));
                    }
                }
            }
        }
    }
    out.fragColor = float4(col, 1.0) * _1832.qt_Opacity;
    return out;
}


struct lumen_vout
{
    float4 position [[position]];
    float2 qt_TexCoord0 [[user(locn0)]];
};

// Full-screen triangle; texcoord origin is top-left like Qt's, so the scene is the right way up.
vertex lumen_vout lumen_vertex(uint vid [[vertex_id]])
{
    lumen_vout o;
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.qt_TexCoord0 = float2(p.x, 1.0 - p.y);
    return o;
}
"""#
