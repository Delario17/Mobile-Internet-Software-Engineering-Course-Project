#include "pcm_media.h"

#include <multimedia/player_framework/native_avbuffer.h>
#include <multimedia/player_framework/native_avcodec_audiocodec.h>
#include <multimedia/player_framework/native_avcodec_base.h>
#include <multimedia/player_framework/native_avdemuxer.h>
#include <multimedia/player_framework/native_avformat.h>
#include <multimedia/player_framework/native_avsource.h>
#include <hilog/log.h>

#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <fcntl.h>
#include <limits>
#include <mutex>
#include <sys/stat.h>
#include <unistd.h>

namespace audiopatch {
namespace {

constexpr int32_t kBytesPerSample = 2;
constexpr int32_t kIoFrames = 4096;
constexpr unsigned int kLogDomain = 0xA0D2;
constexpr const char *kLogTag = "AudioPatchPcm";

void LogDecodeStage(const char *stage)
{
    OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
        "decode stage=%{public}s", stage);
}

void LogDecodeFormat(const char *mime, int32_t sampleRate, int32_t channels)
{
    OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
        "decode track mime=%{public}s sampleRate=%{public}d channels=%{public}d",
        mime == nullptr ? "unknown" : mime, sampleRate, channels);
}

void LogDecodeFailure(const std::string &error)
{
    OH_LOG_Print(LOG_APP, LOG_ERROR, kLogDomain, kLogTag,
        "decode failed detail=%{public}s", error.c_str());
}

bool WriteAll(int fd, const void *data, size_t length, std::string &error)
{
    const uint8_t *cursor = static_cast<const uint8_t *>(data);
    size_t remaining = length;
    while (remaining > 0) {
        ssize_t written = write(fd, cursor, remaining);
        if (written < 0 && errno == EINTR) {
            continue;
        }
        if (written <= 0) {
            error = "write failed: " + std::to_string(errno);
            return false;
        }
        cursor += written;
        remaining -= static_cast<size_t>(written);
    }
    return true;
}

struct AsyncDecodeContext {
    std::mutex mutex;
    std::condition_variable condition;
    OH_AVDemuxer *demuxer = nullptr;
    uint32_t trackIndex = 0;
    int rawFd = -1;
    int32_t sampleRate = 0;
    int32_t channels = 0;
    int32_t sampleFormat = SAMPLE_S16LE;
    int64_t decodedBytes = 0;
    bool inputEos = false;
    bool outputEos = false;
    bool failed = false;
    std::string error;
    std::chrono::steady_clock::time_point lastActivity = std::chrono::steady_clock::now();
};

void FailDecode(AsyncDecodeContext &context, const std::string &error)
{
    if (!context.failed) {
        context.failed = true;
        context.error = error;
    }
    context.lastActivity = std::chrono::steady_clock::now();
    context.condition.notify_all();
}

void OnCodecError(OH_AVCodec *, int32_t errorCode, void *userData)
{
    auto *context = static_cast<AsyncDecodeContext *>(userData);
    if (context == nullptr) return;
    std::lock_guard<std::mutex> lock(context->mutex);
    FailDecode(*context, "audio decoder callback error: " + std::to_string(errorCode));
}

void OnCodecFormatChanged(OH_AVCodec *, OH_AVFormat *format, void *userData)
{
    auto *context = static_cast<AsyncDecodeContext *>(userData);
    if (context == nullptr || format == nullptr) return;
    int32_t sampleRate = 0;
    int32_t channels = 0;
    int32_t sampleFormat = 0;
    bool complete = OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUD_SAMPLE_RATE, &sampleRate) &&
        OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUD_CHANNEL_COUNT, &channels) &&
        OH_AVFormat_GetIntValue(format, OH_MD_KEY_AUDIO_SAMPLE_FORMAT, &sampleFormat);
    std::lock_guard<std::mutex> lock(context->mutex);
    if (!complete || sampleRate <= 0 || channels <= 0) {
        FailDecode(*context, "decoder output format is incomplete");
    } else if (sampleFormat != SAMPLE_S16LE) {
        FailDecode(*context, "decoder cannot produce interleaved S16LE PCM");
    } else {
        context->sampleRate = sampleRate;
        context->channels = channels;
        context->sampleFormat = sampleFormat;
        context->lastActivity = std::chrono::steady_clock::now();
        context->condition.notify_all();
    }
}

