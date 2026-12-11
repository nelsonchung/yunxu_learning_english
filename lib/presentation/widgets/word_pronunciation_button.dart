import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/services/pronunciation_service.dart';
import '../state/settings_notifier.dart';

class WordPronunciationButton extends StatelessWidget {
  const WordPronunciationButton({
    super.key,
    required this.word,
    this.showSlowToggle = false,
  });

  final String word;
  final bool showSlowToggle;

  Future<void> _speak(BuildContext context, {required bool slow}) async {
    final pronunciation = context.read<PronunciationService>();
    final ok = slow
        ? await pronunciation.speakSlowly(word)
        : await pronunciation.speak(word);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('發音失敗，請確認裝置語音可用')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsNotifier>();
    if (!settings.pronunciationSupported || !settings.pronunciationEnabled) {
      return const SizedBox.shrink();
    }

    return WordPronunciationControls(
      onPlay: () => _speak(context, slow: false),
      onPlaySlow: showSlowToggle ? () => _speak(context, slow: true) : null,
      playTooltip: '播放「$word」的發音',
      slowTooltip: '慢速播放「$word」的發音',
    );
  }
}

class WordPronunciationControls extends StatelessWidget {
  const WordPronunciationControls({
    super.key,
    required this.onPlay,
    required this.playTooltip,
    this.onPlaySlow,
    this.slowTooltip,
    this.enabled = true,
  });

  final VoidCallback onPlay;
  final VoidCallback? onPlaySlow;
  final String playTooltip;
  final String? slowTooltip;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final foreground = enabled ? primary : Colors.black38;

    final playButton = Semantics(
      button: true,
      enabled: enabled,
      label: playTooltip,
      child: Tooltip(
        message: playTooltip,
        child: Material(
          color: enabled
              ? primary.withValues(alpha: 0.1)
              : Colors.black.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(999),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: enabled ? onPlay : null,
            child: SizedBox(
              width: 34,
              height: 32,
              child: Icon(
                Icons.volume_up_outlined,
                size: 19,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );

    if (onPlaySlow == null) {
      return playButton;
    }

    final slowMessage = slowTooltip ?? '慢速播放發音';
    final slowButton = Semantics(
      button: true,
      enabled: enabled,
      label: slowMessage,
      child: Tooltip(
        message: slowMessage,
        child: Material(
          color: Colors.transparent,
          shape: StadiumBorder(
            side: BorderSide(
              color: enabled ? primary.withValues(alpha: 0.28) : Colors.black12,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: enabled ? onPlaySlow : null,
            child: Container(
              height: 32,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.center,
              child: Text(
                '慢',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: foreground,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [playButton, const SizedBox(width: 6), slowButton],
    );
  }
}
