import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';

/// 방문자 탭: Unknown으로 찍힌 사람을 가족/새 사람/계속 Unknown/삭제로 지정
class VisitorsPage extends StatefulWidget {
  final bool active;
  const VisitorsPage({super.key, required this.active});
  @override
  State<VisitorsPage> createState() => _VisitorsPageState();
}

class _VisitorsPageState extends State<VisitorsPage> {
  List<dynamic> items = [];
  List<String> family = [];
  String? error;
  bool loading = false;
  int version = 0; // 카드 이미지 새로고침용

  @override
  void initState() {
    super.initState();
    if (widget.active) _load();
  }

  @override
  void didUpdateWidget(covariant VisitorsPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) _load();
  }

  Future<void> _load() async {
    if (!Api.instance.configured) return;
    setState(() => loading = true);
    try {
      final v = await Api.instance.getJson('/api/visitors');
      final s = await Api.instance.getJson('/api/status');
      if (mounted) {
        setState(() {
          items = v as List;
          family = List<String>.from(s['family'] ?? []);
          error = null;
          version++;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _act(String id, String action, [String? name]) async {
    try {
      final r = name != null
          ? await Api.instance.post('/api/visitors/$id/assign', {'name': name})
          : await Api.instance.post('/api/visitors/$id/$action');
      _snack(r['message'] ?? '처리했어요.');
      await _load();
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<bool> _confirm(String title, String body) async {
    final r = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('확인')),
        ],
      ),
    );
    return r == true;
  }

  Future<void> _assignFamily(String id) async {
    final name = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('누구인가요?', style: TextStyle(fontWeight: FontWeight.w700))),
          for (final n in family)
            ListTile(
              leading: CircleAvatar(child: ClipOval(child: AuthImage('/api/family/$n/thumb.jpg', fit: BoxFit.cover))),
              title: Text(n),
              onTap: () => Navigator.pop(context, n),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (name == null) return;
    if (await _confirm('$name(으)로 지정', '이 사진들이 $name의 기준 사진에 추가돼요. 안경·밤 모습 등이면 다음부터 더 잘 열려요.')) {
      await _act(id, 'assign', name);
    }
  }

  Future<void> _assignNew(String id) async {
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('새 사람으로 등록'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: c,
            autofocus: true,
            decoration: const InputDecoration(labelText: '영문 이름', hintText: '예: minsu, grandma'),
          ),
          const SizedBox(height: 12),
          const Text('등록하면 이 사람이 올 때 문이 열려요.', style: TextStyle(fontWeight: FontWeight.w600)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(context, c.text.trim().toLowerCase()), child: const Text('등록')),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    if (!RegExp(r'^[a-z][a-z0-9_]{1,19}$').hasMatch(name)) {
      _snack('영문 소문자로 시작하는 2~20자 이름만 돼요 (숫자, _ 가능).');
      return;
    }
    if (await _confirm('정말 등록할까요?', '$name 이(가) 현관에 오면 문이 열리게 돼요.')) {
      await _act(id, 'assign', name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(children: [
            Text('방문자', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const Spacer(),
            if (loading) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
            IconButton(onPressed: _load, icon: const Icon(Icons.refresh)),
          ]),
          Text('Unknown으로 찍힌 사람을 사람별로 묶었어요. 지정하지 않은 사진은 14일 뒤 지워져요.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 12),
          if (error != null) Padding(padding: const EdgeInsets.all(16), child: Text(error!, textAlign: TextAlign.center)),
          if (error == null && items.isEmpty && !loading)
            const Padding(padding: EdgeInsets.all(32), child: Text('지정할 방문자가 없어요.', textAlign: TextAlign.center)),
          for (final raw in items) _card(Map<String, dynamic>.from(raw)),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> v) {
    final id = v['id'].toString();
    final path = '/api/visitors/$id/card.jpg?v=$version';
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(
          onTap: () => showPhoto(context, path),
          child: AspectRatio(aspectRatio: 640 / 488, child: AuthImage(path, fit: BoxFit.cover)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text('방문자 #$id · ${v['count']}번 찍힘', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text('${(v['first'] as String).substring(5, 16)} ~ ${(v['last'] as String).substring(5, 16)}'),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (family.isNotEmpty)
              FilledButton.tonalIcon(onPressed: () => _assignFamily(id), icon: const Icon(Icons.family_restroom), label: const Text('가족이에요')),
            OutlinedButton.icon(onPressed: () => _assignNew(id), icon: const Icon(Icons.person_add_alt), label: const Text('새 사람')),
            OutlinedButton.icon(
              onPressed: () async {
                if (await _confirm('계속 Unknown', '문을 열지 않고, 같은 사람이 와도 다시 묻지 않아요.')) _act(id, 'deny');
              },
              icon: const Icon(Icons.block),
              label: const Text('계속 Unknown'),
            ),
            TextButton.icon(onPressed: () => _act(id, 'delete'), icon: const Icon(Icons.delete_outline), label: const Text('삭제')),
          ]),
        ),
      ]),
    );
  }
}
