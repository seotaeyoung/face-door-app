import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api.dart';

/// 현관 탭: 실시간 화면, 상태, PIN 문 열기
class DoorPage extends StatefulWidget {
  final bool active;
  const DoorPage({super.key, required this.active});
  @override
  State<DoorPage> createState() => _DoorPageState();
}

class _DoorPageState extends State<DoorPage> {
  Uint8List? frame;
  Map<String, dynamic>? status;
  String? error;
  Timer? liveTimer, statusTimer;
  bool fetching = false, opening = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant DoorPage old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  void _sync() {
    liveTimer?.cancel();
    statusTimer?.cancel();
    if (!widget.active || !Api.instance.configured) return;
    _loadStatus();
    liveTimer = Timer.periodic(const Duration(milliseconds: 700), (_) => _loadFrame());
    statusTimer = Timer.periodic(const Duration(seconds: 10), (_) => _loadStatus());
  }

  @override
  void dispose() {
    liveTimer?.cancel();
    statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadFrame() async {
    if (fetching) return;
    fetching = true;
    try {
      final b = await Api.instance.getBytes('/api/live.jpg');
      if (mounted) setState(() { frame = b; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      fetching = false;
    }
  }

  Future<void> _loadStatus() async {
    try {
      final s = await Api.instance.getJson('/api/status');
      if (mounted) setState(() => status = Map<String, dynamic>.from(s));
    } catch (_) {}
  }

  Future<void> _open() async {
    final pin = await showDialog<String>(context: context, builder: (_) => const PinDialog());
    if (pin == null || pin.isEmpty) return;
    setState(() => opening = true);
    try {
      final r = await Api.instance.post('/api/door/open', {'pin': pin});
      _snack(r['message'] ?? '문을 열었어요.');
    } catch (e) {
      _snack(friendlyError(e));
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    if (!Api.instance.configured) {
      return const Center(child: Text('설정 탭에서 서버 주소와 토큰을 먼저 입력해 주세요.'));
    }
    final s = status;
    return RefreshIndicator(
      onRefresh: () async { await _loadStatus(); await _loadFrame(); },
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('우리집 현관', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Container(
                color: Colors.black,
                child: frame != null
                    ? Image.memory(frame!, gaplessPlayback: true, fit: BoxFit.contain)
                    : Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(error ?? '카메라 화면 불러오는 중…',
                              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                        ),
                      ),
              ),
            ),
          ),
          if (error != null && frame != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(error!, style: TextStyle(color: cs.error, fontSize: 12)),
            ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _chip('얼굴 인식', s?['recognizer']),
            _chip('카메라', s?['camera_ok']),
            _chip('도어 신호(NodeMCU)', s?['nodemcu']),
          ]),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _stat('오늘 열림', '${s?['opens_today'] ?? '-'}회')),
            const SizedBox(width: 12),
            Expanded(child: _stat('지정 기다리는 방문자', '${s?['visitors_pending'] ?? '-'}명')),
          ]),
          if (s?['rebuilding'] == true)
            const Padding(padding: EdgeInsets.only(top: 12), child: LinearProgressIndicator()),
          const SizedBox(height: 24),
          SizedBox(
            height: 64,
            child: FilledButton.icon(
              onPressed: opening ? null : _open,
              icon: opening
                  ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Icon(Icons.lock_open_rounded, size: 28),
              label: const Text('문 열기', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
            ),
          ),
          const SizedBox(height: 8),
          Text('PIN을 입력해야 열려요. 5번 틀리면 10분 동안 잠겨요.',
              textAlign: TextAlign.center, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
        ],
      ),
    );
  }

  Widget _chip(String label, dynamic ok) {
    final cs = Theme.of(context).colorScheme;
    final (icon, color, text) = switch (ok) {
      true => (Icons.check_circle, Colors.green.shade600, '정상'),
      false => (Icons.error, cs.error, '문제'),
      _ => (Icons.help_outline, cs.outline, '확인 중'),
    };
    return Chip(
      avatar: Icon(icon, color: color, size: 18),
      label: Text('$label · $text'),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _stat(String label, String value) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class PinDialog extends StatefulWidget {
  const PinDialog({super.key});
  @override
  State<PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<PinDialog> {
  final c = TextEditingController();
  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('PIN 입력'),
      content: TextField(
        controller: c,
        autofocus: true,
        obscureText: true,
        keyboardType: TextInputType.number,
        maxLength: 8,
        decoration: const InputDecoration(hintText: '숫자 4~8자리'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(context, c.text), child: const Text('열기')),
      ],
    );
  }
}
