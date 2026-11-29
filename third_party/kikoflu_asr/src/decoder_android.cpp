#include "asr_bridge.h"
#include <media/NdkMediaCodec.h>
#include <media/NdkMediaExtractor.h>
#include <media/NdkMediaFormat.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <unistd.h>
#include <algorithm>
#include <cstring>
#include <memory>
#include <stdexcept>

struct ExtractorOwner {
  AMediaExtractor* value = AMediaExtractor_new();
  ~ExtractorOwner() { if (value) AMediaExtractor_delete(value); }
};
struct CodecOwner {
  AMediaCodec* value = nullptr;
  bool started = false;
  ~CodecOwner() { if (value) { if (started) AMediaCodec_stop(value); AMediaCodec_delete(value); } }
};
struct FormatOwner {
  AMediaFormat* value = nullptr;
  ~FormatOwner() { if (value) AMediaFormat_delete(value); }
};
std::vector<float> kiko_decode_audio(const std::string& input, int64_t offset_ms, int64_t length_ms, const std::string&) {
  ExtractorOwner extractor;
  if (!extractor.value) throw std::runtime_error("Cannot create Android audio extractor");
  const int fd = open(input.c_str(), O_RDONLY);
  if (fd < 0) throw std::runtime_error("Cannot open audio file");
  struct stat statbuf{};
  const bool stat_ok = fstat(fd, &statbuf) == 0;
  const media_status_t opened = stat_ok ? AMediaExtractor_setDataSourceFd(extractor.value, fd, 0, statbuf.st_size) : AMEDIA_ERROR_UNKNOWN;
  close(fd);
  if (opened != AMEDIA_OK) throw std::runtime_error("Android cannot open this audio container");
  FormatOwner format;
  std::string mime;
  for (size_t track = 0; track < AMediaExtractor_getTrackCount(extractor.value); track++) {
    AMediaFormat* candidate = AMediaExtractor_getTrackFormat(extractor.value, track);
    const char* type = nullptr;
    if (candidate && AMediaFormat_getString(candidate, AMEDIAFORMAT_KEY_MIME, &type) && type && std::strncmp(type, "audio/", 6) == 0) {
      format.value = candidate; mime = type;
      AMediaExtractor_selectTrack(extractor.value, track); break;
    }
    if (candidate) AMediaFormat_delete(candidate);
  }
  if (!format.value) throw std::runtime_error("No audio stream found");
  CodecOwner codec;
  codec.value = AMediaCodec_createDecoderByType(mime.c_str());
  if (!codec.value) throw std::runtime_error("Android has no decoder for this audio format");
  if (AMediaCodec_configure(codec.value, format.value, nullptr, nullptr, 0) != AMEDIA_OK || AMediaCodec_start(codec.value) != AMEDIA_OK) {
    throw std::runtime_error("Android audio decoder could not start");
  }
  codec.started = true;
  int32_t rate = 0, channels = 0, encoding = 2;
  AMediaFormat_getInt32(format.value, AMEDIAFORMAT_KEY_SAMPLE_RATE, &rate);
  AMediaFormat_getInt32(format.value, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &channels);
  AMediaExtractor_seekTo(extractor.value, offset_ms * 1000, AMEDIAEXTRACTOR_SEEK_PREVIOUS_SYNC);
  std::vector<float> mono;
  bool input_end = false, output_end = false;
  int idle = 0;
  while (!output_end && !kiko_cancelled.load()) {
    bool progress = false;
    if (!input_end) {
      const ssize_t index = AMediaCodec_dequeueInputBuffer(codec.value, 10000);
      if (index >= 0) {
        size_t capacity = 0;
        uint8_t* data = AMediaCodec_getInputBuffer(codec.value, static_cast<size_t>(index), &capacity);
        if (!data) throw std::runtime_error("Missing decoder input buffer");
        const ssize_t size = AMediaExtractor_readSampleData(extractor.value, data, capacity);
        const int64_t time = AMediaExtractor_getSampleTime(extractor.value);
        input_end = size < 0;
        if (AMediaCodec_queueInputBuffer(codec.value, static_cast<size_t>(index), 0,
            input_end ? 0 : static_cast<size_t>(size), input_end ? 0 : time,
            input_end ? AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM : 0) != AMEDIA_OK) throw std::runtime_error("Cannot queue encoded audio");
        if (!input_end) AMediaExtractor_advance(extractor.value);
        progress = true;
      }
    }
    AMediaCodecBufferInfo info{};
    const ssize_t index = AMediaCodec_dequeueOutputBuffer(codec.value, &info, 10000);
    if (index == AMEDIACODEC_INFO_OUTPUT_FORMAT_CHANGED) {
      FormatOwner output; output.value = AMediaCodec_getOutputFormat(codec.value);
      AMediaFormat_getInt32(output.value, AMEDIAFORMAT_KEY_SAMPLE_RATE, &rate);
      AMediaFormat_getInt32(output.value, AMEDIAFORMAT_KEY_CHANNEL_COUNT, &channels);
      AMediaFormat_getInt32(output.value, "pcm-encoding", &encoding);
      progress = true;
    } else if (index >= 0) {
      if (rate <= 0 || channels <= 0 || channels > 32 || (encoding != 2 && encoding != 4)) throw std::runtime_error("Unsupported decoded Android PCM format");
      size_t capacity = 0;
      const uint8_t* raw = AMediaCodec_getOutputBuffer(codec.value, static_cast<size_t>(index), &capacity);
      if (info.size > 0 && (!raw || info.offset < 0 || static_cast<size_t>(info.offset + info.size) > capacity)) throw std::runtime_error("Invalid decoded audio buffer");
      const int sample_bytes = encoding == 4 ? 4 : 2;
      const int frames = info.size / (sample_bytes * channels);
      for (int frame = 0; frame < frames; frame++) {
        const int64_t time = info.presentationTimeUs + static_cast<int64_t>(frame) * 1000000 / rate;
        if (time < offset_ms * 1000) continue;
        if (time >= (offset_ms + length_ms) * 1000) { output_end = true; break; }
        float sum = 0;
        for (int channel = 0; channel < channels; channel++) {
          const auto* ptr = raw + info.offset + (frame * channels + channel) * sample_bytes;
          if (encoding == 4) { float value; std::memcpy(&value, ptr, 4); sum += value; }
          else { int16_t value; std::memcpy(&value, ptr, 2); sum += value / 32768.0f; }
        }
        mono.push_back(sum / channels);
      }
      if (info.flags & AMEDIACODEC_BUFFER_FLAG_END_OF_STREAM) output_end = true;
      AMediaCodec_releaseOutputBuffer(codec.value, static_cast<size_t>(index), false);
      progress = true;
      if (mono.size() > static_cast<size_t>(rate) * 31) throw std::runtime_error("Decoded interval exceeded its memory bound");
    }
    if (progress) idle = 0;
    else if (++idle > 1500) throw std::runtime_error("Android audio decoder stalled");
  }
  if (rate <= 0) throw std::runtime_error("Unknown Android audio sample rate");
  const size_t count = std::min<size_t>(480000, mono.size() * 16000 / rate);
  std::vector<float> output(count);
  for (size_t index = 0; index < count; index++) {
    const double position = static_cast<double>(index) * rate / 16000;
    const size_t left = static_cast<size_t>(position), right = std::min(left + 1, mono.size() - 1);
    output[index] = mono[left] + (mono[right] - mono[left]) * static_cast<float>(position - left);
  }
  return output;
}
