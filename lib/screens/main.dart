import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:afriomarkets_cust_app/screens/cart.dart';
import 'package:afriomarkets_cust_app/screens/category_list.dart';
import 'package:afriomarkets_cust_app/screens/home.dart';
import 'package:afriomarkets_cust_app/screens/explorer/explorer_main.dart';
import 'package:afriomarkets_cust_app/screens/profile.dart';
import 'package:afriomarkets_cust_app/ui_sections/animated_sidebar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/l10n/app_localizations.dart';

class Main extends StatefulWidget {
  Main({Key? key, this.go_back = true}) : super(key: key);

  final bool go_back;

  @override
  _MainState createState() => _MainState();
}

class _MainState extends State<Main> {
  int _currentIndex = 0;
  final List<Widget> _children = [
    Home(),
    CategoryList(is_base_category: true),
    Home(), // Center placeholder
    Cart(has_bottomnav: true),
    Profile(),
  ];

  final List<GlobalKey<NavigatorState>> _navigatorKeys = [
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
    GlobalKey<NavigatorState>(),
  ];

  void onTapped(int i) {
    if (i == 2) return;
    HapticFeedback.lightImpact();
    if (_currentIndex == i) {
      _navigatorKeys[i].currentState?.popUntil((route) => route.isFirst);
    } else {
      setState(() {
        _currentIndex = i;
      });
    }
  }

  @override
  void initState() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: [SystemUiOverlay.top, SystemUiOverlay.bottom]);
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = MyTheme.isDark(context);
    final primaryColor = MyTheme.primary(context);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final navigator = _navigatorKeys[_currentIndex].currentState;
        if (navigator != null && navigator.canPop()) {
          navigator.pop();
        } else {
          if (_currentIndex != 0) {
            setState(() {
              _currentIndex = 0;
            });
          } else {
            if (widget.go_back) {
              SystemNavigator.pop();
            }
          }
        }
      },
      child: Directionality(
        textDirection: app_language_rtl.$ ? TextDirection.rtl : TextDirection.ltr,
        child: AnimatedSidebarScaffold(
          child: Scaffold(
            extendBody: true,
            body: IndexedStack(
              index: _currentIndex,
              children: _children.asMap().entries.map((entry) {
                return Navigator(
                  key: _navigatorKeys[entry.key],
                  onGenerateRoute: (routeSettings) {
                    return MaterialPageRoute(
                      builder: (context) => MyTheme.brandBackground(
                        context: context,
                        child: entry.value,
                      ),
                    );
                  },
                );
              }).toList(),
            ),
            floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
            floatingActionButton: Visibility(
              visible: MediaQuery.of(context).viewInsets.bottom == 0.0,
              child: GestureDetector(
                onTap: () {
                  HapticFeedback.mediumImpact();
                  Navigator.of(context, rootNavigator: true).push(
                    MaterialPageRoute(builder: (context) => const ExplorerMain()),
                  );
                },
                child: Container(
                  width: 56,
                  height: 56,
                  margin: const EdgeInsets.only(top: 18),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF2A3D0F), Color(0xFF344F16), Color(0xFFE48629)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(color: MyTheme.golden, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: MyTheme.golden.withOpacity(0.4),
                        blurRadius: 14,
                        spreadRadius: 2,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(10.0),
                      child: Image.asset(
                        'assets/square_logo.png',
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            bottomNavigationBar: _buildModernBottomBar(context),
          ),
        ),
      ),
    );
  }

  Widget _buildModernBottomBar(BuildContext context) {
    final isDark = MyTheme.isDark(context);
    final surfaceColor = isDark ? MyTheme.darkCard : Colors.white;
    final borderColor = MyTheme.border(context).withOpacity(isDark ? 0.4 : 0.6);

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        border: Border(top: BorderSide(color: borderColor, width: 1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.4 : 0.06),
            blurRadius: 20,
            spreadRadius: 0,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Container(
          height: 62,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // 1. Home
              _buildNavItem(
                index: 0,
                icon: Icons.storefront_outlined,
                activeIcon: Icons.storefront_rounded,
                label: AppLocalizations.of(context)?.main_screen_bottom_navigation_home ?? "Home",
              ),
              // 2. Categories
              _buildNavItem(
                index: 1,
                icon: Icons.grid_view_outlined,
                activeIcon: Icons.grid_view_rounded,
                label: AppLocalizations.of(context)?.main_screen_bottom_navigation_categories ?? "Categories",
              ),
              // Center Spacer for Explorer FAB
              const SizedBox(width: 56),
              // 3. Cart
              _buildNavItem(
                index: 3,
                icon: Icons.shopping_bag_outlined,
                activeIcon: Icons.shopping_bag_rounded,
                label: AppLocalizations.of(context)?.main_screen_bottom_navigation_cart ?? "Cart",
              ),
              // 4. Profile
              _buildNavItem(
                index: 4,
                icon: Icons.person_outline_rounded,
                activeIcon: Icons.person_rounded,
                label: AppLocalizations.of(context)?.main_screen_bottom_navigation_profile ?? "Profile",
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNavItem({
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
  }) {
    final isSelected = _currentIndex == index;
    final primary = MyTheme.primary(context);
    final inactive = MyTheme.secondaryText(context);

    return Expanded(
      child: InkWell(
        onTap: () => onTapped(index),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: EdgeInsets.symmetric(
                  horizontal: isSelected ? 16 : 0,
                  vertical: isSelected ? 4 : 0,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? primary.withOpacity(0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  isSelected ? activeIcon : icon,
                  size: 22,
                  color: isSelected ? primary : inactive,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: GoogleFonts.comfortaa(
                  fontSize: 10,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w500,
                  color: isSelected ? primary : inactive,
                  letterSpacing: 0.2,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