void OnNeedInputBuffer(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData)
{
    auto *context = static_cast<AsyncDecodeContext *>(userData);
    if (context == nullptr || codec == nullptr || buffer == nullptr) return;
    {
        std::lock_guard<std::mutex> lock(context->mutex);
        if (context->failed || context->inputEos) return;
        OH_AVErrCode read = OH_AVDemuxer_ReadSampleBuffer(
            context->demuxer, context->trackIndex, buffer);
        if (read != AV_ERR_OK) {
            FailDecode(*context, "demuxer could not read an audio packet: " +
                std::to_string(read));
            return;
        }
        OH_AVCodecBufferAttr attr {};
        if (OH_AVBuffer_GetBufferAttr(buffer, &attr) != AV_ERR_OK) {
            FailDecode(*context, "demuxer did not provide packet metadata");
            return;
        }
        context->inputEos = (attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0;
        context->lastActivity = std::chrono::steady_clock::now();
    }
    OH_AVErrCode pushed = OH_AudioCodec_PushInputBuffer(codec, index);
    if (pushed != AV_ERR_OK) {
        std::lock_guard<std::mutex> lock(context->mutex);
        FailDecode(*context, "decoder rejected an input packet: " +
            std::to_string(pushed));
    }
}

void OnNewOutputBuffer(OH_AVCodec *codec, uint32_t index, OH_AVBuffer *buffer, void *userData)
{
    auto *context = static_cast<AsyncDecodeContext *>(userData);
    if (context == nullptr || codec == nullptr || buffer == nullptr) return;
    OH_AVCodecBufferAttr attr {};
    bool outputEos = false;
    std::string outputError;
    bool valid = OH_AVBuffer_GetBufferAttr(buffer, &attr) == AV_ERR_OK &&
        attr.size >= 0 && attr.offset >= 0;
    if (!valid) {
        outputError = "decoder output buffer is invalid";
    } else {
        outputEos = (attr.flags & AVCODEC_BUFFER_FLAGS_EOS) != 0;
        if (attr.size > 0) {
            uint8_t *address = OH_AVBuffer_GetAddr(buffer);
            int32_t capacity = OH_AVBuffer_GetCapacity(buffer);
            if (address == nullptr || attr.offset > capacity || attr.size > capacity - attr.offset) {
                outputError = "decoder output range exceeds its buffer";
            } else {
                std::lock_guard<std::mutex> lock(context->mutex);
                if (!context->failed && WriteAll(context->rawFd, address + attr.offset,
                    static_cast<size_t>(attr.size), outputError)) {
                    context->decodedBytes += attr.size;
                    context->lastActivity = std::chrono::steady_clock::now();
                }
            }
        }
    }
    OH_AVErrCode released = OH_AudioCodec_FreeOutputBuffer(codec, index);
    std::lock_guard<std::mutex> lock(context->mutex);
    if (!outputError.empty()) {
        FailDecode(*context, outputError);
    } else if (released != AV_ERR_OK) {
        FailDecode(*context, "decoder output buffer release failed: " +
            std::to_string(released));
    } else {
        context->outputEos = outputEos;
        context->lastActivity = std::chrono::steady_clock::now();
        context->condition.notify_all();
    }
}

bool ReadExactAt(int fd, void *data, size_t length, int64_t offset, std::string &error)
{
    uint8_t *cursor = static_cast<uint8_t *>(data);
    size_t remaining = length;
    while (remaining > 0) {
        ssize_t count = pread(fd, cursor, remaining, offset);
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            error = count == 0 ? "unexpected end of PCM data" :
                "read failed: " + std::to_string(errno);
            return false;
        }
        cursor += count;
        offset += count;
        remaining -= static_cast<size_t>(count);
    }
    return true;
}

uint16_t ReadLe16(const uint8_t *value)
{
    return static_cast<uint16_t>(value[0]) |
        static_cast<uint16_t>(value[1] << 8);
}

uint32_t ReadLe32(const uint8_t *value)
{
    return static_cast<uint32_t>(value[0]) |
        (static_cast<uint32_t>(value[1]) << 8) |
        (static_cast<uint32_t>(value[2]) << 16) |
        (static_cast<uint32_t>(value[3]) << 24);
}

