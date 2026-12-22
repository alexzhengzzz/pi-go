// Render the same callback-sized blocks as the device. Input is a sequence
// of 24 faders (percent); the last two native transport channels stay idle.
#include "RiverSound.h"
#include <iostream>

int main()
{
    float mix[river::LEVELS] = {};
    while (std::cin >> mix[0]) {
        for (int i = 1; i < river::TRACKS; ++i) {
            if (!(std::cin >> mix[i])) return 1;
        }
        for (float &level : mix) level *= .01f;
        river::Sound sound;
        int16_t block[1920];
        double peak = 0, energy = 0;
        constexpr int blocks = 600;
        for (int i = 0; i < blocks; ++i) {
            sound.render(block, 960, mix);
            for (const int16_t value : block) {
                const double sample = value / 32768.;
                peak = std::max(peak, std::abs(sample));
                energy += sample * sample;
            }
        }
        std::fill_n(mix, river::LEVELS, 0.f);
        for (int i = 0; i < 50; ++i) sound.render(block, 960, mix);
        for (const int16_t value : block) if (value != 0) return 2;
        std::cout << std::sqrt(energy / (blocks * 1920)) << ' ' << peak << '\n';
    }
}
