import 'package:afriomarkets_cust_app/helpers/price_helper.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';
import 'package:afriomarkets_cust_app/helpers/shimmer_helper.dart';
import 'package:afriomarkets_cust_app/l10n/app_localizations.dart';
import 'package:afriomarkets_cust_app/my_theme.dart';
import 'package:afriomarkets_cust_app/screens/haggle_chat_screen.dart';
import 'package:afriomarkets_cust_app/services/supabase_service.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

/// Live customer Haggle & Stall Messages inbox backed by Supabase `public.haggle_session`.
class MessengerList extends StatefulWidget {
  @override
  _MessengerListState createState() => _MessengerListState();
}

class _MessengerListState extends State<MessengerList> {
  List<Map<String, dynamic>> _sessions = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _fetchSessions();
  }

  Future<void> _fetchSessions() async {
    setState(() => _isLoading = true);
    try {
      final email = user_email.$.trim();
      if (email.isEmpty) {
        if (mounted) {
          setState(() {
            _sessions = [];
            _isLoading = false;
          });
        }
        return;
      }

      final rows = await SupabaseService.client
          .from('haggle_session')
          .select('*')
          .eq('customer_email', email)
          .order('updated_at', ascending: false)
          .limit(50);

      if (mounted) {
        setState(() {
          _sessions = List<Map<String, dynamic>>.from(rows);
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('[MessengerList] Error loading haggle sessions: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'accepted':
        return MyTheme.market_green;
      case 'countered':
        return MyTheme.golden;
      case 'rejected':
        return MyTheme.market_red;
      default:
        return MyTheme.primary(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: app_language_rtl.$ ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            icon: Icon(Icons.arrow_back_ios_new,
                size: 20, color: MyTheme.primaryText(context)),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            AppLocalizations.of(context)!.messenger_list_screen_messages,
            style: TextStyle(
              fontSize: 16,
              color: MyTheme.primaryText(context),
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        body: MyTheme.brandBackground(
          context: context,
          child: RefreshIndicator(
            color: MyTheme.accent_color,
            backgroundColor: MyTheme.surface(context),
            onRefresh: _fetchSessions,
            child: _isLoading
                ? Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: ShimmerHelper()
                        .buildListShimmer(item_count: 6, item_height: 80.0),
                  )
                : _sessions.isEmpty
                    ? ListView(
                        children: [
                          SizedBox(
                            height: MediaQuery.of(context).size.height * 0.6,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24.0),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.handshake_outlined,
                                        size: 56,
                                        color: MyTheme.secondaryText(context)
                                            .withOpacity(0.5)),
                                    const SizedBox(height: 12),
                                    Text(
                                      'No active haggle chats yet',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                        color: MyTheme.primaryText(context),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Tap the chat icon on any product to negotiate a deal directly with the market stall.',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: MyTheme.secondaryText(context),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(16),
                        itemCount: _sessions.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final s = _sessions[index];
                          final status = (s['status'] ?? 'open').toString();
                          final currency = (s['currency_code'] ?? 'NGN')
                              .toString()
                              .toUpperCase();
                          final sym = PriceHelper.getSymbol(currency);
                          final offer = num.tryParse(
                                  (s['current_offer'] ?? s['initial_offer'] ?? 0)
                                      .toString()) ??
                              0;
                          final dealCode = s['deal_code']?.toString();
                          final title =
                              (s['product_title'] ?? 'Product Negotiation')
                                  .toString();

                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () async {
                              await Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => HaggleChatScreen(
                                    sessionId: s['id'].toString(),
                                    productId: s['product_id']?.toString(),
                                    productTitle: title,
                                    storeId: s['store_id']?.toString(),
                                    storeName: 'Afriomarkets Stall',
                                    originalPriceMajor: num.tryParse(
                                                (s['original_price'] ?? 0)
                                                    .toString())
                                            ?.toDouble() ??
                                        0,
                                    currencyCode: currency,
                                  ),
                                ),
                              );
                              _fetchSessions();
                            },
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: MyTheme.surface(context),
                                borderRadius: BorderRadius.circular(14),
                                border:
                                    Border.all(color: MyTheme.border(context)),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: _statusColor(status)
                                        .withOpacity(0.14),
                                    child: Icon(Icons.handshake_outlined,
                                        color: _statusColor(status)),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          title,
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: MyTheme.primaryText(context),
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          'Offer: $sym${NumberFormat('#,##0.##').format(offer)}',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: MyTheme.primary(context),
                                          ),
                                        ),
                                        if (dealCode != null &&
                                            dealCode.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            'Deal Code: $dealCode',
                                            style: const TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF059669),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: _statusColor(status)
                                          .withOpacity(0.14),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      status.toUpperCase(),
                                      style: TextStyle(
                                        color: _statusColor(status),
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
          ),
        ),
      ),
    );
  }
}