void PutLe16(uint8_t *target, uint16_t value)
{
    target[0] = static_cast<uint8_t>(value & 0xffU);
    target[1] = static_cast<uint8_t>((value >> 8) & 0xffU);
}

void PutLe32(uint8_t *target, uint32_t value)
{
    target[0] = static_cast<uint8_t>(value & 0xffU);
    target[1] = static_cast<uint8_t>((value >> 8) & 0xffU);
    target[2] = static_cast<uint8_t>((value >> 16) & 0xffU);
    target[3] = static_cast<uint8_t>((value >> 24) & 0xffU);
}

struct PcmFileDescription {
    int64_t dataOffset = 0;
    int64_t dataLength = 0;
    int32_t sampleRate = 0;
    int32_t channels = 0;
};

bool ParsePcmWave(int fd, int64_t fileSize, PcmFileDescription &description)
{
    if (fileSize < 44) {
        return false;
    }
    uint8_t header[12] = {};
    std::string ignored;
    if (!ReadExactAt(fd, header, sizeof(header), 0, ignored) ||
        std::memcmp(header, "RIFF", 4) != 0 ||
        std::memcmp(header + 8, "WAVE", 4) != 0) {
        return false;
    }

    bool hasFormat = false;
    int64_t cursor = 12;
    while (cursor + 8 <= fileSize) {
        uint8_t chunkHeader[8] = {};
        if (!ReadExactAt(fd, chunkHeader, sizeof(chunkHeader), cursor, ignored)) {
            return false;
        }
        uint32_t chunkSize = ReadLe32(chunkHeader + 4);
        int64_t dataOffset = cursor + 8;
        if (dataOffset + chunkSize > fileSize) {
            return false;
        }
        if (std::memcmp(chunkHeader, "fmt ", 4) == 0 && chunkSize >= 16) {
            uint8_t format[16] = {};
            if (!ReadExactAt(fd, format, sizeof(format), dataOffset, ignored)) {
                return false;
            }
            uint16_t formatTag = ReadLe16(format);
            uint16_t bitsPerSample = ReadLe16(format + 14);
            description.channels = ReadLe16(format + 2);
            description.sampleRate = static_cast<int32_t>(ReadLe32(format + 4));
            hasFormat = formatTag == 1 && bitsPerSample == 16 &&
                description.channels > 0 && description.sampleRate > 0;
        } else if (std::memcmp(chunkHeader, "data", 4) == 0) {
            description.dataOffset = dataOffset;
            description.dataLength = chunkSize;
        }
        cursor = dataOffset + chunkSize + (chunkSize & 1U);
    }
    int64_t frameBytes = static_cast<int64_t>(description.channels) * kBytesPerSample;
    return hasFormat && description.dataLength > 0 && frameBytes > 0 &&
        description.dataLength % frameBytes == 0;
}

class FrameReader {
public:
    FrameReader(int fd, int64_t dataOffset, int64_t frameCount, int32_t channels)
        : fd_(fd), dataOffset_(dataOffset), frameCount_(frameCount), channels_(channels),
          cachedStart_(-1), cachedFrames_(0), cache_(kIoFrames * channels)
    {
    }

    bool Get(int64_t frame, int32_t channel, int16_t &sample, std::string &error)
    {
        if (frame < 0 || frame >= frameCount_ || channel < 0 || channel >= channels_) {
            error = "PCM frame request is out of range";
            return false;
        }
        if (cachedStart_ < 0 || frame < cachedStart_ || frame >= cachedStart_ + cachedFrames_) {
            cachedStart_ = frame;
            cachedFrames_ = std::min<int64_t>(kIoFrames, frameCount_ - frame);
            size_t bytes = static_cast<size_t>(cachedFrames_) * channels_ * kBytesPerSample;
            if (!ReadExactAt(fd_, cache_.data(), bytes,
                dataOffset_ + frame * channels_ * kBytesPerSample, error)) {
                return false;
            }
        }
        sample = cache_[static_cast<size_t>(frame - cachedStart_) * channels_ + channel];
        return true;
    }

private:
    int fd_;
    int64_t dataOffset_;
    int64_t frameCount_;
    int32_t channels_;
    int64_t cachedStart_;
    int64_t cachedFrames_;
    std::vector<int16_t> cache_;
};

int16_t ClampSample(double value)
{
    value = std::max(-32768.0, std::min(32767.0, value));
    return static_cast<int16_t>(std::lrint(value));
}

