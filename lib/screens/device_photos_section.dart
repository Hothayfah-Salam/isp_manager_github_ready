import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../models/device_model.dart';
import '../services/db_helper.dart';
import '../utils/app_theme.dart';
import '../utils/helpers.dart';

/// Installation photos for a device. They are encrypted and stored inside the
/// database, so they travel with the encrypted backup.
class DevicePhotosSection extends StatefulWidget {
  final Device device;
  const DevicePhotosSection({super.key, required this.device});
  @override
  State<DevicePhotosSection> createState() => _DevicePhotosSectionState();
}

class _DevicePhotosSectionState extends State<DevicePhotosSection> {
  List<Map<String, Object?>> _photos = [];
  bool _busy = false;

  bool get _mobile => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = widget.device.id;
    if (id == null) return;
    final photos = await DbHelper.instance.getDevicePhotos(id);
    if (mounted) setState(() => _photos = photos);
  }

  Future<void> _add(ImageSource? source) async {
    try {
      final Uint8List bytes;
      if (source != null) {
        final picked = await ImagePicker()
            .pickImage(source: source, maxWidth: 1600, imageQuality: 75);
        if (picked == null) return;
        bytes = await picked.readAsBytes();
      } else {
        final files = await FilePicker.pickFiles(type: FileType.image);
        if (files.isEmpty) return;
        bytes = await files.single.readAsBytes();
      }
      setState(() => _busy = true);
      await DbHelper.instance.addDevicePhoto(widget.device, bytes);
      await _load();
    } catch (e) {
      if (mounted) {
        showSnack(context, 'تعذر إضافة الصورة: ${friendlyError(e)}', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseSource() async {
    if (!_mobile) return _add(null);
    final source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (c) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(
                  leading: const Icon(Icons.photo_camera),
                  title: const Text('التقاط صورة'),
                  onTap: () => Navigator.pop(c, ImageSource.camera)),
              ListTile(
                  leading: const Icon(Icons.photo_library),
                  title: const Text('من المعرض'),
                  onTap: () => Navigator.pop(c, ImageSource.gallery)),
            ])));
    if (source != null) await _add(source);
  }

  Future<void> _open(int photoId) async {
    final bytes = await DbHelper.instance.getDevicePhotoBytes(photoId);
    if (bytes == null || !mounted) return;
    final delete = await showDialog<bool>(
        context: context,
        builder: (c) => Dialog(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              Flexible(
                  child: InteractiveViewer(
                      child: Image.memory(Uint8List.fromList(bytes)))),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('إغلاق')),
                TextButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('حذف',
                        style: TextStyle(color: AppColors.red))),
              ])
            ])));
    if (delete == true) {
      await DbHelper.instance.deleteDevicePhoto(photoId);
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.device.id == null) return const SizedBox.shrink();
    return AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(
            child: Text('صور التركيب',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
        IconButton(
            tooltip: 'إضافة صورة',
            onPressed: _busy ? null : _chooseSource,
            icon: const Icon(Icons.add_a_photo_outlined)),
      ]),
      if (_photos.isEmpty)
        const Text('لا توجد صور.', style: TextStyle(color: AppColors.muted))
      else
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final photo in _photos)
            InkWell(
                onTap: () => _open(photo['id'] as int),
                child: _Thumb(photoId: photo['id'] as int)),
        ]),
    ]));
  }
}

class _Thumb extends StatelessWidget {
  final int photoId;
  const _Thumb({required this.photoId});
  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<int>?>(
        future: DbHelper.instance.getDevicePhotoBytes(photoId),
        builder: (context, snapshot) {
          final data = snapshot.data;
          return Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border)),
              clipBehavior: Clip.antiAlias,
              child: data == null
                  ? const Center(child: Icon(Icons.image_outlined))
                  : Image.memory(Uint8List.fromList(data),
                      fit: BoxFit.cover, cacheWidth: 200));
        });
  }
}
