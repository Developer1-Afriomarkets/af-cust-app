import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:afriomarkets_cust_app/app_config.dart';
import 'package:afriomarkets_cust_app/data_model/order_mini_response.dart';
import 'package:afriomarkets_cust_app/data_model/order_detail_response.dart';
import 'package:afriomarkets_cust_app/data_model/order_item_response.dart';
import 'package:afriomarkets_cust_app/helpers/safe_api_helper.dart';
import 'package:afriomarkets_cust_app/services/medusa_auth_service.dart';
import 'package:afriomarkets_cust_app/services/medusa_http_client.dart';
import 'package:afriomarkets_cust_app/helpers/price_helper.dart';
import 'package:afriomarkets_cust_app/services/region_service.dart';

/// Order data repository — backed by Medusa's customer orders API.
/// Handles multi-vendor parent order presentation, child order filtering,
/// Paystack/Manual payment status mapping, and delivery timeline alignment.
class OrderRepository {
  static const String _base = AppConfig.MEDUSA_BASE_URL;

  static Future<Map<String, String>> _buildHeaders() async {
    return await MedusaAuthService.getAuthBearerHeaders();
  }

  // ─── Status Mapping Helpers ──────────────────────────────────────────────

  /// Maps Medusa fulfillment_status to timeline stepper stages:
  /// 'pending' -> Step 0: Order Placed
  /// 'confirmed' -> Step 1: Confirmed / Processing
  /// 'on_delivery' -> Step 2: On Delivery / In Transit
  /// 'delivered' -> Step 3: Delivered
  static String mapFulfillmentStatusToTimeline(String? raw) {
    if (raw == null || raw.isEmpty) return 'pending';
    switch (raw.toLowerCase()) {
      case 'not_fulfilled':
      case 'requires_action':
        return 'pending';
      case 'partially_fulfilled':
      case 'fulfilled':
        return 'confirmed';
      case 'partially_shipped':
      case 'shipped':
        return 'on_delivery';
      case 'delivered':
        return 'delivered';
      case 'canceled':
        return 'canceled';
      default:
        return raw;
    }
  }

  /// User-friendly label for fulfillment status
  static String mapFulfillmentStatusString(String? raw) {
    if (raw == null || raw.isEmpty) return 'Order Placed';
    switch (raw.toLowerCase()) {
      case 'not_fulfilled':
        return 'Order Placed (Pending)';
      case 'partially_fulfilled':
        return 'Processing (Partial)';
      case 'fulfilled':
        return 'Confirmed & Ready';
      case 'partially_shipped':
        return 'Partially Shipped';
      case 'shipped':
        return 'On Delivery (In Transit)';
      case 'delivered':
        return 'Delivered';
      case 'canceled':
        return 'Canceled';
      default:
        return _cap(raw);
    }
  }

  /// Maps Medusa payment_status ('captured', 'awaiting', etc.) to customer badge status:
  /// 'paid' -> Green checkmark badge
  /// 'unpaid' -> Red/warning badge
  static String mapPaymentStatus(String? raw) {
    if (raw == null) return 'unpaid';
    switch (raw.toLowerCase()) {
      case 'captured':
      case 'paid':
        return 'paid';
      case 'awaiting':
      case 'not_paid':
      case 'requires_action':
        return 'unpaid';
      case 'refunded':
      case 'partially_refunded':
        return 'refunded';
      case 'canceled':
        return 'canceled';
      default:
        return raw.toLowerCase();
    }
  }

  /// User-friendly string for payment status
  static String mapPaymentStatusString(String? raw) {
    if (raw == null) return 'Unpaid';
    switch (raw.toLowerCase()) {
      case 'captured':
      case 'paid':
        return 'Paid';
      case 'awaiting':
        return 'Awaiting Payment';
      case 'not_paid':
        return 'Unpaid';
      case 'requires_action':
        return 'Action Required';
      case 'refunded':
        return 'Refunded';
      case 'partially_refunded':
        return 'Partially Refunded';
      case 'canceled':
        return 'Canceled';
      default:
        return _cap(raw);
    }
  }

  /// Formats payment provider id into a clean customer-facing title
  static String formatPaymentProviderName(dynamic raw) {
    if (raw == null) return 'Pay on Delivery';
    final s = raw.toString().toLowerCase();
    if (s.contains('paystack')) return 'Paystack (Card/Bank/USSD)';
    if (s.contains('manual')) return 'Pay on Delivery';
    if (s.contains('flutterwave')) return 'Flutterwave';
    return _cap(raw.toString());
  }

