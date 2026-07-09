import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The user's light/dark/system preference, read by [StaxApp]'s
/// `MaterialApp.themeMode` and written from the Settings screen.
///
/// In-memory only for now - there's no settings table in the schema yet
/// (see docs/DATA_MODEL.md), so this resets to [ThemeMode.dark] (the app's
/// dark-first default, matching the previous hardcoded value in main.dart)
/// on every cold start. Worth backing with real persistence once a
/// settings table exists.
class AppThemeMode extends Notifier<ThemeMode> {
  @override
  ThemeMode build() => ThemeMode.dark;

  void set(ThemeMode mode) => state = mode;
}

final themeModeProvider = NotifierProvider<AppThemeMode, ThemeMode>(
  AppThemeMode.new,
);
