import 'dart:convert';
import 'package:afriomarkets_cust_app/app_config.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/services/medusa_auth_service.dart';
import 'package:afriomarkets_cust_app/services/medusa_http_client.dart';
import 'package:flutter/foundation.dart';

/// Medusa v1 Cart Service — authenticated & dynamic-logistics enabled.
///
/// Mirrors the checkout flow from the web storefront:
///   1. Create / restore cart (authenticated so customer_id links to orders)
///   2. Update cart region / line items / promo & haggle deal codes
///   3. Update cart address + email
///   4. GET shipping options (filtering out is_return == true) + POST /store/shipping/estimate
///   5. POST shipping method + refresh payment sessions with unique idempotency keys
///   6. Verify Paystack reference via GET /store/paystack/verify?reference=...
///   7. POST complete cart → order confirmed
class MedusaCartService {
  static final String _base = AppConfig.MEDUSA_BASE_URL;

  /// Always attach Authorization Bearer token + Cookie when the customer is
  /// logged in so Medusa associates carts and orders with `customer_id`.
  static Future<Map<String, String>> _authHeaders({
    Map<String, String>? extra,
  }) async {
    final headers = await MedusaAuthService.getAuthBearerHeaders();
    if (extra != null) {
      headers.addAll(extra);
    }
    return headers;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Cart lifecycle
  // ──────────────────────────────────────────────────────────────────────────

  /// Returns the current cart map, creating a new one if none exists or if
  /// the persisted ID is no longer valid (404 / completed).
  static Future<Map<String, dynamic>?> ensureCart() async {
    final existingId = medusa_cart_id.$;
    if (existingId.isNotEmpty) {
      final existing = await _getCart(existingId);
      if (existing != null) {
        final completedAt = existing['completed_at'];
        final status = existing['status'];
        if (completedAt == null && (status == null || status == 'pending')) {
          // If customer logged in after creating guest cart, associate customer_id
          if (is_logged_in.$ == true &&
              existing['customer_id'] == null &&
              user_email.$.isNotEmpty) {
            final linked = await _attachCustomerToCart(existingId);
            if (linked != null) return linked;
          }
          return existing;
        }
      }
    }
    return _createCart();
  }

  /// Fetches an existing cart without creating one (returns null if no cart).
  static Future<Map<String, dynamic>?> getExistingCart() async {
    final existingId = medusa_cart_id.$;
    if (existingId.isEmpty) return null;
    final cart = await _getCart(existingId);
    if (cart == null || cart['completed_at'] != null) return null;
    return cart;
  }

  /// Returns total item quantity in the active Medusa cart (for Profile badge).
  static Future<int> getCartItemCount() async {
    final cart = await getExistingCart();
    if (cart == null) return 0;
    final items = cart['items'] as List? ?? [];
    int total = 0;
    for (final item in items) {
      total += (item['quantity'] as num?)?.toInt() ?? 1;
    }
    return total;
  }

  static Future<Map<String, dynamic>?> _getCart(String cartId) async {
    try {
      final headers = await _authHeaders();
      final res = await medusaClient.get(
        Uri.parse('$_base/store/carts/$cartId'),
        headers: headers,
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['cart'] as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('[MedusaCartService] getCart error: $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _attachCustomerToCart(
      String cartId) async {
    try {
      final headers = await _authHeaders();
      if (!headers.containsKey('Authorization') &&
          !headers.containsKey('Cookie')) {
        return null;
      }
      final payload = <String, dynamic>{};
      if (user_email.$.isNotEmpty) {
        payload['email'] = user_email.$;
      }
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId'),
        headers: headers,
        body: jsonEncode(payload),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['cart'] as Map<String, dynamic>?;
      }
    } catch (e) {
      debugPrint('[MedusaCartService] attachCustomer error: $e');
    }
    return null;
  }

  static Future<Map<String, dynamic>?> _createCart() async {
    try {
      final headers = await _authHeaders();
      final regionId = current_region_id.$;
      final payload = <String, dynamic>{
        if (regionId.isNotEmpty) 'region_id': regionId,
      };

      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts'),
        headers: headers,
        body: jsonEncode(payload),
      );

      if (res.statusCode == 200 || res.statusCode == 201) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        var cart = body['cart'] as Map<String, dynamic>?;
        if (cart != null) {
          final id = cart['id'].toString();
          medusa_cart_id.$ = id;
          medusa_cart_id.save();
          debugPrint('[MedusaCartService] Created cart: $id');

          // Ensure logged-in customer email/id is attached
          if (is_logged_in.$ == true &&
              cart['customer_id'] == null &&
              user_email.$.isNotEmpty) {
            final linked = await _attachCustomerToCart(id);
            if (linked != null) cart = linked;
          }
        }
        return cart;
      }
      debugPrint(
          '[MedusaCartService] createCart failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] createCart error: $e');
    }
    return null;
  }

  /// Updates the active cart's region_id when the user switches region/currency.
  static Future<Map<String, dynamic>?> updateCartRegion(String regionId) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty || regionId.isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId'),
        headers: headers,
        body: jsonEncode({'region_id': regionId}),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final updated = body['cart'] as Map<String, dynamic>?;
        if (updated != null &&
            (updated['payment_sessions'] as List? ?? []).isNotEmpty) {
          await createPaymentSessions();
        }
        return updated;
      }
      debugPrint(
          '[MedusaCartService] updateCartRegion failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] updateCartRegion error: $e');
    }
    return null;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Line items
  // ──────────────────────────────────────────────────────────────────────────

  /// Adds a variant to the cart. Returns updated cart or null on failure.
  static Future<Map<String, dynamic>?> addLineItem(
      String variantId, int quantity) async {
    final cart = await ensureCart();
    if (cart == null) return null;
    final cartId = cart['id'].toString();

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId/line-items'),
        headers: headers,
        body: jsonEncode({'variant_id': variantId, 'quantity': quantity}),
      );
      if (res.statusCode == 200 || res.statusCode == 201) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final updated = body['cart'] as Map<String, dynamic>?;
        if (updated != null &&
            (updated['payment_sessions'] as List? ?? []).isNotEmpty) {
          return await createPaymentSessions() ?? updated;
        }
        return updated;
      }
      debugPrint(
          '[MedusaCartService] addLineItem failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] addLineItem error: $e');
    }
    return null;
  }

  /// Updates quantity of an existing line item.
  static Future<Map<String, dynamic>?> updateLineItem(
      String lineItemId, int quantity) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId/line-items/$lineItemId'),
        headers: headers,
        body: jsonEncode({'quantity': quantity}),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final updated = body['cart'] as Map<String, dynamic>?;
        if (updated != null &&
            (updated['payment_sessions'] as List? ?? []).isNotEmpty) {
          return await createPaymentSessions() ?? updated;
        }
        return updated;
      }
    } catch (e) {
      debugPrint('[MedusaCartService] updateLineItem error: $e');
    }
    return null;
  }

  /// Removes a line item from the cart.
  static Future<bool> removeLineItem(String lineItemId) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return false;

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.delete(
        Uri.parse('$_base/store/carts/$cartId/line-items/$lineItemId'),
        headers: headers,
      );
      if (res.statusCode == 200) {
        try {
          final body = jsonDecode(res.body) as Map<String, dynamic>;
          final updated = body['cart'] as Map<String, dynamic>?;
          if (updated != null &&
              (updated['items'] as List? ?? []).isNotEmpty &&
              (updated['payment_sessions'] as List? ?? []).isNotEmpty) {
            await createPaymentSessions();
          }
        } catch (_) {}
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('[MedusaCartService] removeLineItem error: $e');
    }
    return false;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Promo / Haggle Deal Codes
  // ──────────────────────────────────────────────────────────────────────────

  /// Applies a Medusa discount / Haggle Desk deal code via POST /store/carts/:id.
  static Future<CartDiscountResult> applyDiscountCode(String code) async {
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      return const CartDiscountResult(
        success: false,
        message: 'Please enter a promo or deal code.',
      );
    }

    final cart = await ensureCart();
    if (cart == null) {
      return const CartDiscountResult(
        success: false,
        message: 'No active cart found.',
      );
    }
    final cartId = cart['id'].toString();

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId'),
        headers: headers,
        body: jsonEncode({
          'discounts': [
            {'code': trimmed}
          ],
        }),
      );
      final body = _safeDecode(res.body);
      if (res.statusCode == 200 && body?['cart'] != null) {
        var updatedCart = body!['cart'] as Map<String, dynamic>;
        // Refresh payment sessions so gateway total reflects discount immediately
        if ((updatedCart['payment_sessions'] as List? ?? []).isNotEmpty) {
          updatedCart = await createPaymentSessions() ?? updatedCart;
        }
        return CartDiscountResult(
          success: true,
          message: 'Code "$trimmed" applied!',
          cart: updatedCart,
        );
      }
      return CartDiscountResult(
        success: false,
        message: body?['message']?.toString() ??
            'Invalid or expired deal code.',
      );
    } catch (e) {
      debugPrint('[MedusaCartService] applyDiscountCode error: $e');
      return const CartDiscountResult(
        success: false,
        message: 'Could not apply code. Please try again.',
      );
    }
  }

  /// Removes a discount code via DELETE /store/carts/:id/discounts/:code.
  static Future<CartDiscountResult> removeDiscountCode(String code) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) {
      return const CartDiscountResult(success: false, message: 'No active cart.');
    }

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.delete(
        Uri.parse(
            '$_base/store/carts/$cartId/discounts/${Uri.encodeComponent(code.trim())}'),
        headers: headers,
      );
      final body = _safeDecode(res.body);
      if (res.statusCode == 200 && body?['cart'] != null) {
        var updatedCart = body!['cart'] as Map<String, dynamic>;
        if ((updatedCart['payment_sessions'] as List? ?? []).isNotEmpty) {
          updatedCart = await createPaymentSessions() ?? updatedCart;
        }
        return CartDiscountResult(
          success: true,
          message: 'Code removed.',
          cart: updatedCart,
        );
      }
      return CartDiscountResult(
        success: false,
        message: body?['message']?.toString() ?? 'Could not remove code.',
      );
    } catch (e) {
      debugPrint('[MedusaCartService] removeDiscountCode error: $e');
      return const CartDiscountResult(
        success: false,
        message: 'Could not remove code.',
      );
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Address & contact (Step 1)
  // ──────────────────────────────────────────────────────────────────────────

  static Future<Map<String, dynamic>?> updateCartAddress({
    required String email,
    required Map<String, dynamic> shippingAddress,
    Map<String, dynamic>? billingAddress,
  }) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return null;

    final payload = {
      'email': email,
      'shipping_address': shippingAddress,
      'billing_address': billingAddress ?? shippingAddress,
    };

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId'),
        headers: headers,
        body: jsonEncode(payload),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['cart'] as Map<String, dynamic>?;
      }
      debugPrint(
          '[MedusaCartService] updateCartAddress failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] updateCartAddress error: $e');
    }
    return null;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Dynamic Shipping & Logistics (Step 2)
  // ──────────────────────────────────────────────────────────────────────────

  /// Lists available shipping options for the current cart, filtering out
  /// `is_return == true` options by default.
  static Future<List<Map<String, dynamic>>> getShippingOptions({
    bool excludeReturns = true,
  }) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return [];

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.get(
        Uri.parse('$_base/store/shipping-options/$cartId'),
        headers: headers,
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final raw = List<Map<String, dynamic>>.from(
            body['shipping_options'] as List? ?? []);
        if (excludeReturns) {
          return raw.where((o) => o['is_return'] != true).toList();
        }
        return raw;
      }
    } catch (e) {
      debugPrint('[MedusaCartService] getShippingOptions error: $e');
    }
    return [];
  }

  /// Calls POST /store/shipping/estimate to compute live origin→destination
  /// route corridor, total weight (kg), vendor count, and tier ETAs/rates.
  static Future<Map<String, dynamic>?> estimateShipping({
    String? cartId,
    String? destinationCountry,
    String? destinationState,
    String? destinationCity,
    String? currencyCode,
  }) async {
    final effectiveCartId = cartId ?? medusa_cart_id.$;
    if (effectiveCartId.isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/shipping/estimate'),
        headers: headers,
        body: jsonEncode({
          'cart_id': effectiveCartId,
          if (destinationCountry != null && destinationCountry.isNotEmpty)
            'destination_country': destinationCountry,
          if (destinationState != null && destinationState.isNotEmpty)
            'destination_state': destinationState,
          if (destinationCity != null && destinationCity.isNotEmpty)
            'destination_city': destinationCity,
          if (currencyCode != null && currencyCode.isNotEmpty)
            'currency_code': currencyCode.toLowerCase(),
        }),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['estimate'] as Map<String, dynamic>?;
      }
      debugPrint(
          '[MedusaCartService] estimateShipping failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] estimateShipping error: $e');
    }
    return null;
  }

  /// Attaches a shipping method to the cart and refreshes payment sessions
  /// so Paystack/payment totals always match the selected shipping tier.
  static Future<Map<String, dynamic>?> addShippingMethod(
      String optionId) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId/shipping-methods'),
        headers: headers,
        body: jsonEncode({'option_id': optionId}),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        final updated = body['cart'] as Map<String, dynamic>?;
        if (updated != null &&
            (updated['payment_sessions'] as List? ?? []).isNotEmpty) {
          return await createPaymentSessions() ?? updated;
        }
        return updated;
      }
      debugPrint(
          '[MedusaCartService] addShippingMethod failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] addShippingMethod error: $e');
    }
    return null;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Payment (Step 3) — fresh unique Idempotency-Key per request
  // ──────────────────────────────────────────────────────────────────────────

  /// Creates or refreshes payment sessions for the cart with a fresh unique
  /// Idempotency-Key so changes to shipping, items, or discounts are reflected.
  static Future<Map<String, dynamic>?> createPaymentSessions() async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return null;

    try {
      final uniqueKey = 'pay_${cartId}_${DateTime.now().millisecondsSinceEpoch}';
      final headers = await _authHeaders(extra: {'Idempotency-Key': uniqueKey});
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId/payment-sessions'),
        headers: headers,
        body: jsonEncode({}),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['cart'] as Map<String, dynamic>?;
      }
      debugPrint(
          '[MedusaCartService] createPaymentSessions failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] createPaymentSessions error: $e');
    }
    return null;
  }

  /// Selects a specific payment provider session on the cart.
  static Future<Map<String, dynamic>?> selectPaymentSession(
      String providerId) async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId/payment-session'),
        headers: headers,
        body: jsonEncode({'provider_id': providerId}),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        return body['cart'] as Map<String, dynamic>?;
      }
      debugPrint(
          '[MedusaCartService] selectPaymentSession failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] selectPaymentSession error: $e');
    }
    return null;
  }

  /// Server-side Paystack verification via GET /store/paystack/verify?reference=...
  /// NEVER trust WebView URLs alone — only return verified: true when backend confirms!
  static Future<PaystackVerifyResult> verifyPaystackReference(
      String reference) async {
    final ref = reference.trim();
    if (ref.isEmpty) {
      return const PaystackVerifyResult(
        verified: false,
        status: 'missing_reference',
        message: 'No payment reference was found for verification.',
      );
    }

    try {
      final headers = await _authHeaders();
      final uri = Uri.parse('$_base/store/paystack/verify')
          .replace(queryParameters: {'reference': ref});
      final res = await medusaClient.get(uri, headers: headers);
      final body = _safeDecode(res.body) ?? {};
      final verified = res.statusCode == 200 && body['verified'] == true;
      return PaystackVerifyResult(
        verified: verified,
        status: body['status']?.toString() ?? 'unknown',
        message: body['message']?.toString() ??
            (verified
                ? 'Payment verified successfully.'
                : 'Payment has not been confirmed by Paystack yet.'),
        data: body['data'] as Map<String, dynamic>?,
      );
    } catch (e) {
      debugPrint('[MedusaCartService] verifyPaystackReference error: $e');
      return const PaystackVerifyResult(
        verified: false,
        status: 'error',
        message: 'Network error while verifying payment status. Please retry.',
      );
    }
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Complete cart (Step 4)
  // ──────────────────────────────────────────────────────────────────────────

  /// Completes the cart and places the order.
  /// Returns the order data map or null on failure.
  static Future<Map<String, dynamic>?> completeCart() async {
    final cartId = medusa_cart_id.$;
    if (cartId.isEmpty) return null;

    try {
      final headers = await _authHeaders();
      final res = await medusaClient.post(
        Uri.parse('$_base/store/carts/$cartId/complete'),
        headers: headers,
        body: jsonEncode({}),
      );
      if (res.statusCode == 200) {
        final body = jsonDecode(res.body) as Map<String, dynamic>;
        // Ensure Medusa actually returned an order (type == 'order')
        if (body['type'] == 'cart') {
          debugPrint(
              '[MedusaCartService] completeCart returned incomplete cart: ${res.body}');
          return null;
        }
        medusa_cart_id.$ = '';
        medusa_cart_id.save();
        debugPrint(
            '[MedusaCartService] Cart completed, order: ${body['data']?['id']}');
        return body['data'] as Map<String, dynamic>?;
      }
      debugPrint(
          '[MedusaCartService] completeCart failed: ${res.statusCode} ${res.body}');
    } catch (e) {
      debugPrint('[MedusaCartService] completeCart error: $e');
    }
    return null;
  }

  // ──────────────────────────────────────────────────────────────────────────
  // Helpers
  // ──────────────────────────────────────────────────────────────────────────

  /// Resolves the Medusa variant ID for the given product + selected choices string.
  static Future<String?> getVariantIdForChoices(
      String medusaProductId, String selectedChoices) async {
    try {
      final regionId = current_region_id.$;
      final queryParams = <String, String>{
        'expand': 'variants,variants.options,options',
        if (regionId.isNotEmpty) 'region_id': regionId,
      };
      final uri = Uri.parse('$_base/store/products/$medusaProductId')
          .replace(queryParameters: queryParams);
      final headers = await _authHeaders();
      final res = await medusaClient.get(uri, headers: headers);
      if (res.statusCode != 200) return null;

      final body = jsonDecode(res.body) as Map<String, dynamic>;
      final p = body['product'] as Map<String, dynamic>?;
      if (p == null) return null;

      final choicesList = selectedChoices
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();

      final variants = p['variants'] as List? ?? [];
      if (choicesList.isEmpty && variants.isNotEmpty) {
        return variants.first['id']?.toString();
      }

      for (final variant in variants) {
        final vOptions = variant['options'] as List? ?? [];
        final values =
            vOptions.map((o) => o['value'].toString().trim()).toList();
        final matches = choicesList.every((c) => values.contains(c));
        if (matches) return variant['id']?.toString();
      }
      if (variants.isNotEmpty) {
        return variants.first['id']?.toString();
      }
    } catch (e) {
      debugPrint('[MedusaCartService] getVariantIdForChoices error: $e');
    }
    return null;
  }

  static Map<String, dynamic>? _safeDecode(String body) {
    try {
      return jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}

class CartDiscountResult {
  final bool success;
  final String message;
  final Map<String, dynamic>? cart;

  const CartDiscountResult({
    required this.success,
    required this.message,
    this.cart,
  });
}

class PaystackVerifyResult {
  final bool verified;
  final String status;
  final String message;
  final Map<String, dynamic>? data;

  const PaystackVerifyResult({
    required this.verified,
    required this.status,
    required this.message,
    this.data,
  });
}
