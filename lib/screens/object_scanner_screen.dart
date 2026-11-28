import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/m3_theme.dart';
import '../features/device_model/application/model_benchmark.dart';
import '../features/device_model/domain/model_lifecycle.dart';
import '../features/device_model/domain/model_manifest.dart';
import '../features/media_practice/application/object_scanner_use_cases.dart';
import '../features/media_practice/domain/media_practice_contracts.dart';
import '../features/vocabulary/domain/vocabulary_failure.dart';
import '../features/vocabulary/domain/vocabulary_word.dart';
import '../features/vocabulary/application/vocabulary_use_cases.dart';
import '../runtime/app_dependencies.dart';
import '../navigation/app_routes.dart';
import '../features/voice/application/voice_use_cases.dart';
import '../voice/voice_models.dart';
import '../widgets/adaptive_content_pane.dart';
import 'device_permission_center_screen.dart';
import 'add_vocab_screen.dart';

class ObjectScannerScreen extends StatefulWidget {
  const ObjectScannerScreen({
    super.key,
    this.scanner,
    this.voice,
    this.targetCategoryId,
    this.targetCategoryName,
  });

  final ObjectScannerController? scanner;
  final VoiceUseCases? voice;
  final String? targetCategoryId;
  final String? targetCategoryName;

  @override
  State<ObjectScannerScreen> createState() => _ObjectScannerScreenState();
}

