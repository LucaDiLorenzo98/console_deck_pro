import 'dart:async';
import 'dart:convert';
import 'package:console_deck_ui/pages/skin_creator_page.dart';
import 'package:flutter/material.dart';
import 'l10n/app_translations.dart';
import 'pages/home_page.dart';
import 'pages/modules_page.dart';
import 'pages/settings_page.dart';
import 'services/config_service.dart';
import 'services/feature_flags_service.dart';
import 'package:http/http.dart' as http;

enum BackendStatus {
  connected,
  notConfigured,
  backendDown,
  // Backend running and port configured, but the port cannot be opened.
  portError,
  // Port open, but nothing arrives from it: probably not the deck.
  noDeviceData,
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _selectedIndex = 0;
  BackendStatus _status = BackendStatus.backendDown;
  String? _serialDetail;
  Timer? _statusTimer;
  bool _isCheckingBackend = false;
  bool _skinCreatorEnabled = false;
  late final List<Widget> _persistentPages;

  @override
  void initState() {
    super.initState();
    _persistentPages = const [
      ModulesPage(),
      SkinCreatorPage(),
      SettingsPage(),
    ];
    _loadFeatureFlags();
    _checkBackendStatus();
    _statusTimer = Timer.periodic(
      const Duration(seconds: 3),
      (timer) => _checkBackendStatus(),
    );
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  void _navigateTo(int index) {
    if (index == 2 && !_skinCreatorEnabled) {
      return;
    }
    if (_selectedIndex == index) {
      return;
    }
    setState(() {
      _selectedIndex = index;
    });
  }

  Future<void> _loadFeatureFlags() async {
    final enabled = await FeatureFlagsService.isSkinCreatorEnabled();
    if (!mounted) return;
    setState(() {
      _skinCreatorEnabled = enabled;
      if (!_skinCreatorEnabled && _selectedIndex == 2) {
        _selectedIndex = 0;
      }
    });
  }

  Widget _buildSkinCreatorIcon({required bool selected, required Locale locale}) {
    final iconData = selected ? Icons.add_box_rounded : Icons.add_box;
    if (_skinCreatorEnabled) {
      return Icon(iconData);
    }
    return Tooltip(
      message: AppStrings.get(locale, AppKeys.skinCreatorLockedTooltip),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Icon(iconData, color: Colors.grey),
          Positioned(
            top: -2,
            right: -6,
            child: Container(
              width: 14,
              height: 14,
              decoration: const BoxDecoration(
                color: Colors.amber,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.lock,
                size: 9,
                color: Colors.black,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _checkBackendStatus() async {
    if (_isCheckingBackend) {
      return;
    }
    _isCheckingBackend = true;
    BackendStatus newStatus = _status;
    String? newDetail;

    try {
      final response = await http
          .get(Uri.parse('http://127.0.0.1:8000/status'))
          .timeout(const Duration(seconds: 2));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final isConfigured = body['configured'] == true;
        final serialError = body['serial_error'];
        if (!isConfigured) {
          newStatus = BackendStatus.notConfigured;
        } else if (serialError is String && serialError.isNotEmpty) {
          // Older backends do not send these fields: they stay "connected".
          newStatus = BackendStatus.portError;
          newDetail = serialError;
        } else if (body['device_silent'] == true) {
          newStatus = BackendStatus.noDeviceData;
          newDetail = body['port']?.toString();
        } else {
          newStatus = BackendStatus.connected;
        }
      } else if (response.statusCode == 404) {
        // Backward compatibility with older backend versions.
        final fallback = await http
            .get(Uri.parse('http://127.0.0.1:8000/serial/ports'))
            .timeout(const Duration(seconds: 2));
        if (fallback.statusCode == 200) {
          final config = await ConfigService.loadConfig();
          final serialConfig = config['serial'] as Map<String, dynamic>? ?? {};
          final port = serialConfig['port'];
          newStatus = (port is String && port.isNotEmpty)
              ? BackendStatus.connected
              : BackendStatus.notConfigured;
        } else {
          newStatus = BackendStatus.backendDown;
        }
      } else {
        newStatus = BackendStatus.backendDown;
      }
    } catch (e) {
      newStatus = BackendStatus.backendDown;
    } finally {
      _isCheckingBackend = false;
    }

    if (mounted && (newStatus != _status || newDetail != _serialDetail)) {
      setState(() {
        _status = newStatus;
        _serialDetail = newDetail;
      });
    }

  }

  @override
  Widget build(BuildContext context) {
    final currentLocale = Localizations.localeOf(context);

    return Scaffold(
      body: Row(
        children: [
          NavigationRail(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (int index) {
              _navigateTo(index);
            },
            labelType: NavigationRailLabelType.all,
            destinations: <NavigationRailDestination>[
              NavigationRailDestination(
                icon: const Icon(Icons.home),
                selectedIcon: const Icon(Icons.home_filled),
                label: Text(AppStrings.get(currentLocale, AppKeys.home)),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.view_module),
                selectedIcon: const Icon(Icons.view_module_rounded),
                label: Text(AppStrings.get(currentLocale, AppKeys.modules)),
              ),
              NavigationRailDestination(
                icon: _buildSkinCreatorIcon(
                  selected: false,
                  locale: currentLocale,
                ),
                selectedIcon: _buildSkinCreatorIcon(
                  selected: true,
                  locale: currentLocale,
                ),
                label: Text(AppStrings.get(currentLocale, AppKeys.skinCreator)),
              ),
              NavigationRailDestination(
                icon: const Icon(Icons.settings),
                selectedIcon: const Icon(Icons.settings_applications),
                label: Text(AppStrings.get(currentLocale, AppKeys.settings)),
              ),
            ],
          ),
          const VerticalDivider(thickness: 1, width: 1),
          // Main Content Area
          Expanded(
            child: IndexedStack(
              index: _selectedIndex,
              children: [
                HomePage(
                  status: _status,
                  serialDetail: _serialDetail,
                  onGoToSettings: () => _navigateTo(3),
                ),
                ..._persistentPages,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
