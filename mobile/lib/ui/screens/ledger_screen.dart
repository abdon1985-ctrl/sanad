import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../services/sanad_client.dart';
import '../theme.dart';

class LedgerScreen extends StatefulWidget {
  final SanadClient client;
  final Future<void> Function() onChanged;

  const LedgerScreen({
    super.key,
    required this.client,
    required this.onChanged,
  });

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  Map<String, dynamic>? _payload;
  final Set<int> _expanded = {};
  bool _loading = true;
  bool _busy = false;
  String? _bannerMsg;
  bool _bannerOk = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final res = await widget.client.ledger(limit: 120);
      if (!mounted) return;
      setState(() => _payload = res);
    } catch (e) {
      _showBanner(e.toString(), ok: false);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showBanner(String msg, {required bool ok}) {
    if (!mounted) return;
    setState(() {
      _bannerMsg = msg;
      _bannerOk = ok;
    });
  }

  Future<void> _verifyNow() async {
    setState(() => _busy = true);
    try {
      final res = await widget.client.verify();
      final chain = Map<String, dynamic>.from(res['chain'] as Map);
      final cp = Map<String, dynamic>.from(res['checkpoints'] as Map);
      final ok = chain['ok'] == true && cp['ok'] == true;
      _showBanner(
        ok
            ? 'السلسلة سليمة (${chain['height']} قيد) وكل أختام Ed25519 موثوقة.'
            : 'تحذير! السلسلة: ${chain['problem']} · الأختام: ${cp['problem']}',
        ok: ok,
      );
      await _load();
    } catch (e) {
      _showBanner(e.toString(), ok: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sealCheckpoint() async {
    setState(() => _busy = true);
    try {
      final res = await widget.client.sealCheckpoint();
      final cp = Map<String, dynamic>.from(res['checkpoint'] as Map);
      _showBanner('تم ختم نقطة التحقق عند الارتفاع ${cp['height']} بتوقيع Ed25519.', ok: true);
      await _load();
      await widget.onChanged();
    } catch (e) {
      _showBanner(e.toString(), ok: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _testTamperOnCopy() async {
    setState(() => _busy = true);
    try {
      final res = await widget.client.tamperTestCopy();
      if (res['ok'] != true) {
        _showBanner(res['message']?.toString() ?? 'تعذر الاختبار', ok: false);
      } else {
        final v = Map<String, dynamic>.from(res['verification'] as Map);
        _showBanner(
          'اختبار آمن على نسخة مؤقتة (دون لمس سجلك الحقيقي): عدّلنا السطر #${res['tampered_index']} → اكتشف verify_chain الكسر فوراً: ${v['problem']}.',
          ok: res['detected'] == true,
        );
      }
    } catch (e) {
      _showBanner(e.toString(), ok: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportShare() async {
    setState(() => _busy = true);
    try {
      final res = await widget.client.exportJsonl();
      final content = (res['content'] as String?) ?? '';
      if (content.isEmpty) {
        _showBanner('السجل فارغ — لا يوجد شيء للمشاركة.', ok: false);
      } else {
        await widget.client.shareText(content, subject: 'ledger.jsonl');
      }
    } catch (e) {
      _showBanner(e.toString(), ok: false);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final chain = Map<String, dynamic>.from(_payload?['chain'] as Map? ?? const {});
    final cp = Map<String, dynamic>.from(_payload?['checkpoints'] as Map? ?? const {});
    final entries = ((_payload?['entries'] as List?) ?? const [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final ok = chain['ok'] == true && cp['ok'] == true;
    final height = (chain['height'] as num?)?.toInt() ?? 0;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Integrity summary card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: ok ? SanadColors.okBg : SanadColors.errBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: ok ? SanadColors.ok : SanadColors.err),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      ok ? Icons.verified_rounded : Icons.error_outline_rounded,
                      color: ok ? SanadColors.ok : SanadColors.err,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        ok ? 'سلسلة التجزئة سليمة ($height قيد)' : 'تم اكتشاف خلل في السلسلة!',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: ok ? SanadColors.ok : SanadColors.err,
                          fontSize: 14.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'root: ${shortHash(chain['root'] as String?)} · checkpoints: ${cp['ok'] == true ? 'OK' : cp['problem']}',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: ok ? SanadColors.ok : SanadColors.err,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 12),

          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: _busy ? null : _verifyNow,
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text('تحقق الآن'),
                style: FilledButton.styleFrom(backgroundColor: SanadColors.navy),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _sealCheckpoint,
                icon: const Icon(Icons.workspace_premium_outlined, size: 18),
                label: const Text('ختم Checkpoint'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _testTamperOnCopy,
                icon: const Icon(Icons.bug_report_outlined, size: 18),
                label: const Text('اختبار الكشف (نسخة)'),
              ),
              OutlinedButton.icon(
                onPressed: _busy ? null : _exportShare,
                icon: const Icon(Icons.share_outlined, size: 18),
                label: const Text('مشاركة JSONL'),
              ),
            ],
          ),

          if (_bannerMsg != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: _bannerOk ? SanadColors.okBg : SanadColors.errBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: _bannerOk ? SanadColors.ok : SanadColors.err),
              ),
              child: Text(
                _bannerMsg!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: _bannerOk ? SanadColors.ok : SanadColors.err,
                ),
              ),
            ),
          ],

          const SizedBox(height: 14),

          if (entries.isEmpty)
            const SectionCard(
              child: Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('لا توجد قيود بعد.', style: TextStyle(color: SanadColors.muted)),
                ),
              ),
            )
          else
            ...List.generate(entries.length, (i) {
              final r = entries[i];
              final isOpen = _expanded.contains(i);
              final ts = (r['ts'] as String?) ?? '';
              final timeStr = ts.length >= 19 ? ts.substring(11, 19) : ts;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () {
                      setState(() {
                        if (isOpen) {
                          _expanded.remove(i);
                        } else {
                          _expanded.add(i);
                        }
                      });
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SanadStamp((r['state'] as String?) ?? ''),
                              const SizedBox(width: 8),
                              Text(
                                ((r['stage'] as String?) ?? '').toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: SanadColors.muted,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                timeStr,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: SanadColors.muted,
                                ),
                              ),
                            ],
                          ),
                          if ((r['detail'] as String? ?? '').isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(r['detail'] as String, style: const TextStyle(fontSize: 12.5)),
                          ],
                          const SizedBox(height: 6),
                          Text(
                            'hash=${shortHash(r['event_hash'] as String?)}  prev=${shortHash(r['prev_hash'] as String?)}',
                            style: const TextStyle(
                              fontSize: 10.5,
                              fontFamily: 'monospace',
                              color: SanadColors.muted,
                            ),
                          ),
                          if (isOpen) ...[
                            const SizedBox(height: 10),
                            Directionality(
                              textDirection: TextDirection.ltr,
                              child: Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF141A24),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: SelectableText(
                                  const JsonEncoder.withIndent('  ').convert(r),
                                  style: const TextStyle(
                                    color: Color(0xFFD8E0EC),
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }
}