  /// Formats shipping method name
  static String formatShippingMethodName(dynamic shippingMethods) {
    if (shippingMethods is List && shippingMethods.isNotEmpty) {
      final first = shippingMethods[0];
      final opt = first['shipping_option'];
      if (opt != null && opt['name'] != null) {
        return opt['name'].toString();
      }
      if (first['name'] != null) {
        return first['name'].toString();
      }
    }
    return 'Standard Delivery';
  }

  // ─── Order List ─────────────────────────────────────────────────────────

  Future<OrderMiniResponse> getOrderList({
    page = 1,
    payment_status = '',
    delivery_status = '',
  }) async {
    return safeApiCall(() async {
      const limit = 20;
      final offset = ((page as int) - 1) * limit;

      final queryParams = <String, String>{
        'limit': '$limit',
        'offset': '$offset',
        'expand': 'items,payments',
      };
      if ((payment_status as String).isNotEmpty) {
        queryParams['payment_status'] = payment_status;
      }

      final uri = Uri.parse('$_base/store/customers/me/orders')
          .replace(queryParameters: queryParams);
      final headers = await _buildHeaders();
      final response = await medusaClient.get(uri, headers: headers);
      print('[OrderRepository] getOrderList Status: ${response.statusCode}');

      if (response.statusCode == 401) {
        throw Exception('Unauthorized: Please ensure you are logged in.');
      }

      _guardJson(response);

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawOrders = (body['orders'] as List? ?? []).cast<Map<String, dynamic>>();

      // Filter out child orders generated by multi-vendor order splitting.
      // Customers only see their primary parent orders.
      final parentOrders = rawOrders.where((o) {
        final meta = o['metadata'] as Map<String, dynamic>?;
        final isChild = meta?['type'] == 'childOrder' || meta?['parent'] != null;
        return !isChild;
      }).toList();

      final count = (body['count'] as int?) ?? parentOrders.length;

      final orders = parentOrders
          .map((o) => _mapOrder(o))
          .toList();

      return OrderMiniResponse(
        orders: orders,
        success: true,
        status: 200,
        meta: Meta(
          total: count,
          currentPage: page,
          perPage: limit,
          lastPage: (count / limit).ceil(),
        ),
      );
    }, OrderMiniResponse(orders: [], success: false, status: 0));
  }

  // ─── Order Details ───────────────────────────────────────────────────────

