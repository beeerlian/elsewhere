import 'package:flutter/material.dart';
import 'package:gps_mock/providers/app_state.dart';
import 'package:gps_mock/ui/permissions_sheet.dart';
import 'package:gps_mock/ui/theme.dart';
import 'package:provider/provider.dart';

/// Only what testing needs: the mock-location setup and the Google key used
/// by the GPX + Google route source.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            SliverAppBar.large(
              pinned: true,
              title: const Text('Settings'),
              backgroundColor: theme.colorScheme.surface,
            ),
            SliverList.list(
              children: [
                _SetupCard(appState: appState),
                _Section(title: 'Routing'),
                _Tile(
                  icon: Icons.alt_route,
                  title: 'Google Routes API key',
                  subtitle: appState.googleRoutesKey.isEmpty
                      ? 'Not set — needed for "GPX + Google" routes'
                      : 'Set',
                  onTap: () => editGoogleRoutesKey(context, appState),
                ),
                _Section(title: 'Mocking'),
                _Tile(
                  icon: Icons.checklist,
                  title: 'Setup & permissions',
                  subtitle: 'Mock location app, location, notifications, '
                      'battery',
                  onTap: () => PermissionsSheet.show(context),
                ),
                _Tile(
                  icon: Icons.developer_mode,
                  title: 'Developer options',
                  subtitle: 'Open Android developer settings',
                  onTap: appState.openSettings,
                ),
                const SizedBox(height: 32),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for the Google Routes API key and stores it.
Future<void> editGoogleRoutesKey(BuildContext context, AppState appState) async {
  // Not disposed: the dialog's field may still be animating out, and a
  // disposed controller there throws.
  final controller = TextEditingController(text: appState.googleRoutesKey);
  final key = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Google Routes API key'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Used by "GPX + Google" routes. Billed to your Google Cloud '
            'project; stored only on this device.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: controller,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'API key',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, controller.text),
          child: const Text('Save'),
        ),
      ],
    ),
  );
  if (key != null) await appState.setGoogleRoutesKey(key);
}

/// Surfaces the one bit of setup without which nothing works at all.
class _SetupCard extends StatelessWidget {
  const _SetupCard({required this.appState});

  final AppState appState;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = appState.isMockLocationApp == true;
    final scheme = theme.colorScheme;
    final status = theme.status;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Material(
        color: ready ? status.liveContainer : scheme.errorContainer,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => PermissionsSheet.show(context),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  ready ? Icons.verified_rounded : Icons.warning_amber_rounded,
                  color: ready ? status.onLiveContainer : scheme.onErrorContainer,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        ready ? 'Ready to mock' : 'Setup needed',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: ready
                              ? status.onLiveContainer
                              : scheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ready
                            ? 'GPS Mock is selected as the mock location app.'
                            : 'Select GPS Mock as the mock location app in '
                                'Developer Options.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: ready
                              ? status.onLiveContainer
                              : scheme.onErrorContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: ready ? status.onLiveContainer : scheme.onErrorContainer,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 6),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final enabled = onTap != null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: ListTile(
        enabled: enabled,
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: scheme.surfaceContainerHighest,
          child: Icon(icon, size: 20, color: scheme.onSurfaceVariant),
        ),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: enabled ? const Icon(Icons.chevron_right) : null,
      ),
    );
  }
}
