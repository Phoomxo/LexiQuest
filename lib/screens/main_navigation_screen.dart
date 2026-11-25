import 'dart:async';

import 'package:flutter/material.dart';

import '../config/m3_theme.dart';
import '../features/rewards/application/reward_use_cases.dart';
import '../features/motivation/domain/study_preferences.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/app_runtime_status.dart';
import '../runtime/field_feature.dart';
import '../runtime/field_feature_registry.dart';
import '../runtime/registries/feature_registry.dart';
import '../navigation/app_routes.dart';
import '../widgets/ios_translucent_tab_bar.dart';
import 'ai_tutor_screen.dart';
import 'categories_page.dart';
import 'cefr_article_reader_screen.dart';
import 'choose_mode_screen.dart';
import 'feline_sanctuary_screen.dart';
import 'learning_world_map_screen.dart';
import 'mastery_dashboard_screen.dart';
import 'gemini_settings_screen.dart';
import 'ghost_shadow_duel_screen.dart';
import 'export_center_screen.dart';
import 'object_scanner_screen.dart';
import 'profile_settings_screen.dart';
import 'setting_screen.dart';
import 'shadowing_challenge_screen.dart';
import 'shop_page.dart';
import 'study_preferences_panel.dart';
import 'word_games_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({
    super.key,
    this.initialIndex = 0,
    this.featureRegistry,
    this.useIosTabBar = true,
  });

  final int initialIndex;
  final FieldFeatureRegistry? featureRegistry;
  final bool useIosTabBar;

  @override
  State<MainNavigationScreen> createState() => _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  late int _currentIndex;
  List<_NavigationEntry> _entries = const [];
  AppDependencies? _checkedStudySetup;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final selected = _entries.elementAtOrNull(_currentIndex)?.label;
    _entries = _buildEntries(_fieldFeatures(context));
    final preserved = _entries.indexWhere((entry) => entry.label == selected);
    _currentIndex = preserved >= 0
        ? preserved
        : _currentIndex.clamp(0, _entries.length - 1);
    final scope = AppDependenciesScope.maybeOf(context);
    final session = scope?.account?.currentSession;
    if (scope != null &&
        scope.studyPreferences != null &&
        session != null &&
        !session.isAnonymous &&
        session.emailVerified &&
        !identical(_checkedStudySetup, scope)) {
      _checkedStudySetup = scope;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_hasStudyAccount(scope, session.uid)) {
          unawaited(_openFirstStudyActivity(scope, session.uid));
        }
      });
    }
  }

  bool _hasStudyAccount(AppDependencies scope, String uid) {
    if (!mounted || !identical(AppDependenciesScope.maybeOf(context), scope)) {
      return false;
    }
    final session = scope.account?.currentSession;
    return session?.uid == uid &&
        session?.emailVerified == true &&
        session?.isAnonymous == false;
  }

  Future<void> _openFirstStudyActivity(
    AppDependencies scope,
    String uid,
  ) async {
    final method = await showStudyPreferences(context, firstRunAccountUid: uid);
    if (!mounted ||
        method == null ||
        !_hasStudyAccount(scope, uid) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final features = _fieldFeatures(context);
    switch (method) {
      case StudyMethod.reading:
        if (features.isVisible(FieldFeature.reading) &&
            scope.features.isVisible(Feature.reading)) {
          _pushDestination(
            'learning/first-reading',
            CefrArticleReaderScreen(
              title: 'บทอ่านเริ่มต้น · ที่สถานีรถไฟ',
              content:
                  'Mina reads the sign at the station. '
                  'Her friend is on platform two. '
                  'They meet before the train leaves.',
              cefrLevel: 'A1',
              voice: scope.voice,
            ),
          );
          return;
        }
      case StudyMethod.speaking:
        if (features.isVisible(FieldFeature.speechPractice)) {
          _pushDestination(
            'practice/shadowing',
            ShadowingChallengeScreen(
              referenceSentence: 'Which platform does the train leave from?',
              voice: scope.voice,
            ),
          );
          return;
        }
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('บันทึกวิธีเรียนแล้ว กิจกรรมนี้ยังไม่พร้อมใช้งาน'),
      ),
    );
  }

  FieldFeatureRegistry _fieldFeatures(BuildContext context) {
    return widget.featureRegistry ??
        AppDependenciesScope.maybeOf(context)?.fieldFeatures ??
        const BuildFieldFeatureRegistry.allEnabled();
  }

  List<_NavigationEntry> _buildEntries(FieldFeatureRegistry features) {
    final showPractice =
        features.isVisible(FieldFeature.quiz) ||
        features.isVisible(FieldFeature.srs) ||
        features.isVisible(FieldFeature.reading);
    final showLibrary = features.isVisible(FieldFeature.vocabulary);
    final showJourney = features.isVisible(FieldFeature.reading);
    final showArcade = features.isVisible(FieldFeature.quiz) && showLibrary;
    final showSanctuary =
        features.isVisible(FieldFeature.shop) ||
        features.isVisible(FieldFeature.achievements);
    return [
      if (showPractice)
        _NavigationEntry(
          screen: ChooseModeScreen(
            featureRegistry: features,
            onOpenMenu: _openDrawer,
            onOpenLibrary: _openLibrary,
            onOpenSanctuary: showSanctuary ? _openSanctuary : null,
            isActive: _currentIndex == 0,
          ),
          icon: Icons.school_outlined,
          selectedIcon: Icons.school,
          label: 'เรียน',
        ),
      if (showJourney)
        _NavigationEntry(
          screen: LearningWorldMapScreen(onOpenMenu: _openDrawer),
          icon: Icons.map_outlined,
          selectedIcon: Icons.map,
          label: 'ผจญภัย',
        ),
      if (showLibrary)
        _NavigationEntry(
          screen: CategoriesPage(
            onOpenMenu: _openDrawer,
            featureRegistry: features,
            addWordColorScheme: Theme.of(context).colorScheme,
          ),
          icon: Icons.menu_book_outlined,
          selectedIcon: Icons.menu_book,
          label: 'คลังคำ',
        ),
      if (showArcade)
        _NavigationEntry(
          screen: WordGamesScreen(
            featureRegistry: features,
            onOpenMenu: _openDrawer,
          ),
          icon: Icons.sports_esports_outlined,
          selectedIcon: Icons.sports_esports,
          label: 'อาร์เคด',
        ),
      if (showSanctuary)
        _NavigationEntry(
          screen: _SanctuaryWorkspace(
            onOpenMenu: _openDrawer,
            onOpenShop: features.isVisible(FieldFeature.shop)
                ? () => _pushDestination('rewards/shop', const ShopPage())
                : null,
          ),
          icon: Icons.pets_outlined,
          selectedIcon: Icons.pets,
          label: 'แมวขาว',
        ),
      if (!showPractice &&
          !showJourney &&
          !showLibrary &&
          !showArcade &&
          !showSanctuary)
        _NavigationEntry(
          screen: ProfileSettingsScreen(onOpenMenu: _openDrawer),
          icon: Icons.person_outline,
          selectedIcon: Icons.person,
          label: 'บัญชี',
        ),
    ];
  }

  String _runtimeStatusSummary(BuildContext context) {
    final status = AppDependenciesScope.maybeOf(context)?.runtimeStatus;
    if (status == null) {
      return 'โหมดทดสอบ · ระบบภายนอกอาจยังไม่พร้อมใช้งาน';
    }
    if (status.isFullyReady) {
      return 'ระบบภายนอกพร้อมใช้งาน';
    }

    final unavailable = <String>[
      if (status.firebase != RuntimeAvailability.ready) 'ระบบบัญชี',
      if (status.supabase != RuntimeAvailability.ready) 'ระบบข้อมูลออนไลน์',
      if (status.backends != RuntimeAvailability.ready)
        'ผู้ช่วย AI และระบบเสียง',
    ];
    return '${unavailable.join(' · ')} ยังไม่พร้อม — การเรียนในเครื่องยังใช้ได้';
  }

  String _buildIdentity(BuildContext context) {
    final buildInfo = AppDependenciesScope.maybeOf(context)?.buildInfo;
    if (buildInfo == null) return '';
    return 'เวอร์ชัน ${buildInfo.version}';
  }

  void _pushDestination(String name, Widget destination) {
    _scaffoldKey.currentState?.closeDrawer();
    AppNavigator.pushPage<void>(
      context,
      AppPage<void>(name: name, builder: (_) => destination),
    );
  }

  void _openDrawer() => _scaffoldKey.currentState?.openDrawer();

  void _openLibrary() {
    final index = _entries.indexWhere(
      (entry) => entry.screen is CategoriesPage,
    );
    if (index >= 0) _selectDestination(index);
  }

  void _openSanctuary() {
    final index = _entries.indexWhere(
      (entry) => entry.screen is _SanctuaryWorkspace,
    );
    if (index >= 0) _selectDestination(index);
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final features = _fieldFeatures(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final showNavigation = _entries.length >= 2;
        final useRail =
            showNavigation &&
            constraints.maxWidth >= 600 &&
            constraints.maxHeight >= 480;
        final content = IndexedStack(
          index: _currentIndex,
          children: [
            for (final (index, entry) in _entries.indexed)
              TickerMode(
                key: ValueKey(entry.label),
                enabled: index == _currentIndex,
                child: entry.screen,
              ),
          ],
        );

        return Scaffold(
          key: _scaffoldKey,
          body: Stack(
            children: [
              Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 1200,
                    minHeight: constraints.maxHeight,
                  ),
                  child: Row(
                    children: [
                      if (useRail) ...[
                        SafeArea(
                          child: NavigationRail(
                            scrollable: true,
                            selectedIndex: _currentIndex,
                            onDestinationSelected: _selectDestination,
                            labelType: NavigationRailLabelType.all,
                            destinations: [
                              for (final entry in _entries)
                                NavigationRailDestination(
                                  icon: Icon(entry.icon),
                                  selectedIcon: Icon(entry.selectedIcon),
                                  label: Text(entry.label),
                                ),
                            ],
                          ),
                        ),
                        const VerticalDivider(width: 1),
                      ],
                      Expanded(child: content),
                    ],
                  ),
                ),
              ),
            ],
          ),
          drawer: Drawer(
            child: SafeArea(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  DrawerHeader(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.primaryContainer,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        'LexiQuest',
                        style: TextStyle(
                          color: Theme.of(
                            context,
                          ).colorScheme.onPrimaryContainer,
                          fontSize: 22,
                        ),
                      ),
                    ),
                  ),
                  if (features.isVisible(FieldFeature.vocabulary))
                    ListTile(
                      leading: const Icon(Icons.menu_book),
                      title: const Text('คลังคำศัพท์'),
                      onTap: () {
                        _scaffoldKey.currentState?.closeDrawer();
                        _openLibrary();
                      },
                    ),
                  if (features.isVisible(FieldFeature.shop))
                    ListTile(
                      leading: const Icon(Icons.shopping_bag),
                      title: const Text('ร้านค้ารางวัล'),
                      onTap: () =>
                          _pushDestination('rewards/shop', const ShopPage()),
                    ),
                  if (features.isVisible(FieldFeature.objectScanner))
                    _featureTile(
                      features: features,
                      feature: FieldFeature.objectScanner,
                      icon: Icons.document_scanner_outlined,
                      title: 'สแกนวัตถุ',
                      limitedReason:
                          'ต้องอนุญาตกล้อง และอาจต้องดาวน์โหลดโมเดลก่อนใช้งาน',
                      onTap: () => _pushDestination(
                        'practice/object-scanner',
                        const ObjectScannerScreen(),
                      ),
                      onSetup: () => _pushDestination(
                        'practice/object-scanner',
                        const ObjectScannerScreen(),
                      ),
                    ),
                  if (features.isVisible(FieldFeature.speechPractice))
                    _featureTile(
                      features: features,
                      feature: FieldFeature.speechPractice,
                      icon: Icons.mic_none,
                      title: 'ฝึกพูดตามเสียง',
                      limitedReason:
                          'ต้องอนุญาตไมโครโฟน และใช้ระบบรู้จำเสียงของอุปกรณ์',
                      onTap: () => _pushDestination(
                        'practice/shadowing',
                        const ShadowingChallengeScreen(),
                      ),
                      onSetup: () => _pushDestination(
                        'practice/shadowing',
                        const ShadowingChallengeScreen(),
                      ),
                    ),
                  if (features.isVisible(FieldFeature.ghostDuel))
                    ListTile(
                      leading: const Icon(Icons.sports_esports_outlined),
                      title: const Text('ดวลกับสถิติเดิม'),
                      onTap: () => _pushDestination(
                        'learning/ghost-duel',
                        const GhostShadowDuelScreen(),
                      ),
                    ),
                  if (features.isVisible(FieldFeature.aiTutor)) ...[
                    _featureTile(
                      features: features,
                      feature: FieldFeature.aiTutor,
                      icon: Icons.chat_bubble_outline,
                      title: 'ผู้ช่วยฝึกภาษาอังกฤษ',
                      limitedReason:
                          'ต้องเชื่อมต่อผู้ช่วย AI และยินยอมก่อนใช้งาน',
                      onTap: () => _pushDestination(
                        'gemini/tutor',
                        const AiTutorScreen(restoreComposerDraft: true),
                      ),
                      onSetup: () => _pushDestination(
                        'gemini/settings',
                        const GeminiSettingsScreen(),
                      ),
                      setupLabel: 'เชื่อมต่อผู้ช่วย AI',
                    ),
                  ],
                  if (features.isVisible(FieldFeature.export))
                    ListTile(
                      leading: const Icon(Icons.file_download_outlined),
                      title: const Text('ส่งออกข้อมูล'),
                      onTap: () => _pushDestination(
                        'export/center',
                        const ExportCenterScreen(),
                      ),
                    ),
                  if (features.isVisible(FieldFeature.mastery))
                    ListTile(
                      leading: const Icon(Icons.analytics_outlined),
                      title: const Text('ความก้าวหน้า'),
                      onTap: () => _pushDestination(
                        'learning/mastery',
                        MasteryDashboardScreen(featureRegistry: features),
                      ),
                    ),
                  ListTile(
                    leading: const Icon(Icons.person_outline),
                    title: const Text('บัญชี'),
                    onTap: () => _pushDestination(
                      'profile',
                      const ProfileSettingsScreen(),
                    ),
                  ),
                  ListTile(
                    leading: const Icon(Icons.settings),
                    title: const Text('ตั้งค่า'),
                    onTap: () =>
                        _pushDestination('settings', const SettingScreen()),
                  ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Text(
                      _runtimeStatusSummary(context),
                      key: const ValueKey<String>('runtime-status-summary'),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      _buildIdentity(context),
                      key: const ValueKey<String>('build-identity'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          bottomNavigationBar: useRail || !showNavigation
              ? null
              : widget.useIosTabBar
              ? IosTranslucentTabBar(
                  currentIndex: _currentIndex,
                  onTap: _selectDestination,
                  destinations: [
                    for (final entry in _entries)
                      NavigationDestination(
                        icon: Icon(entry.icon),
                        selectedIcon: Icon(entry.selectedIcon),
                        label: entry.label,
                      ),
                  ],
                )
              : NavigationBar(
                  selectedIndex: _currentIndex,
                  onDestinationSelected: _selectDestination,
                  destinations: [
                    for (final entry in _entries)
                      NavigationDestination(
                        icon: Icon(entry.icon),
                        selectedIcon: Icon(entry.selectedIcon),
                        label: entry.label,
                      ),
                  ],
                ),
        );
      },
    );
  }

  void _selectDestination(int index) {
    setState(() {
      _currentIndex = index;
      _entries = _buildEntries(_fieldFeatures(context));
    });
  }

  Widget _featureTile({
    required FieldFeatureRegistry features,
    required FieldFeature feature,
    required IconData icon,
    required String title,
    required String limitedReason,
    required VoidCallback onTap,
    required VoidCallback onSetup,
    String setupLabel = 'เตรียมใช้',
  }) {
    final limited = features.stateOf(feature) == FieldFeatureState.limited;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          minVerticalPadding: limited ? 12 : null,
          leading: Icon(icon),
          title: Text(title),
          subtitle: limited ? Text('ทดลองใช้ · $limitedReason') : null,
          isThreeLine: limited,
          onTap: onTap,
        ),
        if (limited)
          Padding(
            padding: const EdgeInsetsDirectional.only(
              start: 72,
              end: 16,
              bottom: 4,
            ),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(onPressed: onSetup, child: Text(setupLabel)),
            ),
          ),
      ],
    );
  }
}

