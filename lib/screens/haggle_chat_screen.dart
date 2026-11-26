import 'package:afriomarkets_cust_app/custom/toast_component.dart';
import 'package:afriomarkets_cust_app/helpers/price_helper.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:afriomarkets_cust_app/services/medusa_cart_service.dart';
import 'package:afriomarkets_cust_app/services/supabase_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Live Buyer-Vendor Haggle Negotiation Screen backed by Supabase Realtime
/// (`public.haggle_session` & `public.haggle_messages`).
class HaggleChatScreen extends StatefulWidget {
  final String? sessionId;
  final String? productId;
  final String productTitle;
  final String? storeId;
  final String storeName;
  final double originalPriceMajor;
  final String currencyCode;

  const HaggleChatScreen({
    Key? key,
    this.sessionId,
    this.productId,
    required this.productTitle,
    this.storeId,
    required this.storeName,
    required this.originalPriceMajor,
    this.currencyCode = 'NGN',
  }) : super(key: key);

  @override
  State<HaggleChatScreen> createState() => _HaggleChatScreenState();
}

class _HaggleChatScreenState extends State<HaggleChatScreen> {
  SupabaseClient get _supabase => SupabaseService.client;

  Map<String, dynamic>? _session;
  List<Map<String, dynamic>> _messages = [];
  bool _isLoading = true;
  bool _isSending = false;
  final _messageCtrl = TextEditingController();
  final _offerCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  RealtimeChannel? _msgChannel;
  RealtimeChannel? _sessChannel;

  String get _customerEmail => user_email.$.trim();
  String get _customerName =>
      user_name.$.trim().isNotEmpty ? user_name.$.trim() : _customerEmail;
  String get _currencySymbol => PriceHelper.getSymbol(widget.currencyCode);

  @override
  void initState() {
    super.initState();
    if (widget.originalPriceMajor > 0) {
      final suggested = (widget.originalPriceMajor * 0.9).round();
      _offerCtrl.text = suggested.toString();
    }
    _initSession();
  }

  @override
  void dispose() {
    _messageCtrl.dispose();
    _offerCtrl.dispose();
    _scrollCtrl.dispose();
    if (_msgChannel != null) _supabase.removeChannel(_msgChannel!);
    if (_sessChannel != null) _supabase.removeChannel(_sessChannel!);
    super.dispose();
  }

