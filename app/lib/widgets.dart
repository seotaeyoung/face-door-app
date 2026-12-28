import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'api.dart';

/// 토큰 헤더가 필요한 서버 이미지
class AuthImage extends StatefulWidget {
  final String path;
  final BoxFit fit;
  const AuthImage(this.path, {super.key, this.fit = BoxFit.contain});
  @override
  State<AuthImage> createState() => _AuthImageState();
}

class _AuthImageState extends State<AuthImage> {
  static final Map<String, Uint8List> _cache = {};
  Uint8List? bytes;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant AuthImage old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _load();
  }

  Future<void> _load() async {
    final c = _cache[widget.path];
    if (c != null) {
      setState(() => bytes = c);
      return;
    }
    try {
      final b = await Api.instance.getBytes(widget.path);
      if (_cache.length > 80) _cache.remove(_cache.keys.first);
      _cache[widget.path] = b;
      if (mounted) setState(() => bytes = b);
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (bytes != null) return Image.memory(bytes!, fit: widget.fit, gaplessPlayback: true);
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      alignment: Alignment.center,
      child: failed
          ? const Icon(Icons.broken_image_outlined)
          : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
    );
  }
}

void showPhoto(BuildContext context, String path) {
  showDialog(
    context: context,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(12),
      clipBehavior: Clip.antiAlias,
      child: InteractiveViewer(child: AuthImage(path)),
    ),
  );
}
