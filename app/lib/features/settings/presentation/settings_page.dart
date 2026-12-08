import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/config/settings.dart';
import '../../../core/config/visibility_controller.dart';
import '../../../core/network/api_client.dart';
import '../../../core/state/live_controller.dart';
import '../../../core/state/live_state.dart';
import '../../../core/theme/theme_controller.dart';
import '../../../core/theme/theme_settings.dart';
import '../../../shared/widgets/app_snack_bar.dart';
import '../../../shared/widgets/page_scaffold.dart';
import '../../../shared/widgets/status_pill.dart';

class SettingsPage extends ConsumerStatefulWidget {
  const SettingsPage({super.key});

  @override
  ConsumerState<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends ConsumerState<SettingsPage> {
  static const _autoSaveDelay = Duration(milliseconds: 1200);

  final _formKey = GlobalKey<FormState>();
  late final String _sessionId;
  late final TextEditingController _serverController;
  late final TextEditingController _tokenController;
  late final TextEditingController _nameController;
  late double _warningThreshold;
  late double _criticalThreshold;

  Timer? _saveTimer;
  bool _showServerUrlInMenus = DockyardSettings.defaultShowServerUrl;
  bool _displayAccentColorOnSortedStats =
      DockyardSettings.defaultDisplayAccentColorOnSortedStats;
  bool _testing = false;
  _TestResult? _testResult;

  @override
  void initState() {
    super.initState();
    _sessionId = ref.read(activeSessionIdProvider);
    final session = ref.read(activeSessionProvider);
    _serverController = TextEditingController(text: session.settings.serverUrl);
    _tokenController = TextEditingController(text: session.settings.adminToken);
    _nameController = TextEditingController(text: session.name);
    final thresholds = _normalizedThresholds(
      session.settings.warningThreshold,
      session.settings.criticalThreshold,
    );
    _warningThreshold = thresholds.warning;
    _criticalThreshold = thresholds.critical;
    _showServerUrlInMenus = session.settings.showServerUrl;
    _displayAccentColorOnSortedStats =
        session.settings.displayAccentColorOnSortedStats;
  }

  @override
  void deactivate() {
    final hadPendingSave = _saveTimer?.isActive ?? false;
    _saveTimer?.cancel();
    if (hadPendingSave) {
      // Persist the last edit before this page is torn down (for example when
      // switching sessions). The async tail cannot touch the UI after dispose.
      unawaited(_save(updateUi: false));
    }
    super.deactivate();
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _serverController.dispose();
    _tokenController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  static ({double warning, double critical}) _normalizedThresholds(
    double warning,
    double critical,
  ) {
    var nextWarning = _snapThreshold(warning).clamp(0.0, 95.0);
    var nextCritical = _snapThreshold(critical).clamp(5.0, 100.0);
    if (nextCritical - nextWarning < DockyardSettings.thresholdGap) {
      nextCritical = nextWarning + DockyardSettings.thresholdGap;
    }
    return (warning: nextWarning, critical: nextCritical);
  }

  static double _snapThreshold(double value) =>
      (value / DockyardSettings.thresholdStep).round() *
      DockyardSettings.thresholdStep;

  @override
  Widget build(BuildContext context) {
    final visibility = ref.watch(fieldVisibilityProvider);
    return PageScaffold(
      title: 'Settings',
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _SettingsSection(
              icon: Icons.lan_rounded,
              title: 'Daemon connection',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Form(
                    key: _formKey,
                    child: Column(
                      children: [
                        TextFormField(
                          controller: _serverController,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.next,
                          autocorrect: false,
                          obscureText: !visibility.showServerUrl,
                          validator: DockyardSettings.validateServerUrl,
                          onChanged: (_) => _scheduleSave(),
                          decoration: InputDecoration(
                            labelText: 'Server URL',
                            hintText: 'https://dockyard.example.com',
                            prefixIcon: const Icon(Icons.link_rounded),
                            suffixIcon: IconButton(
                              tooltip: visibility.showServerUrl
                                  ? 'Hide server URL'
                                  : 'Show server URL',
                              onPressed: () => unawaited(
                                ref
                                    .read(fieldVisibilityProvider.notifier)
                                    .setShowServerUrl(
                                      !visibility.showServerUrl,
                                    ),
                              ),
                              icon: Icon(
                                visibility.showServerUrl
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Show server URL in other menus'),
                          value: _showServerUrlInMenus,
                          onChanged: _setShowServerUrlInMenus,
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _tokenController,
                          obscureText: !visibility.showAdminToken,
                          autocorrect: false,
                          enableSuggestions: false,
                          validator: DockyardSettings.validateAdminToken,
                          onChanged: (_) {
                            setState(() {});
                            _scheduleSave();
                          },
                          decoration: InputDecoration(
                            labelText: 'Admin token',
                            hintText: 'DOCKYARD_ADMIN_TOKEN',
                            helperText:
                                'Must match the token configured on the '
                                'daemon.',
                            prefixIcon: const Icon(Icons.key_rounded),
                            suffixIcon: IconButton(
                              tooltip: visibility.showAdminToken
                                  ? 'Hide token'
                                  : 'Show token',
                              onPressed: () => unawaited(
                                ref
                                    .read(fieldVisibilityProvider.notifier)
                                    .setShowAdminToken(
                                      !visibility.showAdminToken,
                                    ),
                              ),
                              icon: Icon(
                                visibility.showAdminToken
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _nameController,
                    textInputAction: TextInputAction.done,
                    onChanged: (_) => _scheduleSave(),
                    onFieldSubmitted: (_) => _save(),
                    decoration: const InputDecoration(
                      labelText: 'Session name (optional)',
                      hintText: 'Home lab',
                      prefixIcon: Icon(Icons.label_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _testing ? null : _testConnection,
                        icon: _testing
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(
                                Icons.wifi_tethering_rounded,
                                size: 18,
                              ),
                        label: const Text('Test connection'),
                      ),
                      TextButton.icon(
                        onPressed: _tokenController.text.isEmpty
                            ? null
                            : _confirmClearToken,
                        icon: const Icon(Icons.key_off_rounded, size: 18),
                        label: const Text('Clear token'),
                      ),
                    ],
                  ),
                  if (_testResult case final result?) ...[
                    const SizedBox(height: 16),
                    _TestBanner(result: result),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            _SettingsSection(
              icon: Icons.notifications_active_rounded,
              title: 'Alert thresholds',
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final theme = Theme.of(context);
                  final warning = _ThresholdSlider(
                    key: const ValueKey('warning-threshold-slider'),
                    icon: Icons.warning_amber_rounded,
                    label: 'Warning at',
                    value: _warningThreshold,
                    min: DockyardSettings.minThreshold,
                    max: DockyardSettings.maxThreshold,
                    allowedMin: DockyardSettings.minThreshold,
                    allowedMax:
                        _criticalThreshold - DockyardSettings.thresholdGap,
                    color: theme.brightness == Brightness.dark
                        ? Colors.orange.shade300
                        : Colors.orange.shade800,
                    onChanged: _setWarningThreshold,
                  );
                  final critical = _ThresholdSlider(
                    key: const ValueKey('critical-threshold-slider'),
                    icon: Icons.error_outline_rounded,
                    label: 'Critical at',
                    value: _criticalThreshold,
                    min: DockyardSettings.minThreshold,
                    max: DockyardSettings.maxThreshold,
                    allowedMin:
                        _warningThreshold + DockyardSettings.thresholdGap,
                    allowedMax: DockyardSettings.maxThreshold,
                    color: theme.colorScheme.error,
                    onChanged: _setCriticalThreshold,
                  );

                  if (constraints.maxWidth < 760) {
                    return Column(
                      children: [warning, const SizedBox(height: 20), critical],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: warning),
                      const SizedBox(width: 24),
                      Expanded(child: critical),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            _SettingsSection(
              icon: Icons.sort_rounded,
              title: 'Process list',
              child: SwitchListTile.adaptive(
                key: const ValueKey('display-accent-on-sorted-stats'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Display accent color on sorted stats'),
                subtitle: const Text(
                  'Highlight the currently sorted process column.',
                ),
                value: _displayAccentColorOnSortedStats,
                onChanged: _setDisplayAccentColorOnSortedStats,
              ),
            ),
            const SizedBox(height: 16),
            const _AppearanceSection(),
            const SizedBox(height: 16),
            const _LiveStatusSection(),
            const SizedBox(height: 16),
            const _AboutSection(),
          ],
        ),
      ),
    );
  }

  Future<void> _setShowServerUrlInMenus(bool value) async {
    setState(() => _showServerUrlInMenus = value);
    if (!mounted) return;
    final current = ref.read(sessionSettingsProvider(_sessionId));
    if (current.showServerUrl == value) return;
    await ref
        .read(sessionControllerProvider.notifier)
        .saveSettings(_sessionId, current.copyWith(showServerUrl: value));
  }

  Future<void> _setDisplayAccentColorOnSortedStats(bool value) async {
    setState(() => _displayAccentColorOnSortedStats = value);
    if (!mounted) return;
    final current = ref.read(sessionSettingsProvider(_sessionId));
    if (current.displayAccentColorOnSortedStats == value) return;
    await ref
        .read(sessionControllerProvider.notifier)
        .saveSettings(
          _sessionId,
          current.copyWith(displayAccentColorOnSortedStats: value),
        );
  }

  void _setWarningThreshold(double value) {
    final next = value.clamp(
      DockyardSettings.minThreshold,
      _criticalThreshold - DockyardSettings.thresholdGap,
    );
    if (next == _warningThreshold) return;
    setState(() => _warningThreshold = next);
    _saveThresholds();
  }

  void _setCriticalThreshold(double value) {
    final next = value.clamp(
      _warningThreshold + DockyardSettings.thresholdGap,
      DockyardSettings.maxThreshold,
    );
    if (next == _criticalThreshold) return;
    setState(() => _criticalThreshold = next);
    _saveThresholds();
  }

  void _saveThresholds() {
    final current = ref.read(sessionSettingsProvider(_sessionId));
    if (current.warningThreshold == _warningThreshold &&
        current.criticalThreshold == _criticalThreshold) {
      return;
    }
    unawaited(
      ref
          .read(sessionControllerProvider.notifier)
          .saveSettings(
            _sessionId,
            current.copyWith(
              warningThreshold: _warningThreshold,
              criticalThreshold: _criticalThreshold,
            ),
          ),
    );
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(_autoSaveDelay, () {
      _saveTimer = null;
      unawaited(_save());
    });
  }

  /// Persists connection edits after the debounce delay.
  ///
  /// Invalid input is left alone so the existing connection stays intact while
  /// the URL or token is still being typed.
  Future<void> _save({bool updateUi = true}) async {
    _saveTimer?.cancel();
    _saveTimer = null;
    if (!mounted) return;

    final session = ref.read(sessionProvider(_sessionId));
    if (session == null) return;

    final serverUrl = _serverController.text;
    final adminToken = _tokenController.text.trim();
    final name = _nameController.text.trim();
    final urlIsValid = DockyardSettings.validateServerUrl(serverUrl) == null;
    final tokenIsValid =
        DockyardSettings.validateAdminToken(adminToken) == null;
    final canKeepTokenEmpty =
        adminToken.isEmpty && session.settings.adminToken.isEmpty;

    if (!urlIsValid || (!tokenIsValid && !canKeepTokenEmpty)) {
      // Keep the last valid connection while the user is still typing, but do
      // not lose a session rename just because the connection is incomplete.
      if (name != session.name) {
        await ref
            .read(sessionControllerProvider.notifier)
            .rename(_sessionId, name);
      }
      return;
    }

    final settings = DockyardSettings(
      serverUrl: serverUrl,
      adminToken: adminToken,
      warningThreshold: session.settings.warningThreshold,
      criticalThreshold: session.settings.criticalThreshold,
      showServerUrl: _showServerUrlInMenus,
      displayAccentColorOnSortedStats: _displayAccentColorOnSortedStats,
      processSort: session.settings.processSort,
      processSortAscending: session.settings.processSortAscending,
    ).normalized();

    if (settings.serverUrl == session.settings.serverUrl &&
        settings.adminToken == session.settings.adminToken &&
        settings.showServerUrl == session.settings.showServerUrl &&
        settings.displayAccentColorOnSortedStats ==
            session.settings.displayAccentColorOnSortedStats &&
        name == session.name) {
      return;
    }

    await ref
        .read(sessionControllerProvider.notifier)
        .updateSession(_sessionId, settings: settings, name: name);
    if (mounted && updateUi) {
      setState(() => _testResult = null);
    }
  }

  Future<void> _testConnection() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _testing = true;
      _testResult = null;
    });

    final candidate = DockyardSettings(
      serverUrl: _serverController.text,
      adminToken: _tokenController.text,
    ).normalized();
    final client = ApiClient(settings: candidate);

    try {
      await client.testConnection();
      if (!mounted) return;
      setState(
        () => _testResult = const _TestResult(
          ok: true,
          message: 'Authenticated with the daemon successfully.',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(
        () => _testResult = _TestResult(ok: false, message: error.toString()),
      );
    } finally {
      client.close();
      if (mounted) setState(() => _testing = false);
    }
  }

  Future<void> _confirmClearToken() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear admin token?'),
        content: const Text(
          'Live updates and container actions will stop until you add a token '
          'again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear token'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    _tokenController.clear();
    final sessionId = _sessionId;
    final settings = ref.read(sessionSettingsProvider(sessionId));
    await ref
        .read(sessionControllerProvider.notifier)
        .saveSettings(sessionId, settings.copyWith(adminToken: ''));
    if (!mounted) return;
    setState(() => _testResult = null);
    AppSnackBar.show(
      ScaffoldMessenger.of(context),
      Theme.of(context),
      kind: AppSnackKind.success,
      message: 'Token cleared',
    );
  }
}

class _ThresholdSlider extends StatefulWidget {
  const _ThresholdSlider({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.allowedMin,
    required this.allowedMax,
    required this.color,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final double value;
  final double min;
  final double max;
  final double allowedMin;
  final double allowedMax;
  final Color color;
  final ValueChanged<double> onChanged;

  @override
  State<_ThresholdSlider> createState() => _ThresholdSliderState();
}

class _ThresholdSliderState extends State<_ThresholdSlider> {
  static const _updateDelay = Duration(milliseconds: 1200);
  static const _sliderUpdateDelay = Duration(milliseconds: 300);

  late final TextEditingController _valueController;
  late final FocusNode _valueFocusNode;
  Timer? _updateTimer;
  Timer? _sliderUpdateTimer;
  late double _sliderValue;
  bool _isDragging = false;

  @override
  void initState() {
    super.initState();
    _valueController = TextEditingController(text: _format(widget.value));
    _valueFocusNode = FocusNode()..addListener(_handleFocusChange);
    _sliderValue = widget.value;
  }

  @override
  void didUpdateWidget(covariant _ThresholdSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && oldWidget.value != widget.value) {
      _sliderValue = widget.value;
    }
    if (!_valueFocusNode.hasFocus && oldWidget.value != widget.value) {
      _setValueText(widget.value);
    }
  }

  @override
  void dispose() {
    _valueFocusNode.removeListener(_handleFocusChange);
    _valueFocusNode.dispose();
    _valueController.dispose();
    _updateTimer?.cancel();
    _sliderUpdateTimer?.cancel();
    super.dispose();
  }

  void _handleFocusChange() {
    if (mounted) setState(() {});
    if (!_valueFocusNode.hasFocus) _commitValue();
  }

  void _commitValue() {
    _updateTimer?.cancel();
    _updateTimer = null;
    _sliderUpdateTimer?.cancel();
    _sliderUpdateTimer = null;
    final parsed = double.tryParse(_valueController.text);
    if (parsed == null) {
      _setValueText(widget.value);
      return;
    }

    final snapped =
        (parsed / DockyardSettings.thresholdStep).round() *
        DockyardSettings.thresholdStep;
    final next = snapped.clamp(widget.allowedMin, widget.allowedMax);
    _setValueText(next);
    if (next != widget.value) widget.onChanged(next);
  }

  void _scheduleValueUpdate(String _) {
    _updateTimer?.cancel();
    _sliderUpdateTimer?.cancel();
    _sliderUpdateTimer = null;
    _sliderValue = widget.value;
    _updateTimer = Timer(_updateDelay, _commitValue);
  }

  void _handleSliderChangeStart(double _) {
    _updateTimer?.cancel();
    _updateTimer = null;
    _sliderUpdateTimer?.cancel();
    _sliderUpdateTimer = null;
    _isDragging = true;
  }

  void _handleSliderChanged(double value) {
    final next = _snapSliderValue(value);
    if (next == _sliderValue) return;
    setState(() => _sliderValue = next);
  }

  void _handleSliderChangeEnd(double value) {
    _isDragging = false;
    final next = _snapSliderValue(value);
    _sliderValue = next;
    _sliderUpdateTimer?.cancel();
    _sliderUpdateTimer = Timer(_sliderUpdateDelay, () {
      _sliderUpdateTimer = null;
      if (mounted && next != widget.value) widget.onChanged(next);
    });
  }

  double _snapSliderValue(double value) {
    final snapped =
        (value / DockyardSettings.thresholdStep).round() *
        DockyardSettings.thresholdStep;
    return snapped.clamp(widget.allowedMin, widget.allowedMax);
  }

  void _setValueText(double value) {
    final text = _format(value);
    if (_valueController.text == text) return;
    _valueController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  static String _format(double value) => value.toStringAsFixed(0);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final clamped = _sliderValue.clamp(widget.min, widget.max);
    final divisions =
        ((widget.max - widget.min) / DockyardSettings.thresholdStep).round();
    final percent = '${clamped.toStringAsFixed(0)}%';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(widget.icon, size: 18, color: widget.color),
                    const SizedBox(width: 8),
                    Text(
                      widget.label,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      '${widget.min.toStringAsFixed(0)}%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackShape: _ThresholdSliderTrackShape(
                            divisions: divisions,
                          ),
                        ),
                        child: Slider(
                          min: widget.min,
                          max: widget.max,
                          value: clamped,
                          label: percent,
                          activeColor: widget.color,
                          onChangeStart: _handleSliderChangeStart,
                          onChanged: _handleSliderChanged,
                          onChangeEnd: _handleSliderChangeEnd,
                        ),
                      ),
                    ),
                    Text(
                      '${widget.max.toStringAsFixed(0)}%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 76,
            child: TextField(
              key: ValueKey('${widget.label}-threshold-input'),
              controller: _valueController,
              focusNode: _valueFocusNode,
              expands: true,
              minLines: null,
              maxLines: null,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              textAlign: TextAlign.center,
              textAlignVertical: TextAlignVertical.center,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              onChanged: _scheduleValueUpdate,
              onSubmitted: (_) => _commitValue(),
              onTapOutside: (_) => _valueFocusNode.unfocus(),
              decoration: InputDecoration(
                isDense: true,
                suffixText: '%',
                contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ThresholdSliderTrackShape extends RoundedRectSliderTrackShape {
  const _ThresholdSliderTrackShape({required this.divisions});

  final int divisions;

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      additionalActiveTrackHeight: additionalActiveTrackHeight,
    );

    final tickShape = sliderTheme.tickMarkShape!;
    final tickWidth = tickShape
        .getPreferredSize(sliderTheme: sliderTheme, isEnabled: isEnabled)
        .width;
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: false,
    );
    final trackPadding = trackRect.height;
    final adjustedTrackWidth = trackRect.width - trackPadding;
    if (adjustedTrackWidth / divisions < 3 * tickWidth) return;

    for (var index = 0; index <= divisions; index++) {
      final dx =
          trackRect.left +
          index / divisions * adjustedTrackWidth +
          trackPadding / 2;
      tickShape.paint(
        context,
        Offset(dx, trackRect.center.dy),
        parentBox: parentBox,
        sliderTheme: sliderTheme,
        enableAnimation: enableAnimation,
        thumbCenter: thumbCenter,
        isEnabled: isEnabled,
        textDirection: textDirection,
      );
    }
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.55)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 19, color: scheme.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            if (subtitle case final text?) ...[
              const SizedBox(height: 8),
              Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.4,
                ),
              ),
            ],
            const SizedBox(height: 20),
            child,
          ],
        ),
      ),
    );
  }
}

class _AppearanceSection extends ConsumerWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final appearance = ref.watch(themeControllerProvider);
    final controller = ref.read(themeControllerProvider.notifier);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return _SettingsSection(
      icon: Icons.palette_outlined,
      title: 'Appearance',
      subtitle:
          'Pick the background and accent used across every session. '
          'Intensity controls how soft or vivid the colors appear.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _ColorChoiceRow(
            title: 'App',
            kind: 'background',
            selected: appearance.background,
            choices: ThemePalette.colors,
            intensity: appearance.backgroundIntensity,
            minIntensity: AppThemeState.minBackgroundIntensityFor(
              appearance.background,
            ),
            maxIntensity: AppThemeState.maxBackgroundIntensityFor(
              appearance.background,
            ),
            divisions: AppThemeState.backgroundIntensityDivisionsFor(
              appearance.background,
            ),
            onSelected: (choice) {
              if (choice.id == appearance.background.id) return;
              if (AppThemeState.isDisallowedColorPair(
                choice,
                appearance.accent,
              )) {
                _showDisallowedColorPairAlert(context, choice);
                return;
              }
              unawaited(controller.selectBackground(choice));
            },
            onIntensityChanged: (value) =>
                unawaited(controller.setBackgroundIntensity(value)),
          ),
          const SizedBox(height: 22),
          _ColorChoiceRow(
            title: 'Accent',
            kind: 'accent',
            selected: appearance.accent,
            choices: ThemePalette.colors,
            intensity: appearance.accentIntensity,
            minIntensity: 0,
            maxIntensity: AppThemeState.maxAccentIntensity,
            divisions: AppThemeState.accentIntensityDivisions,
            onSelected: (choice) {
              if (choice.id == appearance.accent.id) return;
              if (AppThemeState.isDisallowedColorPair(
                appearance.background,
                choice,
              )) {
                _showDisallowedColorPairAlert(context, choice);
                return;
              }
              unawaited(controller.selectAccent(choice));
            },
            onIntensityChanged: (value) =>
                unawaited(controller.setAccentIntensity(value)),
          ),
          const SizedBox(height: 16),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.tips_and_updates_outlined,
                size: 16,
                color: scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Accent colors drive buttons, charts, active tabs, and '
                  'focus rings. Lower intensity softens toward the default '
                  'Material tone; higher intensity keeps the full color.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

void _showDisallowedColorPairAlert(
  BuildContext context,
  ThemeColorChoice color,
) {
  unawaited(
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Color combination not allowed'),
        content: Text(
          '${color.label} cannot be used for both App and Accent colors. '
          'Choose a different color for one of them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

class _ColorChoiceRow extends StatelessWidget {
  const _ColorChoiceRow({
    required this.title,
    required this.kind,
    required this.selected,
    required this.choices,
    required this.intensity,
    required this.minIntensity,
    required this.maxIntensity,
    required this.divisions,
    required this.onSelected,
    required this.onIntensityChanged,
  });

  final String title;
  final String kind;
  final ThemeColorChoice selected;
  final List<ThemeColorChoice> choices;
  final double intensity;
  final double minIntensity;
  final double maxIntensity;
  final int divisions;
  final ValueChanged<ThemeColorChoice> onSelected;
  final ValueChanged<double> onIntensityChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final range = maxIntensity - minIntensity;
    final clamped = intensity.clamp(minIntensity, maxIntensity);
    final sliderValue = (clamped - minIntensity) / range;
    final percent = (sliderValue * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                selected.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(
              '$percent%',
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final choice in choices)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: _ColorSegment(
                    key: ValueKey('$kind-${choice.id}'),
                    color: choice.seed,
                    label: choice.label,
                    selected: choice.id == selected.id,
                    onTap: () => onSelected(choice),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Text(
              'Soft',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            Expanded(
              child: Slider(
                key: ValueKey('$kind-intensity-slider'),
                min: 0,
                max: 1,
                divisions: divisions,
                value: sliderValue,
                onChanged: (value) =>
                    onIntensityChanged(minIntensity + range * value),
                label: '$percent%',
              ),
            ),
            Text(
              'Vivid',
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ColorSegment extends StatelessWidget {
  const _ColorSegment({
    super.key,
    required this.color,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark
        ? Colors.white
        : Colors.black87;

    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: 32,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(
                  color: selected
                      ? scheme.onSurface
                      : scheme.outlineVariant.withValues(alpha: 0.7),
                  width: selected ? 2.5 : 1,
                ),
                boxShadow: selected
                    ? [
                        BoxShadow(
                          color: scheme.onSurface.withValues(alpha: 0.14),
                          blurRadius: 0,
                          spreadRadius: 3,
                        ),
                      ]
                    : null,
              ),
              child: selected
                  ? Icon(Icons.check_rounded, size: 16, color: foreground)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveStatusSection extends ConsumerWidget {
  const _LiveStatusSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessionId = ref.watch(activeSessionIdProvider);
    final settings = ref.watch(activeSettingsProvider);
    final live = ref.watch(liveControllerProvider(sessionId));
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return _SettingsSection(
      icon: Icons.sensors_rounded,
      title: 'Live connection',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StatusPill(status: live.status),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  live.status == LiveStatus.live
                      ? 'Receiving live data'
                      : live.status == LiveStatus.disabled
                      ? 'Add a server URL and token to connect.'
                      : live.message ?? 'Connecting to the daemon…',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (settings.isConfigured)
                TextButton.icon(
                  onPressed: ref
                      .read(liveControllerProvider(sessionId).notifier)
                      .retry,
                  icon: const Icon(Icons.sync_rounded, size: 18),
                  label: const Text('Reconnect'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(Icons.dns_rounded, size: 16, color: scheme.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Endpoint: ${settings.endpointLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return _SettingsSection(
      icon: Icons.info_outline_rounded,
      title: 'About Dockyard',
      subtitle:
          'Desktop client for the Dockyard daemon. Version 0.1.0 · API v1 · '
          'Linux desktop.',
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.shield_outlined,
              size: 18,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'The admin token is stored in this app’s local preferences. '
                'Use a dedicated strong token and keep the daemon on a trusted '
                'network, or put it behind a TLS reverse proxy.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TestResult {
  const _TestResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

class _TestBanner extends StatelessWidget {
  const _TestBanner({required this.result});

  final _TestResult result;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = result.ok ? scheme.primary : scheme.error;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            result.ok
                ? Icons.check_circle_outline_rounded
                : Icons.error_outline_rounded,
            color: color,
            size: 19,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              result.message,
              style: theme.textTheme.bodySmall?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}
