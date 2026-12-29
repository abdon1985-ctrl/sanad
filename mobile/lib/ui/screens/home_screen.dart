import 'package:material_ui/material_ui.dart';

import '../../services/sanad_client.dart';
import '../theme.dart';

class HomeScreen extends StatelessWidget {
  final Map<String, dynamic> data;
  final SanadConfig config;
  final Future<void> Function() onRefresh;
  final void Function(int tabIndex) onNavigateTab;
  final Future<void> Function() onQuickReconcile;

  const HomeScreen({
    super.key,
    required this.data,
    required this.config,
    required this.onRefresh,
    required this.onNavigateTab,
    required this.onQuickReconcile,
  });

  @override
  Widget build(BuildContext context) {
    final pre = Map<String, dynamic>.from(data['pre_auth'] as Map? ?? const {});
    final budget = Map<String, dynamic>.from(data['budget'] as Map? ?? const {});
    final provider = Map<String, dynamic>.from(data['provider'] as Map? ?? const {});
    final chain = Map<String, dynamic>.from(data['chain'] as Map? ?? const {});
    final cp = Map<String, dynamic>.from(data['checkpoints'] as Map? ?? const {});
    final claims = Map<String, dynamic>.from(data['claims'] as Map? ?? const {});
    final events = (data['last_events'] as List? ?? const []).cast<Map>();

    final currency = (budget['currency'] as String?) ?? 'USD';
    final spent = (budget['spent_today_minor'] as num?) ?? 0;
    final limit = (budget['daily_budget_minor'] as num?) ?? 1;
    final ratio = (spent / (limit <= 0 ? 1 : limit)).clamp(0.0, 1.0);
    final chainOk = chain['ok'] == true;
    final cpOk = cp['ok'] == true;
    final preStatus = (pre['status'] as String?) ?? 'UNSIGNED';
    final unresolved = (claims['unresolved_count'] as num?)?.toInt() ?? 0;
    final pendingCount = (data['pending_approvals_count'] as num?)?.toInt() ?? 0;
    final height = (chain['height'] as num?)?.toInt() ?? 0;

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Hero governance card
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [SanadColors.navy, SanadColors.navyLight],
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        config.isRemote ? 'متصل بخادم FastAPI' : 'محرك Sanad مدمج محلياً',
                        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      chainOk && cpOk && preStatus == 'VALID'
                          ? Icons.verified_user_rounded
                          : Icons.gpp_maybe_rounded,
                      color: chainOk && cpOk && preStatus == 'VALID'
                          ? const Color(0xFF6EE7B7)
                          : const Color(0xFFFCD34D),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'المصروف اليومي المشتق من السجل',
                  style: TextStyle(color: Color(0xFFC9D9E4), fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  formatMinor(spent, currency),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'من أصل ${formatMinor(limit, currency)} · الحد التلقائي ${formatMinor(pre['auto_limit_minor'] as num?, currency)}',
                  style: const TextStyle(color: Color(0xFFDCE7EE), fontSize: 12),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratio.toDouble(),
                    minHeight: 7,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                    color: ratio > 0.85
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFF6EE7B7),
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _HeroPill(
                      label: preStatus == 'VALID'
                          ? 'التفويض سليم'
                          : preStatus == 'UNSIGNED'
                              ? 'غير موقّع'
                              : 'تلاعب بالوثيقة!',
                      ok: preStatus == 'VALID',
                    ),
                    _HeroPill(
                      label: chainOk ? 'السلسلة سليمة ($height)' : 'السلسلة مكسورة',
                      ok: chainOk,
                    ),
                    _HeroPill(
                      label: cpOk ? 'الأختام موثوقة' : 'مشكلة بالأختام',
                      ok: cpOk,
                    ),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          // KPI Grid
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  title: 'المزوّد الفعلي',
                  value: formatMinor(provider['charged_minor'] as num?, currency),
                  subtitle: '${provider['calls'] ?? 0} استدعاء',
                  icon: Icons.account_balance_wallet_outlined,
                  color: SanadColors.teal,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  title: 'عمليات مجهولة',
                  value: '$unresolved',
                  subtitle: unresolved > 0 ? 'تحتاج تسوية' : 'لا توجد معلّقات',
                  icon: Icons.sync_problem_rounded,
                  color: unresolved > 0 ? SanadColors.warn : SanadColors.ok,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  title: 'حجوزات SQLite',
                  value: '${claims['total'] ?? 0}',
                  subtitle: 'حجز ذري لمرة واحدة',
                  icon: Icons.lock_outline_rounded,
                  color: SanadColors.navy,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  title: 'موافقات معلّقة',
                  value: '$pendingCount',
                  subtitle: 'قابلة للتنفيذ أو الفحص',
                  icon: Icons.pending_actions_rounded,
                  color: SanadColors.info,
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Quick actions
          const Text(
            'إجراءات سريعة',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: SanadColors.ink),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _QuickAction(
                  icon: Icons.draw_outlined,
                  label: 'التفويضات',
                  onTap: () => onNavigateTab(1),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickAction(
                  icon: Icons.play_circle_outline_rounded,
                  label: 'تنفيذ',
                  onTap: () => onNavigateTab(2),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickAction(
                  icon: Icons.published_with_changes_rounded,
                  label: 'تسوية',
                  onTap: onQuickReconcile,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _QuickAction(
                  icon: Icons.verified_outlined,
                  label: 'السجل',
                  onTap: () => onNavigateTab(3),
                ),
              ),
            ],
          ),

          const SizedBox(height: 18),

          // Recent ledger activity
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'آخر القيود المسجّلة',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () => onNavigateTab(3),
                      child: const Text('عرض الكل'),
                    ),
                  ],
                ),
                if (events.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(
                      child: Text(
                        'السجل فارغ حالياً — ابدأ بتوقيع تفويض من تبويب التفويضات.',
                        style: TextStyle(color: SanadColors.muted, fontSize: 13),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                else
                  ...events.map((raw) {
                    final r = Map<String, dynamic>.from(raw);
                    final state = (r['state'] as String?) ?? '';
                    final stage = (r['stage'] as String?) ?? '';
                    final detail = (r['detail'] as String?) ?? '';
                    return Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: const BoxDecoration(
                        border: Border(top: BorderSide(color: SanadColors.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SanadStamp(state),
                              const SizedBox(width: 8),
                              Text(
                                stage.toUpperCase(),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: SanadColors.muted,
                                  fontWeight: FontWeight.w600,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              const Spacer(),
                              Text(
                                ((r['ts'] as String?) ?? '').length >= 19
                                    ? (r['ts'] as String).substring(11, 19)
                                    : '',
                                style: const TextStyle(fontSize: 11, color: SanadColors.muted, fontFamily: 'monospace'),
                              ),
                            ],
                          ),
                          if (detail.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Text(detail, style: const TextStyle(fontSize: 12.5, color: SanadColors.ink)),
                          ],
                        ],
                      ),
                    );
                  }),
              ],
            ),
          ),

          const SizedBox(height: 12),
          Center(
            child: Text(
              'Python ${data['python_version'] ?? ''} · الجذر: ${shortHash(chain['root'] as String?)}',
              style: const TextStyle(fontSize: 11, color: SanadColors.muted, fontFamily: 'monospace'),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroPill extends StatelessWidget {
  final String label;
  final bool ok;
  const _HeroPill({required this.label, required this.ok});

  @override
  Widget build(BuildContext context) {
    final bg = ok ? const Color(0xFF13795B).withValues(alpha: 0.45) : const Color(0xFFB4690E).withValues(alpha: 0.55);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _KpiCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;

  const _KpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 12, color: SanadColors.muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: SanadColors.ink),
          ),
          const SizedBox(height: 2),
          Text(subtitle, style: const TextStyle(fontSize: 11, color: SanadColors.muted)),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _QuickAction({required this.icon, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
        decoration: BoxDecoration(
          color: SanadColors.card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: SanadColors.border),
        ),
        child: Column(
          children: [
            Icon(icon, color: SanadColors.navy, size: 22),
            const SizedBox(height: 5),
            Text(
              label,
              style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: SanadColors.ink),
            ),
          ],
        ),
      ),
    );
  }
}