class _ObjectScannerScreenState extends State<ObjectScannerScreen>
    with WidgetsBindingObserver {
  static const _viewfinderSurface = Color(0xFF0D1322);
  static const _modelPreparationLabel = 'กำลังดาวน์โหลดและตรวจสอบโมเดล';
  final _panelScroll = ScrollController(keepScrollOffset: false);
  ObjectScannerController? _scanner;
  late final VoiceUseCases _voice;
  bool _ownsVoice = false;
  bool _initializing = true;
  bool _capturing = false;
  bool _downloading = false;
  bool _benchmarking = false;
  bool _modelUnavailable = false;
  bool _accepted = false;
  bool _saving = false;
  bool _editingManual = false;
  String? _expectedOwnerId;
  String? _error;
  CameraFailureCode? _initializationFailure;
  CameraFailureCode? _captureFailure;
  ObjectScanResult? _result;
  List<ModelBenchmarkResult> _benchmarks = const [];
  ModelCancellation? _cancellation;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _voice = widget.voice ?? VoiceUseCases.createScanner();
    _ownsVoice = widget.voice == null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_scanner != null) return;
    _scanner =
        widget.scanner ?? AppDependenciesScope.maybeOf(context)?.objectScanner;
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialize());
  }

  Future<void> _initialize() async {
    final scanner = _scanner;
    if (scanner == null) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'ฟีเจอร์กล้องยังไม่พร้อมใช้งานบนอุปกรณ์นี้';
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _initializing = true;
        _error = null;
        _initializationFailure = null;
      });
    }
    try {
      final owners = AppDependenciesScope.maybeOf(context)?.localOwners;
      if (owners != null) {
        final owner = await owners.getOrCreateActiveOwner();
        if (_expectedOwnerId != null && owner.id != _expectedOwnerId) {
          throw const VocabularyNotFoundFailure();
        }
        _expectedOwnerId = owner.id;
      }
      if (!mounted) return;
      await scanner.initialize();
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = null;
          _initializationFailure = null;
        });
      }
    } on CameraPracticeException catch (error) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _modelUnavailable = error.code == CameraFailureCode.modelUnavailable;
          _initializationFailure = error.code;
          _error = _cameraFailureText(error.code);
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'อ่านบัญชีในเครื่องไม่สำเร็จ กรุณากลับแล้วลองอีกครั้ง';
        });
      }
    }
  }

  Future<void> _capture() async {
    final scanner = _scanner;
    if (scanner == null || _capturing || _saving || _editingManual) return;
    if (_result?.vocabulary != null) _voice.stop().ignore();
    final cancellation = ModelCancellation();
    _cancellation = cancellation;
    setState(() {
      _capturing = true;
      _accepted = false;
      _error = null;
      _result = null;
      _captureFailure = null;
    });
    try {
      final result = await scanner.captureAndClassify(
        cancellation: cancellation,
      );
      if (!mounted || cancellation.isCancelled) return;
      setState(() => _result = result);
      if (result.vocabulary case final vocabulary?) {
        Future<void>.sync(
          () => _voice.prepare(_scannerVoiceRequest(vocabulary.englishWord)),
        ).ignore();
      }
    } on CameraPracticeException catch (error) {
      if (mounted) {
        setState(() {
          _error = _cameraFailureText(error.code);
          _captureFailure = error.code;
        });
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
      _cancellation = null;
    }
  }

  Future<void> _downloadModel() async {
    final scanner = _scanner;
    if (scanner == null || _downloading) return;
    final cancellation = ModelCancellation();
    _cancellation = cancellation;
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      await scanner.downloadModel(cancellation: cancellation);
      if (!mounted) return;
      setState(() {
        _modelUnavailable = false;
        _initializing = true;
      });
      await _initialize();
    } on ModelLifecycleException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = switch (error.code) {
          ModelFailureCode.cancelled => 'ยกเลิกการดาวน์โหลดแล้ว',
          ModelFailureCode.checksumMismatch || ModelFailureCode.sizeMismatch =>
            'โมเดลไม่ผ่านการตรวจสอบและจะไม่ถูกเปิดใช้งาน',
          _ => 'ดาวน์โหลดโมเดลไม่สำเร็จ กรุณาตรวจอินเทอร์เน็ตแล้วลองใหม่',
        };
      });
    } finally {
      if (mounted) setState(() => _downloading = false);
      _cancellation = null;
    }
  }

  Future<void> _benchmarkModel() async {
    final scanner = _scanner;
    if (scanner == null || _benchmarking) return;
    setState(() {
      _benchmarking = true;
      _benchmarks = const [];
      _error = null;
    });
    try {
      final results = await scanner.benchmarkModel();
      if (mounted) setState(() => _benchmarks = results);
    } on ModelLifecycleException {
      if (mounted) {
        setState(
          () => _error = 'ไม่สามารถทดสอบประสิทธิภาพโมเดลบนเครื่องนี้ได้',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'การทดสอบประสิทธิภาพโมเดลไม่สำเร็จ');
      }
    } finally {
      if (mounted) setState(() => _benchmarking = false);
    }
  }

  Future<void> _accept() async {
    final scanner = _scanner;
    final result = _result;
    if (scanner == null ||
        result == null ||
        result.vocabulary == null ||
        _saving ||
        _editingManual ||
        _accepted) {
      return;
    }
    final owners = AppDependenciesScope.maybeOf(context)?.localOwners;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (owners != null) {
        final owner = await owners.getOrCreateActiveOwner();
        if (owner.id != _expectedOwnerId) {
          throw const VocabularyNotFoundFailure();
        }
      }
      if (!mounted) return;
      final word = await scanner.accept(
        result,
        categoryId: widget.targetCategoryId,
        expectedOwnerId: _expectedOwnerId,
      );
      if (owners != null) {
        final owner = await owners.getOrCreateActiveOwner();
        if (owner.id != _expectedOwnerId || word.ownerId != owner.id) {
          throw const VocabularyNotFoundFailure();
        }
      }
      if (!mounted) return;
      if (widget.targetCategoryId != null &&
          word.categoryId != widget.targetCategoryId) {
        throw const VocabularyNotFoundFailure();
      }
      setState(() {
        _accepted = true;
        _saving = false;
      });
      if (widget.targetCategoryId != null) {
        Navigator.of(context).pop<VocabularyWord>(word);
      }
    } on VocabularyNotFoundFailure {
      _showSaveFailure('บัญชีหรือชุดคำเปลี่ยนแล้ว กรุณากลับไปเลือกชุดใหม่');
    } catch (_) {
      _showSaveFailure('บันทึกคำศัพท์ไม่สำเร็จ กรุณาลองอีกครั้ง');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showSaveFailure(String message) {
    if (!mounted) return;
    setState(() => _error = message);
    if (_panelScroll.hasClients) _panelScroll.jumpTo(0);
  }

  Future<void> _correctManually() async {
    if (_editingManual || _saving || _capturing) return;
    final dependencies = AppDependenciesScope.maybeOf(context);
    final vocabulary = dependencies?.vocabulary;
    final scanner = _scanner;
    final result = _result;
    var categoryId = widget.targetCategoryId;
    final ownerId = _expectedOwnerId;
    if (dependencies == null ||
        vocabulary == null ||
        scanner == null ||
        ownerId == null ||
        (result == null &&
            _captureFailure != CameraFailureCode.noConfidentMatch)) {
      return;
    }
    if (categoryId == null) {
      final categories = await vocabulary.watchCategories().first;
      if (categories.isNotEmpty) {
        categoryId = categories.first.id;
      } else {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('กรุณาสร้างชุดคำศัพท์ในคลังคำก่อนเพิ่มคำใหม่'),
            ),
          );
        }
        return;
      }
    }
    final targetId = categoryId;
    setState(() {
      _editingManual = true;
      _error = null;
    });
    try {
      await _requireManualContext(
        dependencies,
        result,
        targetId,
        ownerId,
        scanner,
      );
      await scanner.pause();
      try {
        await _voice.stop();
      } catch (_) {
        // Audio failure must not prevent a manual word correction.
      }
      await _requireManualContext(
        dependencies,
        result,
        targetId,
        ownerId,
        scanner,
      );
      if (!mounted) return;
      final draft = CreateWordCommand(
        categoryId: targetId,
        spelling:
            result?.vocabulary?.englishWord ?? result?.primary.label ?? '',
        meaning: '',
        partOfSpeech: '',
        source: 'object-scanner:manualCorrection',
      );
      final saved = await AppNavigator.pushPage<VocabularyWord>(
        context,
        AppPage<VocabularyWord>(
          name: 'vocabulary/camera-manual-correction',
          builder: (_) => AddWordScreen(
            categoryId: targetId,
            categoryName: widget.targetCategoryName,
            vocabulary: vocabulary,
            expectedOwnerId: ownerId,
            initialDraft: draft,
          ),
        ),
      );
      await _requireManualContext(
        dependencies,
        result,
        targetId,
        ownerId,
        scanner,
      );
      if (saved != null) {
        if (saved.categoryId != targetId || saved.ownerId != ownerId) {
          throw const VocabularyNotFoundFailure();
        }
        if (!mounted) return;
        setState(() {
          _accepted = true;
          _editingManual = false;
        });
        Navigator.of(context).pop<VocabularyWord>(saved);
        return;
      }
      await scanner.resume();
      await _requireManualContext(
        dependencies,
        result,
        targetId,
        ownerId,
        scanner,
      );
      if (mounted) setState(() {});
    } on VocabularyNotFoundFailure {
      if (mounted) {
        setState(
          () => _error = 'บัญชีหรือชุดคำเปลี่ยนแล้ว กรุณากลับไปเลือกชุดใหม่',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'เปิดหน้ากรอกคำหรือกลับไปใช้กล้องไม่สำเร็จ กรุณาลองอีกครั้ง',
        );
      }
    } finally {
      if (mounted) setState(() => _editingManual = false);
    }
  }

  Future<void> _requireManualContext(
    AppDependencies dependencies,
    ObjectScanResult? result,
    String categoryId,
    String ownerId,
    ObjectScannerController scanner,
  ) async {
    bool current() =>
        mounted &&
        identical(AppDependenciesScope.maybeOf(context), dependencies) &&
        identical(_result, result) &&
        identical(_scanner, scanner) &&
        (widget.targetCategoryId == null ||
            widget.targetCategoryId == categoryId) &&
        _expectedOwnerId == ownerId;
    final owners = dependencies.localOwners;
    if (!current() || owners == null) throw const VocabularyNotFoundFailure();
    final owner = await owners.getOrCreateActiveOwner();
    if (!current() || owner.id != ownerId) {
      throw const VocabularyNotFoundFailure();
    }
  }

  VoiceRequest _scannerVoiceRequest(String text) => VoiceRequest.create(
    text: text,
    language: 'en',
    voiceId: 'device-default',
    speed: 0.9,
    mode: VoiceMode.practice,
    deviceOnly: true,
    contentId: 'scanner-vocabulary',
    contentType: 'object-scanner',
  );

  Future<void> _speak(String text) async {
    if (_editingManual) return;
    final result = _result;
    bool current() => mounted && !_editingManual && identical(_result, result);
    try {
      await _voice.speak(_scannerVoiceRequest(text));
    } on VoiceFailure catch (failure) {
      if (current() && failure.category != VoiceFailureCategory.cancelled) {
        setState(() {
          _error = failure.category == VoiceFailureCategory.modelUnavailable
              ? 'ยังไม่มีเสียงภาษาอังกฤษออฟไลน์ ติดตั้งเสียงในตั้งค่า Android แล้วลองใหม่'
              : 'ระบบอ่านออกเสียงไม่พร้อมใช้งาน';
        });
      }
    } catch (_) {
      if (current()) setState(() => _error = 'ระบบอ่านออกเสียงไม่พร้อมใช้งาน');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final scanner = _scanner;
    if (scanner == null) return;
    // The OS permission dialog can pause and resume the app during initialization.
    if (_initializing) return;
    if (state == AppLifecycleState.resumed) {
      if (_editingManual || _initializationFailure != null) return;
      scanner
          .resume()
          .then((_) {
            if (mounted) setState(() => _error = null);
          })
          .catchError((_) {
            if (mounted) setState(() => _error = 'เปิดกล้องอีกครั้งไม่สำเร็จ');
          });
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _cancellation?.cancel();
      _voice.stop().ignore();
      scanner.pause();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancellation?.cancel();
    _panelScroll.dispose();
    final scanner = _scanner;
    if (scanner != null) unawaited(scanner.pause());
    if (!_ownsVoice) _voice.stop().ignore();
    _voice.disposeIfOwned(_ownsVoice);
    // Runtime-owned scanners are disposed by AppDependencies. Injected test
    // scanners are owned by the caller.
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => M3Theme.porcelainPage(_buildPage);

  Widget _buildPage(BuildContext context) {
    final scanner = _scanner;
    final result = _result;
    final vocabulary = result?.vocabulary;
    final dependencies = AppDependenciesScope.maybeOf(context);
    final canCorrectManually =
        widget.targetCategoryId != null &&
        _expectedOwnerId != null &&
        dependencies?.localOwners != null &&
        dependencies?.vocabulary != null &&
        (result != null ||
            _captureFailure == CameraFailureCode.noConfidentMatch);
    final preview = _ScannerViewfinder(
      recognizedWord: vocabulary?.englishWord,
      confidence: result?.matchedClassification?.confidence,
      preview: _initializing || _downloading
          ? Center(
              child: CircularProgressIndicator(
                color: Colors.white,
                semanticsLabel: _modelUnavailable && _downloading
                    ? _modelPreparationLabel
                    : 'กำลังเปิดกล้อง',
              ),
            )
          : scanner?.isReady == true
          ? scanner!.buildPreview()
          : const Icon(
              Icons.no_photography_outlined,
              size: 48,
              color: Colors.white70,
            ),
    );
    return PopScope(
      canPop: !_saving && !_editingManual,
      child: Scaffold(
        backgroundColor: _viewfinderSurface,
        appBar: AppBar(
          toolbarHeight: M3Theme.appBarToolbarHeight(context),
          centerTitle: true,
          backgroundColor: _viewfinderSurface,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: SystemUiOverlayStyle.light,
          titleTextStyle: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
          title: Column(
            children: [
              const Text(
                'LiteRT AI Scanner',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.12),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF085951),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Text(
                    '${ModelManifest.fieldImageClassifier.outputShape.last} คลาส',
                    style: Theme.of(
                      context,
                    ).textTheme.labelSmall?.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
        body: SafeArea(
          top: false,
          child: AdaptiveContentPane(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide =
                    constraints.maxWidth >= 560 &&
                    constraints.maxWidth > constraints.maxHeight * 1.25;
                final previewFlex = result == null
                    ? 6
                    : !wide && constraints.maxHeight < 620
                    ? 3
                    : 4;
                final panel = _buildPanel(
                  context,
                  result: result,
                  canCorrectManually: canCorrectManually,
                  wide: wide,
                );
                return Flex(
                  direction: wide ? Axis.horizontal : Axis.vertical,
                  children: [
                    Expanded(flex: previewFlex, child: preview),
                    Expanded(flex: 10 - previewFlex, child: panel),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPanel(
    BuildContext context, {
    required ObjectScanResult? result,
    required bool canCorrectManually,
    required bool wide,
  }) {
    final colors = Theme.of(context).colorScheme;
    final ready = _scanner?.isReady == true;
    final vocabulary = result?.vocabulary;
    final categoryName =
        widget.targetCategoryName ??
        (widget.targetCategoryId == null ? vocabulary?.category : null);
    final canCapture =
        ready &&
        !_initializing &&
        !_downloading &&
        !_capturing &&
        !_saving &&
        !_editingManual;
    final permanentlyDenied =
        _initializationFailure == CameraFailureCode.permissionPermanentlyDenied;
    final captureLabel = _capturing
        ? 'กำลังวิเคราะห์...'
        : result == null
        ? 'ถ่ายภาพและวิเคราะห์'
        : 'ถ่ายใหม่';
    final captureIcon = _capturing
        ? const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: 'กำลังวิเคราะห์ภาพ',
            ),
          )
        : const Icon(Icons.camera_alt_outlined);
    const captureKey = ValueKey<String>('object-scanner-capture-button');
    const actionSize = Size(48, 48);

    return Material(
      color: colors.surface,
      borderRadius: wide
          ? const BorderRadius.horizontal(left: Radius.circular(24))
          : const BorderRadius.vertical(top: Radius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!wide)
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Expanded(
            child: SingleChildScrollView(
              key: ObjectKey(result),
              controller: _panelScroll,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_modelUnavailable && _downloading)
                    Semantics(
                      liveRegion: true,
                      child: const Text(_modelPreparationLabel),
                    ),
                  if (_error case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        error,
                        key: const ValueKey<String>('object-scanner-error'),
                        style: TextStyle(color: colors.error),
                      ),
                    ),
                  if (result != null)
                    _ScanResultDetails(
                      result: result,
                      onSpeak: vocabulary == null || _editingManual
                          ? null
                          : () => _speak(vocabulary.englishWord),
                    ),
                  if (categoryName != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text('เก็บในชุด $categoryName'),
                    ),
                  if (canCorrectManually) ...[
                    if (vocabulary == null)
                      const Text(
                        'ผลสแกนยังไม่ยืนยันชื่อวัตถุ คุณกรอกคำและคำแปลเองก่อนบันทึกได้',
                      ),
                    OutlinedButton.icon(
                      key: const ValueKey('object-scanner-manual-correction'),
                      onPressed: _editingManual || _saving
                          ? null
                          : _correctManually,
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('กรอกคำเอง'),
                      style: OutlinedButton.styleFrom(minimumSize: actionSize),
                    ),
                  ],
                  if (!_modelUnavailable &&
                      _error != null &&
                      _scanner != null &&
                      !ready)
                    OutlinedButton.icon(
                      key: const ValueKey<String>(
                        'object-scanner-retry-camera',
                      ),
                      onPressed: permanentlyDenied
                          ? () => AppNavigator.pushPage<void>(
                              context,
                              AppPage<void>(
                                name: 'settings/device-permissions',
                                builder: (_) =>
                                    const DevicePermissionCenterScreen(),
                              ),
                            )
                          : _initialize,
                      icon: Icon(
                        permanentlyDenied
                            ? Icons.settings_outlined
                            : Icons.refresh,
                      ),
                      label: Text(
                        permanentlyDenied
                            ? 'เปิดศูนย์สิทธิ์อุปกรณ์'
                            : 'ลองเปิดกล้องอีกครั้ง',
                      ),
                      style: OutlinedButton.styleFrom(minimumSize: actionSize),
                    ),
                  if (ready)
                    OutlinedButton.icon(
                      key: const ValueKey<String>(
                        'object-scanner-benchmark-model',
                      ),
                      onPressed:
                          _benchmarking ||
                              _capturing ||
                              _saving ||
                              _editingManual
                          ? null
                          : _benchmarkModel,
                      icon: _benchmarking
                          ? const SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                semanticsLabel: 'กำลังทดสอบประสิทธิภาพโมเดล',
                              ),
                            )
                          : const Icon(Icons.speed_outlined),
                      label: Text(
                        _benchmarking
                            ? 'กำลังทดสอบประสิทธิภาพ…'
                            : 'ทดสอบประสิทธิภาพบนเครื่องนี้',
                      ),
                      style: OutlinedButton.styleFrom(minimumSize: actionSize),
                    ),
                  if (_benchmarks.isNotEmpty)
                    Card(
                      key: const ValueKey<String>(
                        'object-scanner-benchmark-result',
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('ผลทดสอบโมเดลบนเครื่องนี้'),
                            for (final result in _benchmarks)
                              Text(_benchmarkSummary(result)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_modelUnavailable)
                  FilledButton.icon(
                    key: const ValueKey<String>(
                      'object-scanner-download-model',
                    ),
                    onPressed: _downloading
                        ? () => _cancellation?.cancel()
                        : _downloadModel,
                    icon: Icon(_downloading ? Icons.stop : Icons.download),
                    label: Text(
                      _downloading
                          ? 'ยกเลิกดาวน์โหลด'
                          : 'ดาวน์โหลดโมเดลที่ตรวจสอบแล้ว',
                    ),
                    style: FilledButton.styleFrom(minimumSize: actionSize),
                  )
                else if (vocabulary == null)
                  FilledButton.icon(
                    key: captureKey,
                    onPressed: canCapture ? _capture : null,
                    icon: captureIcon,
                    label: Text(captureLabel),
                    style: FilledButton.styleFrom(minimumSize: actionSize),
                  )
                else ...[
                  FilledButton.tonalIcon(
                    key: captureKey,
                    onPressed: canCapture ? _capture : null,
                    icon: captureIcon,
                    label: Text(captureLabel),
                    style: FilledButton.styleFrom(minimumSize: actionSize),
                  ),
                  FilledButton.icon(
                    key: const ValueKey<String>('object-scanner-save-word'),
                    onPressed: _accepted || _saving || _editingManual
                        ? null
                        : _accept,
                    icon: Icon(_accepted ? Icons.check : Icons.add),
                    label: Text(
                      _accepted
                          ? 'บันทึกแล้ว'
                          : _saving
                          ? 'กำลังบันทึก...'
                          : 'เพิ่มเข้าคลัง',
                    ),
                    style: FilledButton.styleFrom(
                      minimumSize: actionSize,
                      backgroundColor: M3Theme.mastery,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _cameraFailureText(CameraFailureCode code) => switch (code) {
    CameraFailureCode.permissionDenied =>
      'ไม่ได้รับสิทธิ์ใช้กล้อง จึงยังสแกนวัตถุไม่ได้',
    CameraFailureCode.permissionPermanentlyDenied =>
      'สิทธิ์กล้องถูกปิดถาวร กรุณาเปิดจากการตั้งค่าระบบ',
    CameraFailureCode.modelUnavailable =>
      'ยังไม่มีโมเดลที่ตรวจสอบแล้ว กรุณาดาวน์โหลดโมเดลเมื่อออนไลน์',
    CameraFailureCode.cancelled => 'ยกเลิกการสแกนแล้ว',
    CameraFailureCode.invalidImage => 'รูปภาพนี้ไม่สามารถนำมาวิเคราะห์ได้',
    CameraFailureCode.noConfidentMatch =>
      'ยังระบุวัตถุไม่ได้ ลองเพิ่มแสงและถ่ายวัตถุทีละชิ้น',
    CameraFailureCode.captureFailed => 'ถ่ายภาพหรือวิเคราะห์ไม่สำเร็จ',
    CameraFailureCode.unavailable ||
    CameraFailureCode.initializationFailed => 'กล้องไม่พร้อมใช้งานบนอุปกรณ์นี้',
  };

  String _benchmarkSummary(ModelBenchmarkResult result) {
    final medianMs = (result.medianMicros / 1000).toStringAsFixed(1);
    final p90Ms = (result.p90Micros / 1000).toStringAsFixed(1);
    final peakMb = (result.peakWorkingSetBytes / (1024 * 1024)).toStringAsFixed(
      1,
    );
    final mode = result.delegate == ModelDelegate.cpu
        ? 'โหมดมาตรฐาน'
        : 'โหมดเร่งความเร็ว';
    return '$mode · '
        'ทดสอบ ${result.sampleSize} ครั้ง · '
        'เวลากลาง $medianMs มิลลิวินาที · '
        '90% ไม่เกิน $p90Ms มิลลิวินาที · '
        'หน่วยความจำสูงสุด $peakMb MB';
  }
}

final class _ScannerViewfinder extends StatelessWidget {
  const _ScannerViewfinder({
    required this.preview,
    this.recognizedWord,
    this.confidence,
  });

  final Widget preview;
  final String? recognizedWord;
  final double? confidence;

  @override
  Widget build(BuildContext context) {
    const highlight = Color(0xFF76E6C5);
    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: preview),
          const IgnorePointer(
            child: CustomPaint(painter: _ViewfinderCorners()),
          ),
          if (recognizedWord case final word?)
            ExcludeSemantics(
              child: Center(
                child: FractionallySizedBox(
                  widthFactor: 0.76,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xDD0D1322),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: highlight),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        child: Text(
                          confidence == null
                              ? 'ตรวจพบ $word'
                              : '$word · ${(confidence! * 100).round()}%',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(
                            context,
                          ).textTheme.labelLarge?.copyWith(color: highlight),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

final class _ViewfinderCorners extends CustomPainter {
  const _ViewfinderCorners();

  @override
  void paint(Canvas canvas, Size size) {
    final frame = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width * 0.74,
      height: size.height * 0.75,
    );
    final leg = (frame.size.shortestSide * 0.18).clamp(0.0, 28.0).toDouble();
    final corners = Path()
      ..moveTo(frame.left, frame.top + leg)
      ..lineTo(frame.left, frame.top)
      ..lineTo(frame.left + leg, frame.top)
      ..moveTo(frame.right - leg, frame.top)
      ..lineTo(frame.right, frame.top)
      ..lineTo(frame.right, frame.top + leg)
      ..moveTo(frame.left, frame.bottom - leg)
      ..lineTo(frame.left, frame.bottom)
      ..lineTo(frame.left + leg, frame.bottom)
      ..moveTo(frame.right - leg, frame.bottom)
      ..lineTo(frame.right, frame.bottom)
      ..lineTo(frame.right, frame.bottom - leg);
    canvas.drawPath(
      corners,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 6
        ..color = Colors.black54,
    );
    canvas.drawPath(
      corners,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3
        ..color = const Color(0xFF76E6C5),
    );
  }

  @override
  bool shouldRepaint(_ViewfinderCorners oldDelegate) => false;
}

final class _ScanResultDetails extends StatelessWidget {
  const _ScanResultDetails({required this.result, this.onSpeak});

  final ObjectScanResult result;
  final VoidCallback? onSpeak;

  @override
  Widget build(BuildContext context) {
    final vocabulary = result.vocabulary;
    final displayedClassification =
        result.matchedClassification ?? result.primary;
    final confidence = (displayedClassification.confidence * 100)
        .toStringAsFixed(1);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('คำศัพท์จากภาพ', style: theme.textTheme.labelMedium),
        const SizedBox(height: 4),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              vocabulary?.englishWord ?? displayedClassification.label,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            if (vocabulary != null && vocabulary.phonetic.trim().isNotEmpty)
              Text(vocabulary.phonetic, style: theme.textTheme.bodyMedium),
            if (vocabulary != null)
              Text(
                'CEFR ${vocabulary.cefrLevel} · ${vocabulary.category}',
                style: theme.textTheme.labelMedium,
              ),
            if (vocabulary != null)
              OutlinedButton.icon(
                onPressed: onSpeak,
                icon: const Icon(Icons.volume_up_outlined),
                label: const Text('ฟังเสียง'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (vocabulary != null)
          DecoratedBox(
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('ความหมาย', style: theme.textTheme.labelMedium),
                  Text(
                    vocabulary.thaiTranslation,
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
            ),
          )
        else
          const Text(
            'ยังไม่มีคำแปลที่ตรวจสอบแล้วสำหรับคำนี้ ถ้าชื่อไม่ตรงกับภาพ ลองถ่ายใหม่อีกครั้ง',
          ),
        const SizedBox(height: 8),
        Text(
          'ความมั่นใจจากโมเดล: $confidence%',
          style: theme.textTheme.bodySmall,
        ),
        Text('ผลจากโมเดลสแกนวัตถุในอุปกรณ์', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
      ],
    );
  }
}
