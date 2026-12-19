import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

import '../../domain/models/word_card.dart';
import '../../domain/services/online_picture_service.dart';
import '../state/words_notifier.dart';
import 'image_preview.dart';

class OnlinePictureButton extends StatefulWidget {
  const OnlinePictureButton({
    super.key,
    required this.card,
    required this.service,
    this.compact = false,
    this.downloadIfMissing = false,
    this.hideButton = false,
    this.previewHeight,
  });
  final bool compact;
  final bool downloadIfMissing;
  final bool hideButton;
  final double? previewHeight;
  final WordCard card;
  final OnlinePictureService service;

  @override
  State<OnlinePictureButton> createState() => OnlinePictureButtonState();
}

class OnlinePictureButtonState extends State<OnlinePictureButton> {
  bool _busy = false;
  String? _progress;
  String? _message;
  OnlinePicture? _preview;
  WordCard? _addedCard;

  @override
  void initState() {
    super.initState();
    if (widget.downloadIfMissing) unawaited(_download(automatic: true));
  }

  @override
  void didUpdateWidget(OnlinePictureButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.previewHeight != null &&
        widget.previewHeight == null &&
        widget.downloadIfMissing &&
        oldWidget.card.word == widget.card.word) {
      if (_busy) _addedCard = widget.card;
      final picture = _preview;
      _preview = null;
      if (picture != null && !widget.card.imageCleared) {
        unawaited(_download(automatic: true, prepared: picture));
      }
    }
  }

  Future<void> download() => _download();

  Future<void> _download({
    bool automatic = false,
    OnlinePicture? prepared,
  }) async {
    if (_busy) return;
    final startedAsPreview = widget.previewHeight != null;
    var snapshot = widget.card;
    final service = widget.service;
    setState(() {
      _busy = true;
      _progress = automatic ? null : '正在取得線上圖片…';
      _message = null;
    });
    try {
      if (automatic) {
        if (snapshot.imageCleared) return;
        if (snapshot.pictureReference != null) {
          await context.read<WordsNotifier>().refreshCatalogPicture(snapshot);
          return;
        }
        if (snapshot.imageBytes?.isNotEmpty == true) return;
        final imagePath = snapshot.imagePath;
        if (imagePath != null && (kIsWeb || await File(imagePath).exists())) {
          if (mounted && !kIsWeb && service.readSource != null) {
            await context.read<WordsNotifier>().refreshCatalogPicture(snapshot);
          }
          return;
        }
        if (!mounted) return;
      }
      final picture =
          prepared ??
          await service.download(
            snapshot.word,
            onDownloadStarted: automatic
                ? () {
                    if (mounted) setState(() => _progress = '下載線上圖片中…');
                  }
                : null,
          );
      if (!mounted) return;
      if (picture == null) {
        if (!automatic) {
          setState(() => _message = '這個單字尚未提供線上圖片，可日後再試');
        }
        return;
      }
      if (widget.previewHeight != null) {
        setState(() => _preview = picture);
        return;
      }
      if (startedAsPreview) {
        final added = _addedCard;
        if (added == null || added.id != widget.card.id) return;
        snapshot = added;
        if (snapshot.imagePath != null ||
            snapshot.imageBytes?.isNotEmpty == true ||
            snapshot.imageCleared) {
          return;
        }
      }
      if (!automatic && !await _confirmPicture(snapshot, picture)) return;
      if (!mounted) return;
      final words = context.read<WordsNotifier>();
      await words.updateWordImage(
        snapshot.id,
        picture.bytes,
        expectedCard: snapshot,
        pictureReference: picture.reference,
      );
      final saved = words.findById(snapshot.id);
      final sourceUrl = picture.url;
      var sourceSaved = true;
      if (sourceUrl != null && saved?.imagePath != null) {
        try {
          await service.saveSource?.call(
            path.basename(saved!.imagePath!),
            sourceUrl.toString(),
          );
        } catch (_) {
          sourceSaved = false;
        }
      }
      if (mounted && !automatic) {
        setState(
          () => _message = sourceSaved ? '圖片已套用，可離線查看' : '圖片已套用，但來源資訊保存失敗',
        );
      }
    } catch (error) {
      if (mounted && !automatic) {
        setState(
          () => _message = error is OnlinePictureException
              ? error.message
              : widget.previewHeight != null
              ? '無法載入線上圖片，請重試'
              : '圖片未套用，單字可能已變更或暫時無法儲存，請重試',
        );
      }
    } finally {
      _addedCard = null;
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
        });
      }
    }
  }

  Future<bool> _confirmPicture(WordCard snapshot, OnlinePicture picture) async {
    final apply = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('${snapshot.word} 線上圖片'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ImagePreview(
                  imageFile: null,
                  imageBytes: picture.bytes,
                  height: 300,
                  enableZoom: true,
                ),
                const SizedBox(height: 12),
                const Text('請確認圖片符合這個單字的意思。套用會替換目前圖片，之後可離線查看。'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('套用圖片'),
          ),
        ],
      ),
    );
    return apply == true;
  }

  @override
  Widget build(BuildContext context) {
    final preview = switch ((widget.previewHeight, _preview)) {
      (final double height, final OnlinePicture picture) => ImagePreview(
        imageFile: null,
        imageBytes: picture.bytes,
        height: height,
        enableZoom: true,
      ),
      _ => null,
    };
    if (widget.hideButton) {
      if (preview == null && _progress == null && _message == null) {
        return const SizedBox.shrink();
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (preview != null) ...[preview, const SizedBox(height: 8)],
          if (_progress != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 8),
                  Text(_progress!),
                ],
              ),
            ),
          if (_message != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_message!, semanticsLabel: _message),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: widget.compact
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: [
        if (preview != null) ...[preview, const SizedBox(height: 8)],
        OutlinedButton.icon(
          style: widget.compact
              ? OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 64),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 8,
                  ),
                )
              : null,
          onPressed: _busy ? null : _download,
          icon: _progress != null
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.cloud_download_outlined, size: 18),
          label: Text(_progress ?? '下載線上圖片', textAlign: TextAlign.center),
        ),
        if (_message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_message!, semanticsLabel: _message),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
