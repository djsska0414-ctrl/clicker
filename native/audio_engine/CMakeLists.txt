cmake_minimum_required(VERSION 3.15)
project(clicker_audio_engine LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR AND NOT ANDROID)
    set(clicker_test_default ON)
else()
    set(clicker_test_default OFF)
endif()
option(BUILD_TESTING "오프라인 오디오 품질 시험 빌드" ${clicker_test_default})

set(clicker_sources
    src/audio_engine.cpp
    src/clicker_ffi.cpp
    src/intro_analyzer.cpp
    src/oboe_backend.cpp
)
add_library(clicker_audio_engine SHARED ${clicker_sources})
target_compile_definitions(clicker_audio_engine PRIVATE CLICKER_ENGINE_EXPORTS
                                                INTERFACE CLICKER_ENGINE_IMPORTS)
set_target_properties(clicker_audio_engine PROPERTIES
    CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON)
if(WIN32)
    set_target_properties(clicker_audio_engine PROPERTIES PREFIX "")
endif()

add_library(clicker_audio_engine_static STATIC ${clicker_sources})
target_compile_definitions(clicker_audio_engine_static PUBLIC CLICKER_STATIC)
set_target_properties(clicker_audio_engine_static PROPERTIES POSITION_INDEPENDENT_CODE ON)

if(ANDROID)
    find_package(oboe CONFIG QUIET)
    set_target_properties(clicker_audio_engine_static PROPERTIES EXCLUDE_FROM_ALL ON)
endif()

foreach(target IN ITEMS clicker_audio_engine clicker_audio_engine_static)
    target_include_directories(${target} PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/include")
    target_compile_features(${target} PUBLIC cxx_std_17)
    if(MSVC)
        target_compile_options(${target} PUBLIC /utf-8 PRIVATE /W4 /EHsc)
    else()
        target_compile_options(${target} PRIVATE -Wall -Wextra -Wpedantic)
    endif()
    if(ANDROID)
        if(TARGET oboe::oboe)
            target_compile_definitions(${target} PRIVATE CLICKER_HAS_OBOE)
            target_link_libraries(${target} PRIVATE oboe::oboe)
        else()
            # 프리팹이 없으면 백엔드에서 플랫폼 오디오 심벌을 동적으로 읽는다.
            target_link_libraries(${target} PRIVATE dl)
        endif()
    elseif(APPLE)
        find_library(AUDIO_TOOLBOX_FRAMEWORK AudioToolbox REQUIRED)
        # 정적 라이브러리로 링크하는 테스트 실행 파일에도 프레임워크가 전달되도록 PUBLIC으로 연결한다.
        target_link_libraries(${target} PUBLIC ${AUDIO_TOOLBOX_FRAMEWORK})
    endif()
endforeach()

if(BUILD_TESTING AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/tests/engine_tests.cpp")
    enable_testing()
    find_package(Threads REQUIRED)
    add_executable(clicker_engine_tests tests/engine_tests.cpp)
    target_link_libraries(clicker_engine_tests PRIVATE clicker_audio_engine_static Threads::Threads)
    add_test(NAME clicker_engine_tests COMMAND clicker_engine_tests)
endif()
