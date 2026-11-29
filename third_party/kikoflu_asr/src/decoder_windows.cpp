#include "asr_bridge.h"
#include <windows.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <propvarutil.h>
#include <wrl/client.h>
#include <algorithm>
#include <filesystem>
#include <fstream>
#include <chrono>
#include <stdexcept>

using Microsoft::WRL::ComPtr;
static void check(HRESULT result, const char* message) {
  if (FAILED(result)) throw std::runtime_error(std::string(message) + " (HRESULT " + std::to_string(static_cast<unsigned long>(result)) + ")");
}
struct MediaSession {
  bool com = false, media = false;
  MediaSession() {
    const HRESULT init = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    com = SUCCEEDED(init);
    if (FAILED(init) && init != RPC_E_CHANGED_MODE) check(init, "COM initialization failed");
    const HRESULT start = MFStartup(MF_VERSION, MFSTARTUP_LITE);
    media = SUCCEEDED(start);
    if (!media) { if (com) CoUninitialize(); check(start, "Media Foundation initialization failed"); }
  }
  ~MediaSession() { if (media) MFShutdown(); if (com) CoUninitialize(); }
};
static std::vector<float> decode_media_foundation(const std::string& input, int64_t offset_ms, int64_t length_ms) {
  MediaSession session;
  ComPtr<IMFSourceReader> reader;
  const auto file = std::filesystem::u8path(input).wstring();
  check(MFCreateSourceReaderFromURL(file.c_str(), nullptr, reader.GetAddressOf()), "Cannot open this audio format with Windows Media Foundation");
  check(reader->SetStreamSelection(MF_SOURCE_READER_ALL_STREAMS, FALSE), "Cannot select audio stream");
  check(reader->SetStreamSelection(MF_SOURCE_READER_FIRST_AUDIO_STREAM, TRUE), "No audio stream found");
  ComPtr<IMFMediaType> requested;
  check(MFCreateMediaType(requested.GetAddressOf()), "Cannot create audio type");
  check(requested->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio), "Cannot set audio type");
  check(requested->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM), "Cannot select PCM audio");
  check(requested->SetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, 16), "Cannot select PCM16 audio");
  check(reader->SetCurrentMediaType(MF_SOURCE_READER_FIRST_AUDIO_STREAM, nullptr, requested.Get()), "Cannot decode this audio format to PCM16");
  ComPtr<IMFMediaType> actual;
  check(reader->GetCurrentMediaType(MF_SOURCE_READER_FIRST_AUDIO_STREAM, actual.GetAddressOf()), "Cannot read audio format");
  UINT32 rate = 0, channels = 0, bits = 0;
  check(actual->GetUINT32(MF_MT_AUDIO_SAMPLES_PER_SECOND, &rate), "Unknown audio sample rate");
  check(actual->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &channels), "Unknown channel count");
  check(actual->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bits), "Unknown audio sample format");
  if (!rate || !channels || channels > 32 || bits != 16) throw std::runtime_error("Unsupported decoded PCM format");
  PROPVARIANT position; PropVariantInit(&position);
  position.vt = VT_I8; position.hVal.QuadPart = offset_ms * 10000;
  const HRESULT seek = reader->SetCurrentPosition(GUID_NULL, position);
  PropVariantClear(&position);
  check(seek, "Cannot seek decoded audio");
  const int64_t start = offset_ms * 10000, end = (offset_ms + length_ms) * 10000;
  std::vector<float> mono;
  mono.reserve(static_cast<size_t>(rate) * static_cast<size_t>(length_ms) / 1000 + 4096);
  bool done = false;
  int empty_reads = 0;
  while (!done && !kiko_cancelled.load()) {
    DWORD flags = 0; LONGLONG timestamp = 0;
    ComPtr<IMFSample> sample;
    check(reader->ReadSample(MF_SOURCE_READER_FIRST_AUDIO_STREAM, 0, nullptr, &flags, &timestamp, sample.GetAddressOf()), "Audio decoding failed");
    if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
    if (!sample) { if (++empty_reads > 10000) throw std::runtime_error("Audio decoder made no progress"); continue; }
    empty_reads = 0;
    ComPtr<IMFMediaBuffer> buffer;
    check(sample->ConvertToContiguousBuffer(buffer.GetAddressOf()), "Cannot read decoded audio buffer");
    BYTE* bytes = nullptr; DWORD size = 0;
    check(buffer->Lock(&bytes, nullptr, &size), "Cannot access decoded audio samples");
    const auto* samples = reinterpret_cast<const int16_t*>(bytes);
    const size_t frames = size / (sizeof(int16_t) * channels);
    for (size_t frame = 0; frame < frames; frame++) {
      const int64_t time = timestamp + static_cast<int64_t>(frame) * 10000000 / rate;
      if (time < start) continue;
      if (time >= end) { done = true; break; }
      float sum = 0;
      for (UINT32 channel = 0; channel < channels; channel++) sum += samples[frame * channels + channel] / 32768.0f;
      mono.push_back(sum / channels);
    }
    buffer->Unlock();
    if (mono.size() > static_cast<size_t>(rate) * 31) throw std::runtime_error("Decoded interval exceeded its memory bound");
  }
  const size_t count = std::min<size_t>(480000, mono.size() * 16000 / rate);
  std::vector<float> output(count);
  for (size_t index = 0; index < count; index++) {
    const double position = static_cast<double>(index) * rate / 16000;
    const size_t left = static_cast<size_t>(position);
    const size_t right = std::min(left + 1, mono.size() - 1);
    output[index] = mono[left] + (mono[right] - mono[left]) * static_cast<float>(position - left);
  }
  return output;
}

