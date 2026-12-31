import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import '../core/desk.dart';
import 'desk_picker.dart';

/// The picker for photos and videos. Without this switch Android 15 and
/// below open the file browser, with every recent file by name.
ImagePicker photoPicker() {
  if (onPc && ImagePickerPlatform.instance is! DeskImagePicker) {
    ImagePickerPlatform.instance = DeskImagePicker();
  }
  final platform = ImagePickerPlatform.instance;
  if (platform is ImagePickerAndroid) platform.useAndroidPhotoPicker = true;
  return ImagePicker();
}
