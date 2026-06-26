import 'package:flutter/material.dart';
import 'package:afriomarkets_cust_app/ui_sections/drawer.dart';

class AnimatedSidebarScaffold extends StatefulWidget {
  final Widget child;

  const AnimatedSidebarScaffold({Key? key, required this.child}) : super(key: key);

  static _AnimatedSidebarScaffoldState? of(BuildContext context) {
    return context.findAncestorStateOfType<_AnimatedSidebarScaffoldState>();
  }

  @override
  _AnimatedSidebarScaffoldState createState() => _AnimatedSidebarScaffoldState();
}

class _AnimatedSidebarScaffoldState extends State<AnimatedSidebarScaffold>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _slideAnimation;
  bool _isMenuOpen = false;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );

    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.85).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutBack),
    );

    _slideAnimation = Tween<double>(begin: 0.0, end: 0.75).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutBack),
    );
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void toggleMenu() {
    // Sidebar disabled - no-op
  }

  void closeMenu() {
    // Sidebar disabled - no-op
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
