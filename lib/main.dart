import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'audio/audio_engine_adapter.dart';
import 'audio/player_controller.dart';
import 'data/repositories/clicker_repository.dart';
import 'domain/tap_tempo_calculator.dart';
import 'theme/stage_theme.dart';
import 'ui/screens/live_player_screen.dart';

void main() => runApp(const ClickerApp());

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
    title: '클리커',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ko'),
    supportedLocales: const [Locale('ko')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: StageTheme.dark,
    home: LivePlayerScreen(controller: _player),
  );
}
