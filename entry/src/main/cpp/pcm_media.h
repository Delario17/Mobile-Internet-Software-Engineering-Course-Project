#ifndef AUDIOPATCH_PCM_MEDIA_H
#define AUDIOPATCH_PCM_MEDIA_H

#include <cstdint>
#include <string>
#include <vector>

namespace audiopatch {

struct DecodeResult {
    int32_t sampleRateHz = 0;
    int32_t channelCount = 0;
    int64_t frameCount = 0;
    int64_t byteLength = 0;
};

struct RenderAtomSpec {
    bool silence = false;
    std::string pcmPath;
    int32_t inputSampleRateHz = 0;
    int64_t sourceStartFrame = 0;
    int64_t sourceEndFrame = 0;
    int64_t outputFrameCount = 0;
    double gainDb = 0.0;
    int64_t fadeInFrames = 0;
    int64_t fadeOutFrames = 0;
};

struct RenderRequest {
    std::string outputPath;
    int32_t sampleRateHz = 0;
    int32_t channelCount = 0;
    std::vector<RenderAtomSpec> atoms;
};

struct RenderResult {
    int64_t frameCount = 0;
    int64_t byteLength = 0;
};

bool DecodeToPcm(const std::string &inputPath, const std::string &outputPath,
    int32_t targetRate, int32_t targetChannels, DecodeResult &result, std::string &error);

bool RenderWav(const RenderRequest &request, RenderResult &result, std::string &error);

} // namespace audiopatch

#endif