// Reuse the app's bundled libmpv for containers not supported by the Windows
// system codecs (notably downloaded transport streams). This is a separate
// context with PCM file output; it cannot change the listening player's state.
struct MpvEvent { int id; int error; uint64_t userdata; void* data; };
struct MpvEnd { int reason; int error; };
static std::vector<float> decode_mpv(const std::string& input, int64_t offset_ms, int64_t length_ms, const std::string& scratch) {
  const HMODULE module = LoadLibraryW(L"libmpv-2.dll");
  if (!module) throw std::runtime_error("Windows codec could not read the file and bundled libmpv is unavailable");
  struct ModuleOwner { HMODULE value; ~ModuleOwner() { FreeLibrary(value); } } module_owner{module};
  auto create = reinterpret_cast<void* (*)()>(GetProcAddress(module, "mpv_create"));
  auto option = reinterpret_cast<int (*)(void*, const char*, const char*)>(GetProcAddress(module, "mpv_set_option_string"));
  auto initialize = reinterpret_cast<int (*)(void*)>(GetProcAddress(module, "mpv_initialize"));
  auto command = reinterpret_cast<int (*)(void*, const char**)>(GetProcAddress(module, "mpv_command"));
  auto wait = reinterpret_cast<MpvEvent* (*)(void*, double)>(GetProcAddress(module, "mpv_wait_event"));
  auto destroy = reinterpret_cast<void (*)(void*)>(GetProcAddress(module, "mpv_terminate_destroy"));
  if (!create || !option || !initialize || !command || !wait || !destroy) throw std::runtime_error("Bundled libmpv API is incompatible");
  void* player = create();
  if (!player) throw std::runtime_error("Cannot create an audio decoding context");
  struct PlayerOwner { void* value; void (*destroy)(void*); ~PlayerOwner() { if (value) destroy(value); } } owner{player, destroy};
  const auto pcm_path = scratch + ".mpv-pcm";
  struct ScratchOwner { std::filesystem::path value; ~ScratchOwner() { std::error_code error; std::filesystem::remove(value, error); } } scratch_owner{std::filesystem::u8path(pcm_path)};
  auto set = [&](const char* key, const std::string& value) {
    if (option(player, key, value.c_str()) < 0) throw std::runtime_error(std::string("Cannot configure audio decoder: ") + key);
  };
  set("config", "no"); set("terminal", "no"); set("video", "no");
  set("audio-display", "no"); set("ao", "pcm");
  set("ao-pcm-file", pcm_path); set("ao-pcm-waveheader", "no");
  set("ao-pcm-append", "no"); set("audio-format", "s16");
  set("audio-channels", "mono"); set("audio-samplerate", "16000");
  set("untimed", "yes"); set("start", std::to_string(offset_ms / 1000.0));
  set("length", std::to_string(length_ms / 1000.0));
  if (initialize(player) < 0) throw std::runtime_error("Cannot initialize the PCM audio decoder");
  const char* arguments[] = {"loadfile", input.c_str(), nullptr};
  if (command(player, arguments) < 0) throw std::runtime_error("Cannot open audio in the PCM decoder");
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::minutes(3);
  bool ended = false;
  while (!kiko_cancelled.load() && std::chrono::steady_clock::now() < deadline) {
    const MpvEvent* event = wait(player, 0.1);
    if (event && event->id == 7) {
      const auto* end = static_cast<MpvEnd*>(event->data);
      if (end && end->reason == 4) throw std::runtime_error("The PCM decoder could not decode this recording");
      ended = true; break;
    }
  }
  destroy(player); owner.value = nullptr;
  if (kiko_cancelled.load()) throw std::runtime_error("Generation paused");
  if (!ended) throw std::runtime_error("PCM decoding timed out");
  std::ifstream file(std::filesystem::u8path(pcm_path), std::ios::binary);
  if (!file) throw std::runtime_error("The decoder did not produce a PCM file");
  std::vector<float> output;
  unsigned char bytes[2];
  while (file.read(reinterpret_cast<char*>(bytes), 2)) {
    const auto sample = static_cast<int16_t>(static_cast<unsigned>(bytes[0]) | (static_cast<unsigned>(bytes[1]) << 8));
    output.push_back(sample / 32768.0f);
    if (output.size() > 481600) throw std::runtime_error("PCM output exceeded its bounded interval");
  }
  if (output.size() > 480000) output.resize(480000);
  return output;
}

std::vector<float> kiko_decode_audio(const std::string& input, int64_t offset_ms, int64_t length_ms, const std::string& scratch) {
  if (kiko_cancelled.load()) throw std::runtime_error("Generation paused");
  try {
    auto output = decode_media_foundation(input, offset_ms, length_ms);
    if (kiko_cancelled.load()) throw std::runtime_error("Generation paused");
    return output;
  }
  catch (...) {
    if (kiko_cancelled.load()) throw;
    return decode_mpv(input, offset_ms, length_ms, scratch);
  }
}
