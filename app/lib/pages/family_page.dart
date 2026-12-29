import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';

/// 가족 한 명의 등록 사진(직접 등록 / 자동 학습)을 보고, 잘못된 사진은 지우는 화면
class FamilyPage extends StatefulWidget {
  final String name;
  const FamilyPage({super.key, required this.name});
  @override
  State<FamilyPage> createState() => _FamilyPageState();
}

class _FamilyPageState extends State<FamilyPage> {
  List<Map<String, dynamic>> photos = [];
  int manual = 0, auto = 0;
  bool loading = true;
  String? error;
  int version = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => loading = true);
    try {
      final r = await Api.instance.getJson('/api/family/${widget.name}/photos');
      if (!mounted) return;
      setState(() {
        photos = List<Map<String, dynamic>>.from((r['photos'] as List).map((e) => Map<String, dynamic>.from(e)));
        manual = r['manual'] ?? 0;
        auto = r['auto'] ?? 0;
        error = null;
        version++;
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  String _path(Map<String, dynamic> p) => '/api/family/${widget.name}/photo/${p['kind']}/${p['file']}';

  String _label(Map<String, dynamic> p) {
    if (p['kind'] == 'auto') return '자동 학습';
    return p['from_visitor'] == true ? '방문자 지정' : '직접 등록';
  }

  Future<void> _open(Map<String, dynamic> p) async {
    final score = p['score'];
    final del = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        contentPadding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: AspectRatio(aspectRatio: 1, child: AuthImage(_path(p), fit: BoxFit.cover)),
          ),
          const SizedBox(height: 12),
          Text(_label(p), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          if ((p['time'] as String).isNotEmpty) Text((p['time'] as String).substring(0, 16)),
          if (score != null)
            Text('직접 등록 사진과 비슷한 정도: ${(score as num).toStringAsFixed(2)}',
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          const SizedBox(height: 4),
          Text('본인이 아니거나 너무 흐린 사진이면 지워 주세요. 잘못된 사진이 있으면 다른 사람에게 문이 열릴 수 있어요.',
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ]),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.delete_outline),
            label: const Text('이 사진 지우기'),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
          ),
          FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('닫기')),
        ],
      ),
    );
    if (del != true || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('사진을 지울까요?'),
        content: Text('${widget.name}의 ${_label(p)} 사진 1장을 지워요. 되돌릴 수 없어요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('지우기')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final r = await Api.instance.post('${_path(p)}/delete');
      _snack(r['message'] ?? '지웠어요.');
      await _load();
    } catch (e) {
      _snack(friendlyError(e));
    }
  }

  void _snack(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Widget _grid(List<Map<String, dynamic>> items) {
    final cs = Theme.of(context).colorScheme;
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 110, mainAxisSpacing: 8, crossAxisSpacing: 8),
      itemCount: items.length,
      itemBuilder: (_, i) {
        final p = items[i];
        final score = p['score'];
        final low = score != null && (score as num) < 0.4;
        return GestureDetector(
          onTap: () => _open(p),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Stack(fit: StackFit.expand, children: [
              AuthImage('${_path(p)}?v=$version', fit: BoxFit.cover),
              if (score != null)
                Positioned(
                  left: 4, bottom: 4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: low ? cs.error : Colors.black.withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text((score).toStringAsFixed(2), style: const TextStyle(color: Colors.white, fontSize: 11)),
                  ),
                ),
              if (p['from_visitor'] == true)
                const Positioned(right: 4, top: 4, child: Icon(Icons.person_search, size: 16, color: Colors.white)),
            ]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final man = photos.where((p) => p['kind'] == 'manual').toList();
    final aut = photos.where((p) => p['kind'] == 'auto').toList().reversed.toList(); // 최신 먼저
    return Scaffold(
      appBar: AppBar(title: Text(widget.name), actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))]),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          if (loading && photos.isEmpty) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
          if (error != null) Padding(padding: const EdgeInsets.all(16), child: Text(error!, textAlign: TextAlign.center)),
          Text('사진의 숫자는 직접 등록 사진과 비슷한 정도예요. 0.40 미만은 빨간색으로 표시돼요. 사진을 누르면 크게 보고 지울 수 있어요.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13)),
          const SizedBox(height: 16),
          Text('자동 학습  $auto장', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (aut.isEmpty && !loading) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('아직 자동으로 모은 사진이 없어요.')),
          _grid(aut),
          const SizedBox(height: 24),
          Text('직접 등록  $manual장', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          _grid(man),
          const SizedBox(height: 24),
        ]),
      ),
    );
  }
}
