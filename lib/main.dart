import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'app/app_controller.dart';
import 'app/theme.dart';
import 'ui/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: kBackground,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const N76App());
}

class N76App extends StatefulWidget {
  const N76App({super.key});

  @override
  State<N76App> createState() => _N76AppState();
}

class _N76AppState extends State<N76App> with WidgetsBindingObserver {
  late final AppController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = AppController();
    unawaited(
      _controller.init().catchError((Object error) {
        // Keep the UI usable instead of leaving a permanent spinner.
        _controller.initialized = true;
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _controller.isConnected) {
      _controller.refreshStatus();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'N76 Multi APRS',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: HomePage(controller: _controller),
    );
  }
}
