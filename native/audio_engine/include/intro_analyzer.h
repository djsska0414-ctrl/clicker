#pragma once

#include "clicker_ffi.h"

namespace clicker {
// 모노 부동소수점 입력을 작업 스레드에서 분석한다. 박을 찾지 못하면 결과를 비운다.
int32_t analyzeIntro(const float* mono, int32_t frames, int32_t rate,
                     ClickerIntroAnalysisResult& result);
}
