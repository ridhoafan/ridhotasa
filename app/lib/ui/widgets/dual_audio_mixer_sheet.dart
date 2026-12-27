import 'package:flutter/material.dart';

import '../../core/audio/dual_audio_mixer.dart';
import '../../core/models/models.dart';
import '../../platform/audio_route_controller.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';

/// Braun-inspired Dual Audio Mixer + Auto-Ducking sheet/popover.
/// Uses leaf [ValueListenableBuilder]s for VU levels & ducking indicator so
/// video surfaces never rebuild while sliders or audio levels animate.
class DualAudioMixerSheet extends StatelessWidget {
  const DualAudioMixerSheet({
    super.key,
    required this.partnerName,
    required this.mixer,
    required this.audioRoutes,
    required this.onAudioPresetChanged,
  });

  final String partnerName;
  final DualAudioMixer mixer;
  final AudioRouteController audioRoutes;
  final ValueChanged<AudioPreset> onAudioPresetChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(s.lg),
        child: ValueListenableBuilder<DualAudioMixerState>(
          valueListenable: mixer.state,
          builder: (context, mix, _) {
            final voicePct = (mix.voiceMuted ? 0 : mix.voiceVolume * 100).round();
            final mediaPct = (mix.mediaMuted ? 0 : mix.mediaVolume * 100).round();
            final maxMedia = mix.supportsMediaBoost ? 2.0 : 1.0;

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.tune_rounded, color: c.accentPrimary, size: 22),
                    SizedBox(width: s.xs),
                    Expanded(
                      child: Text('Mixer Suara Berdua', style: t.titleMd),
                    ),
                    // Live Auto-Duck status pill (isolated leaf builder)
                    RepaintBoundary(
                      child: ValueListenableBuilder<AudioLevelsSnapshot>(
                        valueListenable: mixer.audioLevels,
                        builder: (_, levels, __) {
                          if (!levels.isDucking) return const SizedBox.shrink();
                          return Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: s.xs,
                              vertical: s.xxs,
                            ),
                            decoration: BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: s.radiusPill,
                              border: Border.all(
                                color: c.accentPrimary.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              'Auto-Duck aktif',
                              style: t.overline.copyWith(color: c.accentPrimary),
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                SizedBox(height: s.md),

                // Slider 1: Partner Voice (0% - 150%) + isolated live VU strip
                _MixerSliderRow(
                  icon: mix.voiceMuted
                      ? Icons.volume_off_rounded
                      : Icons.record_voice_over_rounded,
                  label: AppCopy.voiceSliderLabel(partnerName),
                  percentLabel: '$voicePct%',
                  value: mix.voiceMuted ? 0.0 : mix.voiceVolume.clamp(0.0, 1.5),
                  max: 1.5,
                  activeColor: c.accentPartner,
                  onTapIcon: () => mixer.toggleVoiceMute(),
                  onChanged: mixer.setVoiceVolume,
                  vuMeter: RepaintBoundary(
                    child: ValueListenableBuilder<AudioLevelsSnapshot>(
                      valueListenable: mixer.audioLevels,
                      builder: (_, levels, __) {
                        return ClipRRect(
                          borderRadius: s.radiusPill,
                          child: LinearProgressIndicator(
                            value: levels.partnerVoiceLevel.clamp(0.0, 1.0),
                            minHeight: 4,
                            backgroundColor: c.borderHairline,
                            color: c.accentPartner,
                          ),
                        );
                      },
                    ),
                  ),
                ),

                SizedBox(height: s.sm),

                // Slider 2: Media / Watch-Sync / Screen-Share Audio
                _MixerSliderRow(
                  icon: mix.mediaMuted
                      ? Icons.music_off_rounded
                      : Icons.movie_outlined,
                  label: AppCopy.mediaSliderLabel,
                  percentLabel: '$mediaPct%',
                  value: mix.mediaMuted
                      ? 0.0
                      : mix.mediaVolume.clamp(0.0, maxMedia),
                  max: maxMedia,
                  activeColor: c.accentPrimary,
                  onTapIcon: () => mixer.toggleMediaMute(),
                  onChanged: mixer.setMediaVolume,
                ),

                SizedBox(height: s.md),

                // Auto-Ducking Toggle
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: s.sm,
                    vertical: s.xs,
                  ),
                  decoration: BoxDecoration(
                    color: c.bgCanvas,
                    borderRadius: s.radiusMd,
                    border: Border.all(color: c.borderHairline),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: mix.autoDuckEnabled,
                        onChanged: mixer.setAutoDuckEnabled,
                        title: Text(
                          AppCopy.autoDuckLabel(partnerName),
                          style: t.labelMd,
                        ),
                        subtitle: ValueListenableBuilder<AudioLevelsSnapshot>(
                          valueListenable: mixer.audioLevels,
                          builder: (_, levels, __) {
                            return Text(
                              levels.isDucking
                                  ? AppCopy.autoDuckActive(partnerName)
                                  : 'Suara tontonan otomatis mengecil lembut saat pasangan bicara',
                              style: t.bodySm.copyWith(
                                color: levels.isDucking
                                    ? c.accentPrimary
                                    : c.textSecondary,
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: s.md),

                // Voice Preset: Normal vs Mode Bisik (Sleep-Friendly)
                Text('Gaya Mikrofon', style: t.labelSm),
                SizedBox(height: s.xs),
                Row(
                  children: [
                    Expanded(
                      child: _PresetTile(
                        title: AppCopy.audioNormalTitle,
                        subtitle: AppCopy.audioNormalDesc,
                        selected: mix.audioPreset == AudioPreset.normal,
                        onTap: () => onAudioPresetChanged(AudioPreset.normal),
                      ),
                    ),
                    SizedBox(width: s.xs),
                    Expanded(
                      child: _PresetTile(
                        title: AppCopy.audioWhisperTitle,
                        subtitle: AppCopy.audioWhisperDesc,
                        selected: mix.audioPreset == AudioPreset.whisper,
                        onTap: () => onAudioPresetChanged(AudioPreset.whisper),
                      ),
                    ),
                  ],
                ),

                SizedBox(height: s.md),

                // Audio Output Routing Pills
                Text('Keluaran Suara', style: t.labelSm),
                SizedBox(height: s.xs),
                ValueListenableBuilder<AudioRouteState>(
                  valueListenable: audioRoutes,
                  builder: (_, routeState, __) {
                    return Wrap(
                      spacing: s.xs,
                      runSpacing: s.xs,
                      children: routeState.availableOutputs.map((device) {
                        final selected = device.id == routeState.activeOutput.id;
                        return ChoiceChip(
                          avatar: Icon(
                            _iconForOutput(device.kind),
                            size: 16,
                            color: selected ? c.accentPrimary : c.textSecondary,
                          ),
                          label: Text(device.label),
                          selected: selected,
                          onSelected: (_) => audioRoutes.selectOutput(device),
                          selectedColor: c.accentSoft,
                          backgroundColor: c.bgCanvas,
                          side: BorderSide(
                            color: selected ? c.accentPrimary : c.borderHairline,
                          ),
                          labelStyle: t.labelSm.copyWith(
                            color: selected ? c.accentPrimary : c.textSecondary,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: s.radiusPill,
                          ),
                        );
                      }).toList(growable: false),
                    );
                  },
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static IconData _iconForOutput(AudioOutputKind kind) {
    return switch (kind) {
      AudioOutputKind.speaker => Icons.volume_up_rounded,
      AudioOutputKind.earpiece => Icons.hearing_rounded,
      AudioOutputKind.bluetooth => Icons.bluetooth_audio_rounded,
      AudioOutputKind.wired => Icons.headset_rounded,
      AudioOutputKind.other => Icons.speaker_rounded,
    };
  }
}

class _MixerSliderRow extends StatelessWidget {
  const _MixerSliderRow({
    required this.icon,
    required this.label,
    required this.percentLabel,
    required this.value,
    required this.max,
    required this.activeColor,
    required this.onTapIcon,
    required this.onChanged,
    this.vuMeter,
  });

  final IconData icon;
  final String label;
  final String percentLabel;
  final double value;
  final double max;
  final Color activeColor;
  final VoidCallback onTapIcon;
  final ValueChanged<double> onChanged;
  final Widget? vuMeter;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Container(
      padding: EdgeInsets.fromLTRB(s.xs, s.xs, s.sm, s.xs),
      decoration: BoxDecoration(
        color: c.bgCanvas,
        borderRadius: s.radiusMd,
        border: Border.all(color: c.borderHairline),
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Mute / Unmute $label',
                onPressed: onTapIcon,
                icon: Icon(icon, color: activeColor, size: 22),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: Text(label, style: t.labelMd)),
                        Text(percentLabel, style: t.monoSm),
                      ],
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: activeColor,
                        thumbColor: activeColor,
                      ),
                      child: Slider(
                        value: value.clamp(0.0, max),
                        min: 0.0,
                        max: max,
                        onChanged: onChanged,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (vuMeter != null)
            Padding(
              padding: EdgeInsets.fromLTRB(s.md, 0, s.xs, s.xxs),
              child: vuMeter!,
            ),
        ],
      ),
    );
  }
}

class _PresetTile extends StatelessWidget {
  const _PresetTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Semantics(
      button: true,
      selected: selected,
      label: '$title, $subtitle',
      child: InkWell(
        borderRadius: s.radiusMd,
        onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: s.minTouchTarget),
        padding: EdgeInsets.all(s.sm),
        decoration: BoxDecoration(
          color: selected ? c.accentSoft : c.bgCanvas,
          borderRadius: s.radiusMd,
          border: Border.all(
            color: selected ? c.accentPrimary : c.borderHairline,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: t.labelMd.copyWith(
                color: selected ? c.accentPrimary : c.textPrimary,
              ),
            ),
            SizedBox(height: s.xxs),
            Text(subtitle, style: t.bodySm.copyWith(fontSize: 11.5)),
          ],
        ),
      ),
      ),
    );
  }
}
