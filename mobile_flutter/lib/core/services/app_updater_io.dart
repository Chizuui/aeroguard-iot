import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';

Future<void> checkAndPromptUpdate(BuildContext context, String baseUrl) async {
  try {
    final cleanBase =
        baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final res = await Dio(
      BaseOptions(connectTimeout: const Duration(seconds: 6), receiveTimeout: const Duration(seconds: 8)),
    ).get<Map<String, dynamic>>('$cleanBase/api/v1/app/version');
    final data = res.data;
    if (data == null) return;

    final info = await PackageInfo.fromPlatform();
    final currentCode = int.tryParse(info.buildNumber) ?? 0;
    final latestCode = (data['version_code'] as num?)?.toInt() ?? 0;
    if (latestCode <= currentCode) return;

    final version = '${data['latest_version'] ?? ''}';
    final downloadUrl = '${data['download_url'] ?? '$cleanBase/api/v1/app/download'}';
    final sizeMb = (data['file_size_mb'] as num?)?.toDouble() ?? 0;
    final changelog = ((data['changelog'] as List?) ?? const []).map((e) => '$e').toList();

    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _UpdateDialog(
        version: version,
        sizeMb: sizeMb,
        changelog: changelog,
        downloadUrl: downloadUrl,
      ),
    );
  } catch (e) {
    debugPrint('[updater] cek versi gagal: $e');
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.version,
    required this.sizeMb,
    required this.changelog,
    required this.downloadUrl,
  });

  final String version;
  final double sizeMb;
  final List<String> changelog;
  final String downloadUrl;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  double _progress = 0;
  String? _error;

  Future<void> _startDownload() async {
    setState(() {
      _downloading = true;
      _progress = 0;
      _error = null;
    });
    try {
      final path = '${Directory.systemTemp.path}/aeroguard-update.apk';
      await Dio().download(
        widget.downloadUrl,
        path,
        onReceiveProgress: (received, total) {
          if (total > 0 && mounted) {
            setState(() => _progress = received / total);
          }
        },
      );
      if (!mounted) return;
      final result = await OpenFilex.open(path);
      if (!mounted) return;
      if (result.type != ResultType.done) {
        setState(() {
          _downloading = false;
          _error = 'Gagal membuka installer: ${result.message}';
        });
        return;
      }
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = 'Gagal mengunduh: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Pembaruan Tersedia (${widget.version})'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.sizeMb > 0)
            Text('Ukuran: ${widget.sizeMb.toStringAsFixed(1)} MB',
                style: Theme.of(context).textTheme.bodySmall),
          if (widget.changelog.isNotEmpty) ...[
            const SizedBox(height: 10),
            const Text('Perubahan:', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            for (final item in widget.changelog)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text('• $item', style: const TextStyle(fontSize: 13)),
              ),
          ],
          if (_downloading) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(value: _progress > 0 ? _progress : null),
            const SizedBox(height: 6),
            Text('${(_progress * 100).toStringAsFixed(0)}%',
                style: Theme.of(context).textTheme.bodySmall),
          ],
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12)),
          ],
        ],
      ),
      actions: [
        if (!_downloading)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Nanti'),
          ),
        FilledButton(
          onPressed: _downloading ? null : _startDownload,
          child: Text(_downloading ? 'Mengunduh...' : 'Perbarui'),
        ),
      ],
    );
  }
}