bool ConvertPcmFile(int inputFd, const PcmFileDescription &input,
    const std::string &outputPath, int32_t targetRate, int32_t targetChannels,
    DecodeResult &result, std::string &error)
{
    if (targetRate < 8000 || targetRate > 384000 ||
        (targetChannels != 1 && targetChannels != 2)) {
        error = "unsupported target PCM format";
        return false;
    }
    int64_t inputFrames = input.dataLength /
        (static_cast<int64_t>(input.channels) * kBytesPerSample);
    if (inputFrames <= 0 || inputFrames > std::numeric_limits<int64_t>::max() / targetRate) {
        error = "invalid decoded PCM frame count";
        return false;
    }
    int64_t outputFrames = inputFrames * targetRate / input.sampleRate;
    if (outputFrames <= 0 || outputFrames >
        (std::numeric_limits<int64_t>::max() / (targetChannels * kBytesPerSample))) {
        error = "invalid normalized PCM frame count";
        return false;
    }

    std::string temporary = outputPath + ".native-part";
    int outputFd = open(temporary.c_str(), O_CREAT | O_WRONLY | O_TRUNC, 0600);
    if (outputFd < 0) {
        error = "cannot create normalized PCM file: " + std::to_string(errno);
        return false;
    }

    FrameReader reader(inputFd, input.dataOffset, inputFrames, input.channels);
    std::vector<int16_t> block(static_cast<size_t>(kIoFrames) * targetChannels);
    int64_t produced = 0;
    bool ok = true;
    while (produced < outputFrames && ok) {
        int64_t blockFrames = std::min<int64_t>(kIoFrames, outputFrames - produced);
        for (int64_t local = 0; local < blockFrames && ok; ++local) {
            int64_t outputFrame = produced + local;
            double sourcePosition = static_cast<double>(outputFrame) * input.sampleRate / targetRate;
            int64_t leftFrame = static_cast<int64_t>(std::floor(sourcePosition));
            int64_t rightFrame = std::min(inputFrames - 1, leftFrame + 1);
            double fraction = sourcePosition - leftFrame;
            for (int32_t targetChannel = 0; targetChannel < targetChannels; ++targetChannel) {
                double left = 0.0;
                double right = 0.0;
                if (targetChannels == 1) {
                    for (int32_t sourceChannel = 0; sourceChannel < input.channels; ++sourceChannel) {
                        int16_t leftValue = 0;
                        int16_t rightValue = 0;
                        ok = reader.Get(leftFrame, sourceChannel, leftValue, error) &&
                            reader.Get(rightFrame, sourceChannel, rightValue, error);
                        if (!ok) {
                            break;
                        }
                        left += leftValue;
                        right += rightValue;
                    }
                    left /= input.channels;
                    right /= input.channels;
                } else {
                    int32_t sourceChannel = input.channels == 1 ? 0 :
                        std::min(targetChannel, input.channels - 1);
                    int16_t leftValue = 0;
                    int16_t rightValue = 0;
                    ok = reader.Get(leftFrame, sourceChannel, leftValue, error) &&
                        reader.Get(rightFrame, sourceChannel, rightValue, error);
                    left = leftValue;
                    right = rightValue;
                }
                if (ok) {
                    block[static_cast<size_t>(local) * targetChannels + targetChannel] =
                        ClampSample(left + (right - left) * fraction);
                }
            }
        }
        if (ok) {
            ok = WriteAll(outputFd, block.data(),
                static_cast<size_t>(blockFrames) * targetChannels * kBytesPerSample, error);
        }
        produced += blockFrames;
    }
    if (ok && fsync(outputFd) != 0) {
        error = "cannot synchronize normalized PCM file: " + std::to_string(errno);
        ok = false;
    }
    close(outputFd);

    if (ok && rename(temporary.c_str(), outputPath.c_str()) != 0) {
        error = "cannot commit normalized PCM file: " + std::to_string(errno);
        ok = false;
    }
    if (!ok) {
        unlink(temporary.c_str());
        return false;
    }
    result.sampleRateHz = targetRate;
    result.channelCount = targetChannels;
    result.frameCount = outputFrames;
    result.byteLength = outputFrames * targetChannels * kBytesPerSample;
    return true;
}

