cmake_minimum_required(VERSION 3.15)
project(clicker_android LANGUAGES CXX)

# 앱에서는 공유 라이브러리만 기본 빌드에 포함한다.
set(BUILD_TESTING OFF)
# 하위 프로젝트가 oboe::oboe를 감지해 공유 라이브러리에 연결하도록 한다.
find_package(oboe REQUIRED CONFIG)
get_filename_component(clicker_root "${CMAKE_CURRENT_LIST_DIR}/../../../../.." ABSOLUTE)
add_subdirectory("${clicker_root}/native/audio_engine" "${CMAKE_CURRENT_BINARY_DIR}/clicker_audio_engine")
