#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace river {
constexpr int PARAMS = 9;
inline float sat(float x) { return std::clamp(x, 0.f, 1.f); }
inline float sq(float x) { return x * x; }

// Periodic slope field. Bilinear samples along three directions give the
// broad swell, riding ripples and capillary glints distinct phase velocities.
struct Slopes {
    std::array<float, 256 * 256> data;
    Slopes()
    {
        uint32_t s = 217;
        for (auto &p : data) {
            s = s * 1664525u + 1013904223u;
            p = float(s >> 8) / 8388608.f - 1;
        }
    }

    float at(float x, float y) const
    {
        int i = int(std::floor(x)), j = int(std::floor(y));
        float a = x - i, b = y - j;
        a *= a * (3 - 2 * a);
        b *= b * (3 - 2 * b);
        const int row = (j & 255) << 8, next = ((j + 1) & 255) << 8;
        const int l = i & 255, r = (i + 1) & 255;
        const float p = data[row + l] + a * (data[row + r] - data[row + l]);
        const float q = data[next + l] + a * (data[next + r] - data[next + l]);
        return p + b * (q - p);
    }
};

inline void water(uint8_t *out, int w, int h, const float *p)
{
    static const Slopes n;
    const float t = p[0], travel = p[1], view = p[2], sun = p[3];
    const float raftX = p[4], raftY = p[5] - 462, yaw = p[6], speed = p[7], lateral = p[8];
    const float origin = std::fmod(travel * .24f, 8192.f);
    for (int y = 0; y < h; ++y) {
        const float q = (y + .5f) / h;
        const float sy = q * 538;
        // Perspective: the foreground travels faster than the horizon.
        const float z = 5472 / (sy + 41);
        const float depth = z + origin;
        const float v = sy - raftY;
        const float scale = z / 456;
        const float near = sat((q - .05f) * 1.15f);
        const float detail = sat(3.4f * q);
        const float waterAlpha = sat((q - .018f) * 7.6f) * .81f;
        const float waveZ = depth * 2.62f + t * .60f;
        const float foamZ = (v + 7.f - t * (14 + speed * 126)) * .059f;
        for (int x = 0; x < w; ++x) {
            const float sx = ((x + .5f) / w - .5f) * view;
            const float world = (sx - sun) * scale + lateral;
            const float a = n.at(world * .68f + t * .24f, waveZ + world * .21f);
            const float b = n.at(world * 1.53f + waveZ * .29f, waveZ * 2.33f - t * 2 + a * .68f);
            const float c = n.at(world * 3.71f - waveZ * .41f - t * .5f, waveZ * 5.12f + a + b * .84f);
            const float micro = n.at(world * 7.3f + t * .55f, waveZ * 8.73f + 2 * b + a);
            const float slope = a * .42f + b * .42f + detail * (c * .33f + micro * .22f);
            const float cross = b * .34f - a * .2f + c * .46f + micro * .33f;
            const float dx = sx - sun + (8 + q * 47) * cross;
            const float glow = 1 / (1 + sq(dx / (46 + q * 26)));
            const float path = 1 / (1 + sq(dx / (9 + q * 21)));
            const float sky = sat(.64f - near * .65f + slope * .5f);
            const float sparkle = sat((path * .8f + slope * .92f + micro * .19f - .62f - q * .32f) * 4);
            const float amber = glow * sky;
            const float rim = (path * .90f + .1f) * sparkle;
            float red = 13 + 91 * sky + 101 * amber + 271 * rim + 42 * path;
            float green = 60 + 58 * sky + 28 * amber + 147 * rim + 12 * path;
            float blue = 62 + 51 * sky + 1 * amber + 64 * rim;
            // Hull occlusion and its diverging wake use the same view-space
            // position as the bamboo contact points and the reflected figure.
            if (v > -64) {
                const float u = sx - raftX + yaw * .52f * v;
                const float d = std::abs(u);
                const float edge = d - (28 + (v + 61) * .47f);
                const float trail = sat((v + 64) / 43) * sat((286 - v) / 210);
                const float wake = trail * speed / (1 + sq((edge + a * 8) / (7 + .036f * v)));
                const float wash = n.at(u * .13f + a, foamZ + b);
                const float bubbles = sat(.40f + wash * .75f + c * .62f);
                const float occlusion = sat(1 - sq(u / (87 + a * 9))) * sat(1 - sq((v - 39 + b * 9) / 74));
                const float shadow = 1 - occlusion * .78f;
                const float light = wake * bubbles * 101;
                red = red * shadow + light;
                green = green * shadow + light;
                blue = blue * shadow + light * .94f;
            }
            // Premultiplied RGBA for ImageKit.
            *out++ = uint8_t(std::min(255.f, red) * waterAlpha);
            *out++ = uint8_t(std::min(255.f, green) * waterAlpha);
            *out++ = uint8_t(std::min(255.f, blue) * waterAlpha);
            *out++ = uint8_t(255 * waterAlpha);
        }
    }
}
}
