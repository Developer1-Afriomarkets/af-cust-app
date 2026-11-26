import 'package:afriomarkets_cust_app/other_config.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:afriomarkets_cust_app/screens/splash.dart';
import 'package:shared_value/shared_value.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/helpers/auth_helper.dart';
import 'dart:async';
import 'app_config.dart';
import 'package:afriomarkets_cust_app/services/region_service.dart';
import 'package:afriomarkets_cust_app/services/push_notification_service.dart';
import 'package:one_context/one_context.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:afriomarkets_cust_app/l10n/app_localizations.dart';
import 'package:provider/provider.dart';
import 'package:afriomarkets_cust_app/providers/locale_provider.dart';
import 'package:afriomarkets_cust_app/providers/theme_provider.dart';
import 'package:afriomarkets_cust_app/services/medusa_auth_service.dart';
import 'package:afriomarkets_cust_app/services/supabase_service.dart';
import 'lang_config.dart';

main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Load ALL persisted SharedValues BEFORE runApp() so onboarding, cart,
  // wishlist, region, theme, and auth state survive cold restarts reliably.
  await Future.wait([
    app_language.load(),
    app_mobile_language.load(),
    app_language_rtl.load(),
    app_theme_mode.load(),
    has_seen_onboarding.load(),
    medusa_cart_id.load(),
    local_wishlist_ids.load(),
    current_region_id.load(),
    current_country_code.load(),
    is_logged_in.load(),
    access_token.load(),
    user_id.load(),
    user_name.load(),
    user_email.load(),
    user_phone.load(),
    avatar_original.load(),
  ]);

  // Supabase and Region initialization run asynchronously so they don't
  // block runApp() and trigger an iOS watchdog kill if initialization hangs.
  Future.microtask(() async {
    try {
      await SupabaseService.initialize();
    } catch (e, st) {
      debugPrint('[Supabase] initialization failed: $e\n$st');
    }
  });
  RegionService.detectAndSetRegion();

  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
  ));

  runApp(
    SharedValue.wrapApp(
      MyApp(),
    ),
  );

  // Refresh Medusa customer profile in background without wiping stored token.
  Future.microtask(() async {
    final result = await MedusaAuthService.getSession();
    if (result.success && result.customer != null) {
      AuthHelper().setUserDataFromMedusa(result);
    }
  });
}

class MyApp extends StatefulWidget {
  // This widget is the root of your application.

  @override
  _MyAppState createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();
    if (OtherConfig.USE_PUSH_NOTIFICATION) {
      Future.delayed(Duration(milliseconds: 100), () async {
        PushNotificationService().initialise();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final comfortaaText = GoogleFonts.comfortaaTextTheme(textTheme).copyWith(
      bodyLarge: GoogleFonts.comfortaa(textStyle: textTheme.bodyLarge),
      bodyMedium: GoogleFonts.comfortaa(textStyle: textTheme.bodyMedium, fontSize: 12),
    );
    return MultiProvider(
        providers: [
          ChangeNotifierProvider(create: (_) => LocaleProvider()),
          ChangeNotifierProvider(create: (_) => ThemeProvider()),
        ],
        child: Consumer2<LocaleProvider, ThemeProvider>(
            builder: (context, localeProvider, themeProvider, snapshot) {
          return MaterialApp(
            builder: OneContext().builder,
            navigatorKey: OneContext().navigator.key,
            title: AppConfig.app_name,
            debugShowCheckedModeBanner: false,
            // Light theme — warm parchment + forest-green
            theme: MyTheme.lightTheme(comfortaaText),
            // Dark theme — earth-black + golden-amber
            darkTheme: MyTheme.darkTheme(comfortaaText),
            themeMode: themeProvider.themeMode,
            localizationsDelegates: [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              AppLocalizations.delegate,
            ],
            locale: localeProvider.locale,
            supportedLocales: LangConfig().supportedLocales(),
            home: Splash(),
            //home: Main(),
          );
        }));
  }
}