  Future<void> _initSession() async {
    setState(() => _isLoading = true);
    try {
      Map<String, dynamic>? found;
      if (widget.sessionId != null && widget.sessionId!.isNotEmpty) {
        final row = await _supabase
            .from('haggle_session')
            .select('*')
            .eq('id', widget.sessionId!)
            .maybeSingle();
        if (row != null) found = Map<String, dynamic>.from(row);
      } else if (widget.productId != null &&
          widget.productId!.isNotEmpty &&
          _customerEmail.isNotEmpty) {
        final rows = await _supabase
            .from('haggle_session')
            .select('*')
            .eq('product_id', widget.productId!)
            .eq('customer_email', _customerEmail)
            .neq('status', 'rejected')
            .order('created_at', ascending: false)
            .limit(1);
        if (rows.isNotEmpty) {
          found = Map<String, dynamic>.from(rows.first);
        }
      }

      if (mounted) {
        setState(() {
          _session = found;
          _isLoading = false;
        });
      }

      if (found != null) {
        await _loadMessages();
        _subscribeRealtime(found['id'].toString());
      }
    } catch (e) {
      debugPrint('[HaggleChat] init error: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _subscribeRealtime(String sid) {
    _msgChannel = _supabase
        .channel('cust_haggle_msgs_$sid')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'haggle_messages',
          callback: (payload) {
            if (payload.newRecord['session_id']?.toString() == sid) {
              _loadMessages(silent: true);
            }
          },
        )
        .subscribe();

    _sessChannel = _supabase
        .channel('cust_haggle_sess_$sid')
        .onPostgresChanges(
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'haggle_session',
          callback: (payload) {
            if (payload.newRecord['id']?.toString() == sid && mounted) {
              setState(() {
                _session = Map<String, dynamic>.from(payload.newRecord);
              });
            }
          },
        )
        .subscribe();
  }

  Future<void> _loadMessages({bool silent = false}) async {
    final sid = _session?['id'];
    if (sid == null) return;
    if (!silent) setState(() => _isLoading = true);
    try {
      final rows = await _supabase
          .from('haggle_messages')
          .select('*')
          .eq('session_id', sid)
          .order('created_at', ascending: true);
      if (mounted) {
        setState(() {
          _messages = List<Map<String, dynamic>>.from(rows);
          _isLoading = false;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scrollCtrl.hasClients) {
            _scrollCtrl.animateTo(
              _scrollCtrl.position.maxScrollExtent,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _startSessionWithOffer() async {
    final offerVal = num.tryParse(_offerCtrl.text.replaceAll(',', '').trim());
    if (offerVal == null || offerVal <= 0) {
      ToastComponent.showDialog('Please enter a valid offer amount.', context);
      return;
    }

    setState(() => _isSending = true);
    try {
      final inserted = await _supabase
          .from('haggle_session')
          .insert({
            if (widget.productId != null && widget.productId!.isNotEmpty)
              'product_id': widget.productId,
            'product_title': widget.productTitle,
            if (widget.storeId != null && widget.storeId!.isNotEmpty)
              'store_id': widget.storeId,
            'customer_name': _customerName,
            'customer_email': _customerEmail.isNotEmpty
                ? _customerEmail
                : 'buyer_${user_id.$}@afriomarkets.com',
            'original_price': widget.originalPriceMajor,
            'initial_offer': offerVal,
            'current_offer': offerVal,
            'currency_code': widget.currencyCode.toLowerCase(),
            'status': 'open',
          })
          .select()
          .single();

      final sid = inserted['id'].toString();
      final note = _messageCtrl.text.trim().isNotEmpty
          ? _messageCtrl.text.trim()
          : 'Hi ${widget.storeName}, can we do $_currencySymbol${NumberFormat('#,##0.##').format(offerVal)} for ${widget.productTitle}?';

      await _supabase.from('haggle_messages').insert({
        'session_id': sid,
        'sender_role': 'customer',
        'sender_id': _customerEmail.isNotEmpty ? _customerEmail : user_id.$.toString(),
        'message': note,
        'message_type': 'offer',
        'offer_amount': offerVal,
      });

      _messageCtrl.clear();
      if (mounted) {
        setState(() {
          _session = Map<String, dynamic>.from(inserted);
          _isSending = false;
        });
      }
      await _loadMessages();
      _subscribeRealtime(sid);
    } catch (e) {
      if (mounted) {
        setState(() => _isSending = false);
        ToastComponent.showDialog('Could not start negotiation: $e', context);
      }
    }
  }

  Future<void> _sendTextOrOffer({num? offerAmount}) async {
    final sid = _session?['id'];
    if (sid == null) return;
    final text = _messageCtrl.text.trim();
    if (text.isEmpty && offerAmount == null) return;

    setState(() => _isSending = true);
    try {
      if (offerAmount != null) {
        await _supabase.from('haggle_session').update({
          'current_offer': offerAmount,
          'status': 'open',
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', sid);
      }

      await _supabase.from('haggle_messages').insert({
        'session_id': sid,
        'sender_role': 'customer',
        'sender_id': _customerEmail.isNotEmpty ? _customerEmail : user_id.$.toString(),
        'message': text.isNotEmpty
            ? text
            : 'New offer: $_currencySymbol${NumberFormat('#,##0.##').format(offerAmount)}',
        'message_type': offerAmount != null ? 'offer' : 'text',
        if (offerAmount != null) 'offer_amount': offerAmount,
      });

      _messageCtrl.clear();
      await _loadMessages(silent: true);
    } catch (e) {
      if (mounted) {
        ToastComponent.showDialog('Failed to send message: $e', context);
      }
    } finally {
      if (mounted) setState(() => _isSending = false);
    }
  }

  Future<void> _promptNewOffer() async {
    final ctrl = TextEditingController(
      text: (_session?['current_offer'] ?? widget.originalPriceMajor).toString(),
    );
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Propose Counter-Offer'),
        content: TextField(
          controller: ctrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Offer Amount (${widget.currencyCode.toUpperCase()})',
            prefixText: _currencySymbol,
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
                backgroundColor: MyTheme.accent_color,
                foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send Offer'),
          ),
        ],
      ),
    );
    final amt = num.tryParse(ctrl.text.replaceAll(',', '').trim());
    ctrl.dispose();
    if (ok == true && amt != null && amt > 0) {
      await _sendTextOrOffer(offerAmount: amt);
    }
  }

  Future<void> _copyAndApplyDealCode(String dealCode) async {
    await Clipboard.setData(ClipboardData(text: dealCode));
    try {
      final res = await MedusaCartService.applyDiscountCode(dealCode);
      if (mounted) {
        ToastComponent.showDialog(
          res.success
              ? 'Deal Code $dealCode copied & applied to your cart!'
              : 'Deal Code $dealCode copied! Add the item to your cart and paste at checkout.',
          context,
        );
      }
    } catch (_) {
      if (mounted) {
        ToastComponent.showDialog(
          'Deal Code $dealCode copied to clipboard!',
          context,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dealCode = _session?['deal_code']?.toString();
    final status = (_session?['status'] ?? 'new').toString();

    return Scaffold(
      backgroundColor: MyTheme.background(context),
      appBar: AppBar(
        backgroundColor: MyTheme.primary(context),
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Haggle with ${widget.storeName}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              widget.productTitle,
              style: const TextStyle(fontSize: 11, color: Colors.white70),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _session == null
              ? _buildStartOfferView(context)
              : Column(
                  children: [
                    if (dealCode != null && dealCode.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        color: const Color(0xFF059669).withOpacity(0.14),
                        child: Row(
                          children: [
                            const Icon(Icons.confirmation_number_rounded,
                                color: Color(0xFF059669)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Offer Accepted! Deal Code Ready:',
                                    style: TextStyle(
                                        fontSize: 11.5,
                                        color: Color(0xFF059669),
                                        fontWeight: FontWeight.w600),
                                  ),
                                  Text(
                                    dealCode,
                                    style: const TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFF059669)),
                                  ),
                                ],
                              ),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF059669),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => _copyAndApplyDealCode(dealCode),
                              child: const Text('Copy & Apply'),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        color: MyTheme.surface(context),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Current Offer: $_currencySymbol${NumberFormat('#,##0.##').format(num.tryParse((_session?['current_offer'] ?? 0).toString()) ?? 0)}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: MyTheme.primary(context),
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: status == 'rejected'
                                  ? null
                                  : _promptNewOffer,
                              icon: const Icon(Icons.local_offer_outlined,
                                  size: 16),
                              label: const Text('New Offer',
                                  style: TextStyle(fontSize: 12)),
                            ),
                          ],
                        ),
                      ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        controller: _scrollCtrl,
                        padding: const EdgeInsets.all(14),
                        itemCount: _messages.length,
                        itemBuilder: (context, idx) {
                          final m = _messages[idx];
                          final isMe =
                              (m['sender_role'] ?? '').toString() == 'customer';
                          return Align(
                            alignment: isMe
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 10),
                              constraints: BoxConstraints(
                                  maxWidth:
                                      MediaQuery.of(context).size.width * 0.78),
                              decoration: BoxDecoration(
                                color: isMe
                                    ? MyTheme.primary(context)
                                    : MyTheme.surface(context),
                                borderRadius: BorderRadius.circular(14),
                                border: isMe
                                    ? null
                                    : Border.all(
                                        color: MyTheme.border(context)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    (m['message'] ?? '').toString(),
                                    style: TextStyle(
                                      color: isMe
                                          ? Colors.white
                                          : MyTheme.primaryText(context),
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (m['offer_amount'] != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Proposed: $_currencySymbol${NumberFormat('#,##0.##').format(num.tryParse(m['offer_amount'].toString()) ?? 0)}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.bold,
                                        color: isMe
                                            ? MyTheme.golden
                                            : MyTheme.accent_color,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    SafeArea(
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                        color: MyTheme.surface(context),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _messageCtrl,
                                style: TextStyle(
                                    color: MyTheme.primaryText(context)),
                                decoration: InputDecoration(
                                  hintText: 'Message stall owner...',
                                  isDense: true,
                                  border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(24)),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            CircleAvatar(
                              backgroundColor: MyTheme.primary(context),
                              child: IconButton(
                                icon: const Icon(Icons.send_rounded,
                                    color: Colors.white, size: 18),
                                onPressed:
                                    _isSending ? null : () => _sendTextOrOffer(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _buildStartOfferView(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: MyTheme.surface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: MyTheme.border(context)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.productTitle,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: MyTheme.primaryText(context),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Listed Price: $_currencySymbol${NumberFormat('#,##0.##').format(widget.originalPriceMajor)}',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: MyTheme.primary(context),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Make a fair offer directly to ${widget.storeName}. If accepted, you will receive an instant checkout Deal Code.',
                  style: TextStyle(
                      fontSize: 12, color: MyTheme.secondaryText(context)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Your Offer (${widget.currencyCode.toUpperCase()})',
            style: TextStyle(
                fontWeight: FontWeight.bold,
                color: MyTheme.primaryText(context)),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _offerCtrl,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: MyTheme.primaryText(context)),
            decoration: InputDecoration(
              prefixText: '$_currencySymbol ',
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Optional Note to Vendor',
            style: TextStyle(
                fontWeight: FontWeight.bold,
                color: MyTheme.primaryText(context)),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _messageCtrl,
            maxLines: 3,
            style: TextStyle(color: MyTheme.primaryText(context)),
            decoration: InputDecoration(
              hintText: 'e.g. Buying 2 units today, can we meet at this price?',
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: MyTheme.primary(context),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _isSending ? null : _startSessionWithOffer,
              icon: _isSending
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.handshake_outlined),
              label: Text(
                _isSending ? 'Sending Offer...' : 'Send Live Haggle Offer',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
