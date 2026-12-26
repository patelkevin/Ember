// ui/settings/sound_screen.dart
//
// Clean Sound & Equalizer screen backed by the existing
// [AudioEffectsController] / Android AudioEffect engine.

import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../controllers/audio_effects_controller.dart';
import '../../services/equalizer.dart';

class SoundScreen extends StatelessWidget {
  const SoundScreen({super.key, this.controllerOverride});

  /// Optional test hook so widget tests can pass a controller directly.
  final AudioEffectsController? controllerOverride;

  String _formatHz(int hz) => hz >= 1000 ? '${hz ~/ 1000}k' : '$hz';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final ctrl = controllerOverride ??
        (Get.isRegistered<AudioEffectsController>()
            ? Get.find<AudioEffectsController>()
            : null);

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(
        backgroundColor: cs.surface,
        title: const Text('Sound'),
        actions: [
          if (ctrl != null)
            TextButton(
              onPressed: ctrl.reset,
              child: const Text('Reset'),
            ),
        ],
      ),
      body: ctrl == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  'Audio effects are not available on this device.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            )
          : Obx(() {
              final enabled = ctrl.enabled.value;
              final bands = ctrl.bands;

              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: SwitchListTile(
                      title: Text(
                        'Equalizer',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        'Uses Android system audio effects on the active session',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      value: enabled,
                      onChanged: ctrl.setEnabled,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Bands (dB)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: cs.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: cs.outlineVariant),
                    ),
                    child: Column(
                      children: List.generate(kEqFrequencies.length, (i) {
                        final hz = kEqFrequencies[i];
                        final gain = i < bands.length ? bands[i] : 0.0;
                        return Row(
                          children: [
                            SizedBox(
                              width: 64,
                              child: Text(
                                '${_formatHz(hz)}Hz',
                                maxLines: 1,
                                softWrap: false,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Slider(
                                value: gain.clamp(kEqMinGain, kEqMaxGain),
                                min: kEqMinGain,
                                max: kEqMaxGain,
                                divisions: 24,
                                onChanged: enabled
                                    ? (v) => ctrl.setBand(i, v)
                                    : null,
                              ),
                            ),
                            SizedBox(
                              width: 42,
                              child: Text(
                                '${gain >= 0 ? '+' : ''}${gain.toStringAsFixed(0)}',
                                textAlign: TextAlign.end,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: cs.onSurface,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        );
                      }),
                    ),
                  ),
                ],
              );
            }),
    );
  }
}
