import 'dart:io';

import 'package:chewie/chewie.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../theme/app_theme.dart';

/// مشغّل الفيديو المحلي بنفس أسلوب Osaid File.
class VideoPlayerScreen extends StatefulWidget {
  final String title;
  final String? localFilePath;
  final String? networkUrl;

  const VideoPlayerScreen({
    super.key,
    required this.title,
    this.localFilePath,
    this.networkUrl,
  }) : assert(localFilePath != null || networkUrl != null,
            'يلزم مسار ملف محلي أو رابط شبكة للمعاينة');

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      final VideoPlayerController controller;
      if (widget.networkUrl != null && widget.networkUrl!.isNotEmpty) {
        controller =
            VideoPlayerController.networkUrl(Uri.parse(widget.networkUrl!));
      } else {
        final file = File(widget.localFilePath!);
        if (!await file.exists()) {
          setState(() => _error = 'الملف غير موجود.');
          return;
        }
        controller = VideoPlayerController.file(file);
      }
      await controller.initialize();
      final chewie = ChewieController(
        videoPlayerController: controller,
        autoPlay: true,
        looping: false,
        allowFullScreen: true,
        allowMuting: true,
        aspectRatio: controller.value.aspectRatio == 0
            ? 16 / 9
            : controller.value.aspectRatio,
        materialProgressColors: ChewieProgressColors(
          playedColor: AppTheme.accentCyan,
          handleColor: AppTheme.accentCyan,
          backgroundColor: Colors.white24,
          bufferedColor: Colors.white38,
        ),
      );
      if (!mounted) {
        await controller.dispose();
        chewie.dispose();
        return;
      }
      setState(() {
        _videoController = controller;
        _chewieController = chewie;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذر تشغيل هذا الفيديو على الآيفون.');
      }
    }
  }

  @override
  void dispose() {
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.title,
            maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: _error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70),
                ),
              )
            : _chewieController != null
                ? AspectRatio(
                    aspectRatio: _chewieController!.aspectRatio ?? 16 / 9,
                    child: Chewie(controller: _chewieController!),
                  )
                : const CircularProgressIndicator(color: AppTheme.accentCyan),
      ),
    );
  }
}
