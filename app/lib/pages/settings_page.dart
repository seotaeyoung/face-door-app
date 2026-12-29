import 'package:flutter/material.dart';

import '../api.dart';
import '../main.dart';
import '../widgets.dart';
import 'family_page.dart';

/// 설정 탭: 서버 주소·토큰, 알림 권한, 가족 목록
class SettingsPage extends StatefulWidget {
  final VoidCallback onSaved;
  const SettingsPage({super.key, required this.onSaved});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final url = TextEditingController(text: Api.instance.baseUrl);
  final token = TextEditingController(text: Api.instance.token);
  bool testing = false;
  String? result;
  List<dynamic> family = [];

  @override
  void initState() {
    super.initState();
    _loadFamily();
  }

  Future<void> _loadFamily() async {
    if (!Api.instance.configured) return;
    try {
      final f = await Api.instance.getJson('/api/family');
      if (mounted) setState(() => family = f as List);
    } catch (_) {}
  }

  Future<void> _save() async {
    setState(() { testing = true; result = null; });
    await Api.instance.save(url.text, token.text);
    final err = await Api.instance.test();
    if (!mounted) return;
    setState(() { testing = false; result = err ?? '연결 성공!'; });
    if (err == null) {
      try {
        await native.invokeMethod('requestNotifications');
        await native.invokeMethod('schedule');
      } catch (_) {}
      await _loadFamily();
      widget.onSaved();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text('설정', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        Text('소형 PC 연결', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(controller: url, decoration: const InputDecoration(labelText: '서버 주소', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(
          controller: token,
          obscureText: true,
          decoration: const InputDecoration(labelText: '접속 토큰', border: OutlineInputBorder(),
              helperText: '소형 PC에서 python api.py token 으로 확인'),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: testing ? null : _save,
          child: testing ? const Text('확인 중…') : const Text('저장하고 연결 확인'),
        ),
        if (result != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(result!, style: TextStyle(color: result == '연결 성공!' ? Colors.green.shade700 : cs.error)),
          ),
        const SizedBox(height: 28),
        Text('알림', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        const Text('매일 밤 정해진 시간 이후 Unknown 방문자 요약을 알려 주고, 문 열기 실패 같은 경고는 바로 알려 줘요. '
            '앱이 15분마다 소형 PC를 확인해서, 폰의 Tailscale이 켜져 있어야 해요.'),
        TextButton.icon(
          onPressed: () => native.invokeMethod('requestNotifications').catchError((_) => null),
          icon: const Icon(Icons.notifications_active_outlined),
          label: const Text('알림 권한 허용'),
        ),
        TextButton.icon(
          onPressed: () => native.invokeMethod('checkNow').catchError((_) => null),
          icon: const Icon(Icons.notifications_outlined),
          label: const Text('지금 알림 확인해 보기'),
        ),
        const SizedBox(height: 20),
        Row(children: [
          Text('등록된 가족', style: TextStyle(color: cs.primary, fontWeight: FontWeight.w600)),
          const Spacer(),
          IconButton(onPressed: _loadFamily, icon: const Icon(Icons.refresh)),
        ]),
        for (final raw in family)
          Builder(builder: (_) {
            final f = Map<String, dynamic>.from(raw);
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: ClipOval(child: AuthImage('/api/family/${f['name']}/thumb.jpg', fit: BoxFit.cover))),
              title: Text(f['name']),
              subtitle: Text('직접 등록 ${f['manual']}장 · 자동 학습 ${f['auto']}장'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                await Navigator.push(context, MaterialPageRoute(builder: (_) => FamilyPage(name: f['name'])));
                _loadFamily();
              },
            );
          }),
        const SizedBox(height: 12),
        Text('가족을 누르면 학습된 사진을 볼 수 있어요. 새 가족은 앱의 방문자 탭에서 지정하거나, PC의 face_register.bat으로 등록해요.',
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12)),
      ],
    );
  }
}
