import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/config/session_controller.dart';
import '../../../core/config/settings.dart';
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
  final _thresholdFormKey = GlobalKey<FormState>();
  late final String _sessionId;
  late final TextEditingController _serverController;
  late final TextEditingController _tokenController;
  late final TextEditingController _nameController;
  late final TextEditingController _warningController;
  late final TextEditingController _criticalController;

  Timer? _saveTimer;
  bool _obscureToken = true;
  bool _obscureServerUrl = false;
  bool _showServerUrlInMenus = DockyardSettings.defaultShowServerUrl;
  bool _saving = false;
  bool _savingThresholds = false;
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
    _warningController = TextEditingController(
      text: _formatThreshold(session.settings.warningThreshold),
    );
    _criticalController = TextEditingController(
      text: _formatThreshold(session.settings.criticalThreshold),
    );
    _showServerUrlInMenus = session.settings.showServerUrl;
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
    _warningController.dispose();
    _criticalController.dispose();
    super.dispose();
  }

  static String _formatThreshold(double value) =>
      value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

  @override
  Widget build(BuildContext context) {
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
                          obscureText: _obscureServerUrl,
                          validator: DockyardSettings.validateServerUrl,
                          onChanged: (_) => _scheduleSave(),
                          decoration: InputDecoration(
                            labelText: 'Server URL',
                            hintText: 'https://dockyard.example.com',
                            prefixIcon: const Icon(Icons.link_rounded),
                            suffixIcon: IconButton(
                              tooltip: _obscureServerUrl
                                  ? 'Show server URL'
                                  : 'Hide server URL',
                              onPressed: () => setState(
                                () => _obscureServerUrl = !_obscureServerUrl,
                              ),
                              icon: Icon(
                                _obscureServerUrl
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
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
                          obscureText: _obscureToken,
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
                              tooltip: _obscureToken
                                  ? 'Show token'
                                  : 'Hide token',
                              onPressed: () => setState(
                                () => _obscureToken = !_obscureToken,
                              ),
                              icon: Icon(
                                _obscureToken
                                    ? Icons.visibility_rounded
                                    : Icons.visibility_off_rounded,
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
                      _AutoSaveStatus(saving: _saving),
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
              child: Form(
                key: _thresholdFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final warning = _ThresholdField(
                          controller: _warningController,
                          icon: Icons.warning_amber_rounded,
                          label: 'Warning at',
                          validator: (value) =>
                              DockyardSettings.validateWarningThreshold(
                                value,
                                criticalThreshold:
                                    DockyardSettings.parseThreshold(
                                      _criticalController.text,
                                    ),
                              ),
                        );
                        final critical = _ThresholdField(
                          controller: _criticalController,
                          icon: Icons.error_outline_rounded,
                          label: 'Critical at',
                          validator: (value) =>
                              DockyardSettings.validateCriticalThreshold(
                                value,
                                warningThreshold:
                                    DockyardSettings.parseThreshold(
                                      _warningController.text,
                                    ),
                              ),
                        );

                        if (constraints.maxWidth < 520) {
                          return Column(
                            children: [
                              warning,
                              const SizedBox(height: 16),
                              critical,
                            ],
                          );
                        }
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: warning),
                            const SizedBox(width: 16),
                            Expanded(child: critical),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.icon(
                        onPressed: _savingThresholds ? null : _saveThresholds,
                        icon: _savingThresholds
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.save_rounded, size: 18),
                        label: const Text('Save thresholds'),
                      ),
                    ),
                  ],
                ),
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

  Future<void> _saveThresholds() async {
    FocusScope.of(context).unfocus();
    if (!(_thresholdFormKey.currentState?.validate() ?? false)) return;
    final warning = DockyardSettings.parseThreshold(_warningController.text);
    final critical = DockyardSettings.parseThreshold(_criticalController.text);
    if (warning == null || critical == null) return;

    final sessionId = _sessionId;
    final current = ref.read(sessionSettingsProvider(sessionId));
    if (current.warningThreshold == warning &&
        current.criticalThreshold == critical) {
      return;
    }

    setState(() => _savingThresholds = true);
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .saveSettings(
            sessionId,
            current.copyWith(
              warningThreshold: warning,
              criticalThreshold: critical,
            ),
          );
      if (!mounted) return;
      AppSnackBar.show(
        ScaffoldMessenger.of(context),
        Theme.of(context),
        kind: AppSnackKind.success,
        message: 'Alert thresholds saved',
      );
    } finally {
      if (mounted) setState(() => _savingThresholds = false);
    }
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
    ).normalized();

    if (settings.serverUrl == session.settings.serverUrl &&
        settings.adminToken == session.settings.adminToken &&
        settings.showServerUrl == session.settings.showServerUrl &&
        name == session.name) {
      return;
    }

    if (updateUi) setState(() => _saving = true);
    try {
      await ref
          .read(sessionControllerProvider.notifier)
          .updateSession(_sessionId, settings: settings, name: name);
      if (!mounted || !updateUi) return;
      setState(() => _testResult = null);
    } finally {
      if (mounted && updateUi) setState(() => _saving = false);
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
          message:
              'Authenticated with the daemon successfully. '
              'Connection changes are saved automatically.',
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

class _AutoSaveStatus extends StatelessWidget {
  const _AutoSaveStatus({required this.saving});

  final bool saving;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;

    if (saving) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(
            'Saving…',
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.cloud_done_rounded, size: 16, color: color),
        const SizedBox(width: 6),
        Text(
          'Changes save automatically',
          style: theme.textTheme.bodySmall?.copyWith(color: color),
        ),
      ],
    );
  }
}

class _ThresholdField extends StatelessWidget {
  const _ThresholdField({
    required this.controller,
    required this.icon,
    required this.label,
    required this.validator,
  });

  final TextEditingController controller;
  final IconData icon;
  final String label;
  final FormFieldValidator<String> validator;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        suffixText: '%',
        prefixIcon: Icon(icon),
      ),
    );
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
