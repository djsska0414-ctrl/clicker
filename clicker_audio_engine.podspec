Pod::Spec.new do |s|
  s.name = 'clicker_audio_engine'
  s.version = '2.3.3'
  s.summary = 'CLICKER C++17 Zero-Drift Audio Engine for iOS'
  s.homepage = 'https://example.com/clicker'
  s.license = { :type => 'Proprietary' }
  s.author = { 'CLICKER' => 'dev@clicker.local' }
  s.source = { :path => '.' }
  s.platform = :ios, '13.0'

  s.source_files = 'native/audio_engine/include/*.h', 'native/audio_engine/src/*.cpp'
  s.public_header_files = 'native/audio_engine/include/clicker_ffi.h'
  s.frameworks = 'AudioToolbox', 'AVFoundation'
  s.libraries = 'c++'

  s.pod_target_xcconfig = {
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'GCC_SYMBOLS_PRIVATE_EXTERN' => 'NO',
    'HEADER_SEARCH_PATHS' => '"${PODS_TARGET_SRCROOT}/native/audio_engine/include"'
  }

  # 앱에서 이름으로 조회하는 모든 함수가 릴리스 빌드에서도 유지되도록 한다.
  s.user_target_xcconfig = {
    'OTHER_LDFLAGS' => [
      '$(inherited)',
      '-Wl,-u,_clicker_engine_create',
      '-Wl,-u,_clicker_engine_destroy',
      '-Wl,-u,_clicker_engine_start',
      '-Wl,-u,_clicker_engine_stop',
      '-Wl,-u,_clicker_engine_set_bpm',
      '-Wl,-u,_clicker_engine_set_time_signature',
      '-Wl,-u,_clicker_engine_set_subdivision',
      '-Wl,-u,_clicker_engine_set_volumes',
      '-Wl,-u,_clicker_engine_set_pad_config',
      '-Wl,-u,_clicker_engine_load_pad_pcm',
      '-Wl,-u,_clicker_engine_set_pad_sustain_beats',
      '-Wl,-u,_clicker_engine_toggle_pad',
      '-Wl,-u,_clicker_engine_set_count_in_config',
      '-Wl,-u,_clicker_engine_set_count_in_section_cue',
      '-Wl,-u,_clicker_engine_load_intro_pcm',
      '-Wl,-u,_clicker_engine_clear_intro',
      '-Wl,-u,_clicker_engine_preview_intro_transition',
      '-Wl,-u,_clicker_engine_load_click_pcm',
      '-Wl,-u,_clicker_engine_load_voice_pcm',
      '-Wl,-u,_clicker_engine_load_cue_pcm',
      '-Wl,-u,_clicker_engine_trigger_cue',
      '-Wl,-u,_clicker_engine_trigger_voice',
      '-Wl,-u,_clicker_engine_poll_beat_events',
      '-Wl,-u,_clicker_analyze_intro_pcm',
      '-Wl,-u,_clicker_engine_render_offline'
    ].join(' ')
  }
end