  Future<OrderDetailResponse> getOrderDetails({int id = 0}) async {
    return safeApiCall(() async {
      final headers = await _buildHeaders();
      final uri = Uri.parse('$_base/store/customers/me/orders').replace(
          queryParameters: {
            'limit': '100',
            'expand': 'items,payments,shipping_address,shipping_methods,fulfillments,fulfillments.tracking_links'
          });
      final response = await medusaClient.get(uri, headers: headers);

      if (response.statusCode == 401) {
        return OrderDetailResponse(detailed_orders: [], success: true, status: 200);
      }
      _guardJson(response);

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawOrders = (body['orders'] as List? ?? [])
          .cast<Map<String, dynamic>>();

      // Find the parent order matching our stable int ID
      final o = rawOrders.firstWhere(
        (order) => _stableId(order['id']) == id,
        orElse: () => <String, dynamic>{},
      );

      if (o.isEmpty) {
        return OrderDetailResponse(detailed_orders: [], success: false, status: 404);
      }

      // Check if there are vendor child orders spawned from this parent order
      final parentId = o['id'].toString();
      final childOrders = rawOrders.where((order) {
        final meta = order['metadata'] as Map<String, dynamic>?;
        return meta?['type'] == 'childOrder' && meta?['parent'] == parentId;
      }).toList();

      // Aggregate fulfillment status across child orders if split, else use parent status
      String rawFulfillmentStatus = o['fulfillment_status'] as String? ?? 'not_fulfilled';
      if (childOrders.isNotEmpty) {
        final statuses = childOrders
            .map((c) => (c['fulfillment_status'] as String? ?? 'not_fulfilled').toLowerCase())
            .toList();
        if (statuses.every((s) => s == 'delivered')) {
          rawFulfillmentStatus = 'delivered';
        } else if (statuses.any((s) => s == 'shipped' || s == 'partially_shipped')) {
          rawFulfillmentStatus = 'shipped';
        } else if (statuses.any((s) => s == 'fulfilled' || s == 'partially_fulfilled')) {
          rawFulfillmentStatus = 'fulfilled';
        } else {
          rawFulfillmentStatus = 'not_fulfilled';
        }
      }

      final currency = (o['currency_code'] as String?)?.toUpperCase() ??
          RegionService.currencyCodeSync;
      final displayId = o['display_id']?.toString() ?? o['id'].toString();
      final payStatus = mapPaymentStatus(o['payment_status'] as String?);
      final payStatusStr = mapPaymentStatusString(o['payment_status'] as String?);
      final delStatus = mapFulfillmentStatusToTimeline(rawFulfillmentStatus);
      final delStatusStr = mapFulfillmentStatusString(rawFulfillmentStatus);

      // Extract payment provider title
      final payments = (o['payments'] as List? ?? []);
      final providerId = payments.isNotEmpty
          ? payments[0]['provider_id']?.toString()
          : (o['payment_provider']?.toString());
      final paymentTypeFormatted = formatPaymentProviderName(providerId);

      // Extract shipping method title
      final shippingMethods = o['shipping_methods'] as List? ?? [];
      final shippingMethodFormatted = formatShippingMethodName(shippingMethods);

      // Medusa shipping address
      final sa = o['shipping_address'] as Map<String, dynamic>? ?? {};

      final detailed = DetailedOrder(
        id: id,
        code: '#$displayId',
        user_id: 0,
        manually_payable: false,
        shipping_address: ShippingAddress(
          name: '${sa['first_name'] ?? ''} ${sa['last_name'] ?? ''}'.trim(),
          email: o['email'] as String?,
          address: sa['address_1'] as String?,
          country: sa['country_code'] as String?,
          city: sa['city'] as String?,
          postal_code: sa['postal_code'] as String?,
          phone: sa['phone'] as String?,
          state: sa['province'] as String?,
          checkout_type: null,
        ),
        shipping_type: 'standard',
        shipping_type_string: shippingMethodFormatted,
        payment_type: paymentTypeFormatted,
        payment_status: payStatus,
        payment_status_string: payStatusStr,
        delivery_status: delStatus,
        delivery_status_string: delStatusStr,
        grand_total: PriceHelper.formatPrice(
            (o['total'] as int?) ?? 0, currency),
        coupon_discount: PriceHelper.formatPrice(
            (o['discount_total'] as int?) ?? 0, currency),
        shipping_cost: PriceHelper.formatPrice(
            (o['shipping_total'] as int?) ?? 0, currency),
        subtotal: PriceHelper.formatPrice(
            (o['subtotal'] as int?) ?? 0, currency),
        tax: PriceHelper.formatPrice((o['tax_total'] as int?) ?? 0, currency),
        date: _fmtDate(o['created_at']),
        links: null,
      );

      return OrderDetailResponse(
          detailed_orders: [detailed], success: true, status: 200);
    }, OrderDetailResponse(detailed_orders: [], success: false, status: 0));
  }

  // ─── Order Items ─────────────────────────────────────────────────────────

  Future<OrderItemResponse> getOrderItems({int id = 0}) async {
    return safeApiCall(() async {
      final headers = await _buildHeaders();
      final uri = Uri.parse('$_base/store/customers/me/orders').replace(
          queryParameters: {
            'limit': '100',
            'expand': 'items,items.variant,items.variant.product'
          });
      final response = await medusaClient.get(uri, headers: headers);

      if (response.statusCode == 401) {
        return OrderItemResponse(ordered_items: [], success: true, status: 200);
      }
      _guardJson(response);

      final body = jsonDecode(response.body) as Map<String, dynamic>;
      final rawOrders = (body['orders'] as List? ?? [])
          .cast<Map<String, dynamic>>();

      final o = rawOrders.firstWhere(
        (order) => _stableId(order['id']) == id,
        orElse: () => <String, dynamic>{},
      );

      if (o.isEmpty) {
        return OrderItemResponse(ordered_items: [], success: false, status: 404);
      }

      // Check if there are vendor child orders
      final parentId = o['id'].toString();
      final childOrders = rawOrders.where((order) {
        final meta = order['metadata'] as Map<String, dynamic>?;
        return meta?['type'] == 'childOrder' && meta?['parent'] == parentId;
      }).toList();

      // Build item-to-child-order status map if child orders exist
      final Map<String, String> itemFulfillmentStatusMap = {};
      for (final child in childOrders) {
        final childStatus = child['fulfillment_status'] as String? ?? 'not_fulfilled';
        final childItems = child['items'] as List? ?? [];
        for (final ci in childItems) {
          final title = ci['title']?.toString() ?? '';
          final variantId = ci['variant_id']?.toString() ?? '';
          if (variantId.isNotEmpty) itemFulfillmentStatusMap[variantId] = childStatus;
          if (title.isNotEmpty) itemFulfillmentStatusMap[title] = childStatus;
        }
      }

      final currency = (o['currency_code'] as String?)?.toUpperCase() ??
          RegionService.currencyCodeSync;
      final payStatus = mapPaymentStatus(o['payment_status'] as String?);
      final payStatusStr = mapPaymentStatusString(o['payment_status'] as String?);

      final rawItems = (o['items'] as List? ?? [])
          .cast<Map<String, dynamic>>();

      final items = rawItems.map((item) {
        final variant = item['variant'] as Map<String, dynamic>? ?? {};
        final product = variant['product'] as Map<String, dynamic>? ?? {};
        final qty = (item['quantity'] as int?) ?? 1;

        // Resolve status for this item
        final variantId = item['variant_id']?.toString() ?? '';
        final title = item['title']?.toString() ?? '';
        final itemRawStatus = itemFulfillmentStatusMap[variantId] ??
            itemFulfillmentStatusMap[title] ??
            (o['fulfillment_status'] as String? ?? 'not_fulfilled');

        final itemDelStatus = mapFulfillmentStatusToTimeline(itemRawStatus);
        final itemDelStatusStr = mapFulfillmentStatusString(itemRawStatus);

        return OrderItem(
          id: _stableId(item['id']),
          product_id: _stableId(product['id'] ?? 0),
          product_name: item['title'] as String? ??
              product['title'] as String? ?? '',
          variation: variant['title'] as String? ?? '',
          price: PriceHelper.formatPrice(
              (item['unit_price'] as int?) ?? 0, currency),
          quantity: qty,
          tax: '',
          shipping_cost: '',
          coupon_discount: '',
          payment_status: payStatus,
          payment_status_string: payStatusStr,
          delivery_status: itemDelStatus,
          delivery_status_string: itemDelStatusStr,
          refund_section: false,
          refund_button: false,
          refund_label: '',
          refund_request_status: 0,
        );
      }).toList();

      return OrderItemResponse(
          ordered_items: items, success: true, status: 200);
    }, OrderItemResponse(ordered_items: [], success: false, status: 0));
  }