bool GetTrackInfo(OH_AVSource *source, uint32_t &trackIndex,
    OH_AVFormat *&trackFormat, int32_t &sampleRate, int32_t &channels,
    const char *&mime, std::string &error)
{
    OH_AVFormat *sourceFormat = OH_AVSource_GetSourceFormat(source);
    if (sourceFormat == nullptr) {
        error = "AVSource did not provide source metadata";
        return false;
    }
    int32_t trackCount = 0;
    bool hasCount = OH_AVFormat_GetIntValue(sourceFormat, OH_MD_KEY_TRACK_COUNT, &trackCount);
    OH_AVFormat_Destroy(sourceFormat);
    if (!hasCount || trackCount <= 0) {
        error = "media source contains no tracks";
        return false;
    }

    for (int32_t index = 0; index < trackCount; ++index) {
        OH_AVFormat *candidate = OH_AVSource_GetTrackFormat(source, static_cast<uint32_t>(index));
        if (candidate == nullptr) {
            continue;
        }
        int32_t mediaType = -1;
        const char *candidateMime = nullptr;
        bool audio = (OH_AVFormat_GetIntValue(candidate, OH_MD_KEY_TRACK_TYPE, &mediaType) &&
            mediaType == MEDIA_TYPE_AUD) ||
            (OH_AVFormat_GetStringValue(candidate, OH_MD_KEY_CODEC_MIME, &candidateMime) &&
            candidateMime != nullptr && std::strncmp(candidateMime, "audio/", 6) == 0);
        if (audio && OH_AVFormat_GetStringValue(candidate, OH_MD_KEY_CODEC_MIME, &candidateMime) &&
            OH_AVFormat_GetIntValue(candidate, OH_MD_KEY_AUD_SAMPLE_RATE, &sampleRate) &&
            OH_AVFormat_GetIntValue(candidate, OH_MD_KEY_AUD_CHANNEL_COUNT, &channels) &&
            sampleRate > 0 && channels > 0) {
            trackIndex = static_cast<uint32_t>(index);
            trackFormat = candidate;
            mime = candidateMime;
            return true;
        }
        OH_AVFormat_Destroy(candidate);
    }
    error = "media source contains no supported audio track";
    return false;
}

