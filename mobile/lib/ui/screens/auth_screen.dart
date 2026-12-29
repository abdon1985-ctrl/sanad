import 'package:material_ui/material_ui.dart';

import '../../services/sanad_client.dart';
import '../theme.dart';

class AuthScreen extends StatefulWidget {
  final SanadClient client;
  final Future<void> Function() onChanged;

  const AuthScreen({
    super.key,
    required this.client,
    required this.onChanged,
  });

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _limitCtrl = TextEditingController();
  final _budgetCtrl = TextEditingController();
  final _currencyCtrl = TextEditingController();
  final _blockedCtrl = TextEditingController();
  final _approverCtrl = TextEditingController(text: 'mobile_owner');

  Map<String, dynamic>? _preAuth;
  List<Map<String, dynamic>> _pending = [];
  bool _loading = true;
  bool _busy = false;
  String? _statusMsg;
  bool _statusErr = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _limitCtrl.dispose();
    _budgetCtrl.dispose();
    _currencyCtrl.dispose();
    _blockedCtrl.dispose();
    _approverCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final pre = await widget.client.getPreAuth();
      final pend = await widget.client.pendingApprovals();
      final terms = Map<String, dynamic>.from(pre['terms'] as Map? ?? const {});
      _limitCtrl.text = (((terms['auto_limit_minor'] as num?) ?? 5000) / 100).toStringAsFixed(0);
      _budgetCtrl.text = (((terms['daily_budget_minor'] as num?) ?? 20000) / 100).toStringAsFixed(0);
      _currencyCtrl.text = (terms['currency'] as String?) ?? 'USD';
      _blockedCtrl.text = ((terms['blocked_categories'] as List?) ?? const []).join(', ');
      if (pre['approver'] is String && (pre['approver'] as String).isNotEmpty) {
        _approverCtrl.text = pre['approver'] as String;
      }
      if (!mounted) return;
      setState(() {
        _preAuth = pre;
        _pending = ((pend['pending'] as List?) ?? const [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      });
    } catch (e) {
      _setStatus(e.toString(), isErr: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _setStatus(String msg, {bool isErr = false}) {
    if (!mounted) return;
    setState(() {
      _statusMsg = msg;
      _statusErr = isErr;
    });
  }

  Future<void> _saveTerms() async {
    setState(() => _busy = true);
    try {
      final limitMinor = ((double.tryParse(_limitCtrl.text.trim()) ?? 50) * 100).round();
      final budgetMinor = ((double.tryParse(_budgetCtrl.text.trim()) ?? 200) * 100).round();
      final blocked = _blockedCtrl.text
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final res = await widget.client.updatePreAuth(
        autoLimitMinor: limitMinor,
        dailyBudgetMinor: budgetMinor,
        currency: _currencyCtrl.text.trim().toUpperCase(),
        blockedCategories: blocked,
      );
      setState(() => _preAuth = res);
      _setStatus('تم حفظ pre_auth.json. إن كان موقّعاً سابقاً سيتطلب إعادة توقيع (EXP-004).');
      await widget.onChanged();
    } catch (e) {
      _setStatus(e.toString(), isErr: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sign() async {
    setState(() => _busy = true);
    try {
      await _saveTermsSilent();
      final res = await widget.client.signPreAuth(approver: _approverCtrl.text.trim());
      setState(() => _preAuth = Map<String, dynamic>.from(res['pre_auth'] as Map));
      _setStatus('تم توقيع التفويض وتثبيت بصمة الوثيقة في السجل.');
      await widget.onChanged();
    } catch (e) {
      _setStatus(e.toString(), isErr: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveTermsSilent() async {
    final limitMinor = ((double.tryParse(_limitCtrl.text.trim()) ?? 50) * 100).round();
    final budgetMinor = ((double.tryParse(_budgetCtrl.text.trim()) ?? 200) * 100).round();
    final blocked = _blockedCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    await widget.client.updatePreAuth(
      autoLimitMinor: limitMinor,
      dailyBudgetMinor: budgetMinor,
      currency: _currencyCtrl.text.trim().toUpperCase(),
      blockedCategories: blocked,
    );
  }

  Future<void> _tamper() async {
    setState(() => _busy = true);
    try {
      final res = await widget.client.tamperPreAuth();
      setState(() => _preAuth = res);
      final terms = Map<String, dynamic>.from(res['terms'] as Map? ?? const {});
      _limitCtrl.text = (((terms['auto_limit_minor'] as num?) ?? 0) / 100).toStringAsFixed(0);
      _setStatus(
        'تم تعديل auto_limit_minor على القرص بدون إعادة توقيع! ستُرفض كل العمليات بخطأ PRE_AUTH_HASH_MISMATCH.',
        isErr: true,
      );
      await widget.onChanged();
    } catch (e) {
      _setStatus(e.toString(), isErr: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runExisting(Map<String, dynamic> ap, {bool tamperAmount = false}) async {
    setState(() => _busy = true);
    try {
      final origAmt = (ap['amount_minor'] as num).toInt();
      final res = await widget.client.executeExisting(
        approvalId: ap['approval_id'] as String,
        item: ap['item'] as String,
        amountMinor: tamperAmount ? origAmt + 5000 : origAmt,
        currency: ap['currency'] as String,
      );
      _setStatus(
        '${res['state']}: ${res['detail'] ?? ''}',
        isErr: res['ok'] != true,
      );
      await _load();
      await widget.onChanged();
    } catch (e) {
      _setStatus(e.toString(), isErr: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final status = (_preAuth?['status'] as String?) ?? 'UNSIGNED';
    final signedHash = (_preAuth?['signed_hash'] as String?) ?? '—';
    final currentHash = (_preAuth?['current_hash'] as String?) ?? '—';
    final preAuthId = (_preAuth?['pre_auth_id'] as String?) ?? '—';

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_statusMsg != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _statusErr ? SanadColors.errBg : SanadColors.okBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _statusErr ? SanadColors.err : SanadColors.ok),
              ),
              child: Text(
                _statusMsg!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: _statusErr ? SanadColors.err : SanadColors.ok,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],

          // Hash status card
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'حالة وثيقة التفويض',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    SanadStamp(status),
                  ],
                ),
                const SizedBox(height: 10),
                _HashLine('المعرّف', preAuthId),
                _HashLine('البصمة الموقّعة', signedHash),
                _HashLine('البصمة الحالية', currentHash),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Pre-auth editor
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'حدود التفويض (pre_auth.json)',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _limitCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'الحد التلقائي للعملية'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _budgetCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'الميزانية اليومية'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _currencyCtrl,
                        decoration: const InputDecoration(labelText: 'العملة'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _approverCtrl,
                        decoration: const InputDecoration(labelText: 'اسم الموقّع'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _blockedCtrl,
                  decoration: const InputDecoration(
                    labelText: 'الفئات المحظورة (مفصولة بفاصلة)',
                    hintText: 'investment, cash_advance',
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _sign,
                    icon: const Icon(Icons.draw_rounded),
                    label: const Text('حفظ وتوقيع التفويض (فعل بشري صريح)'),
                    style: FilledButton.styleFrom(
                      backgroundColor: SanadColors.navy,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : _saveTerms,
                        child: const Text('حفظ بدون توقيع'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _tamper,
                        icon: const Icon(Icons.warning_amber_rounded, size: 18, color: SanadColors.err),
                        label: const Text('محاكاة تلاعب', style: TextStyle(color: SanadColors.err)),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: SanadColors.err),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // Pending approvals
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'موافقات معلّقة (${_pending.length})',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                const Text(
                  'تتيح لك اختبار تنفيذ الموافقة السليمة أو اختبار تعديل المبلغ بعد الموافقة (EXP-014).',
                  style: TextStyle(fontSize: 12, color: SanadColors.muted),
                ),
                const SizedBox(height: 10),
                if (_pending.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'لا توجد موافقات معلّقة حالياً. استخدم «اشتقاق موافقة فقط» من تبويب التنفيذ.',
                        style: TextStyle(fontSize: 12.5, color: SanadColors.muted),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  ..._pending.map((ap) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: SanadColors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: SanadColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Text(
                                (ap['approval_id'] as String?) ?? '',
                                style: const TextStyle(fontWeight: FontWeight.w700, fontFamily: 'monospace'),
                              ),
                              const Spacer(),
                              Text(
                                formatMinor(ap['amount_minor'] as num?, ap['currency'] as String?),
                                style: const TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'البند: ${ap['item']} · المعتمد: ${ap['approver']}',
                            style: const TextStyle(fontSize: 12, color: SanadColors.muted),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton(
                                  onPressed: _busy ? null : () => _runExisting(ap),
                                  style: FilledButton.styleFrom(backgroundColor: SanadColors.ok),
                                  child: const Text('تنفيذ الموافقة'),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: _busy ? null : () => _runExisting(ap, tamperAmount: true),
                                  style: OutlinedButton.styleFrom(
                                    side: const BorderSide(color: SanadColors.err),
                                  ),
                                  child: const Text('تعديل +50\$ واختبار', style: TextStyle(color: SanadColors.err)),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HashLine extends StatelessWidget {
  final String label;
  final String value;
  const _HashLine(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Row(
        children: [
          SizedBox(
            width: 105,
            child: Text(label, style: const TextStyle(fontSize: 12, color: SanadColors.muted)),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.w600),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
