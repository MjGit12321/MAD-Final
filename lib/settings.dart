import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'costing.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

class SettingsContent extends StatefulWidget {
  const SettingsContent({
    super.key,
    required this.store,
    required this.theme,
    required this.onTheme,
    required this.onRefresh,
  });
  final SteelStore store;
  final ThemeMode theme;
  final Future<void> Function(ThemeMode) onTheme;
  final Future<void> Function() onRefresh;

  @override
  State<SettingsContent> createState() => _SettingsContentState();
}

class _SettingsContentState extends State<SettingsContent> {
  static const files = MethodChannel('ph.josssteel/settings');
  RecordRow profile = {...defaultBusinessProfile};
  String? version;
  bool busy = false;
  bool safetyAvailable = false;
  bool ready = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final saved = await widget.store.businessProfile();
      final safety = await widget.store.hasSafetyBackup();
      if (!mounted) return;
      setState(() {
        profile = saved;
        safetyAvailable = safety;
        ready = true;
      });
      try {
        final info = await files.invokeMapMethod<String, Object?>('appInfo');
        if (mounted) setState(() => version = info?['version'] as String?);
      } on MissingPluginException {
        // File selection and package metadata are supplied by the Android host.
      }
    } catch (error) {
      if (mounted) {
        notify(context, failureMessage(error), tone: AppModalTone.error);
      }
    }
  }

  Future<void> editBusiness() async {
    final saved = await entryDialog<bool>(
      context,
      'Business information',
      [
        FieldSpec(
          'Business name',
          initial: input(profile, 'name'),
          validate: (v) => v.trim().isEmpty
              ? 'Enter a business name.'
              : v.trim().length > 120
              ? 'Use at most 120 characters.'
              : null,
        ),
        FieldSpec(
          'Business address (optional)',
          initial: input(profile, 'address'),
          validate: (v) =>
              v.trim().length > 250 ? 'Use at most 250 characters.' : null,
        ),
        FieldSpec(
          'Phone (optional)',
          initial: input(profile, 'phone'),
          phone: true,
          validate: (v) => v.trim().isEmpty ? null : customerPhoneError(v),
        ),
        FieldSpec(
          'Email (optional)',
          initial: input(profile, 'email'),
          email: true,
        ),
        FieldSpec(
          'Prepared by (optional)',
          initial: input(profile, 'preparedBy'),
          validate: (v) =>
              v.trim().length > 120 ? 'Use at most 120 characters.' : null,
        ),
      ],
      (values) async {
        await widget.store.saveBusinessProfile({
          'name': values[0],
          'address': values[1],
          'phone': values[2],
          'email': values[3],
          'preparedBy': values[4],
        });
        return true;
      },
      header: const Text(
        'Used for new quotations and saved revisions. Existing documents keep their saved business details.',
      ),
    );
    if (saved == true && mounted) {
      await load();
      if (mounted) {
        notify(
          context,
          'Business information saved.',
          tone: AppModalTone.success,
        );
      }
    }
  }

  Future<void> exportBackup() async {
    setState(() => busy = true);
    try {
      final contents = await widget.store.exportBackup();
      final stamp = DateTime.now().toIso8601String().substring(0, 10);
      final saved = await files.invokeMethod<bool>('saveBackup', {
        'name': 'Joss-Steel-backup-$stamp.json',
        'bytes': utf8.encode(contents),
      });
      if (saved == true && mounted) {
        notify(context, 'Backup saved.', tone: AppModalTone.success);
      }
    } catch (error) {
      if (mounted) {
        notify(context, failureMessage(error), tone: AppModalTone.error);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> restoreBackup({bool previous = false}) async {
    setState(() => busy = true);
    try {
      final String contents;
      if (previous) {
        contents = await widget.store.readSafetyBackup();
      } else {
        final bytes = await files.invokeMethod<Uint8List>('openBackup');
        if (bytes == null) return;
        contents = utf8.decode(bytes);
      }
      final backup = widget.store.inspectBackup(contents);
      final tables = backup['tables'] as RecordRow;
      if (!mounted) return;
      final approved = await showAppMessage(
        context,
        title: previous ? 'Restore previous data?' : 'Restore backup?',
        message:
            'Replace current records with ${(tables['customers'] as List).length} customers, ${(tables['projects'] as List).length} projects and ${(tables['quotations'] as List).length} quotations?\n\nA copy of your current data will be saved automatically before replacement.',
        tone: AppModalTone.confirmation,
        action: 'Restore',
        cancel: 'Cancel',
      );
      if (approved != true) return;
      await widget.store.restoreBackup(contents);
      final savedTheme = await widget.store.setting('theme');
      final theme =
          ThemeMode.values.where((v) => v.name == savedTheme).firstOrNull ??
          ThemeMode.system;
      await widget.onTheme(theme);
      await widget.onRefresh();
      await load();
      if (mounted) {
        notify(context, 'Backup restored.', tone: AppModalTone.success);
      }
    } catch (error) {
      if (mounted) {
        notify(context, failureMessage(error), tone: AppModalTone.error);
      }
      if (mounted) await load();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> refresh() async {
    setState(() => busy = true);
    try {
      await widget.onRefresh();
      await load();
      if (mounted) {
        notify(context, 'Records refreshed.', tone: AppModalTone.success);
      }
    } catch (error) {
      if (mounted) {
        notify(context, failureMessage(error), tone: AppModalTone.error);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = SteelPalette.of(context);
    final enabled = ready && !busy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading(context, 'Business information'),
        card(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.business_outlined, color: palette.focus, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      input(profile, 'name'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: enabled ? editBusiness : null,
                    child: const Text('Edit'),
                  ),
                ],
              ),
              for (final key in ['address', 'phone', 'email', 'preparedBy'])
                if (input(profile, key).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '${key == 'preparedBy' ? 'Prepared by: ' : ''}${input(profile, key)}',
                      style: TextStyle(color: palette.secondary),
                    ),
                  ),
              if ([
                'address',
                'phone',
                'email',
                'preparedBy',
              ].every((key) => input(profile, key).isEmpty))
                Text(
                  'Add contact details and a prepared-by name for quotations.',
                  style: TextStyle(color: palette.secondary),
                ),
            ],
          ),
        ),
        heading(context, 'Appearance'),
        select<ThemeMode>(
          'Theme',
          widget.theme,
          const {
            ThemeMode.system: 'System',
            ThemeMode.light: 'Light',
            ThemeMode.dark: 'Dark',
          },
          (value) async {
            try {
              await widget.onTheme(value);
            } catch (error) {
              if (context.mounted) {
                notify(
                  context,
                  failureMessage(error),
                  tone: AppModalTone.error,
                );
              }
            }
          },
          enabled: enabled,
        ),
        heading(context, 'Backup and restore'),
        card(
          Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.save_alt_outlined),
                title: const Text('Export backup'),
                subtitle: const Text(
                  'Customers, projects, quotations, drafts, prices and settings.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: enabled ? exportBackup : null,
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.restore_outlined),
                title: const Text('Restore backup'),
                subtitle: const Text(
                  'Choose a backup file to replace current records.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: enabled ? () => restoreBackup() : null,
              ),
              if (safetyAvailable) ...[
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history),
                  title: const Text('Restore previous data'),
                  subtitle: const Text(
                    'Recover the automatic copy made before the last restore.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: enabled ? () => restoreBackup(previous: true) : null,
                ),
              ],
            ],
          ),
        ),
        heading(context, 'About'),
        card(
          Column(
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.info_outline),
                title: const Text('Joss Steel'),
                subtitle: Text(
                  version == null
                      ? 'Material costing and quotation management'
                      : 'Version $version',
                ),
                onTap: () => showAppMessage(
                  context,
                  title: 'About Joss Steel',
                  message: 'Manage customers and projects, calculate roll-up door materials, and prepare quotations and PDFs.\n\nYour records are stored on this device. Use Export backup to keep a copy outside the app.',
                ),
              ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.help_outline),
                title: const Text('Quick guide'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAppMessage(
                  context,
                  title: 'Quick guide',
                  message: '1. Add a customer and project in Projects.\n\n2. Review material prices in Materials.\n\n3. Create a quotation: Door Setup, Costs, then Review.\n\n4. Save the quotation, update feedback, or use Revise for changes.\n\n5. Preview and save the customer PDF.',
                ),
              ),
            ],
          ),
        ),
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          leading: const Icon(Icons.refresh),
          title: const Text('Refresh records'),
          onTap: enabled ? refresh : null,
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          ),
      ],
    );
  }
}