bool DecodeCompressedToRaw(const std::string &inputPath, const std::string &rawPath,
    PcmFileDescription &description, std::string &error)
{
    LogDecodeStage("open-input");
    int inputFd = open(inputPath.c_str(), O_RDONLY);
    if (inputFd < 0) {
        error = "cannot open input audio: " + std::to_string(errno);
        return false;
    }
    struct stat info {};
    if (fstat(inputFd, &info) != 0 || info.st_size <= 0) {
        error = "input audio is empty or inaccessible";
        close(inputFd);
        return false;
    }

    OH_AVSource *source = OH_AVSource_CreateWithFD(inputFd, 0, info.st_size);
    OH_AVDemuxer *demuxer = nullptr;
    OH_AVFormat *trackFormat = nullptr;
    OH_AVCodec *decoder = nullptr;
    int rawFd = -1;
    bool started = false;
    bool ok = source != nullptr;
    if (!ok) {
        error = "AVSource rejected the media container";
    }
    if (ok) LogDecodeStage("source-created");

    uint32_t trackIndex = 0;
    int32_t sampleRate = 0;
    int32_t channels = 0;
    const char *mime = nullptr;
    if (ok) {
        ok = GetTrackInfo(source, trackIndex, trackFormat, sampleRate, channels, mime, error);
    }
    if (ok) LogDecodeFormat(mime, sampleRate, channels);
    if (ok) {
        demuxer = OH_AVDemuxer_CreateWithSource(source);
        ok = demuxer != nullptr;
        if (!ok) error = "cannot create AVDemuxer";
    }
    if (ok) LogDecodeStage("demuxer-created");
    if (ok) {
        ok = OH_AVDemuxer_SelectTrackByID(demuxer, trackIndex) == AV_ERR_OK;
        if (!ok) error = "cannot select audio track";
    }
    if (ok) {
        decoder = OH_AudioCodec_CreateByMime(mime, false);
        ok = decoder != nullptr;
        if (!ok) error = "device has no decoder for the audio codec";
    }
    if (ok) LogDecodeStage("decoder-created");
    if (ok) {
        rawFd = open(rawPath.c_str(), O_CREAT | O_WRONLY | O_TRUNC, 0600);
        ok = rawFd >= 0;
        if (!ok) error = "cannot create decoder output: " + std::to_string(errno);
    }

    AsyncDecodeContext context;
    context.demuxer = demuxer;
    context.trackIndex = trackIndex;
    context.rawFd = rawFd;
    context.sampleRate = sampleRate;
    context.channels = channels;
    OH_AVCodecCallback callback {
        OnCodecError,
        OnCodecFormatChanged,
        OnNeedInputBuffer,
        OnNewOutputBuffer
    };
    if (ok) {
        OH_AVErrCode configured = OH_AVFormat_SetIntValue(trackFormat,
            OH_MD_KEY_AUDIO_SAMPLE_FORMAT, SAMPLE_S16LE) ? AV_ERR_OK : AV_ERR_INVALID_VAL;
        if (configured == AV_ERR_OK) {
            configured = OH_AudioCodec_Configure(decoder, trackFormat);
        }
        if (configured == AV_ERR_OK) {
            configured = OH_AudioCodec_RegisterCallback(decoder, callback, &context);
        }
        if (configured == AV_ERR_OK) {
            configured = OH_AudioCodec_Prepare(decoder);
        }
        if (configured == AV_ERR_OK) {
            configured = OH_AudioCodec_Start(decoder);
            started = configured == AV_ERR_OK;
        }
        ok = configured == AV_ERR_OK;
        if (!ok) {
            error = "audio decoder setup failed: " + std::to_string(configured);
        }
    }
    if (ok) LogDecodeStage("decoder-started");

    int64_t decodedBytes = 0;
    if (ok) {
        std::unique_lock<std::mutex> lock(context.mutex);
        while (!context.failed && !context.outputEos) {
            context.condition.wait_for(lock, std::chrono::milliseconds(500));
            if (!context.failed && !context.outputEos &&
                std::chrono::steady_clock::now() - context.lastActivity >
                std::chrono::seconds(30)) {
                FailDecode(context, "audio decoder timed out");
            }
        }
        ok = !context.failed && context.outputEos;
        if (!ok) error = context.error.empty() ?
            "audio decoder stopped without EOS" : context.error;
    }
    if (started) {
        OH_AVErrCode stopped = OH_AudioCodec_Stop(decoder);
        started = false;
        if (ok && stopped != AV_ERR_OK) {
            error = "audio decoder stop failed: " + std::to_string(stopped);
            ok = false;
        }
    }
    {
        std::lock_guard<std::mutex> lock(context.mutex);
        if (context.failed && ok) {
            error = context.error;
            ok = false;
        }
        decodedBytes = context.decodedBytes;
        sampleRate = context.sampleRate;
        channels = context.channels;
    }

    if (ok && (decodedBytes <= 0 || decodedBytes % (channels * kBytesPerSample) != 0)) {
        error = "decoder returned malformed PCM";
        ok = false;
    }
    if (ok && fsync(rawFd) != 0) {
        error = "cannot synchronize decoder output: " + std::to_string(errno);
        ok = false;
    }
    if (rawFd >= 0) close(rawFd);
    if (decoder != nullptr) OH_AudioCodec_Destroy(decoder);
    if (trackFormat != nullptr) OH_AVFormat_Destroy(trackFormat);
    if (demuxer != nullptr) OH_AVDemuxer_Destroy(demuxer);
    if (source != nullptr) OH_AVSource_Destroy(source);
    close(inputFd);

    if (!ok) {
        LogDecodeFailure(error);
        unlink(rawPath.c_str());
        return false;
    }
    OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
        "decode stage=decoder-completed bytes=%{public}lld sampleRate=%{public}d channels=%{public}d",
        static_cast<long long>(decodedBytes), sampleRate, channels);
    description.dataOffset = 0;
    description.dataLength = decodedBytes;
    description.sampleRate = sampleRate;
    description.channels = channels;
    return true;
}

