import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/domain.dart';

const _photos = ['jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif', 'heic', 'heif'];
const _videos = ['mp4', 'mov', 'm4v', 'mkv', 'avi', 'wmv', 'webm', '3gp'];

/// Windows' Open dialog in place of a phone's photo grid.
///
/// It hands over copies in the temporary folder, as phones do: some pages
/// delete what they were given once it is saved, and that must never be the
/// person's own file. iPhone photos (HEIC) become JPEGs on the way, because
/// Windows reads them and Flutter does not.
class DeskImagePicker extends ImagePickerPlatform {
  static Future<Directory> _folder() async {
    final root = Directory(
      p.join((await getTemporaryDirectory()).path, 'miyori-picks'),
    );
    await root.create(recursive: true);
    // Nobody clears the temporary folder on a PC.
    final old = DateTime.now().subtract(const Duration(days: 1));
    await for (final entry in root.list()) {
      try {
        if ((await entry.stat()).modified.isBefore(old)) {
          await entry.delete(recursive: true);
        }
      } on FileSystemException {
        // Still in use: the next time.
      }
    }
    return Directory(p.join(root.path, uuid.v4())).create();
  }

  Future<List<XFile>> _pick(List<String> kinds, int most) async {
    final chosen = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: kinds,
    );
    if (chosen.isEmpty) return const [];
    final folder = await _folder();
    final out = <XFile>[];
    for (final (i, file) in chosen.take(most).indexed) {
      final source = file.path;
      if (source == null) continue;
      final kind = p.extension(source).toLowerCase();
      // A name of ours: two files of two folders can share one.
      var target = p.join(folder.path, '$i$kind');
      if (kind == '.heic' || kind == '.heif') {
        target = p.join(folder.path, '$i.jpg');
        final read = await const MethodChannel(
          'miyori/media',
        ).invokeMethod<bool>('photoJpeg', {'source': source, 'target': target});
        if (read != true) {
          throw const FormatException(
            'Windows cannot read this photo. HEIC photos need HEIF Image Extensions from the Microsoft Store.',
          );
        }
      } else {
        await File(source).copy(target);
      }
      out.add(XFile(target));
    }
    return out;
  }

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => (await _pick(_photos, 1)).firstOrNull;

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async => (await _pick(_videos, 1)).firstOrNull;

  @override
  Future<List<XFile>> getMedia({required MediaOptions options}) =>
      _pick([..._photos, ..._videos], options.limit ?? 100);

  @override
  bool supportsImageSource(ImageSource source) => source == ImageSource.gallery;
}
