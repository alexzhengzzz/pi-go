#pragma once
#include "RiverAmbience.h"
#include <algorithm>
#include <cmath>
#include <cstdint>

// Each channel has its own random source and filter history. No file loops,
// allocation or ArkTS work in the audio callback. Renderer is stereo 48 kHz.
namespace river {
constexpr int TRACKS = 24;
constexpr int LEVELS = TRACKS + 2; // speed and pole immersion follow the mix

struct Channel {
    uint32_t seed;
    float pink[3] = {};
    float slow = 0, fast = 0, air = 0, gust = 0, deep = 0, rustle = 0;
    float splash = 0, crack = 0, drop = 0, round = 0, pitch = 0, phase = 0;
    Voice thunder, train;
    float low = 0, rumble = 0, previous = 0, leaves = 0;
    float mist = 0, bank = 0, canopy = 0, embers = 0;
    float random()
    {
        seed ^= seed << 13;
        seed ^= seed >> 17;
        seed ^= seed << 5;
        return float(int32_t(seed)) * (1.0f / 2147483648.0f);
    }

    float sample(const float *mix, float surge, float breeze)
    {
        const float white = random();
        pink[0] = .99886f * pink[0] + white * .0555179f;
        pink[1] = .980f * pink[1] + white * .296f;
        pink[2] = .85f * pink[2] + white * .62f;
        const float pinkSample = (pink[0] + pink[1] + pink[2] + white * .48f) * .51f;
        deep += .012f * (white - deep);
        const float brown = deep * 12;
        const float n = random();
        slow += .021f * (n - slow);
        fast += .19f * (n - fast);
        gust += .04f * (random() - gust);
        air += .006f * (gust - air);
        rustle += .35f * (random() - rustle);
        // Round off the broadband hiss without filtering the pitched voices.
        // Separate filter memories keep sliders independent of one another.
        bank += .16f * (fast - bank);
        canopy += .21f * (rustle - canopy);
        mist += .24f * (pinkSample - mist);
        const float wind = (air * 5.f + gust * .63f + canopy * .11f) * breeze;
        const float wave = (slow * 1.9f + bank * .34f + canopy * .2f) * surge;

        // Bursts of filtered spray, short rising resonances of bubbles and
        // separate wide-band transients for rain and embers.
        const float speed = mix[TRACKS];
        const float stroke = mix[TRACKS + 1];
        if (random() > .99982f - speed * .00028f - stroke * .0013f) {
            splash = .17f + .12f * random();
            round = .29f + .21f * random();
            pitch = .049f + .028f * random();
        }
        if (random() > .9981f) drop = .6f + .42f * random();
        if (random() > .99987f) crack = .38f + .18f * random();
        splash *= .99934f;
        round *= .9977f;
        pitch = std::min(.14f, pitch * 1.00016f);
        phase += pitch;
        if (phase > 6.2831853f) phase -= 6.2831853f;
        drop *= .991f;
        crack *= .990f;
        embers += .26f * (crack * (fast + white * .4f) - embers);
        const float water = (slow * 1.05f + bank * .19f + canopy * .08f) * (.76f + surge * .5f + speed * .44f)
            + (splash * (bank * 1.45f + canopy * .48f) + round * std::sin(phase) * .23f) * (1 + stroke)
            + stroke * (slow * 2 + fast * 1.14f + rustle * .55f);
        const float rain = canopy * .48f + rustle * .09f + mist * .115f + drop * (fast - bank) * .27f;
        const float fire = brown * .21f + embers * .77f + canopy * .12f;
        const float stream = (bank - slow) * .8f + canopy * .32f + round * std::sin(phase) * .32f;
        const float downpour = (bank * .45f + mist * .175f + canopy * .32f) * (.84f + .24f * breeze);
        low += .016f * (n - low);
        rumble += .011f * (low - rumble);
        leaves += .000055f * (rustle - leaves);
        const float bamboo = (canopy - bank * .36f) * (.22f + 45 * std::min(.008f, std::abs(leaves))) * breeze;
        const float blue = (white - previous) * .48f;
        previous = white;
        float extra = 0;
        if (mix[11]) {
            const float t = thunder.step(10, 4, seed);
            extra += mix[11] * (rumble * 7.6f + slow * .43f) * envelope(t, .62f, 1.9f)
                * (.8f + .23f * std::sin(13 * t) + .18f * std::sin(5 * t));
        }
        if (mix[16]) {
            float t = train.step(1.14f, 0, seed);
            if (t > .19f) t -= .19f;
            extra += mix[16] * (rumble * 2.6f + air * 1.6f + envelope(t, .022f, .079f)
                * (slow * 2.3f + bank * .64f + .12f * std::sin(780 * t)));
        }
        return extra + stream * mix[8] + downpour * mix[10] + bamboo * mix[15]
            + (gust * .94f + canopy * .13f) * mix[17] + blue * mix[23]
            + water * mix[0] + wind * mix[1] + rain * mix[2] + wave * mix[3] + fire * mix[4]
            + white * mix[5] * .67f + pinkSample * mix[6] * .73f + brown * mix[7] * .72f;
    }
};

struct Sound {
    Channel left{391713}, right{155389};
    float gain[LEVELS] = {};
    Ambience ambience;
    int64_t frames = 0;

    void render(int16_t *samples, int count, const float *target)
    {
        // Give dense custom mixes headroom. Keep individual slider ratios,
        // and leave all stock scenes below the normalization threshold.
        float energy = 0;
        int active = 0;
        for (int j = 0; j < TRACKS; ++j) {
            energy += target[j] * target[j];
            if (target[j] > 0) ++active;
        }
        const float trim = 1 / std::sqrt(std::max(1.f, energy));
        for (int i = 0; i < count; ++i) {
            for (int j = 0; j < LEVELS; ++j) {
                const float level = j < TRACKS ? target[j] * trim : target[j];
                const float diff = level - gain[j];
                gain[j] = std::abs(diff) < .0001f ? level : gain[j] + diff * (j < TRACKS ? .00022f : .0015f);
            }
            if ((frames & 127) == 0) {
                const double t = frames / 48000.0;
                surge = .72f + .32f * std::sin(t * .64) + .09f * std::sin(t * 1.13);
                breeze = .78f + .18f * std::sin(t * .42) + .08f * std::sin(t * .93);
            }
            float a = left.sample(gain, surge, breeze);
            float b = right.sample(gain, surge, breeze);
            ambience.render(gain, a, b, active == 1);
            samples[2 * i] = limit(a + b * .33f);
            samples[2 * i + 1] = limit(b + a * .33f);
            frames++;
        }
    }
private:
    float surge = 0, breeze = 0;
    static int16_t limit(float x) { return int16_t(29800 * std::tanh(x * .245f)); }
};
}
