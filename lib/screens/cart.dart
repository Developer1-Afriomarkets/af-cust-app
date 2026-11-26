import 'package:afriomarkets_cust_app/screens/login.dart';
import 'package:afriomarkets_cust_app/screens/medusa_checkout.dart';
import 'package:flutter/material.dart';
import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:afriomarkets_cust_app/ui_sections/animated_sidebar.dart';
import 'package:afriomarkets_cust_app/repositories/cart_repository.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/helpers/shimmer_helper.dart';
import 'package:afriomarkets_cust_app/custom/toast_component.dart';
import 'package:afriomarkets_cust_app/helpers/path_helper.dart';
import 'package:afriomarkets_cust_app/helpers/price_helper.dart';
import 'package:afriomarkets_cust_app/services/medusa_cart_service.dart';
import 'package:afriomarkets_cust_app/l10n/app_localizations.dart';
import 'package:cached_network_image/cached_network_image.dart';

class Cart extends StatefulWidget {
  Cart({Key? key, this.has_bottomnav = false}) : super(key: key);
  final bool has_bottomnav;

  @override
  _CartState createState() => _CartState();
}

class _CartState extends State<Cart> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  ScrollController _mainScrollController = ScrollController();
  List<MedusaCartShop> _shopList = [];
  bool _isInitial = true;
  String _cartTotalString = '. . .';
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (is_logged_in.$ == true) {
      fetchData();
    }
  }

  @override
  void dispose() {
    super.dispose();
    _mainScrollController.dispose();
  }

  Future<void> fetchData() async {
    setState(() => _isInitial = true);
    final list = await CartRepository().getCartResponseList(user_id.$);
    _shopList = list;
    _isInitial = false;
    _recalcTotal();
    if (mounted) setState(() {});
  }

  void _recalcTotal() {
    int totalMinor = 0;
    String currency = 'NGN';
    for (final shop in _shopList) {
      for (final item in shop.items) {
        totalMinor += item.lineTotalMinor;
        currency = item.currencyCode;
      }
    }
    _cartTotalString =
        totalMinor > 0 ? PriceHelper.formatPrice(totalMinor, currency) : '—';
  }

  String _shopPartialTotal(MedusaCartShop shop) {
    int totalMinor = 0;
    String currency = 'NGN';
    for (final item in shop.items) {
      totalMinor += item.lineTotalMinor;
      currency = item.currencyCode;
    }
    return totalMinor > 0 ? PriceHelper.formatPrice(totalMinor, currency) : '';
  }

  void _increaseQty(int si, int ii) async {
    final item = _shopList[si].items[ii];
    if (item.quantity < item.upperLimit) {
      setState(() => item.quantity++);
      _recalcTotal();
      await MedusaCartService.updateLineItem(item.id, item.quantity);
    } else {
      ToastComponent.showDialog('Cannot order more than ${item.upperLimit}', context);
    }
  }

  void _decreaseQty(int si, int ii) async {
    final item = _shopList[si].items[ii];
    if (item.quantity > item.lowerLimit) {
      setState(() => item.quantity--);
      _recalcTotal();
      await MedusaCartService.updateLineItem(item.id, item.quantity);
    } else {
      ToastComponent.showDialog('Minimum quantity is ${item.lowerLimit}', context);
    }
  }

  void _onPressDelete(String lineItemId) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        contentPadding: const EdgeInsets.only(top: 16, left: 16, right: 16, bottom: 4),
        content: Text(
          AppLocalizations.of(context)!.cart_screen_sure_remove_item,
          style: TextStyle(color: MyTheme.primaryText(context), fontSize: 14),
        ),
        backgroundColor: MyTheme.surface(context),
        actions: [
          TextButton(
            child: Text(AppLocalizations.of(context)!.cart_screen_cancel,
                style: TextStyle(color: MyTheme.secondaryText(context))),
            onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
          ),
          TextButton(
            style: TextButton.styleFrom(
              backgroundColor: MyTheme.primary(context),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(AppLocalizations.of(context)!.cart_screen_confirm,
                style: TextStyle(
                  color: MyTheme.isDark(context) ? const Color(0xFF1A1400) : Colors.white,
                  fontWeight: FontWeight.bold,
                )),
            onPressed: () async {
              Navigator.of(context, rootNavigator: true).pop();
              setState(() => _isLoading = true);
              await MedusaCartService.removeLineItem(lineItemId);
              await fetchData();
              setState(() => _isLoading = false);
            },
          ),
        ],
      ),
    );
  }

  void _proceedToCheckout() {
    if (_shopList.isEmpty) {
      ToastComponent.showDialog(
          AppLocalizations.of(context)!.cart_screen_cart_empty, context);
      return;
    }
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute(builder: (_) => const MedusaCheckout()),
    ).then((_) => fetchData());
  }

  Future<void> _onRefresh() => fetchData();

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: app_language_rtl.$ ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: MyTheme.background(context),
        appBar: _buildAppBar(context),
        body: Stack(
          children: [
            RefreshIndicator(
              color: MyTheme.primary(context),
              backgroundColor: MyTheme.surface(context),
              onRefresh: _onRefresh,
              child: CustomScrollView(
                controller: _mainScrollController,
                physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
                slivers: [
                  SliverList(
                    delegate: SliverChildListDelegate([
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: _buildCartBody(),
                      ),
                      SizedBox(height: widget.has_bottomnav ? 160 : 120),
                    ]),
                  ),
                ],
              ),
            ),
            if (_isLoading)
              const Center(child: CircularProgressIndicator()),
            if (is_logged_in.$ == true)
              Align(
                alignment: Alignment.bottomCenter,
                child: _buildBottomBar(),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCartBody() {
    if (is_logged_in.$ == false) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 48.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                height: 80,
                width: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: MyTheme.surface(context).withOpacity(0.08),
                  border: Border.all(color: MyTheme.golden.withOpacity(0.4), width: 1.5),
                ),
                child: Icon(Icons.shopping_cart_outlined, color: MyTheme.golden, size: 40),
              ),
              const SizedBox(height: 24),
              Text(
                "Access Your Cart",
                style: TextStyle(
                  color: MyTheme.primaryText(context),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                AppLocalizations.of(context)!.cart_screen_please_log_in,
                textAlign: TextAlign.center,
                style: TextStyle(color: MyTheme.secondaryText(context), fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: 32),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: MyTheme.primary(context),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    "LOG IN / REGISTER",
                    style: TextStyle(
                      color: MyTheme.isDark(context) ? const Color(0xFF1A1400) : Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(context, rootNavigator: true).push(
                      MaterialPageRoute(builder: (context) => Login()),
                    ).then((value) {
                      fetchData();
                    });
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_isInitial) {
      return ShimmerHelper().buildListShimmer(item_count: 4, item_height: 100);
    }
    if (_shopList.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 60),
          child: Column(
            children: [
              Icon(Icons.shopping_cart_outlined, size: 64, color: MyTheme.light_grey),
              const SizedBox(height: 12),
              Text(
                AppLocalizations.of(context)!.cart_screen_cart_empty,
                style: TextStyle(color: MyTheme.secondaryText(context), fontSize: 15),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      children: _shopList.asMap().entries.map((shopEntry) {
        final si = shopEntry.key;
        final shop = shopEntry.value;
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    Text(shop.name.toUpperCase(), 
                      style: TextStyle(
                        color: MyTheme.primaryText(context), 
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                        letterSpacing: 0.5,
                      ),
                    ),
                    const Spacer(),
                    Text(_shopPartialTotal(shop), 
                      style: TextStyle(
                        color: MyTheme.primary(context), 
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              ...shop.items.asMap().entries.map((itemEntry) {
                final ii = itemEntry.key;
                final item = itemEntry.value;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _buildCartItemCard(item, si, ii),
                );
              }),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildCartItemCard(MedusaCartItem item, int si, int ii) {
    final primary = MyTheme.primary(context);
    final isDark = MyTheme.isDark(context);

    return Container(
      decoration: MyTheme.cardDecoration(context, radius: 14.0),
      padding: const EdgeInsets.all(10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // 1. Thumbnail
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              width: 80,
              height: 80,
              color: MyTheme.border(context).withOpacity(0.2),
              child: CachedNetworkImage(
                imageUrl: PathHelper.getImageUrlSafe(item.thumbnailImage),
                fit: BoxFit.cover,
                placeholder: (c, u) => ShimmerHelper().buildBasicShimmer(radius: 0),
                errorWidget: (c, u, e) => Icon(
                  Icons.image_not_supported_outlined,
                  color: MyTheme.secondaryText(context).withOpacity(0.4),
                  size: 24,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // 2. Info (Title & Price)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.productName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: MyTheme.primaryText(context),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  item.formattedLineTotal,
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                  ),
                ),
              ],
            ),
          ),

          // 3. Modern Capsule Stepper & Delete Button
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Delete Button
              GestureDetector(
                onTap: () => _onPressDelete(item.id),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: MyTheme.market_red.withOpacity(0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.close_rounded,
                    color: MyTheme.market_red.withOpacity(0.8),
                    size: 14,
                  ),
                ),
              ),

              // Modern Capsule Stepper
              Container(
                decoration: BoxDecoration(
                  color: isDark ? MyTheme.darkCardElevated : MyTheme.lightBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: MyTheme.border(context).withOpacity(0.8),
                    width: 1,
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _stepperButton(Icons.remove, () => _decreaseQty(si, ii)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '${item.quantity}',
                        style: TextStyle(
                          color: MyTheme.primaryText(context),
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    _stepperButton(Icons.add, () => _increaseQty(si, ii)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepperButton(IconData icon, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: MyTheme.surface(context),
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.06),
              blurRadius: 2,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Icon(icon, size: 12, color: MyTheme.primary(context)),
      ),
    );
  }

  Widget _buildBottomBar() {
    final isDark = MyTheme.isDark(context);
    return Container(
      decoration: BoxDecoration(
        color: isDark ? MyTheme.darkCard : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        border: Border(
          top: BorderSide(
            color: MyTheme.border(context).withOpacity(isDark ? 0.4 : 0.7),
            width: 1,
          ),
        ),
        boxShadow: MyTheme.floatingShadow(context),
      ),
      padding: EdgeInsets.only(
        left: 18,
        right: 18,
        top: 14,
        bottom: widget.has_bottomnav ? 80 : 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                AppLocalizations.of(context)!.cart_screen_total_amount,
                style: TextStyle(
                  color: MyTheme.secondaryText(context),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                _cartTotalString,
                style: TextStyle(
                  color: MyTheme.primary(context),
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: MyTheme.primary(context),
                foregroundColor: isDark ? const Color(0xFF1A1400) : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              onPressed: _proceedToCheckout,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    AppLocalizations.of(context)!.cart_screen_proceed_to_shipping.toUpperCase(),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.arrow_forward_rounded, size: 16),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  AppBar _buildAppBar(BuildContext context) {
    final isDark = MyTheme.isDark(context);
    return AppBar(
      backgroundColor: isDark ? MyTheme.darkCard : MyTheme.accent_color,
      flexibleSpace: Container(
        decoration: BoxDecoration(
          gradient: isDark ? MyTheme.appBarGradientDark : MyTheme.appBarGradient,
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: AfricanSilhouettePainter(
                  baseColor: MyTheme.golden,
                  opacity: isDark ? 0.3 : 0.5,
                ),
              ),
            ),
          ],
        ),
      ),
      elevation: 0,
      centerTitle: true,
      leading: null,
      title: Text(
        AppLocalizations.of(context)!.cart_screen_shopping_cart,
        style: const TextStyle(fontSize: 16, color: Colors.white, fontWeight: FontWeight.w700),
      ),
    );
  }
}
