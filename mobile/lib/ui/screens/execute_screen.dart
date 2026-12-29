import 'package:material_ui/material_ui.dart';

import '../../services/sanad_client.dart';
import '../theme.dart';

class ExecuteScreen extends StatefulWidget {
  final SanadClient client;
  final Future<void> Function() onChanged;

  const ExecuteScreen({
    super.key,
    required this.client,
    required this.onChanged,
  });

  @override
  State<ExecuteScreen> createState() => _ExecuteScreenState();
}

class _ExecuteScreenState extends State<ExecuteScreen> {
  int _mode = 0; // 0: Gateway, 1: Wakeel, 2: Reconcile

  // Gateway fields
  final _itemCtrl = TextEditingController(text: 'coffee');
  final _amtCtrl = TextEditingController(text: '12');
  final _curCtrl = TextEditingController(text: 'USD');
  final _humanCtrl = TextEditingController();
  bool _dropResponse = false;

  // Wakeel fields
  final _wkTextCtrl = TextEditingController(text: 'المنتج وصل تالف ومكسور وأريد استرداد المبلغ');
  final _wkAmtCtrl = TextEditingController(text: '25');
  final _wkAgeCtrl = TextEditingController(text: '5');
  final _wkApproverCtrl = TextEditingController();
  String _wkChargeStatus = 'succeeded';

  // Shared state
  bool _busy = false;
  Map<String, dynamic>? _lastResult;
  Map<String, dynamic>? _claimsInfo;

  @override
  void initState() {
    super.initState();
    _loadClaims();
  }

