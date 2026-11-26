import 'package:afriomarkets_cust_app/screens/medusa_paystack_screen.dart';
import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:afriomarkets_cust_app/services/medusa_auth_service.dart';
import 'package:afriomarkets_cust_app/services/medusa_cart_service.dart';
import 'package:afriomarkets_cust_app/services/region_service.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/helpers/price_helper.dart';
import 'package:afriomarkets_cust_app/custom/toast_component.dart';
import 'package:afriomarkets_cust_app/screens/order_list.dart';
import 'package:flutter/material.dart';

/// Multi-step Afriomarkets Medusa Checkout with:
///   - Saved customer addresses (GET/POST /store/customers/me/addresses)
///   - 37 Nigerian states dropdown (+ free-text fallback for Ghana/US/EU)
///   - Address Line 2 & Postal Code fields
///   - Dynamic logistics rate & route corridor banner (POST /store/shipping/estimate
///     + GET /store/shipping-options/:cart_id filtering out `is_return == true`)
///   - Promo & Haggle Desk deal code apply/remove (POST/DELETE /store/carts/:id/discounts)
///   - Server-verified Paystack payment & automatic payment-session refresh
class MedusaCheckout extends StatefulWidget {
  const MedusaCheckout({Key? key}) : super(key: key);

  @override
  State<MedusaCheckout> createState() => _MedusaCheckoutState();
}

class _MedusaCheckoutState extends State<MedusaCheckout> {
  static const List<String> _nigerianStates = [
    'Abia',
    'Adamawa',
    'Akwa Ibom',
    'Anambra',
    'Bauchi',
    'Bayelsa',
    'Benue',
    'Borno',
    'Cross River',
    'Delta',
    'Ebonyi',
    'Edo',
    'Ekiti',
    'Enugu',
    'FCT - Abuja',
    'Gombe',
    'Imo',
    'Jigawa',
    'Kaduna',
    'Kano',
    'Katsina',
    'Kebbi',
    'Kogi',
    'Kwara',
    'Lagos',
    'Nasarawa',
    'Niger',
    'Ogun',
    'Ondo',
    'Osun',
    'Oyo',
    'Plateau',
    'Rivers',
    'Sokoto',
    'Taraba',
    'Yobe',
    'Zamfara',
  ];

  static const Map<String, String> _scenarioLabels = {
    'same-city': 'Same-City',
    'intra-state': 'Intra-State',
    'inter-state': 'Inter-State',
    'international': 'International',
  };

  final PageController _pageController = PageController();
  int _currentStep = 0;
  bool _isLoading = false;

  // ── Step 1: Contact & Address ──────────────────────────────────────────────
  final _formKey = GlobalKey<FormState>();
  final _firstNameCtrl = TextEditingController();
  final _lastNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _address1Ctrl = TextEditingController();
  final _address2Ctrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _provinceCtrl = TextEditingController();
  final _postalCodeCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();

  String _countryCode = 'ng';
  String? _selectedNigeriaState;
  bool _saveAddressToAccount = true;
  List<Map<String, String>> _availableCountries = [];
  List<Map<String, dynamic>> _savedAddresses = [];
  String? _selectedSavedAddressId;

  // ── Step 2: Dynamic Shipping & Logistics ───────────────────────────────────
  List<Map<String, dynamic>> _shippingOptions = [];
  Map<String, dynamic>? _shippingEstimate;
  bool _loadingShipping = false;
  String? _selectedShippingOptionId;
  String _lastShippingSignature = '';

  // ── Step 3 & 4: Payment, Promo/Haggle Code & Cart ─────────────────────────
  Map<String, dynamic>? _cart;
  List<Map<String, dynamic>> _paymentSessions = [];
  String? _selectedProvider;
  final _promoCodeCtrl = TextEditingController();
  bool _applyingPromo = false;
  String? _promoFeedback;
  bool _promoFeedbackError = false;

  // ── Step 5: Confirmation ──────────────────────────────────────────────────
  String? _orderId;

  String get _cartCurrency =>
      (_cart?['region']?['currency_code'] as String? ??
              RegionService.currencyCodeSync)
          .toUpperCase();

  String get _effectiveProvince => _countryCode == 'ng'
      ? (_selectedNigeriaState ?? '').trim()
      : _provinceCtrl.text.trim();

  String _computeShippingSignature() {
    final items = (_cart?['items'] as List? ?? []);
    final itemSig = items
        .map((i) => '${i['variant_id'] ?? i['id']}:${i['quantity'] ?? 1}')
        .join(',');
    return [
      _cart?['region_id'] ?? current_region_id.$,
      _countryCode,
      _effectiveProvince,
      _cityCtrl.text.trim().toLowerCase(),
      itemSig,
    ].join('|');
  }

  @override
  void initState() {
    super.initState();
    _emailCtrl.text = user_email.$;
    _phoneCtrl.text = user_phone.$;
    final nameParts = (user_name.$).trim().split(' ');
    _firstNameCtrl.text = nameParts.isNotEmpty ? nameParts.first : '';
    _lastNameCtrl.text =
        nameParts.length > 1 ? nameParts.skip(1).join(' ') : '';
    _loadInitialCheckoutData();
  }

