#include "intro_analyzer.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <complex>
#include <vector>

namespace clicker {
namespace {
constexpr int fftSize = 256;
constexpr double pi = 3.14159265358979323846;
using Spectrum = std::array<std::complex<double>, fftSize>;

// 비트 역순 재배열 후 각 단계의 회전 인자를 재사용한다.
void fft(Spectrum& x, const Spectrum& roots) {
    for (int i = 1, j = 0; i < fftSize; ++i) {
        int bit = fftSize / 2;
        for (; j & bit; bit >>= 1) j ^= bit;
        j ^= bit;
        if (i < j) std::swap(x[i], x[j]);
    }
    for (int n = 2; n <= fftSize; n *= 2) {
        for (int start = 0; start < fftSize; start += n) {
            for (int k = 0; k < n / 2; ++k) {
                const auto a = x[start + k];
                const auto b = x[start + k + n / 2] * roots[k * fftSize / n];
                x[start + k] = a + b;
                x[start + k + n / 2] = a - b;
            }
        }
    }
}

std::vector<double> onsetEnvelope(const float* pcm, int frames, int rate, int hop) {
    Spectrum roots{};
    std::array<double, fftSize> window{};
    for (int i = 0; i < fftSize; ++i) {
        roots[i] = std::polar(1.0, -2 * pi * i / fftSize);
        window[i] = 0.5 - 0.5 * std::cos(2 * pi * i / (fftSize - 1));
    }
    const int stride = std::max(1, rate / 10000);
    std::array<double, fftSize / 2 + 1> previous{};
    double previousRms = 0;
    std::vector<double> envelope;
    envelope.reserve(1 + (frames - 1) / hop);
    for (int64_t start = 0; start < frames; start += hop) {
        double energy = 0;
        for (int64_t j = start; j < std::min<int64_t>(start + hop, frames); ++j) {
            const double s = pcm[j];
            energy += s * s;
        }
        const double rms = std::sqrt(energy / hop);
        Spectrum bins{};
        for (int k = 0; k < fftSize; ++k) {
            const auto index = start + hop / 2 + (k - fftSize / 2) * stride;
            // 구간 평균으로 축소해 한 샘플짜리 펄스도 스펙트럼에 반영한다.
            double sample = 0;
            for (int j = 0; j < stride; ++j)
                if (index + j >= 0 && index + j < frames) sample += pcm[index + j];
            bins[k] = window[k] * sample / stride;
        }
        fft(bins, roots);
        double flux = 0;
        for (int k = 1; k <= fftSize / 2; ++k) {
            const double magnitude = std::abs(bins[k]);
            flux += std::max(0.0, magnitude - previous[k]);
            previous[k] = magnitude;
        }
        // 파형의 에너지 증가량과 주파수별 양의 변화량을 합산한다.
        envelope.push_back(std::max(0.0, rms - previousRms) + flux / fftSize);
        previousRms = rms;
    }
    return envelope;
}

struct Onset {
    int frame;
    double amplitude;
};

Onset refineOnset(const float* data, int frames, int center, int hop) {
    const int begin = std::max(0, center - 2 * hop);
    const int end = static_cast<int>(std::min<int64_t>(frames, int64_t(center) + 3 * hop));
    float peak = 0;
    for (int i = begin; i < end; ++i) peak = std::max(peak, std::abs(data[i]));
    for (int i = begin; i < end; ++i)
        if (std::abs(data[i]) >= 0.1f * peak) return {i, peak};
    return {center, 0};
}

struct Period {
    double frames = 0;
    double confidence = 0;
};

Period autocorrelate(const std::vector<Onset>& onsets, int rate) {
    // 온셋 열의 자기상관에서 영이 아닌 항만 누적한다. 5밀리초 간격으로 30~400 BPM을 탐색한다.
    constexpr int low = 30, high = 400;
    struct Bin {
        double score = 0, weightedFrames = 0;
        int pairs = 0;
    };
    std::array<Bin, high + 1> bins{};
    double power = 0;
    for (std::size_t i = 0; i < onsets.size(); ++i) {
        power += onsets[i].amplitude;
        for (std::size_t j = i + 1; j < onsets.size(); ++j) {
            const int delta = onsets[j].frame - onsets[i].frame;
            const double lag = delta * 200.0 / rate;
            if (lag > high + 4) break;
            const int center = static_cast<int>(std::round(lag));
            // 강박의 과도한 영향을 줄이고자 진폭의 제곱근을 가중치로 사용한다.
            const double product = std::sqrt(onsets[i].amplitude * onsets[j].amplitude);
            for (int k = std::max(low, center - 4); k <= std::min(high, center + 4); ++k) {
                const double d = (lag - k) / 4;
                if (std::abs(d) >= 1) continue;
                const double w = (1 - d * d) * product;
                bins[k].score += w;
                bins[k].weightedFrames += w * delta;
                ++bins[k].pairs;
            }
        }
    }
    Bin best;
    for (int k = low; k <= high; ++k) {
        const auto& bin = bins[k];
        if (bin.pairs < 2 || (k < high && bin.score < bins[k + 1].score)) continue;
        // 배수 지연의 피크가 비슷하면 짧은 기본 주기를 선택한다.
        if (bin.score > best.score * 1.08) best = bin;
    }
    if (best.score <= 0) return {};
    return {best.weightedFrames / best.score, std::clamp(best.score / power, 0.0, 1.0)};
}
}

int32_t analyzeIntro(const float* mono, int32_t frames, int32_t rate,
                     ClickerIntroAnalysisResult& result) {
    result = {};
    if (!mono || rate < 8000 || rate > 384000 || frames < rate)
        return CLICKER_INVALID_ARGUMENT;
    for (int i = 0; i < frames; ++i)
        if (!std::isfinite(mono[i])) return CLICKER_INVALID_ARGUMENT;

    const int hop = static_cast<int>(std::llround(rate * 0.005));
    const auto env = onsetEnvelope(mono, frames, rate, hop);
    const double peak = *std::max_element(env.begin(), env.end());
    if (peak < 1e-7) return CLICKER_NO_TEMPO;
    // 국소 평균보다 두드러지는 봉우리에서 70밀리초 이내의 중복 검출을 합친다.
    std::vector<int> peaks;
    const int n = static_cast<int>(env.size());
    for (int i = 0; i < n; ++i) {
        if (env[i] < 0.05 * peak || (i > 0 && env[i] <= env[i - 1]) ||
            (i + 1 < n && env[i] < env[i + 1])) continue;
        const int begin = std::max(0, i - 20), end = std::min(n, i + 21);
        double sum = 0;
        for (int j = begin; j < end; ++j) sum += env[j];
        if (env[i] < 2 * sum / (end - begin)) continue;
        if (peaks.empty() || i - peaks.back() > 14) peaks.push_back(i);
        else if (env[i] > env[peaks.back()]) peaks.back() = i;
    }
    std::vector<Onset> onsets;
    for (int p : peaks) {
        const auto onset = refineOnset(mono, frames, p * hop, hop);
        if (onset.amplitude > 0) onsets.push_back(onset);
    }
    if (onsets.size() < 3) return CLICKER_NO_TEMPO;
    const auto period = autocorrelate(onsets, rate);
    if (period.confidence < 0.30) return CLICKER_NO_TEMPO;

    // 앞쪽 잡음이나 여린박에 고정되지 않도록 반복적으로 관측되는 위상을 고른다.
    int first = onsets.front().frame;
    double bestSupport = 0;
    for (std::size_t i = 0; i < std::min<std::size_t>(16, onsets.size()); ++i) {
        double support = 0;
        for (const auto& onset : onsets) {
            const double error = std::remainder(onset.frame - onsets[i].frame, period.frames);
            if (std::abs(error) < 0.10 * period.frames) support += onset.amplitude;
        }
        if (support > bestSupport * 1.05) {
            first = onsets[i].frame;
            bestSupport = support;
        }
    }
    // 원본 샘플 위치에 직선을 맞춰 소수점 주기의 누적 오차를 줄인다.
    double sum = 0, weight = 0;
    for (const auto& onset : onsets) {
        const double elapsed = onset.frame - first;
        const double k = std::round(elapsed / period.frames);
        if (k == 0 || std::abs(elapsed - k * period.frames) > 0.10 * period.frames) continue;
        sum += elapsed * k;
        weight += k * k;
    }
    double beatFrames = weight > 0 ? sum / weight : period.frames;
    double bpm = 60.0 * rate / beatFrames;
    while (bpm < 59.99) bpm *= 2;
    while (bpm > 200.01) bpm *= 0.5;
    result.bpm = std::clamp(bpm, 60.0, 200.0);
    result.confidence = period.confidence;
    beatFrames = 60.0 * rate / result.bpm;

    // 박자표가 없는 입력은 네 박의 위상별 평균 강도로 첫 강박을 추정한다.
    std::array<double, 4> strength{};
    std::array<int, 4> hits{}, positions{};
    int firstIndex = 0;
    bool aligned = false;
    for (const auto& onset : onsets) {
        const double beat = (onset.frame - first) / beatFrames;
        const int index = static_cast<int>(std::llround(beat));
        if (std::abs(beat - index) > 0.12) continue;
        if (!aligned) {
            firstIndex = index;
            aligned = true;
        }
        const int phase = (index - firstIndex) % 4;
        if (hits[phase]++ == 0) positions[phase] = onset.frame;
        strength[phase] += onset.amplitude;
    }
    int down = 0;
    for (int i = 0; i < 4; ++i) {
        if (hits[i]) strength[i] /= hits[i];
        if (strength[i] > 1.12 * strength[down]) down = i;
    }
    result.first_downbeat_ms = 1000.0 * positions[down] / rate;
    // 파일 끝과 같은 출력 샘플로 반올림되는 박을 한 박 앞당기지 않는다.
    const double beats = std::floor((frames - positions[down] + 0.5) / beatFrames);
    const double snap = std::min<double>(frames, positions[down] + beats * beatFrames);
    result.click_entry_ms = 1000.0 * snap / rate;
    result.fade_start_ms = std::max(0.0, result.click_entry_ms - 500.0);
    return CLICKER_OK;
}
}
