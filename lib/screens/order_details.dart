import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:afriomarkets_cust_app/app_config.dart';
import 'package:afriomarkets_cust_app/my_theme.dart';

import 'package:timeline_tile/timeline_tile.dart';
import 'package:afriomarkets_cust_app/repositories/order_repository.dart';
import 'package:afriomarkets_cust_app/helpers/shimmer_helper.dart';
import 'package:afriomarkets_cust_app/custom/toast_component.dart';

import 'package:afriomarkets_cust_app/screens/main.dart';
import 'package:afriomarkets_cust_app/repositories/refund_request_repository.dart';
import 'package:afriomarkets_cust_app/screens/refund_request.dart';
import 'package:afriomarkets_cust_app/screens/checkout.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/services/medusa_auth_service.dart';
import 'package:afriomarkets_cust_app/services/medusa_http_client.dart';
import 'package:afriomarkets_cust_app/l10n/app_localizations.dart';

class OrderDetails extends StatefulWidget {
  final int id;
  final bool from_notification;
  final bool go_back;

  OrderDetails(
      {Key? key,
      required this.id,
      this.from_notification = false,
      this.go_back = true})
      : super(key: key);

  @override
  _OrderDetailsState createState() => _OrderDetailsState();
}

class _OrderDetailsState extends State<OrderDetails> {
  ScrollController _mainScrollController = ScrollController();
  var _steps = ['pending', 'confirmed', 'on_delivery', 'delivered'];

  TextEditingController _refundReasonController = TextEditingController();
  bool _showReasonWarning = false;

  //init
  int _stepIndex = 0;
  var _orderDetails = null;
  List<dynamic> _orderedItemList = [];
  bool _orderItemsInit = false;
  List<Map<String, dynamic>> _trackedParcels = [];
  bool _trackingLoading = false;

  @override
  void initState() {
    fetchAll();
    super.initState();

    print(widget.id);
  }

  @override
  void dispose() {
    _mainScrollController.dispose();
    _refundReasonController.dispose();
    super.dispose();
  }

  fetchAll() {
    fetchOrderDetails();
    fetchOrderedItems();
  }

  fetchOrderDetails() async {
    var orderDetailsResponse =
        await OrderRepository().getOrderDetails(id: widget.id);

    if (orderDetailsResponse.detailed_orders.length > 0) {
      _orderDetails = orderDetailsResponse.detailed_orders[0];
      setStepIndex(_orderDetails.delivery_status);
      _fetchLiveDeliveryTracking();
    }

    if (mounted) setState(() {});
  }

  Future<void> _fetchLiveDeliveryTracking() async {
    final medusaOrderId = OrderRepository.getMedusaOrderId(widget.id);
    if (medusaOrderId == null || medusaOrderId.isEmpty) return;

    if (mounted) {
      setState(() {
        _trackingLoading = true;
      });
    }

    try {
      final addrEmail = (_orderDetails?.shipping_address?.email ?? '').toString().trim();
      final buyerEmail = addrEmail.isNotEmpty ? addrEmail : user_email.$.trim();
      final query = buyerEmail.isNotEmpty
          ? '?email=${Uri.encodeQueryComponent(buyerEmail)}'
          : '';
      final uri = Uri.parse(
        '${AppConfig.MEDUSA_BASE_URL}/store/orders/${Uri.encodeComponent(medusaOrderId)}/tracking$query',
      );
      final headers = await MedusaAuthService.getAuthBearerHeaders();
      final response = await medusaClient.get(uri, headers: headers);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final tracking = decoded is Map ? decoded['tracking'] : null;
        final rawParcels = tracking is Map && tracking['parcels'] is List
            ? (tracking['parcels'] as List)
            : <dynamic>[];
        final parcels = rawParcels
            .whereType<Map>()
            .map((p) => Map<String, dynamic>.from(p))
            .toList();

        if (mounted) {
          setState(() {
            _trackedParcels = parcels;
            _trackingLoading = false;
          });
          if (parcels.isNotEmpty) {
            final allDelivered = parcels.every((p) {
              final m = (p['milestone'] ?? '').toString().toLowerCase();
              return m == 'delivered' || m == 'completed';
            });
            final anyInTransit = parcels.any((p) {
              final m = (p['milestone'] ?? '').toString().toLowerCase();
              return m == 'picked_up' ||
                  m == 'at_station' ||
                  m == 'at_hub' ||
                  m == 'in_transit' ||
                  m == 'out_for_delivery' ||
                  m == 'delivered' ||
                  m == 'completed';
            });
            final anyConfirmed = parcels.any((p) =>
                p['delivery_id'] != null || p['pickup_status'] != null);

            if (allDelivered) {
              setStepIndex('delivered');
            } else if (anyInTransit) {
              setStepIndex('on_delivery');
            } else if (anyConfirmed && _stepIndex < 1) {
              setStepIndex('confirmed');
            }
          }
        }
        return;
      }
    } catch (_) {}

