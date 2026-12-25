#include "clicker_ffi.h"
#include "spsc_queue.h"

#include <cstdio>
#include <limits>
#include <thread>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <exception>
#include <iomanip>
#include <iostream>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>

namespace {
constexpr int rate = 48000;
constexpr int block = 1024;
constexpr double pi = 3.14159265358979323846;
using Pcm = std::vector<float>;
using Engine = std::unique_ptr<ClickerEngine, decltype(&clicker_engine_destroy)>;

void require(bool pass, const char* message) {
    if (!pass) throw std::runtime_error(message);
}

void check(int32_t status) {
    if (status != CLICKER_OK)
        throw std::runtime_error("엔진 호출 오류 " + std::to_string(status));
}

Engine offline(double bpm = 120.0) {
    const ClickerEngineConfig config{rate, block, 1};
    Engine engine(clicker_engine_create(&config), clicker_engine_destroy);
    require(engine != nullptr, "오프라인 엔진 생성 실패");
    check(clicker_engine_set_bpm(engine.get(), bpm));
    return engine;
}

double ms(double frames) { return frames * 1000.0 / rate; }

void setClicks(ClickerEngineHandle h, const Pcm& pcm) {
    for (int slot = 0; slot < 3; ++slot)
        check(clicker_engine_load_click_pcm(h, slot, pcm.data(), static_cast<int32_t>(pcm.size())));
}

struct Recording {
    Pcm pcm;
    std::vector<ClickerBeatEvent> beats;
};

// 긴 렌더도 블록마다 이벤트를 비워 큐 포화에 의한 박 누락을 방지한다.
template<class Consumer>
std::vector<ClickerBeatEvent> render(ClickerEngineHandle h, int frames, Consumer consume) {
    std::array<float, 2 * block> buffer{};
    ClickerBeatEvent events[16];
    std::vector<ClickerBeatEvent> beats;
    for (int base = 0; base < frames; base += block) {
        const int n = std::min(block, frames - base);
        check(clicker_engine_render_offline(h, buffer.data(), n));
        consume(base, buffer.data(), n);
        for (;;) {
            const int count = clicker_engine_poll_beat_events(h, events, 16);
            if (count < 0) check(count);
            for (int i = 0; i < count; ++i) {
                const auto pos = events[i].sample_position;
                require(pos >= base && pos < base + n, "이벤트가 출력 블록 범위를 벗어남");
                beats.push_back(events[i]);
            }
            if (count < 16) break;
        }
    }
    check(clicker_engine_stop(h));
    return beats;
}

Recording record(ClickerEngineHandle h, int frames) {
    Recording r;
    r.pcm.reserve(2 * frames);
    check(clicker_engine_start(h));
    r.beats = render(h, frames, [&](int, const float* data, int n) {
        for (int i = 0; i < 2 * n; ++i)
            require(std::isfinite(data[i]), "유한하지 않은 출력 샘플");
        r.pcm.insert(r.pcm.end(), data, data + 2 * n);
    });
    return r;
}

// 한 프레임짜리 클릭으로 이벤트 시각과 실제 출력 시각을 독립적으로 대조한다.
std::vector<int> clickTimes(double bpm, int seconds) {
    auto engine = offline(bpm);
    const auto h = engine.get();
    setClicks(h, {0.5f});
    check(clicker_engine_set_volumes(h, 1, 0, 0, 0, 0));
    check(clicker_engine_start(h));
    std::vector<int> times;
    // 시작 박부터 종료 시점의 박까지 비교하려고 종료 프레임도 한 번 읽는다.
    const auto beats = render(h, seconds * rate + 1, [&](int base, const float* data, int n) {
        for (int i = 0; i < n; ++i) {
            if (data[2 * i] == 0 && data[2 * i + 1] == 0) continue;
            require(data[2 * i] == 0.5f && data[2 * i + 1] == 0.5f, "클릭 파형 오류");
            times.push_back(base + i);
        }
    });
    const auto expected = 1 + static_cast<std::size_t>(std::llround(seconds * bpm / 60.0));
    require(times.size() == expected && beats.size() == expected, "클릭 또는 박 이벤트 개수 오류");
    for (std::size_t i = 0; i < expected; ++i)
        require(beats[i].sample_position == times[i] && !beats[i].is_count_in,
                "클릭과 정규 박 이벤트 불일치");
    return times;
}

void drift(double bpm) {
    const auto times = clickTimes(bpm, 3600);
    double worst = 0;
    // 직전 박에서 반올림한 주기를 누적하지 않고 각 박의 절대 위치를 구한다.
    for (std::size_t i = 0; i < times.size(); ++i)
        worst = std::max(worst, std::abs(ms(times[i] - i * 60.0 * rate / bpm)));
    const double elapsed = times.back() - times.front();
    const double driftMs = std::abs(ms(elapsed - (times.size() - 1) * 60.0 * rate / bpm));
    std::cout << "1. " << bpm << " BPM, 60분, " << times.size() << "박, 누적 오차 "
              << driftMs << " ms, 최대 위상 오차 " << worst << " ms\n";
    require(driftMs <= 1.0 && worst <= 1.0, "누적 오차 한도 초과");
}

void jitter() {
    constexpr double bpm = 127.3;
    const auto times = clickTimes(bpm, 600);
    double mean = 0, m2 = 0, peak = 0;
    for (std::size_t i = 1; i < times.size(); ++i) {
        const double error = ms(times[i] - times[i - 1]) - 60000.0 / bpm;
        const double delta = error - mean;
        mean += delta / i;
        m2 += delta * (error - mean);
        peak = std::max(peak, std::abs(error));
    }
    const double sd = std::sqrt(m2 / (times.size() - 1));
    std::cout << "2. 10분 지터 표준편차 " << sd << " ms, 최대 " << peak << " ms\n";
    require(sd < 0.2 && peak < 0.5, "지터 한도 초과");
}

Pcm capture(ClickerEngineHandle h, int frames) {
    Pcm pcm(2 * frames, std::numeric_limits<float>::quiet_NaN());
    for (int i = 0; i < frames; i += 251) {
        check(clicker_engine_render_offline(h, pcm.data() + 2 * i, std::min(251, frames - i)));
    }
    for (auto s : pcm) require(std::isfinite(s) && std::abs(s) <= 1, "invalid audio sample");
    return pcm;
}

double rms(const Pcm& pcm, int start, int frames) {
    double sum = 0;
    for (int i = start; i < start + frames; ++i) sum += pcm[2 * i] * pcm[2 * i];
    return std::sqrt(sum / frames);
}

void limiter() {
    auto engine = offline();
    const auto h = engine.get();
    check(clicker_engine_set_pad_config(h, 0, 1, 1));
    check(clicker_engine_set_volumes(h, 0, 0, 1, 0, 0));
    const auto pad = record(h, rate);

    // 실제 카운트인에서 클릭, 패드, 보이스를 모두 최대 볼륨으로 겹친다.
    check(clicker_engine_set_count_in_config(h, 1, 1));
    check(clicker_engine_set_volumes(h, 1, 1, 1, 1, 1));
    Pcm click(rate / 4), voice(rate / 4);
    for (int i = 0; i < rate / 4; ++i) {
        click[i] = static_cast<float>(std::sin(2 * pi * 500 * i / rate));
        voice[i] = static_cast<float>(std::sin(2 * pi * 300 * i / rate));
    }
    setClicks(h, click);
    for (int beat = 1; beat <= 2; ++beat)
        check(clicker_engine_load_voice_pcm(h, beat, voice.data(), static_cast<int>(voice.size())));
    const auto mix = record(h, rate);
    double peak = 0;
    double rawPeak = 0;
    int clips = 0, overlaps = 0;
    for (int i = 0; i < rate; ++i) {
        const int j = i % (rate / 2);
        const double c = j < rate / 4 ? click[j] : 0;
        const double v = j < rate / 4 ? voice[j] : 0;
        if (std::abs(c) > 0.1 && std::abs(v) > 0.1 && std::abs(pad.pcm[2 * i]) > 0.1)
            ++overlaps;
        for (int ch = 0; ch < 2; ++ch) {
            const int index = 2 * i + ch;
            const double sample = mix.pcm[index];
            peak = std::max(peak, std::abs(sample));
            if (std::abs(sample) >= 1.0) ++clips;
            // 단독 패드 녹음과 원샷 원본으로 합산 전후의 전달 특성을 대조한다.
            const double x = c + v + pad.pcm[index];
            rawPeak = std::max(rawPeak, std::abs(x));
            const double expected = std::abs(x) <= 0.85 ? x :
                std::copysign(0.85 + 0.145 * std::tanh((std::abs(x) - 0.85) / 0.145), x);
            require(std::abs(sample - expected) < 1e-5, "동시 합산 또는 리미터 오류");
        }
    }
    std::cout << "3. 동시 출력 " << overlaps << "프레임, 제한 전 최대 " << rawPeak << ", 제한 후 최대 " << peak
              << ", 클리핑 " << clips << "건\n";
    require(overlaps > 0 && rawPeak > 2 && peak > 0.98 && peak <= 1.0 && clips == 0, "최대 볼륨 검증 실패");
}

void padLoops() {
    auto engine = offline();
    const auto h = engine.get();
    check(clicker_engine_set_volumes(h, 0, 0, 1, 0, 0));
    constexpr int loop = 2 * rate, overlap = rate * 80 / 1000;
    double step = 0, curvature = 0;
    for (int key = 0; key < 12; ++key) {
        check(clicker_engine_set_pad_config(h, key, 1, 1));
        const auto r = record(h, 2 * loop + overlap + 3);
        for (int edge : {loop, 2 * loop}) {
            for (int ch = 0; ch < 2; ++ch) {
                double energy = 0;
                // 경계 양쪽과 크로스페이드 끝까지 진폭 및 기울기의 급변을 검사한다.
                for (int i = edge - 2; i <= edge + overlap + 1; ++i) {
                    const int j = 2 * i + ch;
                    const double x = r.pcm[j], prev = r.pcm[j - 2], next = r.pcm[j + 2];
                    step = std::max(step, std::abs(x - prev));
                    curvature = std::max(curvature, std::abs(next - 2 * x + prev));
                    energy += x * x;
                    require(std::abs(x - r.pcm[j + (edge == loop ? 2 * loop : -2 * loop)]) < 1e-6,
                            "패드 루프 반복 파형 불일치");
                }
                require(energy / overlap > 0.001, "패드 루프 무음");
            }
        }
    }
    std::cout << "4. 패드 12키, 경계 최대 1차 차분 " << step << ", 2차 차분 " << curvature << '\n';
    require(step < 0.04 && curvature < 0.0022, "패드 루프 불연속");
}

void countIn(int numerator, int denominator) {
    constexpr double bpm = 127.3;
    const double period = 60.0 * rate * 4 / (bpm * denominator);
    auto engine = offline(bpm);
    const auto h = engine.get();
    check(clicker_engine_set_time_signature(h, numerator, denominator, nullptr, 0));
    check(clicker_engine_set_count_in_config(h, 1, 0));
    check(clicker_engine_set_volumes(h, 1, 0, 0, 1, 0));
    // 음수 표식은 카운트인 음절, 양수 표식은 본곡 클릭이다.
    setClicks(h, {0.5f});
    for (int beat = 1; beat <= numerator; ++beat) {
        const float marker = -beat / 16.0f;
        check(clicker_engine_load_voice_pcm(h, beat, &marker, 1));
    }
    const int frames = static_cast<int>((numerator + 0.5) * period);
    const auto r = record(h, frames);
    require(static_cast<int>(r.beats.size()) == numerator + 1, "카운트인 박 수 오류");
    int found = 0;
    double worst = 0;
    for (int i = 0; i < frames; ++i) {
        if (r.pcm[2 * i] == 0 && r.pcm[2 * i + 1] == 0) continue;
        require(found <= numerator, "카운트인 중복 출력");
        const bool counting = found < numerator;
        const auto& event = r.beats[found];
        const float marker = counting ? -(found + 1) / 16.0f : 0.5f;
        require(event.sample_position == i && event.is_count_in == counting &&
                event.bar_number == 1 && event.beat_number == (counting ? found + 1 : 1) &&
                (counting || event.accent_level == 2) &&
                r.pcm[2 * i] == marker && r.pcm[2 * i + 1] == marker, "보이스와 첫 박 전환 오류");
        worst = std::max(worst, std::abs(ms(i - found * period)));
        ++found;
    }
    const double phase = std::abs(ms(r.beats.back().sample_position - numerator * period));
    std::cout << "5. " << numerator << '/' << denominator << " 정규 첫 박 위상 오차 " << phase << " ms\n";
    require(found == numerator + 1 && worst <= 1.0 && phase <= 1.0, "카운트인 위상 오류");
}

void introFade(int equalPower) {
    auto engine = offline();
    const auto h = engine.get();
    constexpr int start = rate / 2, entry = 3 * rate / 4, frames = rate;
    // 좌우 반대 극성의 직류 신호와 중앙 클릭으로 페이드와 클릭을 분리한다.
    Pcm intro(2 * frames), click(rate / 100);
    for (int i = 0; i < frames; ++i) {
        intro[2 * i] = 0.5f;
        intro[2 * i + 1] = -0.5f;
    }
    for (int i = 0; i < static_cast<int>(click.size()); ++i)
        click[i] = static_cast<float>(0.2 * std::sin(2 * pi * 500 * i / rate));
    setClicks(h, click);
    check(clicker_engine_set_volumes(h, 1, 0, 0, 0, 1));
    check(clicker_engine_load_intro_pcm(h, intro.data(), frames, rate, 500, 250, 725, 25, equalPower));
    const auto r = record(h, frames);
    require(r.beats.size() == 1 && r.beats[0].beat_number == 1 && !r.beats[0].is_count_in,
            "인트로 첫 박 이벤트 오류");
    double previous = 0, jump = 0, residual = 0;
    int onset = -1;
    for (int i = 0; i < frames; ++i) {
        const double left = r.pcm[2 * i], right = r.pcm[2 * i + 1];
        const double dc = (left - right) / 2, mono = (left + right) / 2;
        const double u = std::clamp((i - start) / double(entry - start), 0.0, 1.0);
        const double attack = 0.5 - 0.5 * std::cos(pi * std::min(1.0, i / (rate * 0.003)));
        const double gain = attack * (equalPower ? std::cos(pi * u / 2) : 1 - u);
        const double target = i >= entry && i < entry + static_cast<int>(click.size())
                            ? click[i - entry] : 0;
        if (onset < 0 && std::abs(mono) > 1e-5) onset = i;
        if (i >= start) jump = std::max(jump, std::abs(dc - previous));
        residual = std::max(residual, std::max(std::abs(dc - 0.5 * gain), std::abs(mono - target)));
        previous = dc;
    }
    const double phase = std::abs(ms(r.beats[0].sample_position - entry));
    std::cout << "6. " << (equalPower ? "등전력" : "선형") << " 진입 오차 " << phase
              << " ms, 최대 직류 변화 " << jump << ", 잔차 " << residual << '\n';
    require(onset == entry + 1 && phase == 0.0 && jump < 0.0001 && residual < 1e-6,
            "인트로 페이드 또는 클릭 진입 불연속");
}

void syntheticVoices() {
    auto handle = offline();
    auto h = handle.get();
    constexpr double bpm = 127.3;
    check(clicker_engine_set_bpm(h, bpm));
    check(clicker_engine_set_volumes(h, 1, 0, 0, 1, 0));
    const float marker = 0.7f;
    check(clicker_engine_load_click_pcm(h, 2, &marker, 1));
    for (int numerator : {4, 3, 6, 16}) {
        const int den = numerator == 6 ? 8 : 4;
        check(clicker_engine_set_time_signature(h, numerator, den, nullptr, 0));
        const double period = rate * 60.0 * 4 / (bpm * den);
        double worst = 0;
        for (int bars : {0, 1, 2}) {
            const int count = bars * numerator;
            const int frame = static_cast<int>(std::llround(count * period));
            check(clicker_engine_set_count_in_config(h, bars, 0));
            check(clicker_engine_start(h));
            const auto pcm = capture(h, frame + 4);
            std::array<ClickerBeatEvent, 34> events{};
            require(clicker_engine_poll_beat_events(h, events.data(), 34) == count + 1, "count-in length");
            for (int i = 0; i <= count; ++i) {
                const auto& e = events[i];
                require(e.beat_number == i % numerator + 1 && e.is_count_in == (i < count) &&
                      e.bar_number == (i == count ? 1 : 1 + i / numerator), "count-in phase");
                const double error = std::abs(e.sample_position - i * period) * 1000.0 / rate;
                worst = std::max(worst, error);
                if (i < count) {
                    require(rms(pcm, static_cast<int>(e.sample_position), rate / 6) > 0.02, "missing voice");
                }
            }
            require(pcm[2 * frame] == marker && pcm[2 * frame + 2] == 0, "first regular downbeat");
            check(clicker_engine_stop(h));
        }
        std::printf("count-in %d/%d bars=0,1,2 max_error=%.6fms\n", numerator, den, worst);
        require(worst <= 1.0, "count-in timing");
    }
}

void introPreview() {
    auto handle = offline();
    auto h = handle.get();
    constexpr int srcRate = 44100, frames = 4 * srcRate;
    Pcm source(frames * 2);
    // 반대 부호의 직류를 사용하면 좌우 차이에서 페이드, 합에서 클릭을 분리할 수 있다.
    for (int i = 0; i < frames; ++i) {
        source[2 * i] = 0.4f;
        source[2 * i + 1] = -0.4f;
    }
    check(clicker_engine_set_pad_config(h, 3, 1, 1));
    check(clicker_engine_set_count_in_config(h, 2, 1));
    check(clicker_engine_set_volumes(h, 1, 1, 1, 1, 1));
    const float marker = 0.2f;
    check(clicker_engine_load_click_pcm(h, 2, &marker, 1));
    for (int equalPower : {0, 1}) {
        const double offset = equalPower ? -37.25 : 12.5;
        const int entry = static_cast<int>(std::llround((3000 + offset) * rate / 1000));
        check(clicker_engine_load_intro_pcm(h, source.data(), frames, srcRate, 2750, 500, 3000, offset, equalPower));
        check(clicker_engine_start(h));
        const auto pcm = capture(h, 33 * rate / 10);
        ClickerBeatEvent e{};
        require(clicker_engine_poll_beat_events(h, &e, 1) == 1 && !e.is_count_in &&
              e.sample_position == entry && e.beat_number == 1, "intro click entry");
        double delta = 0, last = 0, maxError = 0;
        for (int i = 0; i < static_cast<int>(pcm.size() / 2); ++i) {
            const double click = (pcm[2 * i] + pcm[2 * i + 1]) * 0.5;
            require(std::abs(click - (i == entry ? marker : 0.0)) < 1e-6, "intro priority / alignment");
            const double dc = (pcm[2 * i] - pcm[2 * i + 1]) * 0.5;
            delta = std::max(delta, std::abs(dc - last));
            last = dc;
            if (i < rate / 100) continue;
            const double u = std::clamp((i - 2.75 * rate) / (0.5 * rate), 0.0, 1.0);
            const double reference = 0.4 * (equalPower ? std::cos(pi * u / 2) : 1 - u);
            maxError = std::max(maxError, std::abs(dc - reference));
        }
        std::printf("intro %s entry=%d sync=%lld frames max_dc_step=%.7f envelope_error=%.9f\n",
                    equalPower ? "cos" : "linear", entry, static_cast<long long>(e.sample_position - entry),
                    delta, maxError);
        require(delta < 0.005 && maxError < 1e-6 && last == 0, "intro pop / fade");
        check(clicker_engine_stop(h));
        check(clicker_engine_preview_intro_transition(h));
        const auto preview = capture(h, 5 * rate + 256);
        require(clicker_engine_poll_beat_events(h, &e, 1) == 1 && e.sample_position == entry, "preview event");
        require(std::abs(preview[5 * rate] - pcm[2 * entry]) < 1e-6 &&
              rms(preview, 5 * rate, 256) == 0 && rms(preview, 4 * rate, 2400) > 0, "preview window");
        check(clicker_engine_stop(h));
    }
    check(clicker_engine_clear_intro(h));
    require(clicker_engine_preview_intro_transition(h) == CLICKER_INVALID_STATE, "empty preview");
}

void accentedAnalysis() {
    constexpr double tempo = 128.0;
    for (int fs : {44100, 48000}) {
        Pcm pcm(16 * fs);
        ClickerIntroAnalysisResult result{};
        require(clicker_analyze_intro_pcm(pcm.data(), 16 * fs, fs, &result) == CLICKER_NO_TEMPO &&
                result.bpm == 0 && result.confidence == 0, "무음 분석 오류");
        for (int i = 0; i < 34; ++i) {
            const auto frame = static_cast<int>(std::llround(fs * (0.125 + i * 60.0 / tempo)));
            for (int j = 0; j < fs / 24; ++j) {
                const double t = static_cast<double>(j) / fs;
                const double sound = fs == 48000 ? std::cos(2 * pi * 1300 * t) :
                    0.65 * std::cos(2 * pi * 85 * t) + 0.35 * std::cos(2 * pi * 1550 * t);
                pcm[frame + j] = static_cast<float>((i % 4 ? 0.7 : 1) * sound * std::exp(-115 * t));
            }
        }
        check(clicker_analyze_intro_pcm(pcm.data(), 16 * fs, fs, &result));
        std::printf("analysis Fs=%d BPM=%.6f first=%.4fms entry=%.4fms fade=%.4fms confidence=%.4f\n",
                    fs, result.bpm, result.first_downbeat_ms, result.click_entry_ms,
                    result.fade_start_ms, result.confidence);
        // 125밀리초에서 시작한 34개 박 중 마지막 박은 파일 끝보다 앞선다.
        constexpr double lastBeat = 125.0 + 33 * 60000.0 / tempo;
        require(std::abs(result.bpm - tempo) <= 1 && std::abs(result.first_downbeat_ms - 125) < 1 &&
                std::abs(result.click_entry_ms - lastBeat) < 1 &&
                std::abs(result.fade_start_ms - (lastBeat - 500)) < 1 &&
                result.confidence > 0 && result.confidence <= 1, "템포 또는 추천 시각 오류");
    }
}

void subdivisionsAndQueue() {
    clicker::SpscQueue<int, 7> q;
    std::thread writer([&] {
        for (int i = 0; i < 100000; ++i) while (!q.push(i)) std::this_thread::yield();
    });
    bool ordered = true;
    for (int i = 0; i < 100000; ++i) {
        int v = 0;
        while (!q.pop(v)) std::this_thread::yield();
        if (i != v) ordered = false;
    }
    writer.join();
    require(ordered, "SPSC order");
    auto handle = offline();
    auto h = handle.get();
    require(clicker_engine_set_bpm(h, std::numeric_limits<double>::quiet_NaN()) == CLICKER_INVALID_ARGUMENT,
          "invalid tempo");
    check(clicker_engine_set_volumes(h, 0, 1, 0, 0, 0));
    constexpr float markers[] = {0.2f, 0.4f, 0.6f};
    for (int slot = 0; slot < 3; ++slot)
        check(clicker_engine_load_click_pcm(h, slot, &markers[slot], 1));
    constexpr int accents[] = {2, 0, 1, 0};
    constexpr int intervals[] = {0, 12000, 6000, 8000, 18000};
    for (int type = 0; type < 5; ++type) {
        check(clicker_engine_set_subdivision(h, type));
        check(clicker_engine_start(h));
        const auto pcm = capture(h, rate * 2);
        for (int i = 0; i < rate * 2; ++i) {
            const bool sub = type && i % intervals[type] == 0 && i % 24000 != 0;
            const float expected = sub ? markers[accents[i / 24000]] : 0;
            require(pcm[2 * i] == expected && pcm[2 * i + 1] == expected, "세분박 위치 또는 강세 오류");
        }
        check(clicker_engine_stop(h));
    }

    // 본박의 3/4 지점에서 분모를 바꾸면 새 박 길이의 1/4 뒤에 다음 본박이 온다.
    check(clicker_engine_set_volumes(h, 1, 0.5f, 0, 0, 0));
    check(clicker_engine_set_subdivision(h, 1));
    check(clicker_engine_start(h));
    capture(h, 18000);
    auto checkChange = [&](int numerator, int denominator, int beatFrames, float marker) {
        check(clicker_engine_set_time_signature(h, numerator, denominator, nullptr, 0));
        const auto pcm = capture(h, beatFrames);
        for (int i = 0; i < beatFrames; ++i) {
            const float expected = i == beatFrames / 4 ? marker :
                                   i == 3 * beatFrames / 4 ? marker * 0.5f : 0;
            require(pcm[2 * i] == expected && pcm[2 * i + 1] == expected, "분모 변경 후 세분박 정렬 오류");
        }
    };
    checkChange(6, 8, 12000, markers[0]);
    checkChange(2, 2, 48000, markers[2]);
    check(clicker_engine_stop(h));
    std::puts("subdivision grids=5 SPSC transfers=100000 OK");
}

void analysis() {
    constexpr int bpm = 128, period = 60 * rate / bpm;
    Pcm track(32 * period, 0.0f);
    for (int beat = 0; beat < 32; ++beat) {
        for (int i = 0; i < rate / 50; ++i) {
            const double t = static_cast<double>(i) / rate;
            track[beat * period + i] = static_cast<float>(0.9 * std::exp(-240 * t) * std::cos(2 * pi * 1500 * t));
        }
    }
    ClickerIntroAnalysisResult result{};
    check(clicker_analyze_intro_pcm(track.data(), static_cast<int32_t>(track.size()), rate, &result));
    const double error = std::abs(result.bpm - bpm);
    std::cout << "7. 합성 128 BPM, 추정 " << result.bpm << " BPM, 오차 " << error << " BPM\n";
    require(error <= 1.0, "인트로 템포 분석 오차 초과");
}
}

int main() {
    try {
        std::cout << std::fixed << std::setprecision(6);
        drift(120.0);
        drift(127.3);
        jitter();
        limiter();
        padLoops();
        countIn(4, 4);
        countIn(3, 4);
        countIn(6, 8);
        introFade(0);
        introFade(1);
        syntheticVoices();
        introPreview();
        analysis();
        accentedAnalysis();
        subdivisionsAndQueue();
        std::cout << "전체 7개 검증 통과\n";
    } catch (const std::exception& e) {
        std::cerr << "검증 실패 — " << e.what() << '\n';
        return 1;
    } catch (...) {
        std::cerr << "검증 실패 — 알 수 없는 오류\n";
        return 1;
    }
    return 0;
}
