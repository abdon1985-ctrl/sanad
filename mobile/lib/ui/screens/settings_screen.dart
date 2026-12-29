import 'package:material_ui/material_ui.dart';

import '../../services/sanad_client.dart';
import '../theme.dart';

class SettingsScreen extends StatefulWidget {
  final SanadClient client;
  final Map<String, dynamic>? dashboardData;
  final Future<void> Function() onConfigApplied;

  const SettingsScreen({
    super.key,
    required this.client,
    required this.dashboardData,
    required this.onConfigApplied,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late String _mode;
  late TextEditingController _urlCtrl;
  late TextEditingController _keyCtrl;
  bool _busy = false;
  String? _msg;
  bool _err = false;

  @override
  void initState() {
    super.initState();
    _mode = widget.client.config.mode;
    _urlCtrl = TextEditingController(text: widget.client.config.serverUrl);
    _keyCtrl = TextEditingController(text: widget.client.config.apiKey);
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  void _setMsg(String m, {bool err = false}) {
    if (!mounted) return;
    setState(() {
      _msg = m;
      _err = err;
    });
  }

  Future<void> _testHealth() async {
    setState(() => _busy = true);
    try {
      final res = await widget.client.testRemoteHealth(_urlCtrl.text, _keyCtrl.text);
      _setMsg('تم الاتصال بالخادم بنجاح: ${res['engine']} (${res['mode']})');
    } catch (e) {
      _setMsg('فشل الاتصال: $e', err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await widget.client.saveConfig(
        SanadConfig(
          mode: _mode,
          serverUrl: _urlCtrl.text.trim(),
          apiKey: _keyCtrl.text.trim(),
        ),
      );
      await widget.onConfigApplied();
      _setMsg('تم حفظ الإعدادات وتبديل وضع التشغيل.');
    } catch (e) {
      _setMsg(e.toString(), err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resetDemo() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('إعادة ضبط البيانات التجريبية؟'),
          content: const Text(
            'سيتم مسح ledger.jsonl و claims.db وإعادة إنشاء تفويض افتراضي جديد موقّع.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(backgroundColor: SanadColors.err),
              child: const Text('إعادة ضبط'),
            ),
          ],
        ),
      ),
    );
    if (confirm != true) return;
    setState(() => _busy = true);
    try {
      await widget.client.resetDemo();
      await widget.onConfigApplied();
      _setMsg('تمت إعادة الضبط وتوقيع تفويض افتراضي جديد.');
    } catch (e) {
      _setMsg(e.toString(), err: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signer = Map<String, dynamic>.from(widget.dashboardData?['signer'] as Map? ?? const {});
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الإعدادات ووضع التشغيل')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_msg != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: _err ? SanadColors.errBg : SanadColors.okBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _err ? SanadColors.err : SanadColors.ok),
                ),
                child: Text(
                  _msg!,
                  style: TextStyle(
                    fontSize: 12.5,
                    color: _err ? SanadColors.err : SanadColors.ok,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'وضع تشغيل محرك Sanad',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'الخيار المعتمد: محرك Python الحقيقي يعمل محلياً داخل التطبيق مع جاهزية الاتصال بخادم FastAPI لاحقاً دون إعادة بناء APK.',
                    style: TextStyle(fontSize: 12, color: SanadColors.muted),
                  ),
                  const SizedBox(height: 10),
                  RadioGroup<String>(
                    groupValue: _mode,
                    onChanged: (v) {
                      if (v != null) setState(() => _mode = v);
                    },
                    child: const Column(
                      children: [
                        RadioListTile<String>(
                          value: 'local',
                          contentPadding: EdgeInsets.zero,
                          title: Text('محلي مدمج على الهاتف (Chaquopy)'),
                          subtitle: Text('يعمل دون إنترنت باستخدام Python + SQLite + ChainedLedger'),
                        ),
                        RadioListTile<String>(
                          value: 'remote',
                          contentPadding: EdgeInsets.zero,
                          title: Text('خادم Sanad بعيد (FastAPI)'),
                          subtitle: Text('يتصل عبر HTTP/HTTPS مع Bearer Token'),
                        ),
                      ],
                    ),
                  ),
                  if (_mode == 'remote') ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _urlCtrl,
                      decoration: const InputDecoration(
                        labelText: 'رابط خادم FastAPI',
                        hintText: 'https://sanad.example.com',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _keyCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(labelText: 'Bearer Token (SANAD_API_KEY)'),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _testHealth,
                        icon: const Icon(Icons.wifi_tethering_rounded),
                        label: const Text('اختبار الاتصال (/health)'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _busy ? null : _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: SanadColors.navy,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      child: const Text('حفظ وتطبيق الوضع'),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'معلومات المحرك والمفاتيح',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  _infoRow('نسخة Python', widget.dashboardData?['python_version']?.toString() ?? '—'),
                  _infoRow('الموقّع (Ed25519)', signer['name']?.toString() ?? '—'),
                  _infoRow('المفتاح العام', shortHash(signer['public_key_b64']?.toString())),
                  _infoRow('تخزين المفتاح الخاص', 'التخزين الداخلي للتطبيق (0600)'),
                  _infoRow('مجلد البيانات', widget.dashboardData?['data_dir']?.toString() ?? '—'),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: SanadColors.warnBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: SanadColors.warn.withValues(alpha: 0.4)),
                    ),
                    child: const Text(
                      'ملاحظة أمان صادقة: المفتاح الخاص يُحفظ في ملف داخلي محمي داخل مساحة التطبيق ولا يلمس السجل أبداً، لكنه ليس مربوطاً بـ Android Keystore بعد.',
                      style: TextStyle(fontSize: 11.5, color: SanadColors.warn),
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            SectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('إدارة البيانات', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _busy ? null : _resetDemo,
                      icon: const Icon(Icons.restart_alt_rounded, color: SanadColors.err),
                      label: const Text('إعادة ضبط السجل التجريبي', style: TextStyle(color: SanadColors.err)),
                      style: OutlinedButton.styleFrom(side: const BorderSide(color: SanadColors.err)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _infoRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(k, style: const TextStyle(fontSize: 12, color: SanadColors.muted)),
          ),
          Expanded(
            child: Text(
              v,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
