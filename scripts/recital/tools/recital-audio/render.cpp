#include "sfizz.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <limits>
#include <memory>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#ifdef __FAST_MATH__
#error "Audio validation requires finite/NaN checks."
#endif

namespace {
constexpr int rate = 48000, blockSize = 256, polyphony = 256;
struct Event { int64_t sample; int status, a, b; };
using File = std::unique_ptr<FILE, decltype(&fclose)>;

void word(FILE* file, uint32_t value, int bytes) {
    for (int i = 0; i < bytes; ++i)
        if (fputc((value >> (8 * i)) & 255, file) == EOF) throw std::runtime_error("WAV write failed");
}
void header(FILE* file, uint32_t frames) {
    rewind(file);
    if (fwrite("RIFF", 1, 4, file) != 4) throw std::runtime_error("WAV header failed");
    word(file, 36 + frames * 8, 4);
    if (fwrite("WAVEfmt ", 1, 8, file) != 8) throw std::runtime_error("WAV header failed");
    word(file, 16, 4); word(file, 3, 2); word(file, 2, 2);
    word(file, rate, 4); word(file, rate * 8, 4); word(file, 8, 2); word(file, 32, 2);
    if (fwrite("data", 1, 4, file) != 4) throw std::runtime_error("WAV header failed");
    word(file, frames * 8, 4);
}
std::vector<Event> readEvents(const char* path) {
    std::ifstream input(path);
    if (!input) throw std::runtime_error("Cannot open MIDI ledger");
    std::vector<Event> events;
    std::array<bool, 128> held {};
    int sustain = 0;
    std::string line;
    while (std::getline(input, line)) {
        Event event;
        std::string extra;
        std::istringstream row(line);
        if (!(row >> event.sample >> event.status >> event.a >> event.b) || row >> extra ||
            event.sample < 0 || (!events.empty() && event.sample < events.back().sample) ||
            (event.status != 128 && event.status != 144 && event.status != 176) ||
            event.a < 0 || event.a > 127 || event.b < 0 || event.b > 127)
            throw std::runtime_error("Malformed or unordered MIDI ledger");
        if (event.status == 144) {
            if (event.b == 0 || held[event.a]) throw std::runtime_error("Overlapping physical key attacks");
            held[event.a] = true;
        } else if (event.status == 128) {
            if (!held[event.a]) throw std::runtime_error("Note-off has no matching physical attack");
            held[event.a] = false;
        } else if (event.a == 64) sustain = event.b;
        events.push_back(event);
        if (events.size() > 2000000) throw std::runtime_error("MIDI ledger exceeds the offline event limit");
    }
    if (input.bad() || events.empty() || sustain >= 64 ||
        std::any_of(held.begin(), held.end(), [](bool value) { return value; }))
        throw std::runtime_error("Incomplete MIDI ledger or unreleased terminal keys/pedal");
    return events;
}
}