  // ─── Private helpers ─────────────────────────────────────────────────────

  static Order _mapOrder(Map<String, dynamic> o) {
    final total = (o['total'] as int?) ?? 0;
    final currency = (o['currency_code'] as String?)?.toUpperCase() ??
        RegionService.currencyCodeSync;
    final payStatus = mapPaymentStatus(o['payment_status'] as String?);
    final payStatusStr = mapPaymentStatusString(o['payment_status'] as String?);
    final delStatus = mapFulfillmentStatusToTimeline(o['fulfillment_status'] as String?);
    final delStatusStr = mapFulfillmentStatusString(o['fulfillment_status'] as String?);
    final displayId = o['display_id']?.toString() ?? o['id'].toString();

    // Extract payment provider nicely
    final payments = (o['payments'] as List? ?? []);
    final providerId = payments.isNotEmpty
        ? payments[0]['provider_id']?.toString()
        : (o['payment_provider']?.toString());
    final providerName = formatPaymentProviderName(providerId);

    return Order(
      id: _stableId(o['id']),
      code: '#$displayId',
      user_id: 0,
      payment_type: providerName,
      payment_status: payStatus,
      payment_status_string: payStatusStr,
      delivery_status: delStatus,
      delivery_status_string: delStatusStr,
      grand_total: PriceHelper.formatPrice(total, currency),
      date: _fmtDate(o['created_at']),
      links: null,
    );
  }

  static void _guardJson(http.Response response) {
    final trimmed = response.body.trim();
    if (trimmed.startsWith('<') || trimmed.toLowerCase().contains('<!doctype')) {
      final snippet =
          trimmed.length > 200 ? trimmed.substring(0, 200) : trimmed;
      print('[OrderRepository] HTML Response detected (${response.statusCode}): $snippet');
      throw Exception(
          'Afriomarkets API returned HTML (${response.statusCode}) for '
          '${response.request?.url}. Snippet: $snippet');
    }
  }

  static final Map<int, String> _stableIdToOrderId = {};

  static String? getMedusaOrderId(int stableId) => _stableIdToOrderId[stableId];

  static int _stableId(dynamic rawId) {
    if (rawId is int) return rawId;
    if (rawId == null) return 0;
    final str = rawId.toString();
    final sid = str.hashCode.abs();
    if (str.startsWith('order_')) {
      _stableIdToOrderId[sid] = str;
    }
    return sid;
  }

  static String _cap(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).replaceAll('_', ' ');

  static String _fmtDate(dynamic raw) {
    if (raw == null) return '';
    try {
      final dt = DateTime.parse(raw.toString()).toLocal();
      return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-'
          '${dt.day.toString().padLeft(2, '0')}';
    } catch (_) {
      return raw.toString();
    }
  }
}
