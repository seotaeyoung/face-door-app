import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';

/// 기록 탭: 문 열림·원격 열기·실패·학습·지정 기록
class EventsPage extends StatefulWidget {
  final bool active;
  const EventsPage({super.key, required this.active});
  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> {
  List<dynamic> items = [];
  String? error;
  bool loading = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant EventsPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _load();
  }

  Future<void> _load() async {
    if (!Api.instance.configured) return;
    setState(() => loading = true);
    try {
      final r = await Api.instance.getJson('/api/events?limit=150');
      if (mounted) setState(() { items = r as List; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  (IconData, Color, String) _look(String kind, ColorScheme cs) => switch (kind) {
        'open' => (Icons.door_front_door, Colors.green.shade600, '얼굴 인식으로 열림'),
        'remote' => (Icons.phone_android, cs.primary, '앱에서 열기'),
        'fail' => (Icons.error, cs.error, '실패'),
        'warn' => (Icons.warning_amber, Colors.orange.shade700, '경고'),
        'learn' => (Icons.auto_awesome, Colors.purple.shade400, '학습 수집'),
        'assign' => (Icons.how_to_reg, Colors.teal, '방문자 지정'),
        _ => (Icons.circle, cs.outline, kind),
      };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 8),
        itemCount: items.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(children: [
                Text('기록', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                const Spacer(),
                if (loading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
              ]),
            );
          }
          if (error != null && i == 1 && items.isEmpty) {
            return Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center));
          }
          final e = Map<String, dynamic>.from(items[i - 1]);
          final (icon, color, title) = _look(e['kind'] ?? '', cs);
          final who = e['who'];
          final snap = e['snap'];
          return ListTile(
            leading: CircleAvatar(backgroundColor: color.withValues(alpha: 0.15), child: Icon(icon, color: color)),
            title: Text(who != null ? '$title · $who (${(e['score'] as num).toStringAsFixed(2)})' : title),
            subtitle: Text('${(e['time'] as String).substring(5, 16)}\n${e['text']}', maxLines: 3, overflow: TextOverflow.ellipsis),
            isThreeLine: true,
            trailing: snap != null
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(width: 72, height: 40, child: AuthImage('/api/snap/$snap', fit: BoxFit.cover)),
                  )
                : null,
            onTap: snap != null ? () => showPhoto(context, '/api/snap/$snap') : null,
          );
        },
      ),
    );
  }
}