  Future<void> _loadInitialCheckoutData() async {
    setState(() => _isLoading = true);

    final results = await Future.wait([
      MedusaCartService.ensureCart(),
      RegionService.fetchRegions(),
      if (is_logged_in.$ == true) MedusaAuthService.getCustomerAddresses(),
    ]);

    final cart = results[0] as Map<String, dynamic>?;
    final regions = results[1] as List<MedusaRegion>;
    final savedAddresses = results.length > 2
        ? results[2] as List<Map<String, dynamic>>
        : <Map<String, dynamic>>[];

    // Build unified country list from all Medusa regions so users can pick NG, GH, US, EU, etc.
    final seenCodes = <String>{};
    final countries = <Map<String, String>>[];
    for (final r in regions) {
      for (final c in r.countries) {
        if (seenCodes.add(c.iso2)) {
          countries.add({'code': c.iso2, 'name': c.displayName});
        }
      }
    }
    if (countries.isEmpty) {
      countries.add({'code': 'ng', 'name': 'Nigeria'});
    }
    // Put Nigeria first for convenience
    countries.sort((a, b) {
      if (a['code'] == 'ng') return -1;
      if (b['code'] == 'ng') return 1;
      return (a['name'] ?? '').compareTo(b['name'] ?? '');
    });

    if (mounted) {
      setState(() {
        _cart = cart;
        _availableCountries = countries;
        _savedAddresses = savedAddresses;

        // Pre-populate from existing cart shipping_address if present
        final sa = cart?['shipping_address'] as Map<String, dynamic>?;
        if (sa != null && (sa['address_1']?.toString().isNotEmpty ?? false)) {
          _applyAddressToForm(sa);
        } else if (savedAddresses.isNotEmpty) {
          _selectedSavedAddressId = savedAddresses.first['id']?.toString();
          _applyAddressToForm(savedAddresses.first);
        } else {
          final cartRegionCountries =
              (cart?['region']?['countries'] as List? ?? []);
          if (cartRegionCountries.isNotEmpty) {
            _countryCode =
                (cartRegionCountries.first['iso_2']?.toString() ?? 'ng')
                    .toLowerCase();
          } else if (current_country_code.$.isNotEmpty) {
            _countryCode = current_country_code.$.toLowerCase();
          }
          if (!countries.any((c) => c['code'] == _countryCode)) {
            _countryCode = countries.first['code']!;
          }
        }

        if ((cart?['email']?.toString() ?? '').isNotEmpty) {
          _emailCtrl.text = cart!['email'].toString();
        }
        _isLoading = false;
      });
    }
  }

  void _applyAddressToForm(Map<String, dynamic> addr) {
    final fn = addr['first_name']?.toString() ?? '';
    final ln = addr['last_name']?.toString() ?? '';
    if (fn.isNotEmpty) _firstNameCtrl.text = fn;
    if (ln.isNotEmpty) _lastNameCtrl.text = ln;
    _address1Ctrl.text = addr['address_1']?.toString() ?? '';
    _address2Ctrl.text = addr['address_2']?.toString() ?? '';
    _cityCtrl.text = addr['city']?.toString() ?? '';
    _postalCodeCtrl.text = addr['postal_code']?.toString() ?? '';
    final phone = addr['phone']?.toString() ?? '';
    if (phone.isNotEmpty) _phoneCtrl.text = phone;

    final rawCountry =
        (addr['country_code']?.toString() ?? 'ng').toLowerCase();
    if (_availableCountries.any((c) => c['code'] == rawCountry)) {
      _countryCode = rawCountry;
    }

    final rawProvince = (addr['province']?.toString() ?? '').trim();
    if (_countryCode == 'ng') {
      final matched = _matchNigerianState(rawProvince);
      _selectedNigeriaState = matched;
      _provinceCtrl.text = matched ?? rawProvince;
    } else {
      _selectedNigeriaState = null;
      _provinceCtrl.text = rawProvince;
    }
  }

  String? _matchNigerianState(String raw) {
    if (raw.isEmpty) return null;
    final clean = raw.toLowerCase().replaceAll(' state', '').trim();
    for (final s in _nigerianStates) {
      final sLow = s.toLowerCase();
      if (sLow == clean ||
          sLow.contains(clean) ||
          (clean == 'abuja' && sLow.contains('abuja')) ||
          (clean == 'fct' && sLow.contains('fct'))) {
        return s;
      }
    }
    return null;
  }

  @override
  void dispose() {
    _pageController.dispose();
    _firstNameCtrl.dispose();
    _lastNameCtrl.dispose();
    _emailCtrl.dispose();
    _address1Ctrl.dispose();
    _address2Ctrl.dispose();
    _cityCtrl.dispose();
    _provinceCtrl.dispose();
    _postalCodeCtrl.dispose();
    _phoneCtrl.dispose();
    _promoCodeCtrl.dispose();
    super.dispose();
  }

