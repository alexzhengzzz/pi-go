#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>

namespace river {
// Times are local to each event, so pitch accuracy is independent of session length.
struct Voice {
    int age = 0, next = 0;
    int delay = 0;
    bool ready(bool solo)
    {
        // A slider being auditioned on its own should respond promptly.
        if (solo) delay = std::min(delay, 9600);
        if (!delay) return true;
        --delay;
        return false;
    }
    float pitch = 1;
    float step(float period, float jitter, uint32_t &seed)
    {
        if (age >= next) {
            seed = seed * 1664525u + 1013904223u;
            age = 0;
            next = int(48000 * (period + jitter * (float(seed >> 8) / 8388608 - 1)));
            pitch = .92f + .16f * (seed & 255) / 255.f;
        }
        return age++ / 48000.f;
    }
};

inline float tone(float cycles) { return std::sin(6.2831853f * cycles); }
inline float envelope(float time, float attack, float decay)
{
    return std::min(1.f, time / attack) * std::exp(-time / decay);
}
inline float bell(float t, float hz)
{
    const float x = t * hz;
    return envelope(t, .115f, 1.85f) * (.24f * tone(x) + .12f * tone(1.006f * x)
        + std::exp(-2 * t) * (.055f * tone(2.68f * x) + .026f * tone(4.17f * x)));
}

// Pitched events share a stereo image. Diffuse sounds (rain, wind, etc.) are
// synthesized separately in each channel. Unused voices do no oscillator work.
struct Ambience {
    Voice events[24];
    uint32_t seed = 82743;
    int cue = 6 * 48000;
    Ambience()
    {
        // Stagger the first event on each track. In particular the temple
        // bell and bowl should have space to decay before the next attack.
        events[9].delay = 48000;
        events[12].delay = 3 * 48000;
        events[13].delay = 2 * 48000;
        events[14].delay = 4 * 48000;
        events[18].delay = 24000;
        events[19].delay = 48000;
        events[20].delay = 5 * 48000;
        events[21].delay = 2 * 48000;
        events[22].delay = 24000;
    }
    void ring() { cue = 0; }
    void add(float &left, float &right, float value, float pan)
    {
        left += value * (1 - pan);
        right += value * (1 + pan);
    }
    void render(const float *gain, float &a, float &b, bool solo)
    {
        if (cue < 6 * 48000) add(a, b, bell(cue++ / 48000.f, 392), 0);
        float t, x;
        if (gain[9] && events[9].ready(solo)) {
            t = events[9].step(2.3f, 1.1f, seed);
            if (t < .5f) add(a, b, gain[9] * .31f * envelope(t, .012f, .068f) *
                tone(events[9].pitch * (580 + 740 * t) * t), (events[9].pitch - 1) * 2);
        }
        if (gain[12] && events[12].ready(solo)) {
            t = events[12].step(7.8f, 3.2f, seed);
            const bool answer = t > .36f;
            if (answer) t -= .36f;
            if (t < .24f) {
                x = events[12].pitch * t * (answer ? 1910 - 1100 * t : 1280 + 1280 * t);
                const float swell = tone(t / .48f);
                add(a, b, (answer ? .10f : .14f) * gain[12] * swell * swell * tone(x + .09f * tone(15 * t)), -.16f);
            }
        }
        if (gain[13] && events[13].ready(solo)) {
            // A short irregular trill, with no sustained pure whistle.
            t = events[13].step(2.65f, 1.06f, seed);
            if (t < .66f) {
                x = tone(t / 1.32f);
                const float trill = .60f + .40f * tone(t * (29 - 8 * t));
                const float chirp = events[13].pitch * t * (2440 - 220 * t) + .19f * tone(47 * t);
                add(a, b, gain[13] * .058f * x * x * trill * tone(chirp), .12f);
            }
        }
        if (gain[14] && events[14].ready(solo)) {
            t = events[14].step(4.6f, 1.8f, seed);
            if (t < 1) {
                x = events[14].pitch * t * (405 - 134 * t);
                add(a, b, gain[14] * envelope(t, .085f, .16f) * (.32f + .08f * tone(25 * t))
                    * (tone(x) + .31f * tone(x * 2) + .12f * tone(x * 3)), .15f);
            }
        }
        if (gain[17]) {
            t = events[17].step(1, 0, seed);
            add(a, b, gain[17] * (.106f * tone(96 * t) + .034f * tone(192 * t)), 0);
        }
        if (gain[18] && events[18].ready(solo)) {
            t = events[18].step(1, 0, seed);
            if (t < .13f) add(a, b, gain[18] * envelope(t, .005f, .018f) *
                (.24f * tone(1090 * t) + .10f * tone(1660 * t)), -.09f);
        }
        if (gain[19] && events[19].ready(solo)) {
            t = events[19].step(3.5f, 0, seed);
            if (t < .8f) add(a, b, gain[19] * envelope(t, .012f, .105f) *
                (.44f * tone(438 * t) + .128f * tone(970 * t) + .047f * tone(1430 * t)), 0);
        }
        if (gain[20] && events[20].ready(solo)) {
            t = events[20].step(15, 2, seed);
            add(a, b, gain[20] * envelope(t, .65f, 2.85f) *
                (.24f * tone(294 * t) + .126f * tone(294.4f * t) + .041f * tone(804 * t)), 0);
        }
        if (gain[21] && events[21].ready(solo)) {
            t = events[21].step(5.7f, 2, seed);
            constexpr float notes[] = {392, 440, 494, 587, 659};
            add(a, b, gain[21] * .20f * envelope(t, .066f, .63f) *
                tone(t * notes[int(events[21].pitch * 100) % 5]), (events[21].pitch - 1) * 2);
        }
        if (gain[22] && events[22].ready(solo)) {
            t = events[22].step(20, 3, seed);
            if (t < 8) add(a, b, gain[22] * bell(t, 196), -.1f);
        }
    }
};
}