bool WriteWaveHeader(int fd, int32_t sampleRate, int32_t channels,
    int64_t frames, std::string &error)
{
    int64_t dataBytes64 = frames * channels * kBytesPerSample;
    if (dataBytes64 < 0 || dataBytes64 > std::numeric_limits<uint32_t>::max() - 36) {
        error = "WAV output exceeds the RIFF 4 GiB limit";
        return false;
    }
    uint32_t dataBytes = static_cast<uint32_t>(dataBytes64);
    uint8_t header[44] = {};
    std::memcpy(header, "RIFF", 4);
    PutLe32(header + 4, dataBytes + 36);
    std::memcpy(header + 8, "WAVEfmt ", 8);
    PutLe32(header + 16, 16);
    PutLe16(header + 20, 1);
    PutLe16(header + 22, static_cast<uint16_t>(channels));
    PutLe32(header + 24, static_cast<uint32_t>(sampleRate));
    PutLe32(header + 28, static_cast<uint32_t>(sampleRate * channels * kBytesPerSample));
    PutLe16(header + 32, static_cast<uint16_t>(channels * kBytesPerSample));
    PutLe16(header + 34, 16);
    std::memcpy(header + 36, "data", 4);
    PutLe32(header + 40, dataBytes);
    return WriteAll(fd, header, sizeof(header), error);
}

bool RenderAudioAtom(int outputFd, const RenderRequest &request,
    const RenderAtomSpec &atom, std::string &error)
{
    if (atom.pcmPath.empty() || atom.outputFrameCount <= 0 ||
        atom.sourceStartFrame < 0 || atom.sourceEndFrame <= atom.sourceStartFrame ||
        atom.sourceEndFrame - atom.sourceStartFrame < atom.outputFrameCount ||
        atom.fadeInFrames < 0 || atom.fadeOutFrames < 0 ||
        atom.fadeInFrames > atom.outputFrameCount || atom.fadeOutFrames > atom.outputFrameCount ||
        !std::isfinite(atom.gainDb)) {
        error = "render audio atom is invalid";
        return false;
    }
    int inputFd = open(atom.pcmPath.c_str(), O_RDONLY);
    if (inputFd < 0) {
        error = "cannot open normalized PCM asset: " + std::to_string(errno);
        return false;
    }
    struct stat info {};
    int64_t requiredEndBytes = atom.sourceEndFrame * request.channelCount * kBytesPerSample;
    if (fstat(inputFd, &info) != 0 || info.st_size < requiredEndBytes) {
        error = "normalized PCM asset is shorter than the render range";
        close(inputFd);
        return false;
    }

    double linearGain = std::pow(10.0, atom.gainDb / 20.0);
    std::vector<int16_t> block(static_cast<size_t>(kIoFrames) * request.channelCount);
    int64_t rendered = 0;
    bool ok = true;
    while (rendered < atom.outputFrameCount && ok) {
        int64_t frames = std::min<int64_t>(kIoFrames, atom.outputFrameCount - rendered);
        size_t bytes = static_cast<size_t>(frames) * request.channelCount * kBytesPerSample;
        int64_t sourceOffset = (atom.sourceStartFrame + rendered) *
            request.channelCount * kBytesPerSample;
        ok = ReadExactAt(inputFd, block.data(), bytes, sourceOffset, error);
        for (int64_t local = 0; local < frames && ok; ++local) {
            int64_t frame = rendered + local;
            double envelope = linearGain;
            if (atom.fadeInFrames > 0 && frame < atom.fadeInFrames) {
                envelope *= static_cast<double>(frame) / atom.fadeInFrames;
            }
            int64_t framesFromEnd = atom.outputFrameCount - 1 - frame;
            if (atom.fadeOutFrames > 0 && framesFromEnd < atom.fadeOutFrames) {
                envelope *= static_cast<double>(framesFromEnd) / atom.fadeOutFrames;
            }
            for (int32_t channel = 0; channel < request.channelCount; ++channel) {
                size_t index = static_cast<size_t>(local) * request.channelCount + channel;
                block[index] = ClampSample(block[index] * envelope);
            }
        }
        if (ok) ok = WriteAll(outputFd, block.data(), bytes, error);
        rendered += frames;
    }
    close(inputFd);
    return ok;
}

bool RenderSilenceAtom(int outputFd, const RenderRequest &request,
    const RenderAtomSpec &atom, std::string &error)
{
    if (atom.outputFrameCount <= 0) {
        error = "render silence atom is invalid";
        return false;
    }
    std::vector<int16_t> zeros(static_cast<size_t>(kIoFrames) * request.channelCount, 0);
    int64_t remaining = atom.outputFrameCount;
    while (remaining > 0) {
        int64_t frames = std::min<int64_t>(kIoFrames, remaining);
        if (!WriteAll(outputFd, zeros.data(),
            static_cast<size_t>(frames) * request.channelCount * kBytesPerSample, error)) {
            return false;
        }
        remaining -= frames;
    }
    return true;
}

} // namespace

