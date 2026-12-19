import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'audio/audio_engine_adapter.dart';
import 'audio/player_controller.dart';
import 'data/repositories/clicker_repository.dart';
import 'data/repositories/persistent_clicker_repository.dart';
import 'domain/tap_tempo_calculator.dart';
import 'theme/stage_theme.dart';
import 'ui/screens/live_player_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Bootstrapper());
}

class _Bootstrapper extends StatefulWidget {
  const _Bootstrapper();

  @override
  State<_Bootstrapper> createState() => _BootstrapperState();
}

class _BootstrapperState extends State<_Bootstrapper> {
  ClickerRepository? _repository;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    const channel = MethodChannel('com.clicker/background_playback');
    ClickerRepository? repo;
    try {
      final dirPath = await channel
          .invokeMethod<String>('getAppDataDir')
          .timeout(const Duration(milliseconds: 1200));
      if (dirPath != null && dirPath.trim().isNotEmpty) {
        repo = PersistentClickerRepository(Directory(dirPath));
      }
    } catch (_) {
      // 경로 조회나 저장소 초기화에 실패하면 빈 메모리 저장소로 시작한다.
    }
    if (!mounted) return;
    setState(() {
      _repository = repo ?? InMemoryClickerRepository(seed: false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final repo = _repository;
    if (repo == null) return const ColoredBox(color: StageTheme.background);
    return ClickerApp(repository: repo);
  }
}

class ClickerApp extends StatefulWidget {
  const ClickerApp({
    super.key,
    this.repository,
    this.engineAdapter,
    this.clock,
    this.initialPerformanceMode = false,
  });

  final ClickerRepository? repository;
  final AudioEngineAdapter? engineAdapter;
  final Clock? clock;
  final bool initialPerformanceMode;

  @override
  State<ClickerApp> createState() => _ClickerAppState();
}

class _ClickerAppState extends State<ClickerApp> {
  late final _samples = InMemoryClickerRepository(seed: true);
  late PlayerController _player = _createPlayer();

  PlayerController _createPlayer() => PlayerController(
    widget.repository ?? _samples,
    engine: widget.engineAdapter,
    clock: widget.clock,
    initialPerformanceMode: widget.initialPerformanceMode,
  );

  @override
  void didUpdateWidget(ClickerApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository ||
        oldWidget.engineAdapter != widget.engineAdapter ||
        oldWidget.clock != widget.clock) {
      _player.dispose();
      _player = _createPlayer();
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CLICKER',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: StageTheme.dark,
    home: LivePlayerScreen(controller: _player),
  );
}
