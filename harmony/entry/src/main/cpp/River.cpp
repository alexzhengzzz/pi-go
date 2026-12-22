#include "RiverSound.h"
#include "RiverWater.h"
#include <atomic>
#include <mutex>
#include <napi/native_api.h>
#include <ohaudio/native_audiorenderer.h>
#include <ohaudio/native_audiostreambuilder.h>

namespace {
std::mutex lifecycle;
OH_AudioRenderer *renderer = nullptr;
std::atomic<float> levels[river::LEVELS]{};
river::Sound sound;
std::atomic<bool> cue{false};

OH_AudioData_Callback_Result Write(OH_AudioRenderer *, void *, void *pcm, int32_t bytes)
{
    float target[river::LEVELS];
    for (int i = 0; i < river::LEVELS; i++) target[i] = levels[i].load(std::memory_order_relaxed);
    if (cue.exchange(false)) sound.ambience.ring();
    sound.render(static_cast<int16_t *>(pcm), bytes / 4, target);
    return AUDIO_DATA_CALLBACK_RESULT_VALID;
}

void Close()
{
    if (!renderer) return;
    OH_AudioRenderer_Stop(renderer);
    OH_AudioRenderer_Release(renderer);
    renderer = nullptr;
}

napi_value Start(napi_env env, napi_callback_info)
{
    std::lock_guard lock(lifecycle);
    Close();
    sound = river::Sound{};
    cue.store(false);
    OH_AudioStreamBuilder *builder = nullptr;
    bool ok = OH_AudioStreamBuilder_Create(&builder, AUDIOSTREAM_TYPE_RENDERER) == AUDIOSTREAM_SUCCESS &&
        OH_AudioStreamBuilder_SetSamplingRate(builder, 48000) == AUDIOSTREAM_SUCCESS &&
        OH_AudioStreamBuilder_SetChannelCount(builder, 2) == AUDIOSTREAM_SUCCESS &&
        OH_AudioStreamBuilder_SetSampleFormat(builder, AUDIOSTREAM_SAMPLE_S16LE) == AUDIOSTREAM_SUCCESS &&
        OH_AudioStreamBuilder_SetRendererInfo(builder, AUDIOSTREAM_USAGE_MUSIC) == AUDIOSTREAM_SUCCESS &&
        OH_AudioStreamBuilder_SetRendererWriteDataCallback(builder, Write, nullptr) == AUDIOSTREAM_SUCCESS &&
        OH_AudioStreamBuilder_GenerateRenderer(builder, &renderer) == AUDIOSTREAM_SUCCESS &&
        OH_AudioRenderer_Start(renderer) == AUDIOSTREAM_SUCCESS;
    if (builder) OH_AudioStreamBuilder_Destroy(builder);
    if (!ok) Close();
    napi_value result;
    napi_get_boolean(env, ok, &result);
    return result;
}

napi_value Stop(napi_env, napi_callback_info)
{
    std::lock_guard lock(lifecycle);
    Close();
    return nullptr;
}

template<size_t N>
bool Read(napi_env env, napi_value input, float (&out)[N])
{
    for (size_t i = 0; i < N; ++i) {
        napi_value item;
        double value;
        if (napi_get_element(env, input, i, &item) != napi_ok ||
            napi_get_value_double(env, item, &value) != napi_ok || !std::isfinite(value)) return false;
        out[i] = static_cast<float>(value);
    }
    return true;
}

napi_value Mix(napi_env env, napi_callback_info info)
{
    napi_value input;
    size_t argc = 1;
    napi_get_cb_info(env, info, &argc, &input, nullptr, nullptr);
    float values[river::LEVELS];
    if (argc == 1 && Read(env, input, values)) {
        for (int i = 0; i < river::LEVELS; i++) levels[i].store(std::clamp(values[i], 0.f, 1.f));
    }
    return nullptr;
}

napi_value Ring(napi_env, napi_callback_info)
{
    cue.store(true);
    return nullptr;
}

napi_value Water(napi_env env, napi_callback_info info)
{
    size_t argc = 4, bytes = 0;
    napi_value args[4];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    void *buffer = nullptr;
    int32_t width, height;
    float params[river::PARAMS];
    if (argc == 4 && napi_get_arraybuffer_info(env, args[0], &buffer, &bytes) == napi_ok && buffer &&
        napi_get_value_int32(env, args[1], &width) == napi_ok && napi_get_value_int32(env, args[2], &height) == napi_ok &&
        width > 0 && height > 0 && width <= 2048 && height <= 2048 && size_t(width * height * 4) == bytes &&
        Read(env, args[3], params)) {
        river::water(static_cast<uint8_t *>(buffer), width, height, params);
    }
    return nullptr;
}

napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor methods[] = {
        {"startRiverAudio", nullptr, Start, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stopRiverAudio", nullptr, Stop, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setRiverMix", nullptr, Mix, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"ringRiverBell", nullptr, Ring, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"renderWater", nullptr, Water, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, sizeof(methods) / sizeof(methods[0]), methods);
    return exports;
}

napi_module module = {1, 0, nullptr, Init, "river", nullptr, {0}};
}

extern "C" __attribute__((constructor)) void RegisterRiver()
{
    napi_module_register(&module);
}
