#include "asr_bridge.h"
#include <cmath>
#include <filesystem>
#include <fstream>
#include <iostream>
#include <stdexcept>
std::atomic<bool> kiko_cancelled{false};
static void number(std::ofstream& file, uint32_t value, int bytes) {
  for (int index = 0; index < bytes; index++) file.put(static_cast<char>((value >> (8 * index)) & 255));
}
int main(int argc, char** argv) {
  try {
    if (argc != 2) throw std::runtime_error("Supply a writable fixture path");
    const std::string path = argv[1];
    std::ofstream file(std::filesystem::u8path(path), std::ios::binary);
    const uint32_t bytes = 48000 * 65 * 2 * 2;
    file.write("RIFF",4); number(file, bytes + 36,4); file.write("WAVEfmt ",8);
    number(file,16,4); number(file,1,2); number(file,2,2); number(file,48000,4);
    number(file,48000 * 4,4); number(file,4,2); number(file,16,2);
    file.write("data",4); number(file,bytes,4);
    for (int index = 0; index < 48000 * 65; index++) { number(file,8192,2); number(file,24576,2); }
    file.close();
    const auto middle = kiko_decode_audio(path, 30000, 30000, path + ".pcm");
    const auto end = kiko_decode_audio(path, 60000, 30000, path + ".pcm");
    if (middle.size() < 479998 || middle.size() > 480000) throw std::runtime_error("Middle chunk is not 30 seconds");
    if (end.size() < 79998 || end.size() > 80002) throw std::runtime_error("Final chunk is not five seconds");
    if (std::abs(middle.at(100) - 0.5f) > 0.01f) throw std::runtime_error("Stereo downmix produced incorrect samples");
    kiko_cancelled.store(true);
    bool cancelled = false;
    try { (void)kiko_decode_audio(path, 0, 30000, path + ".pcm"); } catch (...) { cancelled = true; }
    if (!cancelled) throw std::runtime_error("Cancellation was not honored");
    std::cout << "PASS: bounded decoding, 48kHz stereo to 16kHz mono, seek, final chunk, cancellation\n";
    return 0;
  } catch (const std::exception& error) { std::cerr << "FAIL: " << error.what() << '\n'; return 1; }
}
