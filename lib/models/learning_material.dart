/// FR-13: rules for uploading learning materials.
///
/// The limits come from the STD test cases (TC-22, TC-50, TC-51).
/// If the group changes them, change only these two constants.
class MaterialRules {
  /// Largest file that may be uploaded: 30 MB (TC-50 / TC-51).
  static const maxBytes = 30 * bytesPerMb;
  static const bytesPerMb = 1024 * 1024;

  /// File types the tutor may upload. Anything else (e.g. .exe) is rejected.
  /// TODO(group): confirm this list with the client.
  static const allowedExtensions = {
    'pdf',
    'doc',
    'docx',
    'ppt',
    'pptx',
    'jpg',
    'jpeg',
    'png',
  };

  /// Returns an error message, or null when the file may be uploaded.
  static String? validate({required String fileName, required int sizeBytes}) {
    final dot = fileName.lastIndexOf('.');
    final ext = dot < 0 ? '' : fileName.substring(dot + 1).toLowerCase();
    if (!allowedExtensions.contains(ext)) {
      return 'This file type is not supported';
    }
    if (sizeBytes <= 0) return 'This file is empty';
    if (sizeBytes > maxBytes) {
      return 'File is too large (max ${maxBytes ~/ bytesPerMb} MB)';
    }
    return null;
  }
}