  void _goToStep(int step) {
    setState(() => _currentStep = step);
    _pageController.animateToPage(
      step,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _handleBack() {
    if (_currentStep > 0 && _currentStep < 4) {
      _goToStep(_currentStep - 1);
    } else {
      Navigator.pop(context);
    }
  }

  // ── Dynamic Shipping Sync ─────────────────────────────────────────────────
  Future<void> _syncDynamicShipping({bool force = false}) async {
    final cartId = _cart?['id']?.toString() ?? medusa_cart_id.$;
    if (cartId.isEmpty) return;

    final sig = _computeShippingSignature();
    if (!force && sig == _lastShippingSignature && _shippingOptions.isNotEmpty) {
      return;
    }

    setState(() => _loadingShipping = true);

    final results = await Future.wait([
      MedusaCartService.getShippingOptions(excludeReturns: true),
      MedusaCartService.estimateShipping(
        cartId: cartId,
        destinationCountry: _countryCode,
        destinationState: _effectiveProvince,
        destinationCity: _cityCtrl.text.trim(),
        currencyCode: _cartCurrency,
      ),
    ]);

    final options = (results[0] as List<Map<String, dynamic>>)
        .where((o) => o['is_return'] != true)
        .toList();
    final estimate = results[1] as Map<String, dynamic>?;

    // Sort cheapest / standard first
    options.sort((a, b) {
      final aAmt = (a['amount'] as num?)?.toInt() ?? 0;
      final bAmt = (b['amount'] as num?)?.toInt() ?? 0;
      return aAmt.compareTo(bAmt);
    });

    if (mounted) {
      setState(() {
        _shippingOptions = options;
        _shippingEstimate = estimate;
        _lastShippingSignature = sig;
        if (options.isNotEmpty) {
          final stillExists = options
              .any((o) => o['id'].toString() == _selectedShippingOptionId);
          if (!stillExists) {
            _selectedShippingOptionId = options.first['id'].toString();
          }
        } else {
          _selectedShippingOptionId = null;
        }
        _loadingShipping = false;
      });
    }
  }

  String _resolveTierSpeed(Map<String, dynamic> option) {
    final rawData = option['data'] as Map<String, dynamic>? ?? {};
    final rawMeta = option['metadata'] as Map<String, dynamic>? ?? {};
    final nameLower = (option['name']?.toString() ?? '').toLowerCase();
    final explicit =
        (rawData['speed'] ?? rawMeta['speed'] ?? '').toString().toLowerCase();
    if (explicit.isNotEmpty) return explicit;
    if (nameLower.contains('overnight') || nameLower.contains('priority')) {
      return 'overnight';
    }
    if (nameLower.contains('express')) return 'express';
    return 'standard';
  }

  // ── Step 1 → Submit Address ───────────────────────────────────────────────
  Future<void> _submitAddress() async {
    if (!_formKey.currentState!.validate()) return;
    if (_countryCode == 'ng' &&
        (_selectedNigeriaState == null || _selectedNigeriaState!.isEmpty)) {
      ToastComponent.showDialog('Please select your Nigerian state.', context);
      return;
    }

    setState(() => _isLoading = true);

    // If user chose a country from a different Medusa region, switch cart region first
    final targetRegion = await RegionService.findRegionForCountry(_countryCode);
    if (targetRegion != null && targetRegion.id != _cart?['region_id']) {
      await RegionService.setRegion(targetRegion, _countryCode, syncCart: true);
    }

    final addressPayload = {
      'first_name': _firstNameCtrl.text.trim(),
      'last_name': _lastNameCtrl.text.trim(),
      'address_1': _address1Ctrl.text.trim(),
      'address_2': _address2Ctrl.text.trim(),
      'city': _cityCtrl.text.trim(),
      'province': _effectiveProvince,
      'postal_code': _postalCodeCtrl.text.trim(),
      'country_code': _countryCode,
      'phone': _phoneCtrl.text.trim(),
    };

    final updatedCart = await MedusaCartService.updateCartAddress(
      email: _emailCtrl.text.trim(),
      shippingAddress: addressPayload,
    );

    if (updatedCart == null) {
      if (mounted) {
        ToastComponent.showDialog(
            'Could not save address. Please verify fields and try again.',
            context);
        setState(() => _isLoading = false);
      }
      return;
    }

    // Optionally save new address to customer's Medusa address book
    if (is_logged_in.$ == true &&
        _saveAddressToAccount &&
        _selectedSavedAddressId == null) {
      await MedusaAuthService.addCustomerAddress(addressPayload);
    }

    if (mounted) {
      setState(() {
        _cart = updatedCart;
        _isLoading = false;
      });
    }

    await _syncDynamicShipping(force: true);
    if (mounted) {
      _goToStep(1);
    }
  }

  // ── Step 2 → Select Shipping & Refresh Payment Sessions ───────────────────
  Future<void> _submitShipping() async {
    if (_selectedShippingOptionId == null) {
      ToastComponent.showDialog('Please select a delivery method.', context);
      return;
    }
    setState(() => _isLoading = true);

    final cart =
        await MedusaCartService.addShippingMethod(_selectedShippingOptionId!);
    if (cart == null) {
      if (mounted) {
        ToastComponent.showDialog(
            'Could not apply shipping method. Please try again.', context);
        setState(() => _isLoading = false);
      }
      return;
    }

    // ALWAYS create/refresh payment sessions after shipping selection so gateway
    // amounts include live dynamic logistics tariffs
    final cartWithSessions =
        await MedusaCartService.createPaymentSessions() ?? cart;

    final paymentSessions = List<Map<String, dynamic>>.from(
        (cartWithSessions['payment_sessions'] as List? ?? []));

    if (mounted) {
      setState(() {
        _cart = cartWithSessions;
        _paymentSessions = paymentSessions;
        // Prefer Paystack if available
        final hasPaystack =
            paymentSessions.any((s) => s['provider_id'] == 'paystack');
        _selectedProvider = hasPaystack
            ? 'paystack'
            : (paymentSessions.isNotEmpty
                ? paymentSessions.first['provider_id'].toString()
                : 'manual');
        _isLoading = false;
      });
      _goToStep(2);
    }
  }

  // ── Promo / Haggle Deal Code Handlers ─────────────────────────────────────
  Future<void> _applyPromoCode() async {
    final code = _promoCodeCtrl.text.trim();
    if (code.isEmpty) return;

    setState(() {
      _applyingPromo = true;
      _promoFeedback = null;
    });

    final result = await MedusaCartService.applyDiscountCode(code);
    if (!mounted) return;

    setState(() {
      _applyingPromo = false;
      _promoFeedback = result.message;
      _promoFeedbackError = !result.success;
      if (result.success && result.cart != null) {
        _cart = result.cart;
        _paymentSessions = List<Map<String, dynamic>>.from(
            (result.cart!['payment_sessions'] as List? ?? []));
        _promoCodeCtrl.clear();
      }
    });
  }

  Future<void> _removePromoCode(String code) async {
    setState(() => _applyingPromo = true);
    final result = await MedusaCartService.removeDiscountCode(code);
    if (!mounted) return;
    setState(() {
      _applyingPromo = false;
      _promoFeedback = result.message;
      _promoFeedbackError = !result.success;
      if (result.success && result.cart != null) {
        _cart = result.cart;
        _paymentSessions = List<Map<String, dynamic>>.from(
            (result.cart!['payment_sessions'] as List? ?? []));
      }
    });
  }

  // ── Step 3 → Confirm Payment Method ───────────────────────────────────────
  Future<void> _submitPayment() async {
    if (_selectedProvider == null) {
      ToastComponent.showDialog('Please select a payment method.', context);
      return;
    }
    setState(() => _isLoading = true);

    // Ensure fresh payment session reflects latest total (shipping + discounts)
    await MedusaCartService.createPaymentSessions();
    final cartWithSession =
        await MedusaCartService.selectPaymentSession(_selectedProvider!);
    if (cartWithSession == null) {
      if (mounted) {
        ToastComponent.showDialog(
            'Could not initialize payment session. Please try again.', context);
        setState(() => _isLoading = false);
      }
      return;
    }

    if (mounted) {
      setState(() {
        _cart = cartWithSession;
        _isLoading = false;
      });
      _goToStep(3);
    }
  }

  // ── Step 4 → Place Order (with server-verified Paystack) ──────────────────
  Future<void> _placeOrder() async {
    if (_selectedProvider == 'paystack') {
      setState(() => _isLoading = true);
      // Re-select paystack to guarantee fresh authorization_url for current cart total
      final freshCart = await MedusaCartService.selectPaymentSession('paystack');
      if (mounted) {
        setState(() {
          if (freshCart != null) _cart = freshCart;
          _isLoading = false;
        });
      }

      String? authUrl;
      String? ref;

      final session = _cart?['payment_session'];
      if (session != null) {
        final sData = session['data'] as Map<String, dynamic>?;
        final authData = sData?['paystackTxAuthData'] as Map<String, dynamic>?;
        authUrl =
            (authData?['authorization_url'] ?? sData?['authorization_url'])
                ?.toString();
        ref = (authData?['reference'] ??
                sData?['paystackTxRef'] ??
                sData?['reference'])
            ?.toString();
      }

      if (authUrl == null || authUrl.isEmpty) {
        final sessions = (_cart?['payment_sessions'] as List? ?? []);
        for (final s in sessions) {
          if (s['provider_id'] == 'paystack') {
            final sData = s['data'] as Map<String, dynamic>?;
            final authData =
                sData?['paystackTxAuthData'] as Map<String, dynamic>?;
            authUrl =
                (authData?['authorization_url'] ?? sData?['authorization_url'])
                    ?.toString();
            ref = (authData?['reference'] ??
                    sData?['paystackTxRef'] ??
                    sData?['reference'])
                ?.toString();
            break;
          }
        }
      }

      if (authUrl == null || authUrl.isEmpty) {
        if (mounted) {
          ToastComponent.showDialog(
              'Could not load Paystack gateway. Please try again.', context);
        }
        return;
      }

      final totalMinor = (_cart?['total'] as num?)?.toInt() ?? 0;
      final totalStr = PriceHelper.formatPrice(totalMinor, _cartCurrency);

      // Launch Paystack screen — returns true ONLY when backend /store/paystack/verify confirms verified == true
      final bool? paymentVerified = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => MedusaPaystackScreen(
            authorizationUrl: authUrl!,
            reference: ref,
            amountFormatted: totalStr,
          ),
        ),
      );

      if (paymentVerified != true) {
        if (mounted) {
          ToastComponent.showDialog(
              'Payment was not verified. Your order has not been placed.',
              context);
        }
        return;
      }
    }

    setState(() => _isLoading = true);

    final order = await MedusaCartService.completeCart();
    if (order == null) {
      if (mounted) {
        ToastComponent.showDialog(
            'Order placement failed. Please verify your payment or try again.',
            context);
        setState(() => _isLoading = false);
      }
      return;
    }

    if (mounted) {
      setState(() {
        _orderId = order['display_id']?.toString() ?? order['id']?.toString();
        _isLoading = false;
      });
      _goToStep(4);
    }
  }

