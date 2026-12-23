import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:pdfx/pdfx.dart';
import 'package:provider/provider.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart'
    hide PlayerState;

import '../../core/theme/app_theme.dart';
import '../../core/widgets/empty_state.dart';
import '../../data/material_repository.dart';
import '../../models/study_material.dart';
import 'downloads_provider.dart';

/// Shows a material inside the app (FR-14): PDFs in a viewer, images with
/// zoom, audio with a player and YouTube in an embedded player. Used by the
/// tutor and the student.
class MaterialViewerScreen extends StatelessWidget {
  const MaterialViewerScreen({super.key, required this.material});

  final StudyMaterial material;

  /// Opens the viewer on top of the current screen.
  static Future<void> open(BuildContext context, StudyMaterial material) {
    final repo = context.read<MaterialRepository>();
    // Students only; the tutor always opens files online.
    final downloads = context.read<DownloadsProvider?>();
    return Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => MultiProvider(
        providers: [
          Provider.value(value: repo),
          ChangeNotifierProvider<DownloadsProvider?>.value(value: downloads),
        ],
        child: MaterialViewerScreen(material: material),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(material.title)),
      body: switch (material.kind) {
        MaterialKind.pdf => _PdfView(material: material),
        MaterialKind.image => _ImageView(material: material),
        MaterialKind.audio => _AudioView(material: material),
        MaterialKind.youtube => _YoutubeView(material: material),
      },
    );
  }
}

/// The file's bytes: the saved copy if there is one, else from the internet.
Future<Uint8List> _loadBytes(BuildContext context, StudyMaterial material) {
  final downloads = context.read<DownloadsProvider?>();
  return downloads?.bytes(material) ??
      context.read<MaterialRepository>().fileBytes(material);
}

class _OpenError extends StatelessWidget {
  const _OpenError({required this.onRetry, this.error});
  final VoidCallback onRetry;
  final Object? error;

  @override
  Widget build(BuildContext context) => error is DownloadNeededException
      ? EmptyState(
          icon: Icons.download_for_offline_outlined,
          title: 'Download needed',
          message: 'You are offline and this file is not saved on your phone. '
              'Connect to the internet to open or download it.',
          actionLabel: 'Try again',
          onAction: onRetry,
        )
      : EmptyState(
          icon: Icons.broken_image_outlined,
          title: 'Could not open this file',
          message: 'Check your internet connection and try again.',
          actionLabel: 'Try again',
          onAction: onRetry,
        );
}

// ---- PDF ----

class _PdfView extends StatefulWidget {
  const _PdfView({required this.material});
  final StudyMaterial material;

  @override
  State<_PdfView> createState() => _PdfViewState();
}

class _PdfViewState extends State<_PdfView> {
  PdfControllerPinch? _controller;
  bool _failed = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _failed = false;
      _controller?.dispose();
      _controller = null;
    });
    try {
      final bytes = await _loadBytes(context, widget.material);
      if (!mounted) return;
      setState(() {
        _controller =
            PdfControllerPinch(document: PdfDocument.openData(bytes));
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _error = e;
      });
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return _OpenError(onRetry: _load, error: _error);
    final controller = _controller;
    if (controller == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return PdfViewPinch(
      controller: controller,
      onDocumentError: (_) {
        if (!mounted) return;
        setState(() {
          _failed = true;
          _error = null;
        });
      },
    );
  }
}

// ---- Image ----

class _ImageView extends StatefulWidget {
  const _ImageView({required this.material});
  final StudyMaterial material;

  @override
  State<_ImageView> createState() => _ImageViewState();
}

class _ImageViewState extends State<_ImageView> {
  late Future<Uint8List> _bytes = _fetch();

  Future<Uint8List> _fetch() => _loadBytes(context, widget.material);

  void _retry() {
    setState(() {
      _bytes = _fetch();
    });
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return _OpenError(onRetry: _retry, error: snap.error);
        }
        return InteractiveViewer(
          maxScale: 5,
          child: Center(
            child: Image.memory(
              snap.data!,
              errorBuilder: (_, _, _) => _OpenError(onRetry: _retry),
            ),
          ),
        );
      },
    );
  }
}

// ---- Audio ----

class _AudioView extends StatefulWidget {
  const _AudioView({required this.material});
  final StudyMaterial material;

  @override
  State<_AudioView> createState() => _AudioViewState();
}

class _AudioViewState extends State<_AudioView> {
  final _player = AudioPlayer();
  bool _ready = false;
  bool _failed = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _failed = false;
      _ready = false;
    });
    try {
      final repo = context.read<MaterialRepository>();
      final saved = await context
          .read<DownloadsProvider?>()
          ?.savedPath(widget.material);
      if (saved != null) {
        await _player.setFilePath(saved);
      } else {
        await _player.setUrl(await repo.fileUrl(widget.material));
      }
      if (mounted) setState(() => _ready = true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _error = e;
      });
    }
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  static String _time(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return _OpenError(onRetry: _load, error: _error);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              color: AppColors.mintSoft,
              borderRadius: BorderRadius.circular(32),
            ),
            child: const Icon(Icons.headphones,
                size: 56, color: AppColors.primary),
          ),
          const SizedBox(height: 20),
          Text(widget.material.title,
              textAlign: TextAlign.center,
              style: text.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700, color: AppColors.textDark)),
          const SizedBox(height: 24),
          if (!_ready)
            const CircularProgressIndicator()
          else ...[
            StreamBuilder<Duration>(
              stream: _player.positionStream,
              builder: (context, snap) {
                final total = _player.duration ?? Duration.zero;
                final pos = snap.data ?? Duration.zero;
                final max = total.inMilliseconds.toDouble();
                return Column(
                  children: [
                    Slider(
                      value: max <= 0
                          ? 0
                          : pos.inMilliseconds.clamp(0, max).toDouble(),
                      max: max <= 0 ? 1 : max,
                      onChanged: max <= 0
                          ? null
                          : (v) => _player
                              .seek(Duration(milliseconds: v.round())),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [Text(_time(pos)), Text(_time(total))],
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            StreamBuilder<PlayerState>(
              stream: _player.playerStateStream,
              builder: (context, snap) {
                final state = snap.data;
                final done =
                    state?.processingState == ProcessingState.completed;
                final playing = (state?.playing ?? false) && !done;
                return IconButton.filled(
                  iconSize: 40,
                  tooltip: playing ? 'Pause' : 'Play',
                  icon: Icon(playing ? Icons.pause : Icons.play_arrow),
                  onPressed: () async {
                    if (playing) {
                      await _player.pause();
                    } else {
                      if (done) await _player.seek(Duration.zero);
                      await _player.play();
                    }
                  },
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

// ---- YouTube ----

class _YoutubeView extends StatefulWidget {
  const _YoutubeView({required this.material});
  final StudyMaterial material;

  @override
  State<_YoutubeView> createState() => _YoutubeViewState();
}

class _YoutubeViewState extends State<_YoutubeView> {
  YoutubePlayerController? _controller;

  @override
  void initState() {
    super.initState();
    final id = widget.material.youtubeId;
    if (id != null) {
      _controller = YoutubePlayerController.fromVideoId(
        videoId: id,
        params: const YoutubePlayerParams(
          showFullscreenButton: true,
          strictRelatedVideos: true,
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      return const EmptyState(
        icon: Icons.link_off,
        title: 'This YouTube link does not work',
      );
    }
    return ListView(
      children: [
        YoutubePlayer(controller: controller),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            widget.material.title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700, color: AppColors.textDark),
          ),
        ),
      ],
    );
  }
}
