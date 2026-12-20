import '../core/json.dart';
import '../domain/models.dart';
import '../domain/rapid_transfer.dart';
import '../domain/uploads.dart';
import '../platform/rust_core.dart';

/// Dart `CloudConnector` backed by the Rust rewrite through [RustCore].
///
/// `capabilities` is the original Dart connector: it answers the feature
/// flags (rapid transfer, upload support) and handles operations that still
/// need the Flutter file channel (uploads).
class RustCloudConnector extends CloudConnector {
  RustCloudConnector(this.platform, {this.capabilities});

  @override
  final CloudPlatform platform;

  /// The concrete Dart connector used for capability flags and uploads.
  final CloudConnector? capabilities;

  Future<Object?> _call(String method, Json args) => RustCore.call('cloud', {
    ...args,
    'platform': platform.key,
    'method': method,
  });

  Json _credential(Credential? credential) =>
      credential == null ? const {} : {'credential': credential.toJson()};

  @override
  bool canUploadTo(BrowseSession session, String parent) =>
      capabilities?.canUploadTo(session, parent) ??
      super.canUploadTo(session, parent);

  @override
  bool canCreateFolderIn(BrowseSession session, String parent) =>
      capabilities?.canCreateFolderIn(session, parent) ??
      super.canCreateFolderIn(session, parent);

  @override
  bool canRenameFile(BrowseSession session, CloudFile file) =>
      capabilities?.canRenameFile(session, file) ??
      super.canRenameFile(session, file);

  @override
  bool canDeleteFile(BrowseSession session, CloudFile file) =>
      capabilities?.canDeleteFile(session, file) ??
      super.canDeleteFile(session, file);

  @override
  bool canMoveFile(BrowseSession session, CloudFile file) =>
      capabilities?.canMoveFile(session, file) ??
      super.canMoveFile(session, file);

  @override
  bool canDownloadFile(BrowseSession session, CloudFile file) =>
      capabilities?.canDownloadFile(session, file) ??
      super.canDownloadFile(session, file);

  @override
  String destinationId(BrowseSession session, String parentId) =>
      capabilities?.destinationId(session, parentId) ??
      super.destinationId(session, parentId);

  @override
  bool get providesTransferMd5 => capabilities?.providesTransferMd5 ?? false;

  @override
  bool canRapidTransferTo(BrowseSession session) =>
      capabilities?.canRapidTransferTo(session) ?? false;

  @override
  Future<String?> transferMd5(
    BrowseSession session,
    CloudFile file,
    Credential? credential,
  ) async {
    if (!providesTransferMd5) {
      return super.transferMd5(session, file, credential);
    }
    final value = await _call('transferMd5', {
      'session': session.toJson(),
      'file': file.toJson(),
      ..._credential(credential),
    });
    return value?.toString();
  }

  @override
  Future<RapidTransferResult> rapidTransfer(
    BrowseSession session,
    String parent,
    RapidTransferFile file,
    Credential credential,
  ) async {
    final value = asJson(
      await _call('rapidTransfer', {
        'session': session.toJson(),
        'parentId': parent,
        'file': {'name': file.name, 'size': file.size, 'md5': file.md5},
        'credential': credential.toJson(),
      }),
    );
    final id = value.str('fileId');
    return id.isEmpty
        ? const RapidTransferResult.missed()
        : RapidTransferResult.reused(id);
  }

  @override
  Future<CloudAccount> account(Credential credential) async {
    final value = asJson(
      await _call('account', _credential(credential)),
    );
    return CloudAccount(
      value.str('nickname'),
      used: value.integer('used'),
      total: value.integer('total'),
    );
  }

  @override
  Future<BrowseSession> openShare(
    ParsedLink link,
    Credential? credential,
  ) async {
    final value = asJson(
      await _call('openShare', {
        'link': link.toJson(),
        ..._credential(credential),
      }),
    );
    return BrowseSession.fromJson(value);
  }

  @override
  Future<BrowseSession> openPersonal(Credential credential) async {
    final value = asJson(
      await _call('openPersonal', _credential(credential)),
    );
    return BrowseSession.fromJson(value);
  }

  @override
  Future<List<CloudSpace>> personalSpaces(Credential credential) async {
    final value = await _call('personalSpaces', _credential(credential));
    return objects(value)
        .map((space) => CloudSpace(space.str('id'), space.str('name')))
        .toList();
  }

  @override
  Future<BrowseSession> openPersonalSpace(
    CloudSpace space,
    Credential credential,
  ) async {
    final value = asJson(
      await _call('openPersonalSpace', {
        'space': {'id': space.id, 'name': space.name},
        ..._credential(credential),
      }),
    );
    return BrowseSession.fromJson(value);
  }

