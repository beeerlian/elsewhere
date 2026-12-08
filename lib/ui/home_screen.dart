import 'package:flutter/material.dart';
import 'package:gps_mock/providers/app_state.dart';
import 'package:gps_mock/ui/map_view.dart';
import 'package:gps_mock/ui/settings_page.dart';
import 'package:gps_mock/ui/theme.dart';
import 'package:provider/provider.dart';

/// App shell: the map (set a location or a route) and settings.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final status = Theme.of(context).status;

    return Scaffold(
      // Keep both tabs alive so the map never rebuilds its controller.
      body: IndexedStack(
        index: _index,
        children: const [MapView(), SettingsPage()],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (value) => setState(() => _index = value),
        destinations: [
          NavigationDestination(
            // A dot on the Map tab keeps a running mock visible from any tab.
            icon: Badge(
              isLabelVisible: appState.isMocking,
              backgroundColor: status.live,
              child: const Icon(Icons.map_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: appState.isMocking,
              backgroundColor: status.live,
              child: const Icon(Icons.map),
            ),
            label: 'Map',
          ),
          const NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
