import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_controller.dart';
import '../widgets/glass.dart';

/// Bottom sheet listing every account the signed-in Discord user can access.
/// Pops with the selected account login, or null when dismissed.
Future<String?> showAccountSwitcher(BuildContext context) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.6),
    builder: (_) => const _AccountSwitcherSheet(),
  );
}

class _AccountSwitcherSheet extends StatelessWidget {
  const _AccountSwitcherSheet();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final accounts = app.accounts;
    final current = app.selectedAccount;
    final maxH = MediaQuery.of(context).size.height * 0.78;

    return Container(
      constraints: BoxConstraints(maxHeight: maxH),
      decoration: const BoxDecoration(
        color: Color(0xFF0C1320),
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        border: Border(top: BorderSide(color: AppColors.lineStrong)),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.lineStrong,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Switch account', style: AppText.h2.copyWith(fontSize: 19)),
                        const SizedBox(height: 2),
                        Text(
                          '${accounts.length} account${accounts.length == 1 ? '' : 's'} linked to your Discord user',
                          style: AppText.small,
                        ),
                      ],
                    ),
                  ),
                  Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(11),
                      onTap: () => Navigator.of(context).pop(),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: AppColors.glass,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: AppColors.line),
                        ),
                        child: const Icon(Icons.close_rounded, size: 17, color: AppColors.inkSoft),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (accounts.isEmpty)
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 4, 18, 24),
                child: Text(
                  'No accounts are linked to your Discord user yet. Connect one from Discord and pull to refresh.',
                  style: AppText.bodySoft,
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 18),
                  itemCount: accounts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final Account a = accounts[index];
                    return AccountTile(
                      account: a,
                      selected: a.login == current,
                      onTap: () => Navigator.of(context).pop(a.login),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AccountTile extends StatelessWidget {
  const AccountTile({
    super.key,
    required this.account,
    required this.selected,
    required this.onTap,
  });

  final Account account;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = account;
    final accent = a.readOnly ? AppColors.brandSoft : (a.phase == 'funded' ? AppColors.teal : AppColors.brand);
    final delta = a.equity - a.balance;
    final deltaColor = delta > 0 ? AppColors.up : (delta < 0 ? AppColors.down : AppColors.inkMute);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(13, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: selected
                  ? [accent.withValues(alpha: 0.18), const Color(0xE60B111E)]
                  : [const Color(0xCC141C2E), const Color(0xCC0B111E)],
            ),
            border: Border.all(
              color: selected ? accent.withValues(alpha: 0.6) : AppColors.line,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  InitialsAvatar(
                    initials: initialsFor(a.displayName, a.login),
                    size: 40,
                    gradient: AppGradients.brandMark,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                a.displayName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.label.copyWith(fontSize: 14, color: AppColors.inkStrong),
                              ),
                            ),
                            const SizedBox(width: 7),
                            StatusChip(
                              label: a.phaseLabel,
                              color: a.phase == 'funded' ? AppColors.up : AppColors.brandSoft,
                              fontSize: 8.5,
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          accountMeta(a.login, a.platform, a.phase, a.riskPct),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.small.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    size: 21,
                    color: selected ? accent : AppColors.inkMute,
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.glass,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppColors.line),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _Metric(
                        label: 'BALANCE',
                        value: formatMoney(a.balance),
                      ),
                    ),
                    Expanded(
                      child: _Metric(
                        label: 'EQUITY',
                        value: formatMoney(a.equity),
                        caption: formatSigned(delta),
                        captionColor: deltaColor,
                      ),
                    ),
                    Expanded(
                      child: _Metric(
                        label: 'OPEN',
                        value: '${a.positions}',
                        caption: a.pending > 0 ? '${a.pending} pending' : 'no pending',
                      ),
                    ),
                  ],
                ),
              ),
              if (a.readOnly || a.blocked || a.marketClosed) ...[
                const SizedBox(height: 9),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (a.readOnly)
                      const StatusChip(label: 'READ-ONLY', color: AppColors.brandSoft, fontSize: 8.5, padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3)),
                    if (a.blocked)
                      const StatusChip(label: 'BLOCKED TODAY', color: AppColors.warn, fontSize: 8.5, padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3)),
                    if (a.marketClosed)
                      const StatusChip(label: 'MARKET CLOSED', color: AppColors.inkSoft, fontSize: 8.5, padding: EdgeInsets.symmetric(horizontal: 6, vertical: 3)),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.caption,
    this.captionColor,
  });

  final String label;
  final String value;
  final String? caption;
  final Color? captionColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.micro.copyWith(fontSize: 8.5)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppText.mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.inkStrong),
          ),
        ),
        if (caption != null) ...[
          const SizedBox(height: 1),
          Text(
            caption!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.small.copyWith(
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
              color: captionColor ?? AppColors.inkMute,
            ),
          ),
        ],
      ],
    );
  }
}
