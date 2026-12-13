import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../domain/models/ai_provider.dart';
import '../state/learning_image_notifier.dart';
import 'section_card.dart';

class AiLearningImageSettings extends StatefulWidget {
  const AiLearningImageSettings({super.key});

  @override
  State<AiLearningImageSettings> createState() =>
      _AiLearningImageSettingsState();
}

class _AiLearningImageSettingsState extends State<AiLearningImageSettings> {
  final _key = TextEditingController();
  bool _visible = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _changeKey(LearningImageNotifier notifier, bool delete) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (notifier.provider != AiProvider.openai) {
        await notifier.setProvider(AiProvider.openai);
      }
      if (delete) {
        await notifier.deleteApiKey();
      } else {
        await notifier.saveApiKey(_key.text.trim());
      }
      if (mounted) _key.clear();
    } catch (_) {
      if (mounted) setState(() => _error = '無法更新金鑰，請確認裝置安全儲存可用');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final notifier = context.watch<LearningImageNotifier?>();
    if (notifier == null) return const SizedBox.shrink();
    final hasOpenAiKey = notifier.hasOpenAiKey;
    final connected = notifier.chatGptAccount != null;
    return SectionCard(
      title: 'AI 學習助手',
      subtitle: '可連線 ChatGPT 帳號（免 API Key），或使用 OpenAI API Key',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (notifier.chatGptSupported) ...[
            Text(
              connected
                  ? '已連線 ChatGPT · ${notifier.chatGptAccount}'
                  : '使用 ChatGPT 訂閱帳號生成例句與延伸學習（推薦，免 API Key）',
            ),
            const SizedBox(height: 8),
            if (connected)
              OutlinedButton(
                onPressed: notifier.isBusy ? null : notifier.disconnectChatGpt,
                child: const Text('中斷 ChatGPT 連線'),
              )
            else
              FilledButton(
                onPressed: notifier.isBusy ? null : notifier.connectChatGpt,
                child: const Text('使用 ChatGPT 繼續'),
              ),
            if (notifier.chatGptError case final error?) ...[
              const SizedBox(height: 8),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const Divider(height: 24),
          ],
          Text(hasOpenAiKey ? 'OpenAI API Key 已設定' : '尚未設定 OpenAI API Key'),
          const SizedBox(height: 12),
          TextField(
            controller: _key,
            enabled: !_saving && !notifier.isBusy,
            obscureText: !_visible,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'OpenAI API Key',
              hintText: hasOpenAiKey ? '輸入新金鑰以替換' : '輸入 OpenAI API Key（選填）',
              suffixIcon: IconButton(
                tooltip: _visible ? '隱藏金鑰' : '顯示金鑰',
                icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => _visible = !_visible),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(
                onPressed:
                    _saving || notifier.isBusy || _key.text.trim().isEmpty
                    ? null
                    : () => _changeKey(notifier, false),
                child: const Text('儲存金鑰'),
              ),
              TextButton(
                onPressed: _saving || notifier.isBusy || !hasOpenAiKey
                    ? null
                    : () => _changeKey(notifier, true),
                child: const Text('刪除金鑰'),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            '已連線 ChatGPT 時優先使用 ChatGPT 方案額度；未連線時改用 OpenAI API Key。金鑰與登入資訊不會隨 iCloud 同步。',
          ),
        ],
      ),
    );
  }
}

class AiLearningImageSettingsPage extends StatelessWidget {
  const AiLearningImageSettingsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AI 學習助手設定')),
    body: const SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: AiLearningImageSettings(),
    ),
  );
}