int main(int argc, char** argv) try {
    if (argc == 2 && std::string(argv[1]) == "--engine-info") {
        std::cout << "{\"sfizzRevision\":\"" HP_SFIZZ_REVISION
            "\",\"sampleRate\":48000,\"blockFrames\":256,\"polyphony\":256,\"sampleQuality\":2,"
               "\"floatingPoint\":\"no-fast-math; fp-contract=off\"}\n";
        return 0;
    }
    if (argc != 6) throw std::runtime_error("Usage: recital-audio-render sfz ledger.tsv minimum-seconds new.wav new-stats.csv");
    const auto events = readEvents(argv[2]);
    size_t parsed = 0;
    const double minimumSeconds = std::stod(argv[3], &parsed);
    constexpr int64_t maximumFrames = (std::numeric_limits<uint32_t>::max() - 36ULL) / 8;
    if (parsed != std::string(argv[3]).size() || !std::isfinite(minimumSeconds) || minimumSeconds <= 0 ||
        minimumSeconds > double(maximumFrames) / rate - 64)
        throw std::runtime_error("Invalid duration or RIFF size exceeded");
    const int64_t minimumFrames = static_cast<int64_t>(std::ceil(minimumSeconds * rate));
    const int64_t last = events.back().sample;
    if (last > minimumFrames) throw std::runtime_error("MIDI events extend beyond the declared performance");
    const int64_t limit = minimumFrames + 64 * rate;

    auto synth = std::unique_ptr<sfizz_synth_t, decltype(&sfizz_free)>(sfizz_create_synth(), sfizz_free);
    if (!synth) throw std::runtime_error("Cannot create sampler");
    sfizz_set_sample_rate(synth.get(), rate);
    sfizz_set_samples_per_block(synth.get(), blockSize);
    sfizz_set_num_voices(synth.get(), polyphony);
    sfizz_set_sample_quality(synth.get(), SFIZZ_PROCESS_FREEWHEELING, 2);
    sfizz_enable_freewheeling(synth.get());
    if (!sfizz_load_file(synth.get(), argv[1])) throw std::runtime_error("Cannot load complete SFZ");
    const auto samples = sfizz_get_num_preloaded_samples(synth.get());
    if (!samples || !sfizz_get_num_regions(synth.get())) throw std::runtime_error("SFZ contains no loaded samples");

    File output(fopen(argv[4], "wbx"), fclose), stats(fopen(argv[5], "wx"), fclose);
    if (!output || !stats) throw std::runtime_error("New writable output paths are required");
    if (fprintf(stats.get(), "endSeconds,activeVoices,peak,rms\n") < 0) throw std::runtime_error("Cannot write statistics");
    header(output.get(), 0);
    std::array<float, blockSize> left {}, right {};
    std::array<float, blockSize * 2> interleaved {};
    float* channels[] = {left.data(), right.data()};
    int64_t frame = 0, statSamples = 0, quietFrames = 0;
    size_t next = 0;
    double peak = 0, sum = 0, totalPeak = 0;
    int maximumVoices = 0;
    bool complete = false;
    const auto voiceCount = [&]() {
        const int voices = sfizz_get_num_active_voices(synth.get());
        maximumVoices = std::max(maximumVoices, voices);
        if (voices >= polyphony) throw std::runtime_error("Sampler capacity reached; audio completeness is unproven");
        return voices;
    };
    for (; frame < limit;) {
        const int count = static_cast<int>(std::min<int64_t>(blockSize, limit - frame));
        while (next < events.size() && events[next].sample < frame + count) {
            const auto& event = events[next++];
            const int delay = static_cast<int>(event.sample - frame);
            if (event.status == 128) sfizz_send_note_off(synth.get(), delay, event.a, event.b);
            else if (event.status == 144) sfizz_send_note_on(synth.get(), delay, event.a, event.b);
            else sfizz_send_cc(synth.get(), delay, event.a, event.b);
            voiceCount();
        }
        sfizz_render_block(synth.get(), channels, 2, count);
        double blockPeak = 0;
        for (int i = 0; i < count; ++i) for (int channel = 0; channel < 2; ++channel) {
            const float value = channels[channel][i];
            if (!std::isfinite(value)) throw std::runtime_error("Nonfinite PCM");
            interleaved[2 * i + channel] = value;
            blockPeak = std::max(blockPeak, std::abs(double(value)));
            sum += double(value) * value;
        }
        if (fwrite(interleaved.data(), sizeof(float), count * 2, output.get()) != size_t(count * 2))
            throw std::runtime_error("PCM write failed");
        frame += count; statSamples += count * 2;
        peak = std::max(peak, blockPeak); totalPeak = std::max(totalPeak, blockPeak);
        const int voices = voiceCount();
        if (frame > last && voices == 0 && blockPeak < 1e-7) quietFrames += count;
        else quietFrames = 0;
        complete = frame >= minimumFrames && next == events.size() && quietFrames >= 2 * rate;
        if (statSamples >= rate * 2 || frame == limit || complete) {
            if (fprintf(stats.get(), "%.17g,%d,%.17g,%.17g\n", double(frame) / rate, voices, peak,
                        std::sqrt(sum / statSamples)) < 0 || fflush(stats.get()) != 0)
                throw std::runtime_error("Statistics write failed");
            statSamples = 0; peak = 0; sum = 0;
        }
        // ponytail: 完整演奏之后声部归零且连续2秒静音才结束；64秒上限只用于明确报错，不裁音。
        if (complete) break;
    }
    header(output.get(), static_cast<uint32_t>(frame));
    if (fflush(output.get()) != 0) throw std::runtime_error("WAV flush failed");
    std::cout << std::setprecision(17) << "{\"frames\":" << frame
        << ",\"duration\":" << double(frame) / rate << ",\"lastEventSeconds\":" << double(last) / rate
        << ",\"maximumActiveVoices\":" << maximumVoices
        << ",\"finalActiveVoices\":" << sfizz_get_num_active_voices(synth.get())
        << ",\"preloadedSamples\":" << samples << ",\"peak\":" << totalPeak
        << ",\"complete\":" << (complete ? "true" : "false") << "}\n";
    return complete ? 0 : 2;
} catch (const std::exception& error) {
    std::cerr << error.what() << "\n";
    return 1;
}
