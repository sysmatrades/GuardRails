import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/theme.dart';
import '../state/app_controller.dart';
import '../state/auth_controller.dart';
import '../widgets/glass.dart';
import 'account_switcher.dart';
import 'settings_sheet.dart';

/// Profile workspace: the signed-in Discord user, the account selector and the
/// full settings & security panel (moved out of the old top bar so the chart
/// gets the whole screen).
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthController>();
    final app = context.watch<AppController>();
    final accounts = app.accounts;
    final selected = app.selectedAccount;
    final user = auth.user;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Profile', style: AppText.h2.copyWith(fontSize: 22)),
                  const SizedBox(height: 2),
                  Text('Account, app lock and connection', style: AppText.small),
                ],
              ),
            ),
            StatusChip(
              label: '${accounts.length} ACCOUNT${accounts.length == 1 ? '' : 'S'}',
              color: AppColors.brandSoft,
              fontSize: 9,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            ),
          ],
        ),
        const SizedBox(height: 12),
        ProfileCard(user: user, legacy: auth.session?.legacy ?? false),
        const SizedBox(height: 18),
        SectionLabel(
          'Accounts',
          trailing: app.loadingAccounts
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => app.refreshAccounts(showSpinner: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Text(
                      'Refresh',
                      style: AppText.small.copyWith(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        color: AppColors.brandSoft,
                      ),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: 8),
        if (accounts.isEmpty)
          GlassCard(
            padding: EdgeInsets.zero,
            radius: 18,
            child: EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'No accounts connected',
              message:
                  'Connect a cTrader or MT5 account from Discord using /addctrader or /addaccount. It will appear here as soon as its terminal reports in.',
              action: GhostButton(
                label: 'Refresh accounts',
                icon: Icons.refresh_rounded,
                expand: false,
                busy: app.loadingAccounts,
                onPressed: () => app.refreshAccounts(showSpinner: true),
              ),
            ),
          )
        else
          for (var i = 0; i < accounts.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == accounts.length - 1 ? 0 : 8),
              child: AccountTile(
                account: accounts[i],
                selected: accounts[i].login == selected,
                onTap: () {
                  if (accounts[i].login == selected) return;
                  HapticFeedback.selectionClick();
                  app.selectAccount(accounts[i].login);
                },
              ),
            ),
        const SizedBox(height: 20),
        const SettingsPanel(embedded: true),
      ],
    );
  }
}
