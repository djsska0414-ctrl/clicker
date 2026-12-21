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

#if defined(__APPLE__)
#  include <AudioToolbox/AudioToolbox.h>
#  include <TargetConditionals.h>
#  include <algorithm>
#  include <cstring>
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
#elif defined(__APPLE__)

struct OboeAudioBackend::Impl {
    AudioEngine* engine = nullptr;
    AudioUnit unit = nullptr;

    static OSStatus renderCallback(void* inRefCon, AudioUnitRenderActionFlags* ioActionFlags,
                                   const AudioTimeStamp*, UInt32, UInt32 inNumberFrames,
                                   AudioBufferList* ioData) noexcept {
        if (!ioData || ioData->mNumberBuffers < 1 || !ioData->mBuffers[0].mData) return noErr;

        auto* impl = static_cast<Impl*>(inRefCon);
        const UInt32 maxFrames = ioData->mBuffers[0].mDataByteSize / static_cast<UInt32>(2 * sizeof(float));
        const UInt32 count = std::min(inNumberFrames, maxFrames);

        // 마지막 미리듣기 버퍼에는 소리가 남을 수 있으므로 렌더링 전에 종료 여부를 확인한다.
        if (impl && impl->engine && impl->engine->previewFinished() && ioActionFlags) {
            *ioActionFlags |= kAudioUnitRenderAction_OutputIsSilence;
        }

        UInt32 renderedBytes = 0;
        if (impl && impl->engine && count > 0) {
            impl->engine->render(static_cast<float*>(ioData->mBuffers[0].mData), static_cast<int32_t>(count));
            renderedBytes = count * static_cast<UInt32>(2 * sizeof(float));
        }
        const auto& buffer = ioData->mBuffers[0];
        if (renderedBytes < buffer.mDataByteSize) {
            std::memset(static_cast<unsigned char*>(buffer.mData) + renderedBytes, 0,
                        buffer.mDataByteSize - renderedBytes);
        }
        return noErr;
    }
};

bool OboeAudioBackend::start(AudioEngine& engine, int32_t rate, int32_t /*burst*/) {
    stop();
    impl_->engine = &engine;

    AudioComponentDescription desc{};
    desc.componentType = kAudioUnitType_Output;
#if TARGET_OS_IPHONE
    desc.componentSubType = kAudioUnitSubType_RemoteIO;
#else
    desc.componentSubType = kAudioUnitSubType_DefaultOutput;
#endif
    desc.componentManufacturer = kAudioUnitManufacturer_Apple;

    AudioComponent component = AudioComponentFindNext(nullptr, &desc);
    if (!component || AudioComponentInstanceNew(component, &impl_->unit) != noErr) {
        stop();
        return false;
    }

    AudioStreamBasicDescription format{};
    format.mSampleRate = static_cast<Float64>(rate);
    format.mFormatID = kAudioFormatLinearPCM;
    format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked;
    format.mBitsPerChannel = 32;
    format.mChannelsPerFrame = 2;
    format.mFramesPerPacket = 1;
    format.mBytesPerFrame = sizeof(float) * 2;
    format.mBytesPerPacket = sizeof(float) * 2;

    AURenderCallbackStruct callback{Impl::renderCallback, impl_.get()};
    if (AudioUnitSetProperty(impl_->unit, kAudioUnitProperty_StreamFormat,
                             kAudioUnitScope_Input, 0, &format, sizeof(format)) != noErr ||
        AudioUnitSetProperty(impl_->unit, kAudioUnitProperty_SetRenderCallback,
                             kAudioUnitScope_Input, 0, &callback, sizeof(callback)) != noErr ||
        AudioUnitInitialize(impl_->unit) != noErr ||
        AudioOutputUnitStart(impl_->unit) != noErr) {
        stop();
        return false;
    }
    return true;
}

void OboeAudioBackend::stop() noexcept {
    if (impl_->unit) {
        AudioOutputUnitStop(impl_->unit);
        AudioUnitUninitialize(impl_->unit);
        AudioComponentInstanceDispose(impl_->unit);
        impl_->unit = nullptr;
    }
    impl_->engine = nullptr;
}

#else

// 데스크톱에서는 오프라인 렌더만 지원한다.
struct OboeAudioBackend::Impl {};
bool OboeAudioBackend::start(AudioEngine&, int32_t, int32_t) { return false; }
void OboeAudioBackend::stop() noexcept {}

#endif

OboeAudioBackend::OboeAudioBackend() : impl_(std::make_unique<Impl>()) {}
OboeAudioBackend::~OboeAudioBackend() { stop(); }
}
