#include <chrono>
#include <cstdint>
#include <cstring>
#include <mutex>
#include <vector>
#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avscreen_capture.h>
#include <napi/native_api.h>
#include <native_buffer/native_buffer.h>

namespace {
using Clock = std::chrono::steady_clock;

std::mutex mutex;
OH_AVScreenCapture *capture = nullptr;
uint32_t captureId = 0;
int32_t state = -1;
bool background = false;
bool privateScene = false;
int32_t width = 0;
int32_t height = 0;
uint32_t frameNumber = 0;
Clock::time_point receivedAt;
std::vector<uint8_t> pixels;

void ClearFrame()
{
    receivedAt = {};
    pixels.clear();
}

void OnState(OH_AVScreenCapture *instance, OH_AVScreenCaptureStateCode code, void *)
{
    std::lock_guard lock(mutex);
    if (capture != instance) return;
    switch (code) {
        case OH_SCREEN_CAPTURE_STATE_STARTED:
        case OH_SCREEN_CAPTURE_STATE_RESUMED_BY_USER:
            state = 1;
            break;
        case OH_SCREEN_CAPTURE_STATE_ENTER_PRIVATE_SCENE:
            privateScene = true;
            ClearFrame();
            break;
        case OH_SCREEN_CAPTURE_STATE_EXIT_PRIVATE_SCENE:
            privateScene = false;
            break;
        case OH_SCREEN_CAPTURE_STATE_PAUSED_BY_USER:
            state = 2;
            ClearFrame();
            break;
        case OH_SCREEN_CAPTURE_STATE_CANCELED:
        case OH_SCREEN_CAPTURE_STATE_STOPPED_BY_USER:
        case OH_SCREEN_CAPTURE_STATE_INTERRUPTED_BY_OTHER:
        case OH_SCREEN_CAPTURE_STATE_STOPPED_BY_CALL:
        case OH_SCREEN_CAPTURE_STATE_STOPPED_BY_USER_SWITCHES:
            state = -1;
            ClearFrame();
            break;
        default:
            break;
    }
}

void OnError(OH_AVScreenCapture *instance, int32_t, void *)
{
    std::lock_guard lock(mutex);
    if (capture == instance) {
        state = -1;
        ClearFrame();
    }
}

void OnBuffer(OH_AVScreenCapture *instance, OH_AVBuffer *buffer, OH_AVScreenCaptureBufferType type, int64_t, void *)
{
    if (type != OH_SCREEN_CAPTURE_BUFFERTYPE_VIDEO || !buffer) return;
    std::lock_guard lock(mutex);
    const auto now = Clock::now();
    if (capture != instance || state != 1 || !background || privateScene ||
        now - receivedAt < std::chrono::milliseconds(400)) return;

    OH_NativeBuffer *native = OH_AVBuffer_GetNativeBuffer(buffer);
    if (!native) return;
    OH_NativeBuffer_Config config{};
    OH_NativeBuffer_GetConfig(native, &config);
    if (config.width <= 0 || config.width > 1280 || config.height <= 0 || config.height > 1280 ||
        config.stride < config.width * 4) return;
    void *data = nullptr;
    if (OH_NativeBuffer_Map(native, &data) != 0) return;
    if (data) {
        width = config.width;
        height = config.height;
        const size_t rowBytes = width * 4;
        pixels.resize(rowBytes * height);
        for (int32_t row = 0; row < height; row++) {
            std::memcpy(pixels.data() + row * rowBytes, static_cast<uint8_t *>(data) + row * config.stride, rowBytes);
        }
        receivedAt = now;
        ++frameNumber;
    }
    OH_NativeBuffer_Unmap(native);
}

void Stop(uint32_t id)
{
    OH_AVScreenCapture *instance;
    {
        std::lock_guard lock(mutex);
        if (!capture || captureId != id) return;
        instance = capture;
        capture = nullptr;
        state = -1;
        ClearFrame();
    }
    OH_AVScreenCapture_StopScreenCapture(instance);
    OH_AVScreenCapture_Release(instance);
}

napi_value Integer(napi_env env, int32_t value)
{
    napi_value result = nullptr;
    napi_create_int32(env, value, &result);
    return result;
}

napi_value Start(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2]{};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    int32_t frameWidth = 0;
    int32_t frameHeight = 0;
    if (argc != 2 || napi_get_value_int32(env, args[0], &frameWidth) != napi_ok ||
        napi_get_value_int32(env, args[1], &frameHeight) != napi_ok ||
        frameWidth < 2 || frameHeight < 2 || frameWidth > 1280 || frameHeight > 1280) return Integer(env, 0);