bool DecodeToPcm(const std::string &inputPath, const std::string &outputPath,
    int32_t targetRate, int32_t targetChannels, DecodeResult &result, std::string &error)
{
    OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
        "normalize stage=started targetRate=%{public}d targetChannels=%{public}d",
        targetRate, targetChannels);
    int inputFd = open(inputPath.c_str(), O_RDONLY);
    if (inputFd < 0) {
        error = "cannot open input audio: " + std::to_string(errno);
        return false;
    }
    struct stat info {};
    bool statOk = fstat(inputFd, &info) == 0 && info.st_size > 0;
    PcmFileDescription input;
    bool pcmWave = statOk && ParsePcmWave(inputFd, info.st_size, input);
    close(inputFd);
    if (!statOk) {
        error = "input audio is empty or inaccessible";
        LogDecodeFailure(error);
        return false;
    }

    std::string decodedPath;
    if (!pcmWave) {
        decodedPath = outputPath + ".decoded-part";
        if (!DecodeCompressedToRaw(inputPath, decodedPath, input, error)) {
            return false;
        }
        inputFd = open(decodedPath.c_str(), O_RDONLY);
    } else {
        inputFd = open(inputPath.c_str(), O_RDONLY);
    }
    if (inputFd < 0) {
        error = "cannot open decoded PCM: " + std::to_string(errno);
        LogDecodeFailure(error);
        if (!decodedPath.empty()) unlink(decodedPath.c_str());
        return false;
    }
    bool ok = ConvertPcmFile(inputFd, input, outputPath, targetRate, targetChannels,
        result, error);
    close(inputFd);
    if (!decodedPath.empty()) unlink(decodedPath.c_str());
    if (!ok) {
        LogDecodeFailure(error);
    } else {
        OH_LOG_Print(LOG_APP, LOG_INFO, kLogDomain, kLogTag,
            "normalize stage=completed frames=%{public}lld bytes=%{public}lld",
            static_cast<long long>(result.frameCount), static_cast<long long>(result.byteLength));
    }
    return ok;
}

bool RenderWav(const RenderRequest &request, RenderResult &result, std::string &error)
{
    if (request.outputPath.empty() || request.sampleRateHz < 8000 ||
        request.sampleRateHz > 384000 ||
        (request.channelCount != 1 && request.channelCount != 2) || request.atoms.empty()) {
        error = "render request is invalid";
        return false;
    }
    int64_t totalFrames = 0;
    for (const RenderAtomSpec &atom : request.atoms) {
        if (atom.outputFrameCount <= 0 || totalFrames >
            std::numeric_limits<int64_t>::max() - atom.outputFrameCount) {
            error = "render timeline length is invalid";
            return false;
        }
        totalFrames += atom.outputFrameCount;
    }
    std::string temporary = request.outputPath + ".native-part";
    int outputFd = open(temporary.c_str(), O_CREAT | O_WRONLY | O_TRUNC, 0600);
    if (outputFd < 0) {
        error = "cannot create WAV output: " + std::to_string(errno);
        return false;
    }

    bool ok = WriteWaveHeader(outputFd, request.sampleRateHz, request.channelCount,
        totalFrames, error);
    for (const RenderAtomSpec &atom : request.atoms) {
        if (!ok) break;
        ok = atom.silence ? RenderSilenceAtom(outputFd, request, atom, error) :
            RenderAudioAtom(outputFd, request, atom, error);
    }
    if (ok && fsync(outputFd) != 0) {
        error = "cannot synchronize WAV output: " + std::to_string(errno);
        ok = false;
    }
    close(outputFd);
    if (ok && rename(temporary.c_str(), request.outputPath.c_str()) != 0) {
        error = "cannot commit WAV output: " + std::to_string(errno);
        ok = false;
    }
    if (!ok) {
        unlink(temporary.c_str());
        return false;
    }
    result.frameCount = totalFrames;
    result.byteLength = 44 + totalFrames * request.channelCount * kBytesPerSample;
    return true;
}

} // namespace audiopatch
