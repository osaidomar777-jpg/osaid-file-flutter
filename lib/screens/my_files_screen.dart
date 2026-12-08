import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';

import '../models/media_models.dart';
import '../services/storage_service.dart';
import '../theme/app_theme.dart';

/// شاشة «ملفاتي» كما في لقطة المستخدم: مجلدات Downloads و Videos و
/// Photos و Documents و Other مع عدد الملفات، ثم قائمة الملفات مع بحث
/// وفتح ومشاركة وحذف. تقرأ مجلد Documents الخاص بالتطبيق مباشرة.
class MyFilesScreen extends StatefulWidget {
  const MyFilesScreen({super.key});

  @override
  State<MyFilesScreen> createState() => _MyFilesScreenState();
}

class _FolderInfo {
  final String name;
  final String arabicName;
  final IconData icon;
  final Color color;
  int count = 0;
  int bytes = 0;
  _FolderInfo(this.name, this.arabicName, this.icon, this.color);
}

class _FileInfo {
  final File file;
  final String name;
  final int size;
  final DateTime modified;
  final QualityKind kind;
  _FileInfo(this.file, this.name, this.size, this.modified, this.kind);
}

class _MyFilesScreenState extends State<MyFilesScreen> {
  final TextEditingController _searchController = TextEditingController();
  String? _selectedFolder;
  List<_FolderInfo> _folders = [];
  List<_FileInfo> _files = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    try {
      final storage = StorageService();
      final root = await storage.documentsDirectory();
      final folders = <_FolderInfo>[
        _FolderInfo('Downloads', 'التنزيلات', Icons.download_rounded,
            AppTheme.primaryBlue),
        _FolderInfo('فيديوهات', 'الفيديوهات', Icons.movie_rounded,
            AppTheme.accentIndigo),
        _FolderInfo('صور', 'الصور', Icons.image_rounded, AppTheme.accentCyan),
        _FolderInfo('صوتيات', 'الصوتيات', Icons.music_note_rounded,
            AppTheme.accentAmber),
        _FolderInfo('ملفات', 'المستندات', Icons.description_rounded,
            AppTheme.accentEmerald),
      ];
      final allFiles = <_FileInfo>[];
      for (final folder in folders) {
        final dir = Directory('${root.path}/${folder.name}');
        if (!await dir.exists()) continue;
        await for (final entity in dir.list()) {
          if (entity is! File) continue;
          final stat = await entity.stat();
          final kind = StorageService.kindForMime('', entity.path);
          folder.count++;
          folder.bytes += stat.size;
          allFiles.add(_FileInfo(
            entity,
            entity.path.split('/').last,
            stat.size,
            stat.modified,
            kind,
          ));
        }
      }
      // ملفات في جذر Documents (PDF/TXT/…) تُعرض ضمن «مستندات أخرى».
      final other = _FolderInfo(
          'Other', 'أخرى', Icons.folder_rounded, AppTheme.textSecondary);
      await for (final entity in root.list()) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        other.count++;
        other.bytes += stat.size;
        allFiles.add(_FileInfo(
          entity,
          entity.path.split('/').last,
          stat.size,
          stat.modified,
          StorageService.kindForMime('', entity.path),
        ));
      }
      allFiles.sort((a, b) => b.modified.compareTo(a.modified));
      if (!mounted) return;
      setState(() {
        _folders = [...folders, other];
        _files = allFiles;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<_FileInfo> get _visible {
    final query = _searchController.text.trim().toLowerCase();
    return _files.where((f) {
      if (_selectedFolder != null && _selectedFolder != 'Other') {
        if (!f.file.path.contains('/$_selectedFolder/')) return false;
      }
      if (_selectedFolder == 'Other' &&
          !f.file.path
              .split('/')
              .reversed
              .skip(1)
              .first
              .contains('Documents')) {
        // ملفات الجذر فقط
        if (f.file.parent.path.endsWith('Documents') == false) return false;
      }
      if (query.isNotEmpty && !f.name.toLowerCase().contains(query)) {
        return false;
      }
      return true;
    }).toList();
  }

  String _sizeText(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    return RefreshIndicator(
      onRefresh: _refresh,
      color: AppTheme.accentCyan,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  gradient: AppTheme.brandGradient,
                  borderRadius: BorderRadius.circular(14),
                ),
                child:
                    const Icon(Icons.folder_rounded, color: Colors.white, size: 24),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ملفاتي',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimaryOf(context),
                      ),
                    ),
                    Text(
                      'كل ملفات Osaid File على هذا الآيفون',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.textSecondaryOf(context),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh_rounded, size: 20),
                tooltip: 'تحديث',
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'ابحث في الملفات…',
              hintStyle: TextStyle(
                color: AppTheme.textSecondaryOf(context).withOpacity(0.6),
                fontSize: 12.5,
              ),
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              filled: true,
              fillColor: AppTheme.fieldFillOf(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 14),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.6,
            ),
            itemCount: _folders.length,
            itemBuilder: (context, index) {
              final folder = _folders[index];
              final selected = _selectedFolder == folder.name;
              return InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => setState(() => _selectedFolder =
                    selected ? null : folder.name),
                child: GlassCard(
                  borderColor: selected
                      ? AppTheme.primaryBlue.withOpacity(0.5)
                      : null,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(folder.icon, color: folder.color, size: 22),
                          const Spacer(),
                          if (selected)
                            const Icon(Icons.check_circle_rounded,
                                color: AppTheme.primaryBlue, size: 18),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        folder.arabicName,
                        style: const TextStyle(
                            fontSize: 14, fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${folder.count} ملف · ${_sizeText(folder.bytes)}',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textSecondaryOf(context),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(Icons.list_rounded,
                  size: 18, color: AppTheme.accentCyan),
              const SizedBox(width: 6),
              Text(
                _selectedFolder == null
                    ? 'كل الملفات (${visible.length})'
                    : 'ملفات ${_folders.firstWhere((f) => f.name == _selectedFolder, orElse: () => _folders.first).arabicName} (${visible.length})',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (visible.isEmpty)
            GlassCard(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'لا توجد ملفات هنا بعد — نزّل رابطاً من الرئيسية وستظهر ملفاتك هنا.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 12.5,
                      color: AppTheme.textSecondaryOf(context)),
                ),
              ),
            )
          else
            for (final file in visible)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: GlassCard(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Icon(
                        file.kind == QualityKind.video
                            ? Icons.movie_rounded
                            : file.kind == QualityKind.audio
                                ? Icons.music_note_rounded
                                : file.kind == QualityKind.image
                                    ? Icons.image_rounded
                                    : Icons.insert_drive_file_rounded,
                        color: AppTheme.primaryBlue,
                        size: 22,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              file.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textDirection: TextDirection.ltr,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              '${_sizeText(file.size)} · ${file.modified.year}/${file.modified.month}/${file.modified.day}',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppTheme.textSecondaryOf(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        tooltip: 'مشاركة',
                        onPressed: () => Share.shareXFiles(
                            [XFile(file.file.path)],
                            text: file.name),
                      ),
                      IconButton(
                        icon: const Icon(Icons.open_in_new_rounded, size: 18),
                        tooltip: 'فتح',
                        onPressed: () => OpenFilex.open(file.file.path),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded,
                            size: 18, color: AppTheme.accentRose),
                        tooltip: 'حذف',
                        onPressed: () async {
                          await file.file.delete();
                          _refresh();
                        },
                      ),
                    ],
                  ),
                ),
              ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}
