#pragma once
#include <atomic>
#include <cstdint>
#include <string>
#include <vector>
#ifdef _WIN32
#define KIKO_EXPORT extern "C" __declspec(dllexport)
#else
#define KIKO_EXPORT extern "C" __attribute__((visibility("default")))
#endif
extern std::atomic<bool> kiko_cancelled;
char* kiko_result(const std::string& value);
std::vector<float> kiko_decode_audio(const std::string& input, int64_t offset_ms, int64_t length_ms, const std::string& scratch);
