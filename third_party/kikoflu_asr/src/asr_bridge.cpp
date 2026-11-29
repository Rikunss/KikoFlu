#include "asr_bridge.h"
#include "whisper.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <memory>
#include <sstream>
#include <stdexcept>

std::atomic<bool> kiko_cancelled{false};
static whisper_context* context = nullptr;
static std::string loaded_model;
char* kiko_result(const std::string& value) {
  auto* result = static_cast<char*>(std::malloc(value.size() + 1));
  if (result) std::memcpy(result, value.c_str(), value.size() + 1);
  return result;
}
KIKO_EXPORT void kiko_asr_free(char* value) { std::free(value); }
KIKO_EXPORT void kiko_asr_cancel() { kiko_cancelled.store(true); }
KIKO_EXPORT void kiko_asr_reset_cancel() { kiko_cancelled.store(false); }
KIKO_EXPORT void kiko_asr_release() {
  if (context) whisper_free(context);
  context = nullptr; loaded_model.clear();
}
KIKO_EXPORT char* kiko_asr_decode(const char* input, const char* output, int64_t offset_ms, int64_t length_ms) {
  try {
    if (!input || !output || offset_ms < 0 || length_ms <= 0 || length_ms > 30000) throw std::runtime_error("Invalid decode interval");
    const auto samples = kiko_decode_audio(input, offset_ms, length_ms, output);
    if (kiko_cancelled.load()) throw std::runtime_error("Generation paused");
    std::ofstream file(std::filesystem::u8path(output), std::ios::binary | std::ios::trunc);
    if (!file) throw std::runtime_error("Cannot create decoded audio chunk");
    for (float value : samples) {
      const auto pcm = static_cast<int16_t>(std::clamp(value, -1.0f, 1.0f) * 32767.0f);
      const unsigned char bytes[2] = {static_cast<unsigned char>(pcm & 255), static_cast<unsigned char>((pcm >> 8) & 255)};
      file.write(reinterpret_cast<const char*>(bytes), 2);
    }
    if (!file) throw std::runtime_error("Cannot write decoded audio chunk");
    return kiko_result(std::to_string(samples.size()));
  } catch (const std::exception& error) { return kiko_result(std::string("ERROR:") + error.what()); }
  catch (...) { return kiko_result("ERROR:Native audio decoding failed"); }
}
static std::string timestamp(int64_t ms) {
  std::ostringstream result;
  result << std::setfill('0') << std::setw(2) << ms / 3600000 << ':' << std::setw(2) << (ms / 60000) % 60
         << ':' << std::setw(2) << (ms / 1000) % 60 << ',' << std::setw(3) << ms % 1000;
  return result.str();
}
KIKO_EXPORT char* kiko_asr_transcribe(const char* model, const char* pcm, const char* language, int threads) {
  try {
    if (!model || !pcm || !language) throw std::runtime_error("Invalid transcription arguments");
    if (kiko_cancelled.load()) throw std::runtime_error("Generation paused");
    std::ifstream input(std::filesystem::u8path(pcm), std::ios::binary);
    if (!input) throw std::runtime_error("Cannot open decoded audio chunk");
    std::vector<float> samples;
    unsigned char bytes[2];
    double energy = 0;
    while (input.read(reinterpret_cast<char*>(bytes), 2)) {
      const auto value = static_cast<int16_t>(static_cast<unsigned>(bytes[0]) | (static_cast<unsigned>(bytes[1]) << 8));
      const float normalized = static_cast<float>(value) / 32768.0f;
      samples.push_back(normalized); energy += normalized * normalized;
      if (samples.size() > 480000) throw std::runtime_error("Audio chunk exceeds 30 seconds");
    }
    // Only suppress digital/near-digital silence; whispering must not be gated
    // using a normal-speaking volume threshold.
    if (samples.empty() || std::sqrt(energy / samples.size()) < 0.00001) return kiko_result("");
    if (context == nullptr || loaded_model != model) {
      kiko_asr_release();
      auto params = whisper_context_default_params(); params.use_gpu = false;
      std::ifstream file(std::filesystem::u8path(model), std::ios::binary | std::ios::ate);
      if (!file) throw std::runtime_error("Cannot open local Whisper model");
      const auto size = file.tellg();
      if (size <= 0 || size > 600000000) throw std::runtime_error("Invalid local Whisper model size");
      std::vector<char> buffer(static_cast<size_t>(size)); file.seekg(0);
      if (!file.read(buffer.data(), size)) throw std::runtime_error("Cannot read local Whisper model");
      context = whisper_init_from_buffer_with_params(buffer.data(), buffer.size(), params);
      if (!context) throw std::runtime_error("Whisper model initialization failed");
      loaded_model = model;
    }
    auto params = whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
    params.n_threads = std::clamp(threads, 1, 4);
    params.translate = false; params.no_context = true;
    params.print_realtime = false; params.print_progress = false;
    params.print_timestamps = false; params.print_special = false;
    params.language = std::strcmp(language, "auto") == 0 ? "auto" : language;
    params.detect_language = false;
    params.suppress_blank = true;
    params.abort_callback = [](void*) { return kiko_cancelled.load(); };
    params.abort_callback_user_data = nullptr;
    if (whisper_full(context, params, samples.data(), static_cast<int>(samples.size())) != 0) {
      throw std::runtime_error(kiko_cancelled.load() ? "Generation paused" : "Whisper inference failed");
    }
    if (kiko_cancelled.load()) throw std::runtime_error("Generation paused");
    std::ostringstream srt;
    int cue = 1;
    for (int index = 0; index < whisper_full_n_segments(context); index++) {
      if (whisper_full_get_segment_no_speech_prob(context, index) > 0.8f) continue;
      const char* text = whisper_full_get_segment_text(context, index);
      if (!text || !*text) continue;
      const auto start = std::max<int64_t>(0, whisper_full_get_segment_t0(context, index) * 10);
      const auto end = std::min<int64_t>(static_cast<int64_t>(samples.size()) * 1000 / 16000,
        whisper_full_get_segment_t1(context, index) * 10);
      if (end <= start) continue;
      srt << cue++ << '\n' << timestamp(start) << " --> " << timestamp(end) << '\n' << text << "\n\n";
    }
    return kiko_result(srt.str());
  } catch (const std::exception& error) { return kiko_result(std::string("ERROR:") + error.what()); }
  catch (...) { return kiko_result("ERROR:Native speech recognition failed"); }
}
