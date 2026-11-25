import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../config/m3_theme.dart';
import '../features/feline/application/feline_care_use_cases.dart';
import '../features/feline/domain/feline_care.dart';
import '../features/rewards/application/reward_use_cases.dart';
import '../features/rewards/domain/reward_models.dart';
import '../navigation/app_routes.dart';
import '../runtime/app_dependencies.dart';
import '../runtime/field_feature.dart';
import '../runtime/field_feature_registry.dart';
import '../runtime/registries/feature_registry.dart';
import '../widgets/adaptive_content_pane.dart';
import '../widgets/khao_manee_portrait.dart';
import 'srs_flashcards_screen.dart';
import 'avatar_equipment_screen.dart';
import 'cefr_reading_menu_screen.dart';
import 'shop_page.dart';

class FelineSanctuaryScreen extends StatefulWidget {
  const FelineSanctuaryScreen({
    super.key,
    required this.rewards,
    required this.expectedOwnerId,
    this.felineCare,
    this.onOpenMenu,
  });

  final RewardShopOperations rewards;
  final String expectedOwnerId;
  final FelineCareUseCases? felineCare;
  final VoidCallback? onOpenMenu;

  @override
  State<FelineSanctuaryScreen> createState() => _FelineSanctuaryScreenState();
}

class _FelineSanctuaryScreenState extends State<FelineSanctuaryScreen> {
  AppDependencies? _scope;
  StreamSubscription<void>? _ownerWrites;
  StreamSubscription<RewardAppearance>? _appearance;
  Timer? _nextCareRefresh;
  RewardAccount? _account;
  FelineCareProgress? _careProgress;
  ({_CareActivity activity, String id})? _pendingCare;
  String? _careFeedback;
  int _loadGeneration = 0;
  bool _bound = false;
  bool _invalidated = false;
  bool _loadFailed = false;
  bool _savingCare = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = AppDependenciesScope.maybeOf(context);
    if (_bound) {
      if (!identical(_scope, scope)) _invalidate();
      return;
    }
    _bound = true;
    _scope = scope;
    if ((scope?.rewards != null &&
            !identical(widget.rewards, scope?.rewards)) ||
        (scope?.felineCare != null &&
            !identical(widget.felineCare, scope?.felineCare))) {
      _invalidate();
      return;
    }
    final ownerWrites = scope?.watchLocalOwnerWrites();
    if (ownerWrites != null) {
      _ownerWrites = ownerWrites.listen(
        (_) => _invalidate(),
        onError: (Object _) => _invalidate(),
      );
    } else {
      _appearance = widget.rewards.watchAppearance().listen((appearance) {
        if (appearance.ownerId != widget.expectedOwnerId) _invalidate();
      }, onError: (Object _) => _invalidate());
    }
    unawaited(_loadAccount());
  }

  @override
  void didUpdateWidget(covariant FelineSanctuaryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expectedOwnerId != widget.expectedOwnerId ||
        !identical(oldWidget.rewards, widget.rewards) ||
        !identical(oldWidget.felineCare, widget.felineCare)) {
      _invalidate();
    }
  }

  @override
  void dispose() {
    unawaited(_ownerWrites?.cancel());
    unawaited(_appearance?.cancel());
    _nextCareRefresh?.cancel();
    super.dispose();
  }

  void _invalidate() {
    if (!mounted || _invalidated) return;
    _loadGeneration++;
    _nextCareRefresh?.cancel();
    setState(() {
      _invalidated = true;
      _account = null;
      _careProgress = null;
      _pendingCare = null;
      _careFeedback = null;
    });
  }

  void _retryLoad() {
    setState(() => _loadFailed = false);
    unawaited(_loadAccount());
  }

  Future<void> _loadAccount() async {
    if (_savingCare || _invalidated) return;
    final generation = ++_loadGeneration;
    bool current() => mounted && !_invalidated && generation == _loadGeneration;

    try {
      final session = await widget.rewards.loadSession();
      if (!current()) return;
      final progress = await widget.felineCare?.load(
        expectedOwnerId: widget.expectedOwnerId,
      );
      if (!current()) return;
      final scope = _scope;
      final ownerMatches =
          scope?.database == null ||
          await scope!.readActiveOwnerId() == widget.expectedOwnerId;
      if (!current()) return;
      if (session.ownerId != widget.expectedOwnerId || !ownerMatches) {
        _invalidate();
        return;
      }
      setState(() {
        _account = session.account;
        _careProgress = progress;
        _loadFailed = false;
      });
      _scheduleCareRefresh(progress);
    } on FelineCareOwnerChanged {
      if (current()) _invalidate();
    } on RewardException catch (error) {
      if (!current()) return;
      if (error.code == RewardFailureCode.ownerChanged) {
        _invalidate();
        return;
      }
      setState(() => _loadFailed = true);
    } catch (_) {
      if (current()) setState(() => _loadFailed = true);
    }
  }

  void _scheduleCareRefresh(FelineCareProgress? progress) {
    _nextCareRefresh?.cancel();
    if (progress == null) return;
    final waiting =
        FelineCareActivity.values
            .map(progress.nextCareAtUtc)
            .whereType<DateTime>()
            .where((next) => next.isAfter(progress.asOfUtc))
            .toList()
          ..sort();
    if (waiting.isEmpty) return;
    _nextCareRefresh = Timer(waiting.first.difference(progress.asOfUtc), () {
      if (mounted && !_invalidated) unawaited(_loadAccount());
    });
  }

  Future<void> _completeCare(_CareActivity activity) async {
    final care = widget.felineCare;
    if (_invalidated || _account == null || care == null || _savingCare) return;
    final pending = _pendingCare ?? (activity: activity, id: const Uuid().v4());
    if (pending.activity != activity) return;
    _loadGeneration++;
    _nextCareRefresh?.cancel();
    setState(() {
      _pendingCare = pending;
      _savingCare = true;
      _careFeedback = null;
    });
    try {
      final result = await care.recordCare(
        expectedOwnerId: widget.expectedOwnerId,
        activity: activity.kind,
        operationId: pending.id,
      );
      if (!mounted || _invalidated) return;
      setState(() {
        _careProgress = result.progress;
        _pendingCare = null;
        _careFeedback = result.recorded ? activity.feedback : activity.done;
        _loadFailed = false;
      });
      _scheduleCareRefresh(result.progress);
    } on FelineCareOwnerChanged {
      _invalidate();
    } catch (_) {
      if (mounted && !_invalidated) {
        setState(() => _careFeedback = 'ยังยืนยันผลการบันทึกไม่ได้');
      }
    } finally {
      if (mounted && !_invalidated) setState(() => _savingCare = false);
    }
  }

  void _openReading(FieldFeatureRegistry fieldFeatures) {
    if (_invalidated || ModalRoute.isCurrentOf(context) != true) return;
    final navigator = Navigator.of(context);
    AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'rewards/feline/reading',
        builder: (_) => CefrReadingMenuScreen(
          fieldFeatures: fieldFeatures,
          onReturnHome: () => navigator.popUntil((route) => route.isFirst),
        ),
      ),
    );
  }

  void _openWardrobe(RewardUseCases rewards) {
    if (_invalidated || ModalRoute.isCurrentOf(context) != true) return;
    AppNavigator.pushPage<void>(
      context,
      AppPage<void>(
        name: 'rewards/feline/wardrobe',
        builder: (_) => AvatarEquipmentScreen(
          rewards: rewards,
          expectedOwnerId: widget.expectedOwnerId,
          returnLabel: 'กลับสวนแมวมงคล',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final account = _account;
    final compact = MediaQuery.sizeOf(context).width < 360;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: M3Theme.appBarToolbarHeight(context),
        title: M3Theme.appBarTitle(context, 'สวนแมวมงคล'),
        actions: [
          if (widget.onOpenMenu case final open?) M3Theme.shellMenuButton(open),
        ],
      ),
      body: AdaptiveContentPane(
        maxWidth: AdaptiveContentPane.formMaxWidth,
        child: SafeArea(
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, compact ? 8 : 16, 16, 16),
            children: [
              if (account != null)
                ..._sanctuary(context, account, compact: compact)
              else if (_invalidated)
                Semantics(
                  liveRegion: true,
                  child: const Text('บัญชีเปลี่ยนแล้ว กลับไปเปิดสวนใหม่'),
                )
              else if (_loadFailed) ...[
                const Text('อ่านเหรียญและของสะสมไม่สำเร็จ'),
                OutlinedButton(
                  onPressed: _retryLoad,
                  child: const Text('ลองใหม่'),
                ),
              ] else
                const LinearProgressIndicator(
                  semanticsLabel: 'กำลังอ่านเหรียญและของสะสม',
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _sanctuary(
    BuildContext context,
    RewardAccount account, {
    required bool compact,
  }) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final fieldFeatures =
        _scope?.fieldFeatures ??
        const BuildFieldFeatureRegistry.fieldDefaults();
    final canRead =
        fieldFeatures.isVisible(FieldFeature.reading) &&
        (_scope?.features.isVisible(Feature.reading) ?? true);
    final rewards = widget.rewards;
    final progress = _careProgress;
    final ownedCosmetics = RewardCatalog.items
        .where(
          (item) =>
              item.kind != RewardItemKind.theme &&
              item.kind != RewardItemKind.wallpaper &&
              account.ownedItemIds.contains(item.id),
        )
        .length;
    final bonding = progress?.collarBondProgress;

    return [
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: Chip(
          backgroundColor: const Color(0xFFFFF3CA),
          avatar: const Icon(
            Icons.monetization_on_outlined,
            color: M3Theme.momentumInk,
          ),
          label: Text('เหรียญคงเหลือ ${account.balance} เหรียญ'),
        ),
      ),
      Card(
        color: M3Theme.surface,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 20,
            vertical: compact ? 12 : 20,
          ),
          child: Column(
            children: [
              ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xFFE8EBFA),
                    shape: BoxShape.circle,
                  ),
                  child: CustomPaint(
                    key: ValueKey(
                      progress?.collarUnlocked == true
                          ? 'feline-portrait-silk-collar'
                          : 'feline-portrait',
                    ),
                    size: Size.square(compact ? 88 : 108),
                    painter: KhaoManeePortrait(
                      collar: progress?.collarUnlocked == true,
                    ),
                  ),
                ),
              ),
              SizedBox(height: compact ? 8 : 12),
              Semantics(
                header: true,
                child: Text(
                  'ขาวมณี',
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
              if (progress != null && bonding != null) ...[
                const SizedBox(height: 8),
                Text(
                  'ความผูกพันระดับ ${progress.bondLevel} · ดูแล ${progress.careActions} ครั้ง',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: M3Theme.mastery,
                  ),
                ),
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: bonding,
                  color: M3Theme.mastery,
                  backgroundColor: M3Theme.border,
                  borderRadius: BorderRadius.circular(8),
                  minHeight: 8,
                  semanticsLabel: 'ความผูกพันสำหรับปลอกคอไหมไทย',
                ),
                const SizedBox(height: 4),
                Text('ความผูกพันสำหรับปลอกคอ ${(bonding * 100).round()}%'),
              ],
            ],
          ),
        ),
      ),
      SizedBox(height: compact ? 8 : 16),
      Semantics(
        header: true,
        child: Text('ดูแลขาวมณี', style: theme.textTheme.titleMedium),
      ),
      if (_loadFailed) ...[
        Semantics(
          liveRegion: true,
          child: const Text('อัปเดตข้อมูลการดูแลไม่สำเร็จ'),
        ),
        OutlinedButton(
          onPressed: _savingCare ? null : _retryLoad,
          child: const Text('ลองอ่านอีกครั้ง'),
        ),
      ],
      if (progress == null)
        const Text('ยังเปิดบันทึกการดูแลไม่ได้')
      else ...[
        const Text('บันทึกการดูแลได้อย่างละหนึ่งครั้งในทุก 24 ชั่วโมง'),
        const SizedBox(height: 8),
        for (final activity in [_CareActivity.brush, _CareActivity.feed])
          Card(
            color: progress.canCare(activity.kind)
                ? const Color(0xFFFFF7DF)
                : const Color(0xFFE9F8F0),
            child: ListTile(
              leading: Icon(
                progress.canCare(activity.kind)
                    ? activity.icon
                    : Icons.check_circle_outline,
                color: progress.canCare(activity.kind)
                    ? M3Theme.momentumInk
                    : M3Theme.mastery,
              ),
              title: Text(
                progress.canCare(activity.kind)
                    ? activity.label
                    : activity.done,
              ),
              subtitle: Text(
                progress.canCare(activity.kind)
                    ? 'แตะเพื่อดูแลขาวมณี'
                    : 'ดูแลเรียบร้อยแล้ว',
              ),
              onTap: _pendingCare == null && progress.canCare(activity.kind)
                  ? () => _completeCare(activity)
                  : null,
            ),
          ),
        if (_careFeedback case final feedback?)
          Semantics(liveRegion: true, child: Text(feedback)),
        if (_pendingCare case final pending? when !_savingCare)
          TextButton(
            onPressed: () => _completeCare(pending.activity),
            child: const Text('ลองบันทึกอีกครั้ง'),
          ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: const Icon(Icons.style_outlined),
            title: const Text('ทบทวนคำศัพท์สะสมเหรียญ'),
            subtitle: Text(
              'เหรียญจากการทบทวนหลังอัปเดต ${progress.qualifyingReviewCoins} เหรียญ',
            ),
            trailing: const Icon(Icons.chevron_right),
            enabled:
                _scope?.learning != null &&
                fieldFeatures.isVisible(FieldFeature.srs) &&
                (_scope?.features.isVisible(Feature.srs) ?? false),
            onTap: () async {
              await AppNavigator.pushPage<void>(
                context,
                AppPage<void>(
                  name: 'rewards/feline/review',
                  builder: (_) => SrsFlashcardsScreen(
                    expectedOwnerId: widget.expectedOwnerId,
                    learning: _scope?.learning,
                  ),
                ),
              );
              if (mounted && !_invalidated) await _loadAccount();
            },
          ),
        ),
      ],
      if (canRead) ...[
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: () => _openReading(fieldFeatures),
          icon: const Icon(Icons.menu_book_outlined),
          label: const Text('อ่านบทเรียนด้วยกัน'),
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        ),
      ],
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('ปลอกคอไหมไทย', style: theme.textTheme.titleMedium),
              if (progress != null)
                Text(
                  progress.collarUnlocked
                      ? 'ขาวมณีสวมปลอกคอไหมไทยแล้ว'
                      : 'ปลดล็อกเมื่อความผูกพันถึงระดับ ${FelineCareProgress.collarBondLevel} และสะสมเหรียญทบทวนครบ ${FelineCareProgress.collarReviewCoins} เหรียญ',
                ),
              Text('ของตกแต่งโปรไฟล์ที่สะสม $ownedCosmetics ชิ้น'),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  if (rewards is RewardUseCases)
                    FilledButton(
                      onPressed: () => _openWardrobe(rewards),
                      child: const Text('แต่งโปรไฟล์'),
                    ),
                  if (widget.onOpenMenu != null &&
                      fieldFeatures.isVisible(FieldFeature.shop))
                    OutlinedButton(
                      onPressed: () {
                        if (_invalidated ||
                            ModalRoute.isCurrentOf(context) != true) {
                          return;
                        }
                        AppNavigator.pushPage<void>(
                          context,
                          AppPage<void>(
                            name: 'rewards/shop',
                            builder: (_) => const ShopPage(),
                          ),
                        );
                      },
                      child: const Text('ร้านค้า →'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

enum _CareActivity {
  feed(
    FelineCareActivity.feed,
    'ให้อาหาร',
    'ให้อาหารแล้ว',
    'ขาวมณีกินอาหารแล้ว',
    Icons.restaurant_outlined,
  ),
  brush(
    FelineCareActivity.brush,
    'แปรงขน',
    'แปรงขนแล้ว',
    'ขาวมณีหลับตาอย่างสบาย',
    Icons.brush_outlined,
  );

  const _CareActivity(
    this.kind,
    this.label,
    this.done,
    this.feedback,
    this.icon,
  );

  final FelineCareActivity kind;
  final String label;
  final String done;
  final String feedback;
  final IconData icon;
}