    if (mounted) {
      setState(() {
        _trackingLoading = false;
      });
    }
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ToastComponent.showDialog('$label copied', context);
  }

  Future<void> _openExternalUrl(String url) async {
    try {
      final uri = Uri.parse(url);
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ToastComponent.showDialog('Could not open link', context);
    }
  }

  String _formatMilestoneLabel(String raw) {
    switch (raw.toLowerCase()) {
      case 'created':
        return 'PACKED & SCHEDULED';
      case 'picked_up':
        return 'PICKED UP';
      case 'at_station':
      case 'at_hub':
        return 'AT SORTING HUB';
      case 'in_transit':
        return 'IN TRANSIT';
      case 'out_for_delivery':
        return 'OUT FOR DELIVERY';
      case 'delivered':
        return 'DELIVERED';
      case 'completed':
        return 'DELIVERED & VERIFIED';
      default:
        return raw.replaceAll('_', ' ').toUpperCase();
    }
  }

  Widget _buildLiveTrackingSection(BuildContext context) {
    if (_trackingLoading && _trackedParcels.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: ShimmerHelper().buildBasicShimmer(height: 110.0),
      );
    }
    if (_trackedParcels.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8, left: 2),
            child: Row(
              children: [
                Icon(Icons.local_shipping_rounded,
                    color: MyTheme.market_green, size: 18),
                const SizedBox(width: 8),
                Text(
                  _trackedParcels.length > 1
                      ? 'Live Shipment Tracking (${_trackedParcels.length} Parcels)'
                      : 'Live Shipment Tracking',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: MyTheme.primaryText(context),
                  ),
                ),
              ],
            ),
          ),
          ..._trackedParcels.map((parcel) => _buildParcelTrackingCard(context, parcel)),
        ],
      ),
    );
  }

  Widget _buildParcelTrackingCard(
      BuildContext context, Map<String, dynamic> parcel) {
    final storeName = (parcel['store_name'] ?? 'Afriomarkets Merchant').toString();
    final carrierName = (parcel['carrier_name'] ?? 'Afriomarkets Express').toString();
    final milestone = (parcel['milestone'] ?? 'created').toString();
    final milestoneLabel = _formatMilestoneLabel(milestone);
    final trackingNumber = (parcel['tracking_number'] ?? '').toString().trim();
    final trackingUrl = (parcel['tracking_url'] ?? '').toString().trim().isNotEmpty
        ? parcel['tracking_url'].toString().trim()
        : (trackingNumber.isNotEmpty
            ? 'https://www.afriomarkets.com/track/${Uri.encodeComponent(trackingNumber)}'
            : '');
    final originState = (parcel['origin_state'] ?? '').toString().trim();
    final destState = (parcel['dest_state'] ?? '').toString().trim();
    final driverName = (parcel['driver_name'] ?? '').toString().trim();
    final driverPhone = (parcel['driver_phone'] ?? '').toString().trim();
    final vehicleType = (parcel['vehicle_type'] ?? '').toString().trim();
    final vehiclePlate = (parcel['vehicle_plate'] ?? '').toString().trim();
    final handoverOtp = (parcel['handover_otp'] ?? '').toString().trim();
    final handoverVerified = parcel['handover_verified'] == true ||
        milestone.toLowerCase() == 'delivered' ||
        milestone.toLowerCase() == 'completed';
    final podRecipient = (parcel['pod_recipient_name'] ?? '').toString().trim();
    final pickupStation = (parcel['pickup_station'] ?? '').toString().trim();
    final rawMilestones = parcel['milestones'] is List
        ? (parcel['milestones'] as List).whereType<Map>().toList()
        : <Map>[];
    final hasWaybill = parcel['delivery_id'] != null || trackingNumber.isNotEmpty;

    final badgeColor = handoverVerified
        ? MyTheme.market_green
        : (milestone == 'out_for_delivery'
            ? MyTheme.soft_accent_color
            : MyTheme.accent_color);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: MyTheme.surface(context),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: badgeColor.withOpacity(0.32), width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Store + Status Pill
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      storeName,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 14,
                        color: MyTheme.primaryText(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      carrierName +
                          (originState.isNotEmpty || destState.isNotEmpty
                              ? ' • ${originState.isNotEmpty ? originState : 'Origin'} → ${destState.isNotEmpty ? destState : 'Destination'}'
                              : ''),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: MyTheme.secondaryText(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  hasWaybill ? milestoneLabel : 'PREPARING',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),

          // 7-Stage Progress Bar
          if (rawMilestones.isNotEmpty && hasWaybill) ...[
            const SizedBox(height: 12),
            Row(
              children: List.generate(rawMilestones.length, (idx) {
                final done = rawMilestones[idx]['completed'] == true;
                return Expanded(
                  child: Container(
                    height: 5,
                    margin: EdgeInsets.only(
                        right: idx < rawMilestones.length - 1 ? 4 : 0),
                    decoration: BoxDecoration(
                      color: done
                          ? MyTheme.market_green
                          : MyTheme.medium_grey_50.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                );
              }),
            ),
            const SizedBox(height: 5),
            Text(
              () {
                final current = rawMilestones.cast<Map?>().firstWhere(
                      (m) => m?['current'] == true,
                      orElse: () => rawMilestones.last,
                    );
                return (current?['label'] ?? milestoneLabel).toString();
              }(),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: MyTheme.primaryText(context),
              ),
            ),
          ] else if (!hasWaybill) ...[
            const SizedBox(height: 8),
            Text(
              pickupStation.isNotEmpty
                  ? 'Scheduled for courier pickup via $pickupStation. Tracking code will appear as soon as dispatched.'
                  : 'Merchant is preparing your parcel. Live tracking code and handover OTP will appear once dispatched.',
              style: TextStyle(
                fontSize: 11.5,
                color: MyTheme.secondaryText(context),
              ),
            ),
          ],

          // Tracking Number + Copy + Track Live URL
          if (trackingNumber.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: MyTheme.lightBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: MyTheme.lightBorder),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'TRACKING NUMBER',
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: MyTheme.font_grey,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          trackingNumber,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'monospace',
                            color: Colors.black87,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Copy tracking code',
                    icon: const Icon(Icons.copy_rounded, size: 18),
                    color: MyTheme.accent_color,
                    onPressed: () => _copyText(trackingNumber, 'Tracking code'),
                    visualDensity: VisualDensity.compact,
                  ),
                  if (trackingUrl.isNotEmpty)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: MyTheme.accent_color,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 6),
                        minimumSize: const Size(0, 32),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 14),
                      label: const Text(
                        'Track Live',
                        style: TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.w700),
                      ),
                      onPressed: () => _openExternalUrl(trackingUrl),
                    ),
                ],
              ),
            ),
          ],

          // Prominent 6-Digit Buyer Handover OTP Card (before delivery)
          if (handoverOtp.isNotEmpty && !handoverVerified) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8EE),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                    color: MyTheme.soft_accent_color.withOpacity(0.55)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(Icons.verified_user_rounded,
                                size: 14, color: MyTheme.soft_accent_color),
                            const SizedBox(width: 5),
                            Text(
                              '6-DIGIT HANDOVER OTP',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                                color: MyTheme.accent_brown,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          handoverOtp,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 4.5,
                            fontFamily: 'monospace',
                            color: Color(0xFF152418),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Share this code with your courier ONLY after inspecting & receiving your parcel.',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: MyTheme.font_grey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: MyTheme.accent_color,
                      side: BorderSide(color: MyTheme.accent_color),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      minimumSize: const Size(0, 34),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    onPressed: () => _copyText(handoverOtp, 'Handover OTP'),
                    child: const Text(
                      'Copy',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Verified Proof-of-Delivery Badge
          if (handoverVerified) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: MyTheme.market_green.withOpacity(0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded,
                      color: MyTheme.market_green, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      podRecipient.isNotEmpty
                          ? 'Proof of Delivery verified • Received by $podRecipient'
                          : 'Proof of Delivery verified & completed',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: MyTheme.market_green,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Courier Info & Tap-to-Call
          if (driverName.isNotEmpty || driverPhone.isNotEmpty) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Icon(Icons.person_pin_circle_rounded,
                    size: 16, color: MyTheme.secondaryText(context)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Courier: ${driverName.isNotEmpty ? driverName : 'Assigned Rider'}'
                    '${vehicleType.isNotEmpty ? ' • $vehicleType' : ''}'
                    '${vehiclePlate.isNotEmpty ? ' ($vehiclePlate)' : ''}',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: MyTheme.secondaryText(context),
                    ),
                  ),
                ),
                if (driverPhone.isNotEmpty)
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: MyTheme.market_green,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    icon: const Icon(Icons.call_rounded, size: 15),
                    label: const Text(
                      'Call',
                      style: TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w700),
                    ),
                    onPressed: () => _openExternalUrl('tel:$driverPhone'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  setStepIndex(key) {
    _stepIndex = _steps.indexOf(key);
    if (_stepIndex < 0) {
      _stepIndex = 0;
    }
    setState(() {});
  }

  fetchOrderedItems() async {
    var orderItemResponse =
        await OrderRepository().getOrderItems(id: widget.id);
    _orderedItemList.addAll(orderItemResponse.ordered_items);
    _orderItemsInit = true;

    setState(() {});
  }

  reset() {
    _stepIndex = 0;
    _orderDetails = null;
    _orderedItemList.clear();
    _orderItemsInit = false;
    _trackedParcels = [];
    _trackingLoading = false;
    setState(() {});
  }

  Future<void> _onPageRefresh() async {
    reset();
    fetchAll();
  }

  onPressOfflinePaymentButton() {
    Navigator.of(context, rootNavigator: true).push( MaterialPageRoute(builder: (context) {
      return Checkout(
        order_id: widget.id,
        list: "offline",
        manual_payment_from_order_details: true,
      );
    })).then((value) {
      onPopped(value);
    });
  }

  onTapAskRefund(item_id, item_name, order_code) {
    return showDialog(
        context: context,
        builder: (BuildContext context) {
          return StatefulBuilder(builder: (context, StateSetter setState) {
            return AlertDialog(
              insetPadding: EdgeInsets.symmetric(horizontal: 10),
              contentPadding: EdgeInsets.only(
                  top: 36.0, left: 36.0, right: 36.0, bottom: 2.0),
              content: Container(
                width: 400,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            Text(
                                AppLocalizations.of(context)!
                                    .order_details_screen_refund_product_name,
                                style: TextStyle(
                                    color: MyTheme.font_grey, fontSize: 12)),
                            Container(
                              width: 225,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 8.0),
                                child: Text(item_name,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 2,
                                    style: TextStyle(
                                        color: MyTheme.font_grey,
                                        fontSize: 13)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            Text(
                                AppLocalizations.of(context)!
                                    .order_details_screen_refund_order_code,
                                style: TextStyle(
                                    color: MyTheme.font_grey, fontSize: 12)),
                            Padding(
                              padding: const EdgeInsets.only(left: 8.0),
                              child: Text(order_code,
                                  style: TextStyle(
                                      color: MyTheme.font_grey, fontSize: 13)),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8.0),
                        child: Row(
                          children: [
                            Text(
                                "${AppLocalizations.of(context)!.order_details_screen_refund_reason} *",
                                style: TextStyle(
                                    color: MyTheme.font_grey, fontSize: 12)),
                            _showReasonWarning
                                ? Padding(
                                    padding: const EdgeInsets.only(
                                      left: 8.0,
                                    ),
                                    child: Text(
                                        AppLocalizations.of(context)!
                                            .order_details_screen_refund_reason_empty_warning,
                                        style: TextStyle(
                                            color: Colors.red, fontSize: 12)),
                                  )
                                : Container(),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16.0),
                        child: Container(
                          height: 55,
                          child: TextField(
                            controller: _refundReasonController,
                            autofocus: false,
                            maxLines: null,
                            keyboardType: TextInputType.multiline,
                            decoration: InputDecoration(
                                hintText: AppLocalizations.of(context)!
                                    .order_details_screen_refund_enter_reason,
                                hintStyle: TextStyle(
                                    fontSize: 12.0,
                                    color: MyTheme.textfield_grey),
                                enabledBorder: OutlineInputBorder(
                                  borderSide: BorderSide(
                                      color: MyTheme.textfield_grey,
                                      width: 0.5),
                                  borderRadius: const BorderRadius.all(
                                    const Radius.circular(8.0),
                                  ),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderSide: BorderSide(
                                      color: MyTheme.textfield_grey,
                                      width: 1.0),
                                  borderRadius: const BorderRadius.all(
                                    const Radius.circular(8.0),
                                  ),
                                ),
                                contentPadding: EdgeInsets.only(
                                    left: 8.0, top: 16.0, bottom: 16.0)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8.0),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: Size(75, 30),
                          backgroundColor: Color.fromRGBO(253, 253, 253, 1),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8.0),
                            side: BorderSide(
                                color: MyTheme.light_grey, width: 1.0),
                          ),
                        ),
                        child: Text(
                          AppLocalizations.of(context)!
                              .common_close_in_all_capital,
                          style: TextStyle(
                            color: MyTheme.font_grey,
                          ),
                        ),
                        onPressed: () {
                          _refundReasonController.clear();
                          Navigator.of(context, rootNavigator: true).pop();
                        },
                      ),
                    ),
                    SizedBox(
                      width: 1,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(right: 28.0),
                      child: TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: Size(75, 30),
                          backgroundColor: MyTheme.accent_color,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8.0),
                            side: BorderSide(
                                color: MyTheme.light_grey, width: 1.0),
                          ),
                        ),
                        child: Text(
                          AppLocalizations.of(context)!.common_submit,
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w600),
                        ),
                        onPressed: () {
                          onPressSubmitRefund(item_id, setState);
                        },
                      ),
                    )
                  ],
                )
              ],
            );
          });
        });
  }

  shoWReasonWarning(setState) {
    setState(() {
      _showReasonWarning = true;
    });
    Timer timer = Timer(Duration(seconds: 2), () {
      setState(() {
        _showReasonWarning = false;
      });
    });
  }

  onPressSubmitRefund(item_id, setState) async {
    var reason = _refundReasonController.text.toString();

    if (reason == "") {
      shoWReasonWarning(setState);
      return;
    }

    var refundRequestSendResponse = await RefundRequestRepository()
        .getRefundRequestSendResponse(id: item_id, reason: reason);

    if (refundRequestSendResponse.result == false) {
      ToastComponent.showDialog(refundRequestSendResponse.message, context);
      return;
    }

    Navigator.of(context, rootNavigator: true).pop();
    _refundReasonController.clear();

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(
        refundRequestSendResponse.message ?? "",
        style: TextStyle(color: MyTheme.font_grey),
      ),
      backgroundColor: MyTheme.soft_accent_color,
      duration: const Duration(seconds: 3),
      action: SnackBarAction(
        label: AppLocalizations.of(context)!
            .order_details_screen_refund_snackbar_show_request_list,
        onPressed: () {
          Navigator.of(context, rootNavigator: true).push( MaterialPageRoute(builder: (context) {
            return RefundRequest();
          })).then((value) {
            onPopped(value);
          });
        },
        textColor: MyTheme.accent_color,
        disabledTextColor: Colors.grey,
      ),
    ));

    reset();
    fetchAll();
    setState(() {});
  }

  onPopped(value) async {
    reset();
    fetchAll();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) async {
        if (didPop) return;
        if (widget.from_notification || widget.go_back == false) {
          Navigator.of(context, rootNavigator: true).push( MaterialPageRoute(builder: (context) {
            return Main();
          }));
        } else {
          Navigator.of(context).pop();
        }
      },
      child: Directionality(
        textDirection:
            app_language_rtl.$ ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: buildAppBar(context),
          body: MyTheme.brandBackground(
            context: context,
            child: RefreshIndicator(
              color: MyTheme.accent_color,
              backgroundColor: MyTheme.surface(context),
              onRefresh: _onPageRefresh,
              child: CustomScrollView(
                controller: _mainScrollController,
                physics: const BouncingScrollPhysics(
                    parent: AlwaysScrollableScrollPhysics()),
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: _orderDetails != null
                            ? buildTimeLineTiles()
                            : buildTimeLineShimmer()),
                  ),
                  SliverList(
                      delegate: SliverChildListDelegate([
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: _orderDetails != null
                          ? buildOrderDetailsTopCard()
                          : ShimmerHelper().buildBasicShimmer(height: 150.0),
                    ),
                    _buildLiveTrackingSection(context),
                  ])),
                  SliverList(
                      delegate: SliverChildListDelegate([
                    Center(
                      child: Text(
                        AppLocalizations.of(context)!
                            .order_details_screen_ordered_product,
                        style: TextStyle(
                            color: MyTheme.secondaryText(context),
                            fontSize: 14,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: _orderedItemList.length == 0 && !_orderItemsInit
                            ? ShimmerHelper().buildBasicShimmer(height: 100.0)
                            : (_orderedItemList.length > 0
                                ? buildOrderdProductList()
                                : Container(
                                    height: 100,
                                    child: Text(
                                      AppLocalizations.of(context)!
                                          .order_details_screen_ordered_product,
                                      style: TextStyle(color: MyTheme.secondaryText(context)),
                                    ),
                                  )))
                  ])),
                  SliverList(
                      delegate: SliverChildListDelegate([
                    Padding(
                      padding: const EdgeInsets.all(16.0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: 75),
                          buildBottomSection()
                        ],
                      ),
                    )
                  ])),
                  SliverList(
                      delegate:
                          SliverChildListDelegate([buildPaymentButtonSection()]))
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  buildBottomSection() {
    return Expanded(
      child: _orderDetails != null
          ? Column(
              children: [
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 120,
                          child: Text(
                            AppLocalizations.of(context)!
                                .order_details_screen_sub_total,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                color: MyTheme.font_grey,
                                fontSize: 14,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        Spacer(),
                        Text(
                          _orderDetails.subtotal,
                          style: TextStyle(
                              color: MyTheme.font_grey,
                              fontSize: 14,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    )),
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 120,
                          child: Text(
                            AppLocalizations.of(context)!
                                .order_details_screen_tax,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                color: MyTheme.font_grey,
                                fontSize: 14,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        Spacer(),
                        Text(
                          _orderDetails.tax,
                          style: TextStyle(
                              color: MyTheme.font_grey,
                              fontSize: 14,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    )),
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 120,
                          child: Text(
                            AppLocalizations.of(context)!
                                .order_details_screen_shipping_cost,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                color: MyTheme.font_grey,
                                fontSize: 14,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        Spacer(),
                        Text(
                          _orderDetails.shipping_cost,
                          style: TextStyle(
                              color: MyTheme.font_grey,
                              fontSize: 14,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    )),
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 120,
                          child: Text(
                            AppLocalizations.of(context)!
                                .order_details_screen_discount,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                color: MyTheme.font_grey,
                                fontSize: 14,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        Spacer(),
                        Text(
                          _orderDetails.coupon_discount,
                          style: TextStyle(
                              color: MyTheme.font_grey,
                              fontSize: 14,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    )),
                Divider(),
                Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Container(
                          width: 120,
                          child: Text(
                            AppLocalizations.of(context)!
                                .order_details_screen_grand_total,
                            textAlign: TextAlign.end,
                            style: TextStyle(
                                color: MyTheme.font_grey,
                                fontSize: 14,
                                fontWeight: FontWeight.w600),
                          ),
                        ),
                        Spacer(),
                        Text(
                          _orderDetails.grand_total,
                          style: TextStyle(
                              color: MyTheme.accent_color,
                              fontSize: 14,
                              fontWeight: FontWeight.w600),
                        ),
                      ],
                    )),
              ],
            )
          : ShimmerHelper().buildBasicShimmer(height: 100.0),
    );
  }

  buildTimeLineShimmer() {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Padding(
              padding: EdgeInsets.all(8.0),
              child: ShimmerHelper().buildBasicShimmer(height: 40, width: 40.0),
            ),
            Padding(
              padding: EdgeInsets.all(8.0),
              child: ShimmerHelper().buildBasicShimmer(height: 40, width: 40.0),
            ),
            Padding(
              padding: EdgeInsets.all(8.0),
              child: ShimmerHelper().buildBasicShimmer(height: 40, width: 40.0),
            ),
            Padding(
              padding: EdgeInsets.all(8.0),
              child: ShimmerHelper().buildBasicShimmer(height: 40, width: 40.0),
            )
          ],
        ),
        Padding(
          padding: EdgeInsets.all(8.0),
          child: ShimmerHelper().buildBasicShimmer(height: 20, width: 250.0),
        )
      ],
    );
  }

  buildTimeLineTiles() {
    print(_orderDetails.delivery_status);
    return SizedBox(
      height: 230,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          TimelineTile(
            axis: TimelineAxis.vertical,
            alignment: TimelineAlign.end,
            isFirst: true,
            startChild: Container(
              height: 50,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: _orderDetails.delivery_status == "pending" ? 36 : 30,
                    height:
                        _orderDetails.delivery_status == "pending" ? 36 : 30,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: Colors.redAccent, width: 2),

                      //shape: BoxShape.rectangle,
                    ),
                    child: Icon(
                      Icons.list_alt,
                      color: Colors.redAccent,
                      size: 18,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.0),
                      child: Container(
                          height: 2.0,
                          color: MyTheme.medium_grey_50),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      AppLocalizations.of(context)!
                          .order_details_screen_timeline_tile_order_placed,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: MyTheme.font_grey),
                    ),
                  )
                ],
              ),
            ),
            indicatorStyle: IndicatorStyle(
              color: _stepIndex >= 0 ? Colors.green : MyTheme.medium_grey,
              padding: const EdgeInsets.all(0),
              iconStyle: _stepIndex >= 0
                  ? IconStyle(
                      color: Colors.white, iconData: Icons.check, fontSize: 16)
                  : null,
            ),
            afterLineStyle: _stepIndex >= 1
                ? LineStyle(
                    color: Colors.green,
                    thickness: 5,
                  )
                : LineStyle(
                    color: MyTheme.medium_grey,
                    thickness: 4,
                  ),
          ),
          TimelineTile(
            axis: TimelineAxis.vertical,
            alignment: TimelineAlign.end,
            startChild: Container(
              height: 50,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width:
                        _orderDetails.delivery_status == "confirmed" ? 36 : 30,
                    height:
                        _orderDetails.delivery_status == "confirmed" ? 36 : 30,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: Colors.blue, width: 2),

                      //shape: BoxShape.rectangle,
                    ),
                    child: Icon(
                      Icons.thumb_up_sharp,
                      color: Colors.blue,
                      size: 18,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.0),
                      child: Container(
                          height: 2.0,
                          color: MyTheme.medium_grey_50),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      AppLocalizations.of(context)!
                          .order_details_screen_timeline_tile_confirmed,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: MyTheme.font_grey),
                    ),
                  )
                ],
              ),
            ),
            indicatorStyle: IndicatorStyle(
              color: _stepIndex >= 1 ? Colors.green : MyTheme.medium_grey,
              padding: const EdgeInsets.all(0),
              iconStyle: _stepIndex >= 1
                  ? IconStyle(
                      color: Colors.white, iconData: Icons.check, fontSize: 16)
                  : null,
            ),
            beforeLineStyle: _stepIndex >= 1
                ? LineStyle(
                    color: Colors.green,
                    thickness: 5,
                  )
                : LineStyle(
                    color: MyTheme.medium_grey,
                    thickness: 4,
                  ),
            afterLineStyle: _stepIndex >= 2
                ? LineStyle(
                    color: Colors.green,
                    thickness: 5,
                  )
                : LineStyle(
                    color: MyTheme.medium_grey,
                    thickness: 4,
                  ),
          ),
          TimelineTile(
            axis: TimelineAxis.vertical,
            alignment: TimelineAlign.end,
            startChild: Container(
              height: 50,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width: _orderDetails.delivery_status == "on_delivery"
                        ? 36
                        : 30,
                    height: _orderDetails.delivery_status == "on_delivery"
                        ? 36
                        : 30,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: Colors.amber, width: 2),

                      //shape: BoxShape.rectangle,
                    ),
                    child: Icon(
                      Icons.local_shipping_outlined,
                      color: Colors.amber,
                      size: 18,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.0),
                      child: Container(
                          height: 2.0,
                          color: MyTheme.medium_grey_50),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      AppLocalizations.of(context)!
                          .order_details_screen_timeline_tile_on_delivery,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: MyTheme.font_grey),
                    ),
                  )
                ],
              ),
            ),
            indicatorStyle: IndicatorStyle(
              color: _stepIndex >= 2 ? Colors.green : MyTheme.medium_grey,
              padding: const EdgeInsets.all(0),
              iconStyle: _stepIndex >= 2
                  ? IconStyle(
                      color: Colors.white, iconData: Icons.check, fontSize: 16)
                  : null,
            ),
            beforeLineStyle: _stepIndex >= 2
                ? LineStyle(
                    color: Colors.green,
                    thickness: 5,
                  )
                : LineStyle(
                    color: MyTheme.medium_grey,
                    thickness: 4,
                  ),
            afterLineStyle: _stepIndex >= 3
                ? LineStyle(
                    color: Colors.green,
                    thickness: 5,
                  )
                : LineStyle(
                    color: MyTheme.medium_grey,
                    thickness: 4,
                  ),
          ),
          TimelineTile(
            axis: TimelineAxis.vertical,
            alignment: TimelineAlign.end,
            isLast: true,
            startChild: Container(
              height: 50,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Container(
                    width:
                        _orderDetails.delivery_status == "delivered" ? 36 : 30,
                    height:
                        _orderDetails.delivery_status == "delivered" ? 36 : 30,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(5),
                      border: Border.all(color: Colors.purple, width: 2),

                      //shape: BoxShape.rectangle,
                    ),
                    child: Icon(
                      Icons.done_all,
                      color: Colors.purple,
                      size: 18,
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 16.0),
                      child: Container(
                          height: 2.0,
                          color: MyTheme.medium_grey_50),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: Text(
                      AppLocalizations.of(context)!
                          .order_details_screen_timeline_tile_delivered,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: MyTheme.font_grey),
                    ),
                  )
                ],
              ),
            ),
            indicatorStyle: IndicatorStyle(
              color: _stepIndex >= 3 ? Colors.green : MyTheme.medium_grey,
              padding: const EdgeInsets.all(0),
              iconStyle: _stepIndex >= 3
                  ? IconStyle(
                      color: Colors.white, iconData: Icons.check, fontSize: 16)
                  : null,
            ),
            beforeLineStyle: _stepIndex >= 3
                ? LineStyle(
                    color: Colors.green,
                    thickness: 5,
                  )
                : LineStyle(
                    color: MyTheme.medium_grey,
                    thickness: 4,
                  ),
          ),
        ],
      ),
    );
  }

  Container buildOrderDetailsTopCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10.0,
            spreadRadius: 2.0,
            offset: Offset(0, 4),
          ),
        ],
        border: Border.all(color: MyTheme.medium_grey_50, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _orderDetails.code ?? '',
                  style: TextStyle(
                      color: Colors.black87,
                      fontSize: 16,
                      fontWeight: FontWeight.bold),
                ),
                Text(
                  _orderDetails.date ?? '',
                  style: TextStyle(color: MyTheme.font_grey, fontSize: 13),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14.0),
              child: Divider(color: MyTheme.light_grey, thickness: 1.0),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("Payment Method", style: TextStyle(color: MyTheme.font_grey, fontSize: 12)),
                    SizedBox(height: 4),
                    Text(_orderDetails.payment_type ?? 'N/A', style: TextStyle(color: Colors.black87, fontSize: 14, fontWeight: FontWeight.w600)),
                    SizedBox(height: 16),
                    Text("Shipping Method", style: TextStyle(color: MyTheme.font_grey, fontSize: 12)),
                    SizedBox(height: 4),
                    Text(_orderDetails.shipping_type_string ?? 'N/A', style: TextStyle(color: Colors.black87, fontSize: 14, fontWeight: FontWeight.w600)),
                  ]
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                     Container(
                       padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                       decoration: BoxDecoration(
                         color: _orderDetails.payment_status == "paid" ? Colors.green.withOpacity(0.1) : Colors.red.withOpacity(0.1),
                         borderRadius: BorderRadius.circular(20),
                       ),
                       child: Row(
                         children: [
                           Icon(_orderDetails.payment_status == "paid" ? Icons.check_circle : Icons.error,
                                color: _orderDetails.payment_status == "paid" ? Colors.green : Colors.red, size: 12),
                           SizedBox(width: 4),
                           Text(
                             _orderDetails.payment_status_string ?? '',
                             style: TextStyle(
                                 color: _orderDetails.payment_status == "paid" ? Colors.green : Colors.red,
                                 fontSize: 12,
                                 fontWeight: FontWeight.bold),
                           ),
                         ],
                       ),
                     ),
                     SizedBox(height: 12),
                     Container(
                       padding: EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                       decoration: BoxDecoration(
                         color: Colors.blue.withOpacity(0.1),
                         borderRadius: BorderRadius.circular(20),
                       ),
                       child: Row(
                         children: [
                           Icon(Icons.local_shipping, color: Colors.blue, size: 12),
                           SizedBox(width: 4),
                           Text(
                             _orderDetails.delivery_status_string ?? '',
                             style: TextStyle(
                                 color: Colors.blue,
                                 fontSize: 12,
                                 fontWeight: FontWeight.bold),
                           ),
                         ],
                       ),
                     ),
                  ]
                )
              ]
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14.0),
              child: Divider(color: MyTheme.light_grey, thickness: 1.0),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                 Container(
                   width: (MediaQuery.of(context).size.width - 72.0) / 2,
                   child: Column(
                     crossAxisAlignment: CrossAxisAlignment.start,
                     children: [
                       Text("Shipping Address", style: TextStyle(color: MyTheme.font_grey, fontSize: 12)),
                       SizedBox(height: 6),
                       if (_orderDetails.shipping_address.name != null)
                         Text(_orderDetails.shipping_address.name!, style: TextStyle(color: MyTheme.grey_153, fontSize: 13, height: 1.4)),
                       if (_orderDetails.shipping_address.address != null)
                         Text(_orderDetails.shipping_address.address!, style: TextStyle(color: MyTheme.grey_153, fontSize: 13, height: 1.4)),
                       if (_orderDetails.shipping_address.city != null)
                         Text("${_orderDetails.shipping_address.city}, ${_orderDetails.shipping_address.country ?? ''}", style: TextStyle(color: MyTheme.grey_153, fontSize: 13, height: 1.4)),
                       if (_orderDetails.shipping_address.phone != null)
                         Text("Phone: ${_orderDetails.shipping_address.phone}", style: TextStyle(color: MyTheme.grey_153, fontSize: 13, height: 1.4)),
                     ]
                   )
                 ),
                 Column(
                   crossAxisAlignment: CrossAxisAlignment.end,
                   children: [
                      Text(
                        AppLocalizations.of(context)!.order_details_screen_grand_total,
                        style: TextStyle(color: MyTheme.font_grey, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _orderDetails.grand_total,
                        style: TextStyle(
                            color: MyTheme.accent_color,
                            fontSize: 18,
                            fontWeight: FontWeight.w800),
                      ),
                   ],
                 ),
              ]
            )
          ],
        ),
      ),
    );
  }

  Container buildOrderedProductItemsCard(index) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10.0,
            spreadRadius: 2.0,
            offset: Offset(0, 4),
          ),
        ],
        border: Border.all(color: MyTheme.medium_grey_50, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12.0),
              child: Text(
                _orderedItemList[index].product_name,
                maxLines: 2,
                style: TextStyle(
                  color: Colors.black87,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  height: 1.3,
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Text(
                      _orderedItemList[index].quantity.toString() + " x ",
                      style: TextStyle(
                          color: MyTheme.font_grey,
                          fontSize: 13,
                          fontWeight: FontWeight.w600),
                    ),
                    _orderedItemList[index].variation != "" &&
                            _orderedItemList[index].variation != null
                        ? Text(
                            _orderedItemList[index].variation,
                            style: TextStyle(
                                color: MyTheme.font_grey,
                                fontSize: 13,
                                fontWeight: FontWeight.w600),
                          )
                        : Text(
                            "item",
                            style: TextStyle(
                                color: MyTheme.font_grey,
                                fontSize: 13,
                                fontWeight: FontWeight.w600),
                          ),
                  ],
                ),
                Text(
                  _orderedItemList[index].price,
                  style: TextStyle(
                      color: MyTheme.accent_color,
                      fontSize: 15,
                      fontWeight: FontWeight.w800),
                ),
              ],
            ),
            _orderedItemList[index].refund_section &&
                    _orderedItemList[index].refund_button
                ? InkWell(
                    onTap: () {
                      onTapAskRefund(
                          _orderedItemList[index].id,
                          _orderedItemList[index].product_name,
                          _orderDetails.code);
                    },
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            AppLocalizations.of(context)!
                                .order_details_screen_ask_for_refund,
                            style: TextStyle(
                                color: MyTheme.accent_color,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 2.0),
                            child: Icon(
                              Icons.rotate_left,
                              color: MyTheme.accent_color,
                              size: 14,
                            ),
                          )
                        ],
                      ),
                    ),
                  )
                : Container(),
            _orderedItemList[index].refund_section &&
                    _orderedItemList[index].refund_label != ""
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            AppLocalizations.of(context)!
                                .order_details_screen_refund_status,
                            style: TextStyle(color: MyTheme.font_grey),
                          ),
                          Text(
                            _orderedItemList[index].refund_label,
                            style: TextStyle(
                                color: getRefundRequestLabelColor(
                                    _orderedItemList[index]
                                        .refund_request_status)),
                          ),
                        ],
                      ),
                    ],
                  )
                : Container()
          ],
        ),
      ),
    );
  }

  getRefundRequestLabelColor(status) {
    if (status == 0) {
      return Colors.blue;
    } else if (status == 2) {
      return Colors.orange;
    } else if (status == 1) {
      return Colors.green;
    } else {
      return MyTheme.font_grey;
    }
  }

  buildOrderdProductList() {
    return SingleChildScrollView(
      child: ListView.builder(
        itemCount: _orderedItemList.length,
        scrollDirection: Axis.vertical,
        physics: NeverScrollableScrollPhysics(),
        shrinkWrap: true,
        itemBuilder: (context, index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 4.0),
            child: buildOrderedProductItemsCard(index),
          );
        },
      ),
    );
  }

  AppBar buildAppBar(BuildContext context) {
    return AppBar(
      backgroundColor: Colors.white,
      centerTitle: true,
      leading: Builder(
        builder: (context) => IconButton(
            icon: Icon(Icons.arrow_back_ios_new, size: 20, color: MyTheme.dark_grey),
            onPressed: () {
              if (widget.from_notification || widget.go_back == false) {
                Navigator.of(context, rootNavigator: true).push( MaterialPageRoute(builder: (context) {
                  return Main();
                }));
              } else {
                return Navigator.of(context).pop();
              }
            }),
      ),
      title: Text(
        AppLocalizations.of(context)!.order_details_screen_order_details,
        style: TextStyle(fontSize: 16, color: MyTheme.accent_color),
      ),
      elevation: 0.0,
      titleSpacing: 0,
    );
  }

  buildPaymentButtonSection() {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _orderDetails != null && _orderDetails.manually_payable
              ? TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: MyTheme.soft_accent_color,
                  ),
                  child: Text(
                    AppLocalizations.of(context)!
                        .order_details_screen_make_offline_payment,
                    style: TextStyle(color: MyTheme.font_grey),
                  ),
                  onPressed: () {
                    onPressOfflinePaymentButton();
                  },
                )
              : Container(),
        ],
      ),
    );
  }

  Container buildPaymentStatusCheckContainer(String payment_status) {
    return Container(
      height: 16,
      width: 16,
      decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(50.0),
          color: payment_status == "paid" ? Colors.green : Colors.red),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Icon(payment_status == "paid" ? Icons.check : Icons.close,
            color: Colors.white, size: 10),
      ),
    );
  }
}
