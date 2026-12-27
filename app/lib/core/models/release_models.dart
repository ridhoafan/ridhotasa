/// In-App Auto-Updater release metadata models.
library;

class ReleaseLatestResponse {
  const ReleaseLatestResponse({
    required this.updateAvailable,
    required this.platform,
    this.id,
    this.version,
    this.versionCode,
    this.mandatory,
    this.releaseNotes,
    this.fileName,
    this.sizeBytes,
    this.sha256,
    this.downloadUrl,
    this.publishedAt,
  });

  final bool updateAvailable;
  final String platform;
  final String? id;
  final String? version;
  final int? versionCode;
  final bool? mandatory;
  final String? releaseNotes;
  final String? fileName;
  final int? sizeBytes;
  final String? sha256;
  final String? downloadUrl;
  final int? publishedAt;

  factory ReleaseLatestResponse.fromJson(Map<String, dynamic> json) {
    return ReleaseLatestResponse(
      updateAvailable: (json['update_available'] as bool?) ?? false,
      platform: (json['platform'] as String?) ?? 'android',
      id: json['id'] as String?,
      version: json['version'] as String?,
      versionCode: (json['version_code'] as num?)?.toInt(),
      mandatory: json['mandatory'] as bool?,
      releaseNotes: json['release_notes'] as String?,
      fileName: json['file_name'] as String?,
      sizeBytes: (json['size_bytes'] as num?)?.toInt(),
      sha256: json['sha256'] as String?,
      downloadUrl: json['download_url'] as String?,
      publishedAt: (json['published_at'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toJson() => {
        'update_available': updateAvailable,
        if (id != null) 'id': id,
        'platform': platform,
        if (version != null) 'version': version,
        if (versionCode != null) 'version_code': versionCode,
        if (mandatory != null) 'mandatory': mandatory,
        if (releaseNotes != null) 'release_notes': releaseNotes,
        if (fileName != null) 'file_name': fileName,
        if (sizeBytes != null) 'size_bytes': sizeBytes,
        if (sha256 != null) 'sha256': sha256,
        if (downloadUrl != null) 'download_url': downloadUrl,
        if (publishedAt != null) 'published_at': publishedAt,
      };
}