  @override
  Future<List<CloudSpace>> familySpaces(Credential credential) async {
    final value = await _call('familySpaces', _credential(credential));
    return objects(value)
        .map((space) => CloudSpace(space.str('id'), space.str('name')))
        .toList();
  }

  @override
  Future<BrowseSession> openFamily(
    CloudSpace space,
    Credential credential,
  ) async {
    final value = asJson(
      await _call('openFamily', {
        'space': {'id': space.id, 'name': space.name},
        ..._credential(credential),
      }),
    );
    return BrowseSession.fromJson(value);
  }

  @override
  Future<List<CloudFile>> list(
    BrowseSession session,
    String parentId,
    Credential? credential,
  ) async {
    final value = await _call('list', {
      'session': session.toJson(),
      'parentId': parentId,
      ..._credential(credential),
    });
    return objects(value).map(CloudFile.fromJson).toList();
  }

  @override
  Future<CloudFilePage> listPage(
    BrowseSession session,
    String parentId,
    Credential? credential, {
    String? cursor,
  }) async {
    final value = asJson(
      await _call('listPage', {
        'session': session.toJson(),
        'parentId': parentId,
        if (cursor != null) 'cursor': cursor,
        ..._credential(credential),
      }),
    );
    final next = value['nextCursor']?.toString();
    return CloudFilePage(
      objects(value['files']).map(CloudFile.fromJson).toList(),
      nextCursor: next == null || next.isEmpty ? null : next,
    );
  }

  @override
  Future<DownloadSpec> download(
    BrowseSession session,
    CloudFile file,
    Credential? credential,
  ) async {
    final value = asJson(
      await _call('download', {
        'session': session.toJson(),
        'file': file.toJson(),
        ..._credential(credential),
      }),
    );
    return DownloadSpec.fromJson(value);
  }

  @override
  Future<DownloadSpec> playback(
    BrowseSession session,
    CloudFile file,
    Credential? credential,
  ) async {
    final value = asJson(
      await _call('playback', {
        'session': session.toJson(),
        'file': file.toJson(),
        ..._credential(credential),
      }),
    );
    return DownloadSpec.fromJson(value);
  }

  @override
  Future<CloudFile> createFolder(
    BrowseSession session,
    String parent,
    String name,
    Credential credential,
  ) async {
    final value = asJson(
      await _call('createFolder', {
        'session': session.toJson(),
        'parentId': parent,
        'name': name,
        ..._credential(credential),
      }),
    );
    return CloudFile.fromJson(value);
  }

  @override
  Future<CloudFile> upload(
    BrowseSession session,
    String parent,
    UploadFile source,
    Credential credential, {
    UploadProgressCallback? onProgress,
  }) async {
    final inner = capabilities;
    if (inner == null) {
      return super.upload(session, parent, source, credential, onProgress: onProgress);
    }
    return inner.upload(
      session,
      parent,
      source,
      credential,
      onProgress: onProgress,
    );
  }

  @override
  Future<void> rename(
    BrowseSession session,
    CloudFile file,
    String name,
    Credential credential,
  ) async {
    await _call('rename', {
      'session': session.toJson(),
      'file': file.toJson(),
      'name': name,
      ..._credential(credential),
    });
  }

  @override
  Future<void> move(
    BrowseSession session,
    List<CloudFile> files,
    String target,
    Credential credential,
  ) async {
    await _call('move', {
      'session': session.toJson(),
      'files': files.map((f) => f.toJson()).toList(),
      'target': target,
      ..._credential(credential),
    });
  }

  @override
  Future<void> delete(
    BrowseSession session,
    List<CloudFile> files,
    Credential credential,
  ) async {
    await _call('delete', {
      'session': session.toJson(),
      'files': files.map((f) => f.toJson()).toList(),
      ..._credential(credential),
    });
  }

  @override
  Future<ShareCreation> createShare(
    BrowseSession session,
    List<CloudFile> files,
    ShareOptions options,
    Credential credential,
  ) async {
    final value = asJson(
      await _call('createShare', {
        'session': session.toJson(),
        'files': files.map((f) => f.toJson()).toList(),
        'options': {
          'title': options.title,
          'expiryDays': options.expiryDays,
          'passcode': options.passcode,
        },
        ..._credential(credential),
      }),
    );
    return ShareCreation(
      value.str('url'),
      value.str('passcode'),
      value.str('title'),
    );
  }

  @override
  Future<void> saveShare(
    BrowseSession session,
    List<CloudFile> files,
    String target,
    Credential credential,
  ) async {
    await _call('saveShare', {
      'session': session.toJson(),
      'files': files.map((f) => f.toJson()).toList(),
      'target': target,
      ..._credential(credential),
    });
  }
}