    OH_AVScreenCapture *instance;
    uint32_t id;
    {
        std::lock_guard lock(mutex);
        if (capture) return Integer(env, 0);
        instance = OH_AVScreenCapture_Create();
        if (!instance) return Integer(env, 0);
        capture = instance;
        id = ++captureId;
        state = 0;
        background = false;
        privateScene = false;
    }
    OH_AVScreenCaptureConfig config{};
    config.captureMode = OH_CAPTURE_HOME_SCREEN;
    config.dataType = OH_ORIGINAL_STREAM;
    config.videoInfo.videoCapInfo.videoFrameWidth = frameWidth;
    config.videoInfo.videoCapInfo.videoFrameHeight = frameHeight;
    config.videoInfo.videoCapInfo.videoSource = OH_VIDEO_SOURCE_SURFACE_RGBA;
    if (OH_AVScreenCapture_SetStateCallback(instance, OnState, nullptr) != 0 ||
        OH_AVScreenCapture_SetDataCallback(instance, OnBuffer, nullptr) != 0 ||
        OH_AVScreenCapture_SetErrorCallback(instance, OnError, nullptr) != 0 ||
        OH_AVScreenCapture_Init(instance, config) != 0 ||
        OH_AVScreenCapture_SetMicrophoneEnabled(instance, false) != 0 ||
        OH_AVScreenCapture_StartScreenCapture(instance) != 0) {
        Stop(id);
        return Integer(env, 0);
    }
    return Integer(env, id);
}

uint32_t ReadId(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value arg = nullptr;
    uint32_t id = 0;
    napi_get_cb_info(env, info, &argc, &arg, nullptr, nullptr);
    if (argc == 1) napi_get_value_uint32(env, arg, &id);
    return id;
}

napi_value StopCapture(napi_env env, napi_callback_info info)
{
    Stop(ReadId(env, info));
    return nullptr;
}

napi_value SetBackground(napi_env env, napi_callback_info info)
{
    size_t argc = 2;
    napi_value args[2]{};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    uint32_t id = 0;
    bool hidden = false;
    if (argc != 2 || napi_get_value_uint32(env, args[0], &id) != napi_ok ||
        napi_get_value_bool(env, args[1], &hidden) != napi_ok) return nullptr;
    std::lock_guard lock(mutex);
    if (capture && captureId == id) {
        if (hidden && !background) ClearFrame();
        background = hidden;
    }
    return nullptr;
}

napi_value Status(napi_env env, napi_callback_info info)
{
    const uint32_t id = ReadId(env, info);
    std::lock_guard lock(mutex);
    return Integer(env, capture && captureId == id ? state : -1);
}

napi_value Sequence(napi_env env, napi_callback_info info)
{
    const uint32_t id = ReadId(env, info);
    std::lock_guard lock(mutex);
    return Integer(env, capture && captureId == id && state == 1 && !privateScene && !pixels.empty() ? frameNumber : 0);
}

napi_value Frame(napi_env env, napi_callback_info info)
{
    const uint32_t id = ReadId(env, info);
    std::lock_guard lock(mutex);
    if (!capture || captureId != id || state != 1 || privateScene || pixels.empty()) return nullptr;

    void *data = nullptr;
    napi_value bytes = nullptr;
    if (napi_create_arraybuffer(env, pixels.size(), &data, &bytes) != napi_ok) return nullptr;
    std::memcpy(data, pixels.data(), pixels.size());
    napi_value frame = nullptr;
    napi_create_object(env, &frame);
    napi_set_named_property(env, frame, "sequence", Integer(env, frameNumber));
    napi_set_named_property(env, frame, "width", Integer(env, width));
    napi_set_named_property(env, frame, "height", Integer(env, height));
    napi_set_named_property(env, frame, "pixels", bytes);
    return frame;
}

napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor descriptors[] = {
        {"start", nullptr, Start, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"stop", nullptr, StopCapture, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"setBackground", nullptr, SetBackground, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"status", nullptr, Status, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"sequence", nullptr, Sequence, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"frame", nullptr, Frame, nullptr, nullptr, nullptr, napi_default, nullptr},
    };
    napi_define_properties(env, exports, sizeof(descriptors) / sizeof(descriptors[0]), descriptors);
    return exports;
}

napi_module module = {1, 0, nullptr, Init, "screen_share", nullptr, {0}};
}

extern "C" __attribute__((constructor)) void RegisterScreenShare()
{
    napi_module_register(&module);
}