  @override
  void dispose() {
    _itemCtrl.dispose();
    _amtCtrl.dispose();
    _curCtrl.dispose();
    _humanCtrl.dispose();
    _wkTextCtrl.dispose();
    _wkAmtCtrl.dispose();
    _wkAgeCtrl.dispose();
    _wkApproverCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadClaims() async {
    try {
      final dash = await widget.client.dashboard();
      if (!mounted) return;
      setState(() {
        _claimsInfo = Map<String, dynamic>.from(dash['claims'] as Map? ?? const {});
      });
    } catch (_) {}
  }

  Future<void> _executeGateway({bool deriveOnly = false}) async {
    setState(() => _busy = true);
    try {
      final amtMinor = ((double.tryParse(_amtCtrl.text.trim()) ?? 0) * 100).round();
      final res = deriveOnly
          ? await widget.client.deriveApproval(
              item: _itemCtrl.text.trim(),
              amountMinor: amtMinor,
              currency: _curCtrl.text.trim().toUpperCase(),
            )
          : await widget.client.execute(
              item: _itemCtrl.text.trim(),
              amountMinor: amtMinor,
              currency: _curCtrl.text.trim().toUpperCase(),
              dropResponse: _dropResponse,
              humanApprover: _humanCtrl.text.trim().isEmpty ? null : _humanCtrl.text.trim(),
            );
      setState(() => _lastResult = {
        'title': deriveOnly ? 'نتيجة الاشتقاق' : 'نتيجة التنفيذ عبر سند',
        'state': res['state']?.toString() ?? '—',
        'detail': res['detail']?.toString() ?? '',
      });
      await _loadClaims();
      await widget.onChanged();
    } catch (e) {
      setState(() => _lastResult = {'title': 'خطأ', 'state': 'ERROR', 'detail': e.toString()});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runWakeel() async {
    setState(() => _busy = true);
    try {
      final amtMinor = ((double.tryParse(_wkAmtCtrl.text.trim()) ?? 0) * 100).round();
      final ageDays = int.tryParse(_wkAgeCtrl.text.trim()) ?? 0;
      final res = await widget.client.wakeelHandle(
        ticketId: 'T-${DateTime.now().millisecondsSinceEpoch % 10000}',
        text: _wkTextCtrl.text.trim(),
        amountMinor: amtMinor,
        ageDays: ageDays,
        chargeStatus: _wkChargeStatus,
        currency: _curCtrl.text.trim().toUpperCase(),
        humanApprover: _wkApproverCtrl.text.trim().isEmpty ? null : _wkApproverCtrl.text.trim(),
      );
      final exec = res['execution'] as Map?;
      final execState = exec != null ? exec['state']?.toString() : null;
      setState(() => _lastResult = {
        'title': 'قرار وكيل الاسترداد (Wakeel)',
        'state': res['outcome']?.toString() ?? '—',
        'detail': '${res['reason'] ?? ''}${execState != null ? '\nحالة التنفيذ: $execState' : ''}',
      });
      await _loadClaims();
      await widget.onChanged();
    } catch (e) {
      setState(() => _lastResult = {'title': 'خطأ', 'state': 'ERROR', 'detail': e.toString()});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runReconcile() async {
    setState(() => _busy = true);
    try {
      final res = await widget.client.reconcile();
      final count = (res['settled_count'] as num?)?.toInt() ?? 0;
      final settled = (res['settled'] as List? ?? const []);
      final lines = settled
          .map((e) => '${(e as Map)['execution_id']} ← ${e['status']}')
          .join('\n');
      setState(() {
        _claimsInfo = Map<String, dynamic>.from(res['claims'] as Map? ?? const {});
        _lastResult = {
          'title': 'نتيجة التسوية من الواقع (recover_on_startup)',
          'state': count > 0 ? 'EXECUTED' : 'NO_OP',
          'detail': count > 0
              ? 'تمت تسوية $count عملية:\n$lines'
              : 'لا توجد عمليات معلّقة (PENDING / UNRESOLVED) تحتاج تسوية.',
        };
      });
      await widget.onChanged();
    } catch (e) {
      setState(() => _lastResult = {'title': 'خطأ', 'state': 'ERROR', 'detail': e.toString()});
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unresolved = ((_claimsInfo?['unresolved'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SegmentedButton<int>(
          segments: [
            const ButtonSegment(value: 0, label: Text('البوابة'), icon: Icon(Icons.bolt_rounded, size: 18)),
            const ButtonSegment(value: 1, label: Text('Wakeel'), icon: Icon(Icons.support_agent_rounded, size: 18)),
            ButtonSegment(
              value: 2,
              label: Text('التسوية (${unresolved.length})'),
              icon: Icon(Icons.sync_rounded, size: 18),
            ),
          ],
          selected: {_mode},
          onSelectionChanged: (s) => setState(() => _mode = s.first),
        ),
        const SizedBox(height: 14),

        if (_lastResult != null) ...[
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _lastResult!['title'] as String,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                    SanadStamp(_lastResult!['state'] as String),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _lastResult!['detail'] as String,
                  style: const TextStyle(fontSize: 12.5, height: 1.5),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        if (_mode == 0) _buildGatewayCard(),
        if (_mode == 1) _buildWakeelCard(),
        if (_mode == 2) _buildReconcileCard(unresolved),
      ],
    );
  }

  Widget _buildGatewayCard() {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'تنفيذ عملية عبر بوابة سند الحقيقية',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'المسار: derive_approval → SQLite try_claim → provider.execute → ChainedLedger',
            style: TextStyle(fontSize: 11, color: SanadColors.muted, fontFamily: 'monospace'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _itemCtrl,
            decoration: const InputDecoration(
              labelText: 'البند / الفئة',
              hintText: 'coffee, hotel, investment',
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _amtCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المبلغ'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _curCtrl,
                  decoration: const InputDecoration(labelText: 'العملة'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _humanCtrl,
            decoration: const InputDecoration(
              labelText: 'موافقة بشرية صريحة (اختياري)',
              hintText: 'مثال: manager_ali — يتجاوز حد التفويض التلقائي',
            ),
          ),
          const SizedBox(height: 10),
          SwitchListTile(
            value: _dropResponse,
            onChanged: (v) => setState(() => _dropResponse = v),
            contentPadding: EdgeInsets.zero,
            title: const Text('محاكاة ضياع رد المزوّد (UNKNOWN)', style: TextStyle(fontSize: 13)),
            subtitle: const Text(
              'ينفذ المزوّد الشحن فعلاً ثم يرفع TimeoutError لاختبار التسوية',
              style: TextStyle(fontSize: 11.5, color: SanadColors.muted),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _executeGateway(),
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('اشتقاق وتنفيذ الآن'),
              style: FilledButton.styleFrom(
                backgroundColor: SanadColors.navy,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: _busy ? null : () => _executeGateway(deriveOnly: true),
              child: const Text('اشتقاق موافقة فقط (لحفظها في المعلّقات)'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWakeelCard() {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'وكيل الاسترداد (Wakeel RefundAgent)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'لا يملك طريقاً للمال إلا عبر بوابة سند. جرّب أحد الأمثلة أو اكتب تذكرة مخصصة:',
            style: TextStyle(fontSize: 12, color: SanadColors.muted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _presetChip('تالف (\$25)', 'المنتج وصل تالف ومكسور', '25', '5', 'succeeded'),
              _presetChip('تغيير رأي (\$35)', 'غيرت رأيي لا أريد الطلب', '35', '4', 'succeeded'),
              _presetChip('خصم مكرر (\$120)', 'تم خصم المبلغ مرتين', '120', '3', 'succeeded'),
              _presetChip('خارج المهلة (45 يوم)', 'الطلب متأخر ولم يصل', '20', '45', 'succeeded'),
              _presetChip('دفعة فاشلة', 'المنتج غير مطابق', '30', '2', 'failed'),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _wkTextCtrl,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'نص التذكرة (عربي / إنجليزي)'),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _wkAmtCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'المبلغ'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _wkAgeCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'عمر الدفعة (يوم)'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: _wkChargeStatus,
            decoration: const InputDecoration(labelText: 'حالة الدفعة لدى المزوّد'),
            items: const [
              DropdownMenuItem(value: 'succeeded', child: Text('succeeded (ناجحة)')),
              DropdownMenuItem(value: 'failed', child: Text('failed (فاشلة)')),
              DropdownMenuItem(value: 'pending', child: Text('pending (معلّقة)')),
            ],
            onChanged: (v) => setState(() => _wkChargeStatus = v ?? 'succeeded'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _wkApproverCtrl,
            decoration: const InputDecoration(
              labelText: 'موافقة بشرية عند التصعيد (اختياري)',
              hintText: 'اتركه فارغاً لرؤية قرار ESCALATE فقط',
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _runWakeel,
              icon: const Icon(Icons.support_agent_rounded),
              label: const Text('معالجة التذكرة عبر Wakeel'),
              style: FilledButton.styleFrom(
                backgroundColor: SanadColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _presetChip(String label, String text, String amt, String age, String status) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5)),
      onPressed: () {
        setState(() {
          _wkTextCtrl.text = text;
          _wkAmtCtrl.text = amt;
          _wkAgeCtrl.text = age;
          _wkChargeStatus = status;
          _wkApproverCtrl.clear();
        });
      },
    );
  }

  Widget _buildReconcileCard(List<Map<String, dynamic>> unresolved) {
    return SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'التسوية من الواقع (recover_on_startup)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          const Text(
            'تُعيد فحص كل عملية حالتها PENDING أو UNRESOLVED في SQLite بسؤال المزوّد نفسه دون إعادة شحن عمياء.',
            style: TextStyle(fontSize: 12.5, color: SanadColors.muted),
          ),
          const SizedBox(height: 12),
          if (unresolved.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: SanadColors.okBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: SanadColors.ok.withValues(alpha: 0.4)),
              ),
              child: const Text(
                'كل الحجوزات محسومة حالياً — لا توجد عمليات مجهولة.',
                style: TextStyle(color: SanadColors.ok, fontWeight: FontWeight.w600, fontSize: 13),
                textAlign: TextAlign.center,
              ),
            )
          else
            ...unresolved.map((u) => Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: SanadColors.warnBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: SanadColors.warn.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    children: [
                      SanadStamp((u['status'] as String?) ?? 'PENDING'),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${u['execution_id']} ← ${u['approval_id']}',
                          style: const TextStyle(fontSize: 11.5, fontFamily: 'monospace'),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                )),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _busy ? null : _runReconcile,
              icon: const Icon(Icons.published_with_changes_rounded),
              label: const Text('تشغيل التسوية من واقع المزوّد'),
              style: FilledButton.styleFrom(
                backgroundColor: SanadColors.navy,
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
