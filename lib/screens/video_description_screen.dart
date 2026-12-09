import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:afriomarkets_cust_app/custom/afrio_video_player.dart';
import 'package:afriomarkets_cust_app/data_model/product_details_response.dart';
import 'package:afriomarkets_cust_app/helpers/shared_value_helper.dart';

class VideoDescription extends StatefulWidget {
  final String url;
  final List<ProductVideo>? videos;
  final int initialIndex;
  final String? title;

  const VideoDescription({
    Key? key,
    this.url = "",
    this.videos,
    this.initialIndex = 0,
    this.title,
  }) : super(key: key);

  @override
  State<VideoDescription> createState() => _VideoDescriptionState();
}

class _VideoDescriptionState extends State<VideoDescription> {
  late final List<ProductVideo> _playlist;
  late int _activeIndex;
  WebViewController? _webViewController;

  @override
  void initState() {
    super.initState();
    final provided = (widget.videos ?? [])
        .where((v) => (v.bestPlayableUrl ?? '').isNotEmpty)
        .toList();
    if (provided.isNotEmpty) {
      _playlist = provided;
    } else if (widget.url.trim().isNotEmpty) {
      _playlist = [
        ProductVideo(
          playbackUrl: widget.url.trim(),
          title: widget.title ?? 'Product Video',
        ),
      ];
    } else {
      _playlist = [];
    }

    _activeIndex = widget.initialIndex.clamp(
      0,
      _playlist.isEmpty ? 0 : _playlist.length - 1,
    );
    _prepareWebViewIfNeeded();
  }

  bool _isNativePlayable(String url) {
    final lower = url.toLowerCase();
    if (lower.contains('youtube.com') ||
        lower.contains('youtu.be') ||
        lower.contains('vimeo.com')) {
      return false;
    }
    return lower.contains('.mp4') ||
        lower.contains('.m3u8') ||
        lower.contains('.webm') ||
        lower.contains('.mov') ||
        lower.contains('.m4v') ||
        lower.contains('afrio_videos') ||
        lower.contains('cloudflarestream.com') ||
        lower.contains('stream.mux.com');
  }

  void _prepareWebViewIfNeeded() {
    if (_playlist.isEmpty) return;
    final activeUrl = _playlist[_activeIndex].bestPlayableUrl ?? '';
    if (activeUrl.isNotEmpty && !_isNativePlayable(activeUrl)) {
      _webViewController = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..loadRequest(Uri.parse(activeUrl));
    } else {
      _webViewController = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final activeVideo = _playlist.isNotEmpty ? _playlist[_activeIndex] : null;
    final activeUrl = activeVideo?.bestPlayableUrl ?? '';
    final useNative = activeUrl.isNotEmpty && _isNativePlayable(activeUrl);

    return Directionality(
      textDirection: app_language_rtl.$ ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          elevation: 0,
          title: Text(
            activeVideo?.title?.isNotEmpty == true
                ? activeVideo!.title!
                : (widget.title ?? 'Product Video'),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: activeUrl.isEmpty
                    ? const Center(
                        child: Text(
                          'Video is currently unavailable.',
                          style: TextStyle(color: Colors.white70),
                        ),
                      )
                    : useNative
                        ? AfrioVideoPlayer(
                            key: ValueKey(activeUrl),
                            videoUrl: activeUrl,
                            thumbnailUrl: activeVideo?.thumbnailUrl,
                            autoPlay: true,
                          )
                        : _webViewController != null
                            ? WebViewWidget(controller: _webViewController!)
                            : const SizedBox.shrink(),
              ),
              if (_playlist.length > 1)
                Container(
                  height: 76,
                  color: const Color(0xFF101812),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    scrollDirection: Axis.horizontal,
                    itemCount: _playlist.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (context, idx) {
                      final item = _playlist[idx];
                      final selected = idx == _activeIndex;
                      return GestureDetector(
                        onTap: () {
                          setState(() {
                            _activeIndex = idx;
                            _prepareWebViewIfNeeded();
                          });
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? const Color(0xFF344F16)
                                : Colors.white.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: selected
                                  ? const Color(0xFFE48629)
                                  : Colors.white24,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.play_circle_fill_rounded,
                                color: Color(0xFFF8B55B),
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                item.title?.isNotEmpty == true
                                    ? item.title!
                                    : 'Video ${idx + 1}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
