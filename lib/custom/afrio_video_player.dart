import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

class AfrioVideoPlayer extends StatefulWidget {
  const AfrioVideoPlayer({
    super.key,
    required this.videoUrl,
    this.thumbnailUrl,
    this.autoPlay = true,
    this.looping = false,
  });

  final String videoUrl;
  final String? thumbnailUrl;
  final bool autoPlay;
  final bool looping;

  @override
  State<AfrioVideoPlayer> createState() => _AfrioVideoPlayerState();
}

class _AfrioVideoPlayerState extends State<AfrioVideoPlayer> {
  VideoPlayerController? _controller;
  bool _initialized = false;
  bool _hasError = false;
  bool _isMuted = false;
  bool _showControls = true;

  @override
  void initState() {
    super.initState();
    _initController();
  }

  @override
  void didUpdateWidget(covariant AfrioVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoUrl != widget.videoUrl) {
      _disposeController();
      _initController();
    }
  }

  Future<void> _initController() async {
    setState(() {
      _initialized = false;
      _hasError = false;
    });
    final uri = Uri.tryParse(widget.videoUrl);
    if (uri == null) {
      setState(() => _hasError = true);
      return;
    }

    final controller = VideoPlayerController.networkUrl(uri);
    _controller = controller;
    controller.addListener(_onPlayerTick);

    try {
      await controller.initialize();
      await controller.setLooping(widget.looping);
      if (widget.autoPlay) {
        await controller.play();
      }
      if (mounted) {
        setState(() => _initialized = true);
      }
    } catch (e) {
      debugPrint('AfrioVideoPlayer init error: $e');
      if (mounted) {
        setState(() => _hasError = true);
      }
    }
  }

  void _onPlayerTick() {
    if (!mounted) return;
    if (_controller?.value.hasError == true && !_hasError) {
      setState(() => _hasError = true);
    } else {
      setState(() {});
    }
  }

  void _disposeController() {
    _controller?.removeListener(_onPlayerTick);
    _controller?.dispose();
    _controller = null;
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  String _fmt(Duration d) {
    final total = d.inSeconds;
    final m = (total ~/ 60).toString();
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _togglePlay() {
    final ctrl = _controller;
    if (ctrl == null || !_initialized) return;
    if (ctrl.value.isPlaying) {
      ctrl.pause();
    } else {
      if (ctrl.value.position >= ctrl.value.duration &&
          ctrl.value.duration > Duration.zero) {
        ctrl.seekTo(Duration.zero);
      }
      ctrl.play();
    }
    setState(() => _showControls = true);
  }

  void _toggleMute() {
    final ctrl = _controller;
    if (ctrl == null || !_initialized) return;
    _isMuted = !_isMuted;
    ctrl.setVolume(_isMuted ? 0.0 : 1.0);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;

    if (_hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline_rounded, color: Colors.white70, size: 42),
              const SizedBox(height: 12),
              const Text(
                'Unable to play this video right now.',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _initController,
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                ),
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    return GestureDetector(
      onTap: () => setState(() => _showControls = !_showControls),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (_initialized && ctrl != null)
            Center(
              child: AspectRatio(
                aspectRatio: ctrl.value.aspectRatio > 0 ? ctrl.value.aspectRatio : 16 / 9,
                child: VideoPlayer(ctrl),
              ),
            )
          else ...[
            if (widget.thumbnailUrl != null && widget.thumbnailUrl!.isNotEmpty)
              Positioned.fill(
                child: CachedNetworkImage(
                  imageUrl: widget.thumbnailUrl!,
                  fit: BoxFit.contain,
                ),
              ),
            const CircularProgressIndicator(color: Colors.white),
          ],

          if (_initialized && ctrl != null && (_showControls || !ctrl.value.isPlaying))
            Positioned.fill(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.35),
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.65),
                    ],
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const SizedBox(height: 12),
                    IconButton(
                      iconSize: 64,
                      onPressed: _togglePlay,
                      icon: CircleAvatar(
                        radius: 32,
                        backgroundColor: Colors.black54,
                        child: Icon(
                          ctrl.value.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 38,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                      child: Column(
                        children: [
                          VideoProgressIndicator(
                            ctrl,
                            allowScrubbing: true,
                            colors: const VideoProgressColors(
                              playedColor: Color(0xFFE48629),
                              bufferedColor: Colors.white38,
                              backgroundColor: Colors.white24,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${_fmt(ctrl.value.position)} / ${_fmt(ctrl.value.duration)}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                onPressed: _toggleMute,
                                icon: Icon(
                                  _isMuted
                                      ? Icons.volume_off_rounded
                                      : Icons.volume_up_rounded,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        ],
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
}
