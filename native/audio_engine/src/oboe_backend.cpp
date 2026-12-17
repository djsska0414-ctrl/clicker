#include "audio_backend.h"
#include "audio_engine.h"

#ifdef __ANDROID__
#  ifdef CLICKER_HAS_OBOE
#    include <oboe/Oboe.h>
#  else
#    include <aaudio/AAudio.h>
#    include <dlfcn.h>
#  endif
#endif

namespace clicker {

#ifdef __ANDROID__
#ifdef CLICKER_HAS_OBOE

struct OboeAudioBackend::Impl final : oboe::AudioStreamDataCallback {
    AudioEngine* engine = nullptr;
    std::shared_ptr<oboe::AudioStream> stream;

    oboe::DataCallbackResult onAudioReady(oboe::AudioStream*, void* data, int32_t frames) noexcept override {
        engine->render(static_cast<float*>(data), frames);
        return engine->previewFinished() ? oboe::DataCallbackResult::Stop
                                         : oboe::DataCallbackResult::Continue;
    }
};

bool OboeAudioBackend::start(AudioEngine& engine, int32_t rate, int32_t burst) {
    impl_->engine = &engine;
    oboe::AudioStreamBuilder builder;
    builder.setDirection(oboe::Direction::Output);
    builder.setAudioApi(oboe::AudioApi::AAudio);
    builder.setPerformanceMode(oboe::PerformanceMode::LowLatency);
    builder.setFormat(oboe::AudioFormat::Float);
    builder.setSampleRate(rate);
    builder.setChannelCount(2);
    builder.setFramesPerDataCallback(burst);
    builder.setDataCallback(impl_.get());
    if (builder.openStream(impl_->stream) != oboe::Result::OK) return false;
    return impl_->stream->getSampleRate() == rate &&
           impl_->stream->getChannelCount() == 2 &&
           impl_->stream->getFormat() == oboe::AudioFormat::Float &&
           impl_->stream->requestStart() == oboe::Result::OK;
}

void OboeAudioBackend::stop() noexcept {
    if (impl_->stream) {
        impl_->stream->requestStop();
        impl_->stream->close();
        impl_->stream.reset();
    }
}

#else

// 프리팹이 없어도 빌드할 수 있도록 플랫폼 심벌은 제어 스레드에서만 조회한다.
// 구형 기기에서도 라이브러리 및 오프라인 엔진 자체는 로드할 수 있다.
struct OboeAudioBackend::Impl {
    void* library = nullptr;
    AAudioStream* stream = nullptr;
    using StreamOp = aaudio_result_t (*)(AAudioStream*);
    StreamOp requestStop = nullptr;
    StreamOp close = nullptr;

    template <typename Fn>
    Fn load(const char* name) const noexcept {
        return reinterpret_cast<Fn>(dlsym(library, name));
    }

    static aaudio_data_callback_result_t callback(AAudioStream*, void* user, void* data,
                                                   int32_t frames) noexcept {
        auto* engine = static_cast<AudioEngine*>(user);
        engine->render(static_cast<float*>(data), frames);
        return engine->previewFinished() ? AAUDIO_CALLBACK_RESULT_STOP
                                         : AAUDIO_CALLBACK_RESULT_CONTINUE;
    }
};

bool OboeAudioBackend::start(AudioEngine& engine, int32_t rate, int32_t burst) {
    auto& state = *impl_;
    state.library = dlopen("libaaudio.so", RTLD_NOW | RTLD_LOCAL);
    if (!state.library) return false;
    // 최소 API가 26 미만이면 NDK에서 함수 선언 자체의 참조도 금지한다.
    using Builder = AAudioStreamBuilder*;
    using Setter = void (*)(Builder, int32_t);
    using Register = void (*)(Builder, AAudioStream_dataCallback, void*);
    using Open = aaudio_result_t (*)(Builder, AAudioStream**);
    auto create = state.load<aaudio_result_t (*)(Builder*)>("AAudio_createStreamBuilder");
    auto destroy = state.load<aaudio_result_t (*)(Builder)>("AAudioStreamBuilder_delete");
    auto format = state.load<Setter>("AAudioStreamBuilder_setFormat");
    auto channels = state.load<Setter>("AAudioStreamBuilder_setChannelCount");
    auto sampleRate = state.load<Setter>("AAudioStreamBuilder_setSampleRate");
    auto callbackSize = state.load<Setter>("AAudioStreamBuilder_setFramesPerDataCallback");
    auto mode = state.load<Setter>("AAudioStreamBuilder_setPerformanceMode");
    auto callback = state.load<Register>("AAudioStreamBuilder_setDataCallback");
    auto open = state.load<Open>("AAudioStreamBuilder_openStream");
    auto requestStart = state.load<Impl::StreamOp>("AAudioStream_requestStart");
    state.requestStop = state.load<Impl::StreamOp>("AAudioStream_requestStop");
    state.close = state.load<Impl::StreamOp>("AAudioStream_close");
    if (!create || !destroy || !format || !channels || !sampleRate || !callbackSize ||
        !mode || !callback || !open || !requestStart || !state.requestStop || !state.close) return false;
    AAudioStreamBuilder* builder = nullptr;
    if (create(&builder) != AAUDIO_OK) return false;
    format(builder, AAUDIO_FORMAT_PCM_FLOAT);
    channels(builder, 2);
    sampleRate(builder, rate);
    callbackSize(builder, burst);
    mode(builder, AAUDIO_PERFORMANCE_MODE_LOW_LATENCY);
    callback(builder, Impl::callback, &engine);
    const auto result = open(builder, &state.stream);
    destroy(builder);
    return result == AAUDIO_OK && requestStart(state.stream) == AAUDIO_OK;
}

void OboeAudioBackend::stop() noexcept {
    if (impl_->stream) {
        impl_->requestStop(impl_->stream);
        impl_->close(impl_->stream);
        impl_->stream = nullptr;
    }
    if (impl_->library) {
        dlclose(impl_->library);
        impl_->library = nullptr;
    }
}

#endif
#else

// 데스크톱에서는 오프라인 렌더만 지원한다.
struct OboeAudioBackend::Impl {};
bool OboeAudioBackend::start(AudioEngine&, int32_t, int32_t) { return false; }
void OboeAudioBackend::stop() noexcept {}

#endif

OboeAudioBackend::OboeAudioBackend() : impl_(std::make_unique<Impl>()) {}
OboeAudioBackend::~OboeAudioBackend() { stop(); }
}
