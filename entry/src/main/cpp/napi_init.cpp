#include "pcm_media.h"

#include <napi/native_api.h>

#include <string>

namespace {

enum class WorkKind { Decode, Render };

struct MediaWork {
    napi_env env = nullptr;
    napi_deferred deferred = nullptr;
    napi_async_work work = nullptr;
    WorkKind kind = WorkKind::Decode;
    std::string inputPath;
    std::string outputPath;
    int32_t sampleRate = 0;
    int32_t channels = 0;
    audiopatch::RenderRequest render;
    audiopatch::DecodeResult decodeResult;
    audiopatch::RenderResult renderResult;
    std::string error;
    bool succeeded = false;
};

bool GetNamed(napi_env env, napi_value object, const char *name, napi_value &value)
{
    bool has = false;
    return napi_has_named_property(env, object, name, &has) == napi_ok && has &&
        napi_get_named_property(env, object, name, &value) == napi_ok;
}

bool GetString(napi_env env, napi_value value, std::string &result)
{
    size_t length = 0;
    if (napi_get_value_string_utf8(env, value, nullptr, 0, &length) != napi_ok) return false;
    std::string text(length + 1, '\0');
    size_t copied = 0;
    if (napi_get_value_string_utf8(env, value, text.data(), length + 1, &copied) != napi_ok) return false;
    text.resize(copied);
    result = text;
    return true;
}

bool GetNamedString(napi_env env, napi_value object, const char *name, std::string &result)
{
    napi_value value = nullptr;
    return GetNamed(env, object, name, value) && GetString(env, value, result);
}

bool GetNamedInt32(napi_env env, napi_value object, const char *name, int32_t &result)
{
    napi_value value = nullptr;
    return GetNamed(env, object, name, value) &&
        napi_get_value_int32(env, value, &result) == napi_ok;
}

bool GetNamedInt64(napi_env env, napi_value object, const char *name, int64_t &result)
{
    napi_value value = nullptr;
    return GetNamed(env, object, name, value) &&
        napi_get_value_int64(env, value, &result) == napi_ok;
}

bool GetNamedDouble(napi_env env, napi_value object, const char *name, double &result)
{
    napi_value value = nullptr;
    return GetNamed(env, object, name, value) &&
        napi_get_value_double(env, value, &result) == napi_ok;
}

bool ParseRenderRequest(napi_env env, napi_value value,
    audiopatch::RenderRequest &request, std::string &error)
{
    if (!GetNamedString(env, value, "outputPath", request.outputPath) ||
        !GetNamedInt32(env, value, "sampleRateHz", request.sampleRateHz) ||
        !GetNamedInt32(env, value, "channelCount", request.channelCount)) {
        error = "renderWav requires outputPath, sampleRateHz and channelCount";
        return false;
    }
    napi_value atomsValue = nullptr;
    bool isArray = false;
    if (!GetNamed(env, value, "atoms", atomsValue) ||
        napi_is_array(env, atomsValue, &isArray) != napi_ok || !isArray) {
        error = "renderWav requires an atoms array";
        return false;
    }
    uint32_t length = 0;
    napi_get_array_length(env, atomsValue, &length);
    request.atoms.reserve(length);
    for (uint32_t index = 0; index < length; ++index) {
        napi_value item = nullptr;
        napi_get_element(env, atomsValue, index, &item);
        std::string kind;
        audiopatch::RenderAtomSpec atom;
        if (!GetNamedString(env, item, "kind", kind) ||
            !GetNamedInt64(env, item, "outputFrameCount", atom.outputFrameCount) ||
            !GetNamedDouble(env, item, "gainDb", atom.gainDb) ||
            !GetNamedInt64(env, item, "fadeInFrames", atom.fadeInFrames) ||
            !GetNamedInt64(env, item, "fadeOutFrames", atom.fadeOutFrames)) {
            error = "render atom has missing numeric fields";
            return false;
        }
        atom.silence = kind == "SILENCE";
        if (!atom.silence && (kind != "AUDIO" ||
            !GetNamedString(env, item, "pcmPath", atom.pcmPath) ||
            !GetNamedInt32(env, item, "inputSampleRateHz", atom.inputSampleRateHz) ||
            !GetNamedInt64(env, item, "sourceStartFrame", atom.sourceStartFrame) ||
            !GetNamedInt64(env, item, "sourceEndFrame", atom.sourceEndFrame))) {
            error = "render audio atom has missing source fields";
            return false;
        }
        request.atoms.push_back(atom);
    }
    return true;
}

void ExecuteWork(napi_env, void *data)
{
    MediaWork *work = static_cast<MediaWork *>(data);
    if (work->kind == WorkKind::Decode) {
        work->succeeded = audiopatch::DecodeToPcm(work->inputPath, work->outputPath,
            work->sampleRate, work->channels, work->decodeResult, work->error);
    } else {
        work->succeeded = audiopatch::RenderWav(work->render, work->renderResult, work->error);
    }
}

void SetNamedInt64(napi_env env, napi_value object, const char *name, int64_t value)
{
    napi_value number = nullptr;
    napi_create_int64(env, value, &number);
    napi_set_named_property(env, object, name, number);
}

void CompleteWork(napi_env env, napi_status status, void *data)
{
    MediaWork *work = static_cast<MediaWork *>(data);
    if (status != napi_ok || !work->succeeded) {
        napi_value message = nullptr;
        napi_value error = nullptr;
        std::string detail = work->error.empty() ? "native media operation failed" : work->error;
        napi_create_string_utf8(env, detail.c_str(), detail.size(), &message);
        napi_create_error(env, nullptr, message, &error);
        napi_reject_deferred(env, work->deferred, error);
    } else {
        napi_value result = nullptr;
        napi_create_object(env, &result);
        if (work->kind == WorkKind::Decode) {
            SetNamedInt64(env, result, "sampleRateHz", work->decodeResult.sampleRateHz);
            SetNamedInt64(env, result, "channelCount", work->decodeResult.channelCount);
            SetNamedInt64(env, result, "frameCount", work->decodeResult.frameCount);
            SetNamedInt64(env, result, "byteLength", work->decodeResult.byteLength);
        } else {
            SetNamedInt64(env, result, "frameCount", work->renderResult.frameCount);
            SetNamedInt64(env, result, "byteLength", work->renderResult.byteLength);
        }
        napi_resolve_deferred(env, work->deferred, result);
    }
    napi_delete_async_work(env, work->work);
    delete work;
}

napi_value QueueWork(napi_env env, MediaWork *work, const char *name)
{
    napi_value promise = nullptr;
    napi_value resourceName = nullptr;
    napi_create_promise(env, &work->deferred, &promise);
    napi_create_string_utf8(env, name, NAPI_AUTO_LENGTH, &resourceName);
    napi_create_async_work(env, nullptr, resourceName, ExecuteWork, CompleteWork,
        work, &work->work);
    napi_queue_async_work(env, work->work);
    return promise;
}

napi_value DecodeToPcm(napi_env env, napi_callback_info info)
{
    size_t argc = 4;
    napi_value argv[4] = {};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    auto *work = new MediaWork();
    work->env = env;
    work->kind = WorkKind::Decode;
    if (argc != 4 || !GetString(env, argv[0], work->inputPath) ||
        !GetString(env, argv[1], work->outputPath) ||
        napi_get_value_int32(env, argv[2], &work->sampleRate) != napi_ok ||
        napi_get_value_int32(env, argv[3], &work->channels) != napi_ok) {
        delete work;
        napi_throw_type_error(env, nullptr,
            "decodeToPcm(inputPath, outputPath, sampleRateHz, channelCount) expected");
        return nullptr;
    }
    return QueueWork(env, work, "AudioPatchDecodeToPcm");
}

napi_value RenderWav(napi_env env, napi_callback_info info)
{
    size_t argc = 1;
    napi_value argv[1] = {};
    napi_get_cb_info(env, info, &argc, argv, nullptr, nullptr);
    auto *work = new MediaWork();
    work->env = env;
    work->kind = WorkKind::Render;
    if (argc != 1 || !ParseRenderRequest(env, argv[0], work->render, work->error)) {
        std::string message = work->error.empty() ? "renderWav(request) expected" : work->error;
        delete work;
        napi_throw_type_error(env, nullptr, message.c_str());
        return nullptr;
    }
    return QueueWork(env, work, "AudioPatchRenderWav");
}

napi_value Init(napi_env env, napi_value exports)
{
    napi_property_descriptor descriptors[] = {
        { "decodeToPcm", nullptr, DecodeToPcm, nullptr, nullptr, nullptr, napi_default, nullptr },
        { "renderWav", nullptr, RenderWav, nullptr, nullptr, nullptr, napi_default, nullptr }
    };
    napi_define_properties(env, exports,
        sizeof(descriptors) / sizeof(descriptors[0]), descriptors);
    return exports;
}

} // namespace

static napi_module g_audioPatchMediaModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "audiopatch_media",
    .nm_priv = nullptr,
    .reserved = { nullptr }
};

extern "C" __attribute__((constructor)) void RegisterAudioPatchMediaModule()
{
    napi_module_register(&g_audioPatchMediaModule);
}
