import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../core/models/models.dart';
import '../../theme/app_theme.dart';
import '../copy/app_copy.dart';
import '../mascots/mascot_widgets.dart';

/// 6 curated warm daily moods (zero streak guilt).
const List<({String emoji, String label, String hint})> kDailyMoodChoices = [
  (emoji: '☀️', label: 'Senang', hint: 'Hari ini lagi adem dan senang'),
  (emoji: '🥺', label: 'Kangen', hint: 'Pengen cepet ketemu atau call'),
  (emoji: '😮‍💨', label: 'Capek', hint: 'Butuh istirahat dan peluk virtual'),
  (emoji: '🔥', label: 'Semangat', hint: 'Lagi produktif banget hari ini'),
  (emoji: '🤍', label: 'Manja', hint: 'Pengen diperhatiin sebentar'),
  (emoji: '🌙', label: 'Ngantuk', hint: 'Sebentar lagi siap masuk mode tidur'),
];

/// Side-by-side Daily Mood Check-In card for Ridho & Tasa.
class DailyMoodCard extends StatelessWidget {
  const DailyMoodCard({
    super.key,
    required this.selfUser,
    required this.partnerUser,
    required this.onUpdateMood,
  });

  final UserProfile selfUser;
  final UserProfile partnerUser;
  final Future<void> Function(String emoji, String label, String note)
      onUpdateMood;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Container(
      padding: EdgeInsets.all(s.md),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: s.radiusLg,
        border: Border.all(color: c.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Mood Hari Ini', style: t.titleSm)),
              TextButton(
                onPressed: () => _openMoodPicker(context),
                child: Text(
                  selfUser.moodLabel.isEmpty ? 'Isi Mood' : 'Ubah Mood',
                ),
              ),
            ],
          ),
          SizedBox(height: s.xs),
          Row(
            children: [
              Expanded(
                child: _SingleMoodSlot(
                  name: selfUser.displayName,
                  emoji: selfUser.moodEmoji,
                  label: selfUser.moodLabel,
                  note: selfUser.moodNote,
                  accent: c.accentPrimary,
                  onTap: () => _openMoodPicker(context),
                ),
              ),
              SizedBox(width: s.sm),
              Expanded(
                child: _SingleMoodSlot(
                  name: partnerUser.displayName,
                  emoji: partnerUser.moodEmoji,
                  label: partnerUser.moodLabel,
                  note: partnerUser.moodNote,
                  accent: c.accentPartner,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openMoodPicker(BuildContext context) async {
    var selected = kDailyMoodChoices.firstWhere(
      (m) => m.label == selfUser.moodLabel,
      orElse: () => kDailyMoodChoices.first,
    );
    final noteCtrl = TextEditingController(text: selfUser.moodNote);

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final c = ctx.colors;
          final s = ctx.space;
          final t = ctx.text;
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                s.lg,
                s.lg,
                s.lg,
                s.lg + MediaQuery.viewInsetsOf(ctx).bottom,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(AppCopy.moodPromptTitle, style: t.titleMd),
                  SizedBox(height: s.md),
                  Wrap(
                    spacing: s.xs,
                    runSpacing: s.xs,
                    children: kDailyMoodChoices.map((mood) {
                      final active = selected.label == mood.label;
                      return ChoiceChip(
                        label: Text('${mood.emoji} ${mood.label}'),
                        selected: active,
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          setLocal(() => selected = mood);
                        },
                        selectedColor: c.accentSoft,
                        backgroundColor: c.bgCanvas,
                        side: BorderSide(
                          color: active ? c.accentPrimary : c.borderHairline,
                        ),
                      );
                    }).toList(growable: false),
                  ),
                  SizedBox(height: s.md),
                  TextField(
                    controller: noteCtrl,
                    maxLength: 80,
                    decoration: const InputDecoration(
                      labelText: AppCopy.moodNoteHint,
                      counterText: '',
                    ),
                  ),
                  SizedBox(height: s.md),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text('Simpan Mood'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );

    if (ok == true) {
      await onUpdateMood(selected.emoji, selected.label, noteCtrl.text.trim());
    }
    noteCtrl.dispose();
  }
}

class _SingleMoodSlot extends StatelessWidget {
  const _SingleMoodSlot({
    required this.name,
    required this.emoji,
    required this.label,
    required this.note,
    required this.accent,
    this.onTap,
  });

  final String name;
  final String emoji;
  final String label;
  final String note;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;
    final hasMood = label.isNotEmpty;

    return InkWell(
      borderRadius: s.radiusMd,
      onTap: onTap,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: s.xs),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: t.overline.copyWith(color: accent)),
            SizedBox(height: s.xxs),
            Text(
              hasMood ? '$emoji $label' : 'Belum diisi',
              style: t.labelMd.copyWith(
                color: hasMood ? c.textPrimary : c.textMuted,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (note.isNotEmpty) ...[
              SizedBox(height: 2),
              Text(
                note,
                style: t.bodySm.copyWith(fontSize: 12),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Interactive **Date Roulette** (`Putar Ide Kencan`) embedded inside Checklist!
/// Picks randomly from unchecked Checklist items + `to_watch` Watchlist items
/// with smooth slot-spin deceleration and 1-tap "Kirim ke #obrolan".
class DateRouletteCard extends StatefulWidget {
  const DateRouletteCard({
    super.key,
    required this.checklist,
    required this.watchlist,
    required this.onSendToChat,
  });

  final List<ChecklistItem> checklist;
  final List<WatchlistItem> watchlist;
  final ValueChanged<String> onSendToChat;

  @override
  State<DateRouletteCard> createState() => _DateRouletteCardState();
}

class _DateRouletteCardState extends State<DateRouletteCard> {
  final math.Random _rng = math.Random();
  Timer? _spinTimer;
  bool _spinning = false;
  String? _currentResult;

  List<String> get _pool {
    final ideas = <String>[
      ...widget.checklist.where((i) => !i.isDone).map((i) => i.title),
      ...widget.watchlist
          .where((w) => w.status != 'watched')
          .map((w) => 'Nobar ${w.title}'),
    ];
    if (ideas.isEmpty) {
      return const <String>[
        'Nobar film Studio Ghibli bareng',
        'Masak mie atau makan bareng sambil video call',
        'Main tebak lagu favorit berdua',
        'Bikin daftar rencana liburan berikutnya',
      ];
    }
    return ideas;
  }

  void _spin() {
    final candidates = _pool;
    if (candidates.isEmpty || _spinning) return;
    HapticFeedback.mediumImpact();
    setState(() => _spinning = true);

    var ticks = 0;
    const totalTicks = 12;
    _spinTimer?.cancel();
    _spinTimer = Timer.periodic(const Duration(milliseconds: 75), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      ticks++;
      setState(() {
        _currentResult = candidates[_rng.nextInt(candidates.length)];
      });
      if (ticks >= totalTicks) {
        timer.cancel();
        HapticFeedback.heavyImpact();
        setState(() => _spinning = false);
      }
    });
  }

  @override
  void dispose() {
    _spinTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return Container(
      margin: EdgeInsets.fromLTRB(s.md, s.sm, s.md, s.xs),
      padding: EdgeInsets.all(s.md),
      decoration: BoxDecoration(
        color: c.bgSurface,
        borderRadius: s.radiusLg,
        border: Border.all(color: c.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.casino_outlined, color: c.accentPrimary, size: 22),
              SizedBox(width: s.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(AppCopy.dateRouletteTitle, style: t.titleSm),
                    Text(AppCopy.dateRoulettePrompt, style: t.bodySm),
                  ],
                ),
              ),
              FilledButton(
                onPressed: _spinning ? null : _spin,
                child: Text(_spinning ? 'Memutar...' : AppCopy.spinIdeaCta),
              ),
            ],
          ),
          if (_currentResult != null) ...[
            SizedBox(height: s.sm),
            const Divider(),
            SizedBox(height: s.sm),
            Row(
              children: [
                const MascotAvatarBadge(
                  character: MascotCharacter.mochi,
                  mood: MascotMood.kangen,
                  size: 38,
                  showPresenceDot: false,
                ),
                SizedBox(width: s.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pilihan untuk kita:', style: t.overline),
                      Text(_currentResult!, style: t.titleSm),
                    ],
                  ),
                ),
                if (!_spinning)
                  OutlinedButton(
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      widget.onSendToChat(
                        'Hasil Putar Ide Kencan kita: $_currentResult',
                      );
                    },
                    child: const Text('Kirim'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// **Hari Spesial Kita** — Multiple Couple Milestones & Countdowns with
/// 1-tap "Pasang di Widget" pinning.
class CoupleMilestonesView extends StatelessWidget {
  const CoupleMilestonesView({
    super.key,
    required this.milestones,
    required this.dayCount,
    required this.onCreateMilestone,
    required this.onTogglePinWidget,
    required this.onDeleteMilestone,
  });

  final List<CoupleMilestone> milestones;
  final int dayCount;
  final Future<void> Function({
    required String title,
    required String targetDate,
    required String kind,
    required bool isPinnedWidget,
  }) onCreateMilestone;
  final Future<void> Function(CoupleMilestone milestone) onTogglePinWidget;
  final Future<void> Function(int id) onDeleteMilestone;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = context.space;
    final t = context.text;

    return ListView(
      padding: EdgeInsets.all(s.md),
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(AppCopy.milestonesTitle, style: t.displayMd),
                  if (dayCount > 0)
                    Text('Hari ke-$dayCount bersama', style: t.bodySm),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => _openAddMilestoneDialog(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text(AppCopy.addMilestoneCta),
            ),
          ],
        ),
        SizedBox(height: s.md),
        if (milestones.isEmpty)
          CuteEmptyIllustration(
            kind: EmptyMascotKind.checklist,
            message:
                'Tambahkan tanggal jadian, rencana ketemu, atau ulang tahun biar hitung mundurnya tampil di widget!',
            actionLabel: AppCopy.addMilestoneCta,
            onAction: () => _openAddMilestoneDialog(context),
          )
        else
          ...milestones.map((m) {
            final days = m.daysFromNow();
            final badgeText = days > 0
                ? 'H-$days'
                : days == 0
                    ? 'Hari ini!'
                    : '${days.abs()} hari lalu';
            return Padding(
              padding: EdgeInsets.only(bottom: s.sm),
              child: Container(
                padding: EdgeInsets.all(s.md),
                decoration: BoxDecoration(
                  color: c.bgSurface,
                  borderRadius: s.radiusMd,
                  border: Border.all(
                    color: m.isPinnedWidget ? c.accentPrimary : c.borderHairline,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: s.sm,
                        vertical: s.xs,
                      ),
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        borderRadius: s.radiusMd,
                      ),
                      child: Text(
                        badgeText,
                        style: t.monoMd.copyWith(color: c.accentPrimary),
                      ),
                    ),
                    SizedBox(width: s.sm),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.title, style: t.titleSm),
                          Text(m.targetDate, style: t.bodySm),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: m.isPinnedWidget
                          ? 'Terpasang di Widget'
                          : AppCopy.pinToWidgetLabel,
                      onPressed: () => onTogglePinWidget(m),
                      icon: Icon(
                        m.isPinnedWidget
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        color: m.isPinnedWidget
                            ? c.accentPrimary
                            : c.textSecondary,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Hapus momen',
                      onPressed: () => onDeleteMilestone(m.id),
                      icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Future<void> _openAddMilestoneDialog(BuildContext context) async {
    final titleCtrl = TextEditingController();
    var pickedDate = DateTime.now().add(const Duration(days: 14));
    var kind = 'countdown';
    var pinWidget = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final formatted = DateFormat('yyyy-MM-dd').format(pickedDate);
          return AlertDialog(
            title: Text(AppCopy.addMilestoneCta, style: ctx.text.titleMd),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Nama momen spesial',
                      hintText: 'mis. Ketemu di Jogja atau Anniversary',
                    ),
                  ),
                  SizedBox(height: ctx.space.sm),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: pickedDate,
                        firstDate: DateTime(2015),
                        lastDate: DateTime(2035),
                      );
                      if (d != null) setLocal(() => pickedDate = d);
                    },
                    icon: const Icon(Icons.calendar_today_outlined, size: 18),
                    label: Text('Tanggal: $formatted'),
                  ),
                  SizedBox(height: ctx.space.xs),
                  DropdownButtonFormField<String>(
                    value: kind,
                    decoration: const InputDecoration(labelText: 'Jenis'),
                    items: const [
                      DropdownMenuItem(
                        value: 'countdown',
                        child: Text('Hitung Mundur'),
                      ),
                      DropdownMenuItem(
                        value: 'anniversary',
                        child: Text('Anniversary'),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) setLocal(() => kind = v);
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: pinWidget,
                    onChanged: (v) => setLocal(() => pinWidget = v),
                    title: const Text(AppCopy.pinToWidgetLabel),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Simpan'),
              ),
            ],
          );
        },
      ),
    );

    if (ok == true && titleCtrl.text.trim().isNotEmpty) {
      await onCreateMilestone(
        title: titleCtrl.text.trim(),
        targetDate: DateFormat('yyyy-MM-dd').format(pickedDate),
        kind: kind,
        isPinnedWidget: pinWidget,
      );
    }
    titleCtrl.dispose();
  }
}