class _SanctuaryWorkspace extends StatefulWidget {
  const _SanctuaryWorkspace({
    required this.onOpenMenu,
    required this.onOpenShop,
  });

  final VoidCallback onOpenMenu;
  final VoidCallback? onOpenShop;

  @override
  State<_SanctuaryWorkspace> createState() => _SanctuaryWorkspaceState();
}

class _SanctuaryWorkspaceState extends State<_SanctuaryWorkspace> {
  AppDependencies? _scope;
  StreamSubscription<void>? _ownerWrites;
  Future<String?>? _owner;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppDependenciesScope.maybeOf(context);
    if (identical(scope, _scope)) return;
    _scope = scope;
    unawaited(_ownerWrites?.cancel());
    _owner = _resolveOwner(scope);
    _ownerWrites = scope?.watchLocalOwnerWrites()?.listen(
      (_) {
        if (mounted && identical(scope, _scope)) {
          setState(() {
            _owner = _resolveOwner(scope);
          });
        }
      },
      onError: (Object _) {
        if (mounted && identical(scope, _scope)) {
          setState(() => _owner = null);
        }
      },
    );
  }

  Future<String?> _resolveOwner(AppDependencies? scope) async {
    final RewardUseCases? rewards = scope?.rewards;
    if (rewards == null) return null;
    if (scope?.database != null) return scope!.readActiveOwnerId();
    return (await rewards.loadSession()).ownerId;
  }

  @override
  void dispose() {
    unawaited(_ownerWrites?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _owner,
    builder: (context, snapshot) {
      final scope = _scope;
      final rewards = scope?.rewards;
      final ownerId = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      if (rewards != null && ownerId != null) {
        return FelineSanctuaryScreen(
          key: ObjectKey(_owner),
          rewards: rewards,
          expectedOwnerId: ownerId,
          felineCare: scope?.felineCare,
          onOpenMenu: widget.onOpenMenu,
        );
      }
      return Scaffold(
        appBar: AppBar(
          title: M3Theme.appBarTitle(context, 'สวนแมวมงคล'),
          actions: [M3Theme.shellMenuButton(widget.onOpenMenu)],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              snapshot.connectionState == ConnectionState.waiting
                  ? 'กำลังโหลดสวนแมว'
                  : 'สวนแมวยังไม่พร้อมใช้งาน',
            ),
            if (widget.onOpenShop case final openShop?)
              OutlinedButton(
                onPressed: openShop,
                child: const Text('ร้านค้ารางวัล'),
              ),
          ],
        ),
      );
    },
  );
}

final class _NavigationEntry {
  const _NavigationEntry({
    required this.screen,
    required this.icon,
    required this.selectedIcon,
    required this.label,
  });

  final Widget screen;
  final IconData icon;
  final IconData selectedIcon;
  final String label;
}
