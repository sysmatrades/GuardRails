import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_controller.dart';
import '../widgets/feedback.dart';
import '../widgets/glass.dart';

class CopyScreen extends StatefulWidget {
  const CopyScreen({super.key});

  @override
  State<CopyScreen> createState() => _CopyScreenState();
}

class _CopyScreenState extends State<CopyScreen> {
  String? _master;
  Set<String> _slaves = <String>{};
  bool _enabled = false;
  bool _dirty = false;
  String? _error;
  CopyStatus? _adopted;

  void _adopt(CopyStatus status) {
    _master = status.master;
    _slaves = status.slaves.toSet();
    _enabled = status.enabled;
    _adopted = status;
  }

  void _mutate(VoidCallback change) {
    setState(() {
      change();
      _dirty = true;
      _error = null;
    });
  }

  Future<void> _save(AppController app) async {
    final master = _master;
    if (master == null) {
      setState(() => _error = 'Choose a master account before saving.');
      return;
    }
    if (_enabled && _slaves.isEmpty) {
      setState(() => _error = 'Pick at least one slave account, or turn copying off.');
      return;
    }
    setState(() => _error = null);
    try {
      await app.saveCopy(
        master: master,
        slaves: _slaves.toList()..sort(),
        enabled: _enabled,
      );
      if (!mounted) return;
      final updated = app.copyStatus;
      setState(() {
        if (updated != null) _adopt(updated);
      });
      showToast(context, 'Copy settings saved.', kind: ToastKind.success);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not save copy settings. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final acc = app.currentAccount;
    final status = app.copyStatus;

    // Polls refresh server state; never overwrite unsaved operator edits.
    if (!_dirty) {
      if (status == null) {
        _adopted = null;
      } else if (!identical(status, _adopted)) {
        _adopt(status);
      }
    }

    final String subtitle;
    if (status == null) {
      subtitle = 'Mirror a master account to slave accounts';
    } else if (status.enabled) {
      subtitle = 'Active · master ${_master ?? '—'} → ${_slaves.length} slave${_slaves.length == 1 ? '' : 's'}';
    } else {
      subtitle = 'Paused · nothing is being mirrored';
    }

    return RefreshIndicator(
      color: AppColors.brand,
      backgroundColor: AppColors.surface2,
      onRefresh: () => app.refreshCopy(),
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Copy trading', style: AppText.h1),
                    const SizedBox(height: 3),
                    Text(subtitle, style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => app.refreshCopy(),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      gradient: AppGradients.glass,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.line),
                    ),
                    child: const Icon(Icons.refresh_rounded, size: 19, color: AppColors.inkSoft),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (acc == null)
            const GlassCard(
              radius: 20,
              padding: EdgeInsets.only(top: 2, bottom: 6),
              child: EmptyState(
                icon: Icons.copy_all_rounded,
                title: 'No account selected',
                message: 'Select or connect an account before configuring copy trading.',
              ),
            )
          else if (status == null && app.loadingCopy)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2.2)),
            )
          else if (status == null)
            GlassCard(
              radius: 20,
              padding: const EdgeInsets.only(top: 2, bottom: 6),
              child: EmptyState(
                icon: Icons.cloud_off_rounded,
                title: 'Could not load copy settings',
                message: app.copyError ?? 'The copy trading endpoint did not respond.',
                action: GhostButton(
                  label: 'Try again',
                  icon: Icons.refresh_rounded,
                  expand: false,
                  onPressed: () => app.refreshCopy(),
                ),
              ),
            )
          else
            ..._buildConfig(app, status),
          if (status != null) ...[
            const SizedBox(height: 18),
            _buildLinks(status),
          ],
          const SizedBox(height: 10),
          Center(
            child: Text(
              'Copy status refreshes every 5 seconds while this tab is open',
              style: AppText.small.copyWith(fontSize: 10.5, color: AppColors.inkMute, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildConfig(AppController app, CopyStatus status) {
    final accounts = app.accounts;
    final candidates = accounts.where((a) => a.login != _master).toList(growable: false);
    final hasChanges = _dirty;
    final masterAcc = _master == null ? null : app.accountByLogin(_master);

    return [
      const NoticeBanner(
        message: 'Copy trading mirrors positions and pending orders opened on the master account. Each slave uses its own fixed risk, RRR and broker-side checks.',
        color: AppColors.brandSoft,
        icon: Icons.copy_all_rounded,
      ),
      if (_error != null) ...[
        const SizedBox(height: 10),
        NoticeBanner(message: _error!, color: AppColors.down, icon: Icons.error_outline_rounded),
      ],
      const SizedBox(height: 14),
      const SectionLabel('Master account'),
      const SizedBox(height: 8),
      GlassCard(
        radius: 18,
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            for (final a in accounts) ...[
              _PickRow(
                selected: _master == a.login,
                accent: AppColors.brand,
                leading: Icon(
                  _master == a.login ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                  size: 21,
                  color: _master == a.login ? AppColors.brand : AppColors.inkMute,
                ),
                title: a.displayName,
                meta: accountMeta(a.login, a.platform, a.phase, a.riskPct),
                badge: a.readOnly ? StatusChip(label: 'READ-ONLY', color: AppColors.brandSoft, fontSize: 8.5, padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3)) : null,
                onTap: () => _mutate(() {
                  if (_master == a.login) return;
                  _master = a.login;
                  _slaves.remove(a.login);
                }),
              ),
              if (a != accounts.last) const Divider(height: 1, indent: 10, endIndent: 10),
            ],
            if (accounts.isEmpty)
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('No accounts available yet.', style: AppText.small),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      SectionLabel(
        'Copy to slave accounts',
        trailing: _slaves.isEmpty
            ? null
            : StatusChip(label: '${_slaves.length} selected', color: AppColors.teal, fontSize: 9, padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3)),
      ),
      const SizedBox(height: 8),
      if (_master == null)
        Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: AppColors.glass,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line),
          ),
          child: Row(
            children: [
              const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.inkMute),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Pick a master account first. Every other account can then be enabled as a slave.',
                  style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.4),
                ),
              ),
            ],
          ),
        )
      else
        GlassCard(
          radius: 18,
          padding: const EdgeInsets.all(6),
          child: Column(
            children: [
              for (final a in candidates) ...[
                _PickRow(
                  selected: _slaves.contains(a.login),
                  accent: AppColors.teal,
                  leading: Icon(
                    _slaves.contains(a.login) ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                    size: 21,
                    color: _slaves.contains(a.login) ? AppColors.teal : AppColors.inkMute,
                  ),
                  title: a.displayName,
                  meta: accountMeta(a.login, a.platform, a.phase, a.riskPct),
                  onTap: () => _mutate(() {
                    if (!_slaves.remove(a.login)) _slaves.add(a.login);
                  }),
                ),
                if (a != candidates.last) const Divider(height: 1, indent: 10, endIndent: 10),
              ],
              if (candidates.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('No other accounts are available to copy to.', style: AppText.small),
                ),
            ],
          ),
        ),
      const SizedBox(height: 14),
      GlassCard(
        radius: 18,
        padding: const EdgeInsets.fromLTRB(14, 13, 10, 13),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: (_enabled ? AppColors.up : AppColors.inkMute).withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: (_enabled ? AppColors.up : AppColors.inkMute).withValues(alpha: 0.3)),
              ),
              child: Icon(
                _enabled ? Icons.play_arrow_rounded : Icons.pause_rounded,
                size: 21,
                color: _enabled ? AppColors.up : AppColors.inkMute,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Enable copy trading', style: AppText.label),
                  const SizedBox(height: 3),
                  Text(
                    _enabled
                        ? 'New master trades are mirrored to the selected slaves.'
                        : 'Copying is paused. Master trades are ignored until enabled.',
                    style: AppText.small.copyWith(fontWeight: FontWeight.w500, height: 1.35),
                  ),
                ],
              ),
            ),
            Switch(
              value: _enabled,
              onChanged: _master == null ? null : (v) => _mutate(() => _enabled = v),
              activeThumbColor: Colors.white,
              activeTrackColor: AppColors.up,
              inactiveThumbColor: AppColors.inkSoft,
              inactiveTrackColor: AppColors.glassHi,
            ),
          ],
        ),
      ),
      if (status.baselined == false) ...[
        const SizedBox(height: 10),
        const NoticeBanner(
          message: 'The master account has not been baselined yet. Its existing open trades will not be copied — only new ones.',
          color: AppColors.warn,
          icon: Icons.hourglass_bottom_rounded,
        ),
      ],
      const SizedBox(height: 14),
      if (hasChanges)
        Padding(
          padding: const EdgeInsets.only(bottom: 7),
          child: Text(
            'Unsaved changes — save to apply them to the server.',
            textAlign: TextAlign.center,
            style: AppText.small.copyWith(color: AppColors.warn, fontWeight: FontWeight.w600),
          ),
        ),
      GradientButton(
        label: app.savingCopy
            ? 'Saving…'
            : (hasChanges ? 'Save copy settings' : 'Copy settings saved'),
        icon: hasChanges ? Icons.save_rounded : Icons.check_circle_rounded,
        height: 50,
        busy: app.savingCopy,
        onPressed: (hasChanges && !app.savingCopy) ? () => _save(app) : null,
      ),
      if (hasChanges)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Center(
            child: TextButton(
              onPressed: app.savingCopy ? null : () => setState(() { _adopt(status); _error = null; }),
              child: const Text('Discard changes'),
            ),
          ),
        ),
      if (masterAcc != null && masterAcc.readOnly && hasChanges)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '${masterAcc.displayName} is read-only in the app; copy trading still follows its broker feed.',
            textAlign: TextAlign.center,
            style: AppText.small.copyWith(fontWeight: FontWeight.w500, color: AppColors.inkMute),
          ),
        ),
    ];
  }

  Widget _buildLinks(CopyStatus status) {
    final links = status.links;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionLabel('Recent copy links (${links.length})'),
        const SizedBox(height: 8),
        if (links.isEmpty)
          const GlassCard(
            radius: 18,
            padding: EdgeInsets.symmetric(vertical: 4),
            child: EmptyState(
              icon: Icons.link_rounded,
              title: 'No copied trades yet',
              message: 'When the master opens a position or pending order while copying is enabled, its copies and their status appear here.',
            ),
          )
        else
          for (final link in links) ...[
            _CopyLinkCard(link: link, statusColor: _statusColor),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Color _statusColor(String status) {
    final s = status.toLowerCase();
    if (s.contains('fail') || s.contains('reject') || s.contains('error')) return AppColors.down;
    if (s.contains('copy') || s.contains('ok') || s.contains('done') || s.contains('fill') || s.contains('open')) {
      return AppColors.up;
    }
    if (s.contains('skip') || s.contains('cancel') || s.contains('close')) return AppColors.inkMute;
    return AppColors.brandSoft;
  }
}

class _PickRow extends StatelessWidget {
  const _PickRow({
    required this.selected,
    required this.accent,
    required this.leading,
    required this.title,
    required this.meta,
    required this.onTap,
    this.badge,
  });

  final bool selected;
  final Color accent;
  final Widget leading;
  final String title;
  final String meta;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(8, 9, 10, 9),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.09) : Colors.transparent,
            borderRadius: BorderRadius.circular(13),
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.label.copyWith(
                              color: selected ? AppColors.inkStrong : AppColors.ink,
                            ),
                          ),
                        ),
                        if (badge != null) ...[const SizedBox(width: 7), badge!],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.small.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CopyLinkCard extends StatelessWidget {
  const _CopyLinkCard({required this.link, required this.statusColor});

  final CopyLink link;
  final Color Function(String status) statusColor;

  @override
  Widget build(BuildContext context) {
    final l = link;
    final isBuy = l.side.toUpperCase() == 'BUY';
    final sideColor = isBuy ? AppColors.up : AppColors.down;
    final headColor = statusColor(l.status);
    final when = l.createdTs > 0 ? formatRelative(l.createdTs.round()) : '';

    return GlassCard(
      radius: 16,
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 12),
      shadow: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: AppColors.glass,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: AppColors.line),
                ),
                child: Text(
                  l.kind.toUpperCase().isEmpty ? 'TRADE' : l.kind.toUpperCase(),
                  style: AppText.micro.copyWith(fontSize: 9, color: AppColors.inkSoft),
                ),
              ),
              const SizedBox(width: 7),
              Text(
                l.symbol.isEmpty ? '—' : l.symbol,
                style: AppText.mono.copyWith(fontSize: 13.5, fontWeight: FontWeight.w700, color: AppColors.inkStrong),
              ),
              const SizedBox(width: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                decoration: BoxDecoration(
                  color: sideColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: sideColor.withValues(alpha: 0.32)),
                ),
                child: Text(
                  l.side.toUpperCase(),
                  style: TextStyle(
                    fontFamily: 'Manrope',
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.3,
                    color: sideColor,
                  ),
                ),
              ),
              const Spacer(),
              StatusChip(
                label: l.status.isEmpty ? 'LINKED' : l.status.toUpperCase(),
                color: headColor,
                fontSize: 9,
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Master #${l.masterTicket.isEmpty ? '—' : l.masterTicket}${when.isEmpty ? '' : ' · $when'}',
                  style: AppText.small.copyWith(fontSize: 10.5, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                '${l.entry.isEmpty ? '—' : l.entry}  ·  SL ${l.sl.isEmpty ? '—' : l.sl}',
                style: AppText.monoSmall.copyWith(fontSize: 10),
              ),
            ],
          ),
          if (l.reason.isNotEmpty) ...[
            const SizedBox(height: 5),
            Text(
              l.reason,
              style: AppText.small.copyWith(fontSize: 10.5, fontWeight: FontWeight.w500, color: AppColors.warn, height: 1.35),
            ),
          ],
          if (l.legs.isNotEmpty) ...[
            const SizedBox(height: 9),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final leg in l.legs)
                  _LegChip(leg: leg, color: statusColor(leg.status)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LegChip extends StatelessWidget {
  const _LegChip({required this.leg, required this.color});

  final CopyLeg leg;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        '${leg.slaveLogin}: ${leg.status}',
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
    final detail = leg.detail.trim();
    if (detail.isEmpty) return chip;
    return Tooltip(message: detail, child: chip);
  }
}
