import 'dart:async';

import 'package:dio/dio.dart' show CancelToken;

import '../core/json.dart';
import '../domain/models.dart';
import '../domain/resource_search.dart';
import '../platform/rust_core.dart';
import 'resource_search_api.dart';

/// Resource search / discovery / catalog API backed by the Rust rewrite.
///
/// The UI's [ResourceSearch] state machine stays in Dart; all network work
/// (search stream, recommendations, catalog, single-file open) is done by
/// `wenxi-search` through [RustCore].
class RustResourceSearchApi
    implements
        ResourceSearchApi,
        ResourceDiscoveryApi,
        ResourceCatalogApi,
        ResourceSearchConfigurationApi {
  const RustResourceSearchApi();

  Json _rawHit(ResourceSearchHit hit) => {
    'title': hit.title,
    'url': hit.url,
    'cloud_name': hit.cloudName,
    'password': hit.password,
    'description': hit.description,
    'source_name': hit.sourceName,
    'datetime': hit.date,
    'open_ticket': hit.openTicket,
    'pool_supported': hit.poolSupported,
    'recommendation_id': hit.recommendationId,
    'category': hit.category,
    'cover_url': hit.coverUrl,
    'links': [
      for (final link in hit.links)
        {
          'url': link.url,
          'cloud_name': link.cloudName,
          'password': link.password,
          'open_ticket': link.openTicket,
        },
    ],
  };

  @override
  Future<void> prepareSources(CancelToken cancellation) async {}

  @override
  Future<List<ResourceSearchHit>> recommendations({
    List<int> exclude = const [],
    bool refresh = false,
  }) async {
    final value = await RustCore.call('search.recommendations', {
      'exclude': exclude,
      'refresh': refresh,
    });
    return objects(value).map(ResourceSearchHit.fromRaw).toList();
  }

  @override
  Future<ResourceCatalog> catalog({
    String refreshSection = '',
    List<int> exclude = const [],
  }) async {
    final value = await RustCore.call('search.catalog', {
      'refreshSection': refreshSection,
      'exclude': exclude,
    });
    return ResourceCatalog.fromJson(asJson(value));
  }

  @override
  Stream<ResourceSearchBatch> search(
    String keyword,
    CancelToken cancellation,
  ) async* {
    final value = await RustCore.call('search.searchStream', {
      'keyword': keyword,
    });
    for (final item in objects(value)) {
      yield ResourceSearchBatch.fromJson(item);
    }
  }

  @override
  Future<ResourceSearchOpenResult> open(
    ResourceSearchHit hit,
    CancelToken cancellation, {
    required ResourceSearchFileSelection selection,
  }) async {
    final value = asJson(
      await RustCore.call('search.open', {
        'hit': _rawHit(hit),
        'selection': selection.toJson(),
      }),
    );
    final mode = value.str('mode');
    if (mode == 'original') {
      return ResourceSearchOpenResult(
        hit: hit,
        mode: mode,
        reason: value.str('reason'),
        message: value.str('message').ifEmpty('暂时未能生成新的分享链接'),
      );
    }
    final rawHit = asJson(value['hit']);
    return ResourceSearchOpenResult(
      hit: ResourceSearchHit.fromRaw(rawHit),
      mode: mode,
      transferScope: value.str('transfer_scope'),
      sourceFileId: value.str('source_file_id'),
    );
  }
}