  String get _placeOrderButtonText {
    if (_selectedProvider == 'paystack') return 'Pay Securely with Paystack';
    if (_selectedProvider == 'manual') return 'Place Order (Pay on Delivery)';
    if (_selectedProvider == 'flutterwave') return 'Pay with Flutterwave';
    return 'Complete Order';
  }

  // ── Build ─────────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return MyTheme.brandBackground(
      context: context,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_currentStep == 4) {
            Navigator.of(context).popUntil((r) => r.isFirst);
          } else {
            _handleBack();
          }
        },
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            flexibleSpace: Container(
              decoration: BoxDecoration(
                gradient: MyTheme.isDark(context)
                    ? MyTheme.appBarGradientDark
                    : MyTheme.appBarGradient,
              ),
              child: const Positioned.fill(
                child: CustomPaint(
                  painter: AfricanSilhouettePainter(
                    baseColor: MyTheme.golden,
                    opacity: 0.25,
                  ),
                ),
              ),
            ),
            elevation: 0,
            centerTitle: true,
            leading: _currentStep < 4
                ? IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new,
                        size: 20, color: Colors.white),
                    onPressed: _handleBack,
                  )
                : const SizedBox(),
            title: Text(
              ['Address', 'Logistics', 'Payment', 'Review', 'Confirmed']
                  [_currentStep],
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold),
            ),
          ),
          body: Column(
            children: [
              _buildStepIndicator(),
              if (_isLoading || _loadingShipping)
                const LinearProgressIndicator(
                  color: MyTheme.soft_accent_color,
                  minHeight: 3,
                ),
              Expanded(
                child: PageView(
                  controller: _pageController,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    _buildStep1(),
                    _buildStep2(),
                    _buildStep3(),
                    _buildStep4(),
                    _buildStep5(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepIndicator() {
    if (_currentStep == 4) return const SizedBox();
    final labels = ['Address', 'Delivery', 'Payment', 'Review'];
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(4, (i) {
          final done = i < _currentStep;
          final active = i == _currentStep;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Column(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done
                          ? MyTheme.accent_color
                          : active
                              ? MyTheme.soft_accent_color
                              : MyTheme.border(context),
                    ),
                    child: Center(
                      child: done
                          ? const Icon(Icons.check,
                              color: Colors.white, size: 14)
                          : Text(
                              '${i + 1}',
                              style: TextStyle(
                                color: active
                                    ? Colors.white
                                    : MyTheme.secondaryText(context),
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                      color: active
                          ? MyTheme.primaryText(context)
                          : MyTheme.secondaryText(context),
                    ),
                  ),
                ],
              ),
              if (i < 3)
                Container(
                  width: 34,
                  height: 2,
                  margin: const EdgeInsets.only(left: 4, right: 4, bottom: 14),
                  color: done ? MyTheme.accent_color : MyTheme.border(context),
                ),
            ],
          );
        }),
      ),
    );
  }

  // ── Step 1: Contact, Saved Addresses & Shipping Address ───────────────────
  Widget _buildStep1() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_savedAddresses.isNotEmpty) ...[
              _sectionLabel(context, 'Saved Addresses'),
              SizedBox(
                height: 92,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _savedAddresses.length + 1,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, idx) {
                    if (idx == _savedAddresses.length) {
                      final isNew = _selectedSavedAddressId == null;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _selectedSavedAddressId = null;
                            _address1Ctrl.clear();
                            _address2Ctrl.clear();
                            _cityCtrl.clear();
                            _postalCodeCtrl.clear();
                            _selectedNigeriaState = null;
                            _provinceCtrl.clear();
                          });
                        },
                        child: Container(
                          width: 130,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: MyTheme.surface(context),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isNew
                                  ? MyTheme.accent_color
                                  : MyTheme.border(context),
                              width: isNew ? 2 : 1,
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.add_location_alt_outlined,
                                  color: MyTheme.primary(context), size: 22),
                              const SizedBox(height: 6),
                              Text(
                                'New Address',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: MyTheme.primaryText(context),
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }

                    final addr = _savedAddresses[idx];
                    final id = addr['id']?.toString() ?? 'addr_$idx';
                    final selected = _selectedSavedAddressId == id;
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedSavedAddressId = id;
                          _applyAddressToForm(addr);
                        });
                      },
                      child: Container(
                        width: 210,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: selected
                              ? MyTheme.accent_color.withOpacity(0.08)
                              : MyTheme.surface(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected
                                ? MyTheme.accent_color
                                : MyTheme.border(context),
                            width: selected ? 2 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.location_on_rounded,
                                    size: 14,
                                    color: selected
                                        ? MyTheme.accent_color
                                        : MyTheme.soft_accent_color),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    '${addr['first_name'] ?? ''} ${addr['last_name'] ?? ''}'
                                        .trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w800,
                                      color: MyTheme.primaryText(context),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${addr['address_1'] ?? ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: MyTheme.secondaryText(context),
                              ),
                            ),
                            Text(
                              '${addr['city'] ?? ''}${addr['province'] != null && addr['province'].toString().isNotEmpty ? ', ${addr['province']}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: MyTheme.primary(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 18),
            ],
            _sectionLabel(context, 'Contact Information'),
            _buildField(
              context,
              _emailCtrl,
              'Email address *',
              TextInputType.emailAddress,
              validator: (v) =>
                  (v == null || !v.contains('@')) ? 'Enter a valid email' : null,
            ),
            _buildField(
              context,
              _phoneCtrl,
              'Phone number (for rider handover) *',
              TextInputType.phone,
              validator: (v) =>
                  (v == null || v.trim().length < 7) ? 'Required for delivery' : null,
            ),
            const SizedBox(height: 12),
            _sectionLabel(context, 'Delivery Destination'),
            Row(
              children: [
                Expanded(
                  child: _buildField(
                    context,
                    _firstNameCtrl,
                    'First name *',
                    TextInputType.name,
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildField(
                    context,
                    _lastNameCtrl,
                    'Last name *',
                    TextInputType.name,
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
                  ),
                ),
              ],
            ),
            _buildCountryDropdown(context),
            if (_countryCode == 'ng')
              _buildNigeriaStateDropdown(context)
            else
              _buildField(
                context,
                _provinceCtrl,
                'State / Province / Region *',
                TextInputType.text,
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'State/Province required' : null,
              ),
            _buildField(
              context,
              _cityCtrl,
              'City / Town / LGA *',
              TextInputType.text,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
            ),
            _buildField(
              context,
              _address1Ctrl,
              'Street address *',
              TextInputType.streetAddress,
              validator: (v) => (v ?? '').trim().isEmpty ? 'Required' : null,
            ),
            _buildField(
              context,
              _address2Ctrl,
              'Apartment, suite, landmark (optional)',
              TextInputType.streetAddress,
            ),
            _buildField(
              context,
              _postalCodeCtrl,
              'Postal / ZIP code (optional)',
              TextInputType.text,
            ),
            if (is_logged_in.$ == true && _selectedSavedAddressId == null)
              CheckboxListTile(
                value: _saveAddressToAccount,
                onChanged: (v) =>
                    setState(() => _saveAddressToAccount = v ?? true),
                activeColor: MyTheme.accent_color,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  'Save this address to my Afriomarkets account',
                  style: TextStyle(
                    fontSize: 13,
                    color: MyTheme.primaryText(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            _primaryButton('Calculate Delivery & Continue', _submitAddress),
          ],
        ),
      ),
    );
  }

  // ── Step 2: Dynamic Logistics Route Banner & Shipping Tiers ───────────────
  Widget _buildStep2() {
    final est = _shippingEstimate;
    final originMap = est?['origin'] as Map<String, dynamic>?;
    final destMap = est?['destination'] as Map<String, dynamic>?;
    final originLabel =
        originMap?['province']?.toString().isNotEmpty == true
            ? originMap!['province'].toString()
            : (originMap?['country']?.toString().toUpperCase() ?? 'Vendor Hub');
    final destLabel = destMap?['province']?.toString().isNotEmpty == true
        ? destMap!['province'].toString()
        : (_effectiveProvince.isNotEmpty
            ? _effectiveProvince
            : _countryCode.toUpperCase());
    final rawScenario = est?['scenario']?.toString() ?? '';
    final corridorBadge = _scenarioLabels[rawScenario] ??
        (rawScenario.isNotEmpty ? rawScenario : 'Live Corridor');
    final weightKg = est?['total_weight_kg'];
    final vendorCount = (est?['vendor_count'] as num?)?.toInt() ?? 1;
    final estOptions = est?['options'] as Map<String, dynamic>? ?? {};

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: _sectionLabel(context, 'Delivery & Logistics')),
              TextButton.icon(
                onPressed: _loadingShipping
                    ? null
                    : () => _syncDynamicShipping(force: true),
                icon: Icon(Icons.refresh_rounded,
                    size: 16, color: MyTheme.primary(context)),
                label: Text(
                  'Recalculate',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: MyTheme.primary(context),
                  ),
                ),
              ),
            ],
          ),

          // Dynamic Logistics Route Banner
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: MyTheme.isDark(context)
                  ? MyTheme.darkCardElevated
                  : const Color(0xFFF3F7EF),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: MyTheme.accent_color.withOpacity(0.35),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.route_rounded,
                        size: 18, color: MyTheme.soft_accent_color),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$originLabel → $destLabel',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: MyTheme.primaryText(context),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: MyTheme.accent_color,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        corridorBadge,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    if (weightKg != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.scale_outlined,
                              size: 14, color: MyTheme.secondaryText(context)),
                          const SizedBox(width: 4),
                          Text(
                            'Weight: $weightKg kg',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: MyTheme.secondaryText(context),
                            ),
                          ),
                        ],
                      ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.verified_user_outlined,
                            size: 14, color: MyTheme.soft_accent_color),
                        const SizedBox(width: 4),
                        Text(
                          'Handover POD protected',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: MyTheme.secondaryText(context),
                          ),
                        ),
                      ],
                    ),
                    if (vendorCount > 1)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: MyTheme.soft_accent_color.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$vendorCount stalls consolidated',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: MyTheme.soft_accent_color,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          if (_loadingShipping && _shippingOptions.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(
                  child:
                      CircularProgressIndicator(color: MyTheme.accent_color)),
            )
          else if (_shippingOptions.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  children: [
                    Icon(Icons.local_shipping_outlined,
                        size: 48, color: MyTheme.secondaryText(context)),
                    const SizedBox(height: 10),
                    Text(
                      'No delivery options available for this destination. Try editing your state or country.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          color: MyTheme.secondaryText(context), fontSize: 13.5),
                    ),
                  ],
                ),
              ),
            )
          else
            ..._shippingOptions.map((option) {
              final id = option['id'].toString();
              final name = option['name']?.toString() ?? 'Standard Delivery';
              final speed = _resolveTierSpeed(option);
              final estTier = estOptions[speed] as Map<String, dynamic>?;
              final amountMinor = (option['amount'] as num?)?.toInt() ??
                  (estTier?['amount_minor'] as num?)?.toInt() ??
                  0;
              final eta = estTier?['eta']?.toString() ??
                  (option['metadata']?['eta']?.toString()) ??
                  (speed == 'overnight'
                      ? 'Next business day'
                      : speed == 'express'
                          ? '1–2 business days'
                          : '2–5 business days');
              final freeApplied = amountMinor == 0;
              final selected = _selectedShippingOptionId == id;

              return GestureDetector(
                onTap: () => setState(() => _selectedShippingOptionId = id),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: selected
                        ? (MyTheme.isDark(context)
                            ? MyTheme.darkCardElevated
                            : const Color(0xFFFAF8F5))
                        : MyTheme.surface(context),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: selected
                          ? MyTheme.accent_color
                          : MyTheme.border(context),
                      width: selected ? 2 : 1,
                    ),
                    boxShadow: selected ? MyTheme.ambientShadow(context) : null,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        selected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: selected
                            ? MyTheme.accent_color
                            : MyTheme.secondaryText(context),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: TextStyle(
                                color: MyTheme.primaryText(context),
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: MyTheme.border(context)
                                        .withOpacity(0.5),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.schedule_rounded,
                                          size: 11,
                                          color: MyTheme.primary(context)),
                                      const SizedBox(width: 3),
                                      Text(
                                        eta,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: MyTheme.primaryText(context),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (freeApplied)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: MyTheme.market_green
                                          .withOpacity(0.14),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: const Text(
                                      'Free threshold met',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        color: MyTheme.market_green,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        freeApplied
                            ? 'FREE'
                            : PriceHelper.formatPrice(
                                amountMinor, _cartCurrency),
                        style: TextStyle(
                          color: freeApplied
                              ? MyTheme.market_green
                              : MyTheme.primary(context),
                          fontWeight: FontWeight.w900,
                          fontSize: 14.5,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 16),
          _primaryButton('Continue to Payment', _submitShipping),
        ],
      ),
    );
  }

  // ── Step 3: Payment & Promo / Haggle Deal Code ────────────────────────────
  Widget _buildStep3() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel(context, 'Payment Method'),
          if (_paymentSessions.isEmpty)
            _buildPaymentProviderCard(
              context,
              'manual',
              'Pay on Delivery (Manual)',
              Icons.local_shipping_outlined,
              selected: true,
            )
          else
            ..._paymentSessions.map((session) {
              final pid = session['provider_id'].toString();
              final selected = _selectedProvider == pid;
              return _buildPaymentProviderCard(
                context,
                pid,
                _providerLabel(pid),
                _providerIcon(pid),
                selected: selected,
                onTap: () => setState(() => _selectedProvider = pid),
              );
            }),
          const SizedBox(height: 18),
          _buildPromoCodeSection(),
          const SizedBox(height: 18),
          _buildCostBreakdownCard(),
          const SizedBox(height: 20),
          _primaryButton('Review Order', _submitPayment),
        ],
      ),
    );
  }

  Widget _buildPromoCodeSection() {
    final discounts = (_cart?['discounts'] as List? ?? []);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: MyTheme.cardDecoration(context, radius: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_offer_outlined,
                  size: 16, color: MyTheme.soft_accent_color),
              const SizedBox(width: 6),
              Text(
                'Promo or Haggle Deal Code',
                style: TextStyle(
                  color: MyTheme.primaryText(context),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _promoCodeCtrl,
                  textCapitalization: TextCapitalization.characters,
                  style: TextStyle(
                    color: MyTheme.primaryText(context),
                    fontWeight: FontWeight.w700,
                  ),
                  decoration: InputDecoration(
                    hintText: 'Enter deal or promo code',
                    hintStyle: TextStyle(
                        color: MyTheme.secondaryText(context), fontSize: 13),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 13),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 46,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: MyTheme.accent_color,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _applyingPromo ? null : _applyPromoCode,
                  child: _applyingPromo
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Text('Apply',
                          style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
            ],
          ),
          if (_promoFeedback != null) ...[
            const SizedBox(height: 8),
            Text(
              _promoFeedback!,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _promoFeedbackError
                    ? MyTheme.market_red
                    : MyTheme.market_green,
              ),
            ),
          ],
          if (discounts.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: discounts.map((d) {
                final code = d['code']?.toString() ?? '';
                return Chip(
                  backgroundColor: MyTheme.market_green.withOpacity(0.12),
                  side:
                      BorderSide(color: MyTheme.market_green.withOpacity(0.4)),
                  label: Text(
                    code,
                    style: const TextStyle(
                      color: MyTheme.market_green,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                  deleteIcon: const Icon(Icons.close,
                      size: 15, color: MyTheme.market_green),
                  onDeleted:
                      _applyingPromo ? null : () => _removePromoCode(code),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCostBreakdownCard() {
    final subtotal = (_cart?['subtotal'] as num?)?.toInt() ?? 0;
    final shipping = (_cart?['shipping_total'] as num?)?.toInt() ?? 0;
    final discount = (_cart?['discount_total'] as num?)?.toInt() ?? 0;
    final tax = (_cart?['tax_total'] as num?)?.toInt() ?? 0;
    final total = (_cart?['total'] as num?)?.toInt() ?? 0;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: MyTheme.cardDecoration(context, radius: 14),
      child: Column(
        children: [
          _priceLine('Subtotal', PriceHelper.formatPrice(subtotal, _cartCurrency)),
          const SizedBox(height: 8),
          _priceLine(
            'Delivery',
            shipping == 0
                ? 'FREE'
                : PriceHelper.formatPrice(shipping, _cartCurrency),
            valueColor: shipping == 0 ? MyTheme.market_green : null,
          ),
          if (discount > 0) ...[
            const SizedBox(height: 8),
            _priceLine(
              'Deal / Promo Discount',
              '-${PriceHelper.formatPrice(discount, _cartCurrency)}',
              valueColor: MyTheme.market_green,
            ),
          ],
          if (tax > 0) ...[
            const SizedBox(height: 8),
            _priceLine('Tax', PriceHelper.formatPrice(tax, _cartCurrency)),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Divider(color: MyTheme.border(context), height: 1),
          ),
          Row(
            children: [
              Text(
                'Order Total',
                style: TextStyle(
                  color: MyTheme.primaryText(context),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                PriceHelper.formatPrice(total, _cartCurrency),
                style: TextStyle(
                  color: MyTheme.primary(context),
                  fontWeight: FontWeight.w900,
                  fontSize: 19,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _priceLine(String label, String value, {Color? valueColor}) {
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: MyTheme.secondaryText(context),
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        const Spacer(),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? MyTheme.primaryText(context),
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildPaymentProviderCard(
    BuildContext context,
    String pid,
    String label,
    IconData icon, {
    bool selected = false,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap ?? () {},
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: MyTheme.surface(context),
          border: Border.all(
            color: selected ? MyTheme.accent_color : MyTheme.border(context),
            width: selected ? 2 : 1,
          ),
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected
                  ? MyTheme.accent_color
                  : MyTheme.secondaryText(context),
            ),
            const SizedBox(width: 12),
            Icon(
              icon,
              color:
                  selected ? MyTheme.soft_accent_color : MyTheme.primaryText(context),
              size: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: MyTheme.primaryText(context),
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _providerLabel(String pid) {
    switch (pid) {
      case 'paystack':
        return 'Pay with Paystack (Card / Bank / USSD)';
      case 'flutterwave':
        return 'Pay with Flutterwave';
      case 'manual':
        return 'Pay on Delivery (Manual)';
      default:
        return pid;
    }
  }

  IconData _providerIcon(String pid) {
    switch (pid) {
      case 'paystack':
        return Icons.credit_card_rounded;
      case 'flutterwave':
        return Icons.bolt_rounded;
      case 'manual':
        return Icons.local_shipping_outlined;
      default:
        return Icons.payment_rounded;
    }
  }

  // ── Step 4: Review Order ──────────────────────────────────────────────────
  Widget _buildStep4() {
    final selectedShip = _shippingOptions.firstWhere(
      (o) => o['id'].toString() == _selectedShippingOptionId,
      orElse: () => {'name': 'Standard Delivery'},
    );
    final addrLines = [
      '${_firstNameCtrl.text.trim()} ${_lastNameCtrl.text.trim()}'.trim(),
      _address1Ctrl.text.trim(),
      if (_address2Ctrl.text.trim().isNotEmpty) _address2Ctrl.text.trim(),
      '${_cityCtrl.text.trim()}${_effectiveProvince.isNotEmpty ? ', $_effectiveProvince' : ''}',
      if (_postalCodeCtrl.text.trim().isNotEmpty)
        'Postal: ${_postalCodeCtrl.text.trim()}',
      _countryCode.toUpperCase(),
    ].where((s) => s.isNotEmpty).join('\n');

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel(context, 'Order Summary'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: MyTheme.cardDecoration(context, radius: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _summaryRow(context, 'Shipping to', addrLines),
                Divider(color: MyTheme.border(context)),
                _summaryRow(context, 'Delivery',
                    selectedShip['name']?.toString() ?? 'Standard'),
                Divider(color: MyTheme.border(context)),
                _summaryRow(context, 'Payment',
                    _providerLabel(_selectedProvider ?? 'manual')),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _buildPromoCodeSection(),
          const SizedBox(height: 16),
          _buildCostBreakdownCard(),
          const SizedBox(height: 24),
          _primaryButton(_placeOrderButtonText, _placeOrder),
        ],
      ),
    );
  }

  Widget _summaryRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 96,
            child: Text(label,
                style: TextStyle(
                    color: MyTheme.secondaryText(context), fontSize: 13)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    color: MyTheme.primaryText(context),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.4)),
          ),
        ],
      ),
    );
  }

  // ── Step 5: Confirmation ──────────────────────────────────────────────────
  Widget _buildStep5() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 80,
              height: 80,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: MyTheme.accent_color,
              ),
              child: const Icon(Icons.check_rounded,
                  color: Colors.white, size: 42),
            ),
            const SizedBox(height: 24),
            Text(
              'Order Confirmed!',
              style: TextStyle(
                color: MyTheme.primary(context),
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            if (_orderId != null) ...[
              const SizedBox(height: 8),
              Text(
                'Order #$_orderId',
                style: TextStyle(
                  color: MyTheme.primaryText(context),
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Your order has been placed and verified.\nTrack live dispatch updates in Order History.',
              textAlign: TextAlign.center,
              style: TextStyle(
                  color: MyTheme.secondaryText(context), height: 1.6),
            ),
            const SizedBox(height: 32),
            _primaryButton('View My Orders', () {
              Navigator.pushReplacement(
                context,
                MaterialPageRoute(
                    builder: (_) => OrderList(from_checkout: true)),
              );
            }),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () =>
                  Navigator.of(context).popUntil((r) => r.isFirst),
              child: Text(
                'Back to Home',
                style: TextStyle(
                  color: MyTheme.primaryText(context),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Form Helpers ──────────────────────────────────────────────────────────
  Widget _sectionLabel(BuildContext context, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        style: TextStyle(
          color: MyTheme.primaryText(context),
          fontSize: 15,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildField(
    BuildContext context,
    TextEditingController ctrl,
    String label,
    TextInputType type, {
    String? Function(String?)? validator,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        controller: ctrl,
        keyboardType: type,
        validator: validator,
        style: TextStyle(color: MyTheme.primaryText(context), fontSize: 14.5),
        decoration: InputDecoration(
          labelText: label,
          labelStyle:
              TextStyle(color: MyTheme.secondaryText(context), fontSize: 13.5),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        ),
      ),
    );
  }

  Widget _buildCountryDropdown(BuildContext context) {
    final list = _availableCountries.isNotEmpty
        ? _availableCountries
        : [
            {'code': 'ng', 'name': 'Nigeria'}
          ];
    final safeValue =
        list.any((c) => c['code'] == _countryCode) ? _countryCode : list.first['code'];

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        value: safeValue,
        isExpanded: true,
        style: TextStyle(color: MyTheme.primaryText(context), fontSize: 14.5),
        dropdownColor: MyTheme.surface(context),
        items: list.map((c) {
          return DropdownMenuItem<String>(
            value: c['code'],
            child: Text(c['name']!,
                style: TextStyle(color: MyTheme.primaryText(context))),
          );
        }).toList(),
        onChanged: (v) {
          setState(() {
            _countryCode = v ?? 'ng';
            if (_countryCode != 'ng') {
              _selectedNigeriaState = null;
            }
          });
        },
        decoration: InputDecoration(
          labelText: 'Country *',
          labelStyle:
              TextStyle(color: MyTheme.secondaryText(context), fontSize: 13.5),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        ),
      ),
    );
  }

  Widget _buildNigeriaStateDropdown(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<String>(
        value: _selectedNigeriaState,
        isExpanded: true,
        style: TextStyle(color: MyTheme.primaryText(context), fontSize: 14.5),
        dropdownColor: MyTheme.surface(context),
        hint: Text(
          'Select Nigerian State',
          style: TextStyle(color: MyTheme.secondaryText(context), fontSize: 14),
        ),
        items: _nigerianStates.map((state) {
          return DropdownMenuItem<String>(
            value: state,
            child: Text(state,
                style: TextStyle(color: MyTheme.primaryText(context))),
          );
        }).toList(),
        validator: (v) =>
            (v == null || v.isEmpty) ? 'Please select a state' : null,
        onChanged: (v) {
          setState(() {
            _selectedNigeriaState = v;
            _provinceCtrl.text = v ?? '';
          });
        },
        decoration: InputDecoration(
          labelText: 'State / Province *',
          labelStyle:
              TextStyle(color: MyTheme.secondaryText(context), fontSize: 13.5),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
        ),
      ),
    );
  }

  Widget _primaryButton(String label, VoidCallback onPressed) {
    final isDark = MyTheme.isDark(context);
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: isDark ? MyTheme.soft_accent_color : MyTheme.accent_color,
          foregroundColor: Colors.white,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
        onPressed: _isLoading ? null : onPressed,
        child: _isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 2),
              )
            : Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
      ),
    );
  }
}
