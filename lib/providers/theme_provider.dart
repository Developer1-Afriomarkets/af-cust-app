import 'package:flutter/material.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';

class ThemeProvider with ChangeNotifier {
  ThemeMode get themeMode {
    switch (app_theme_mode.$) {
      case "light":
        return ThemeMode.light;
      case "dark":
        return ThemeMode.dark;
      case "system":
        return ThemeMode.system;
      default:
        return ThemeMode.system;
    }
  }

  void setThemeMode(String mode) {
    app_theme_mode.$ = mode;
    app_theme_mode.save();
    notifyListeners();
  }
}
