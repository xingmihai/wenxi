import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../core/json.dart';
import '../data/http.dart';
import '../domain/auth.dart';
import '../domain/download_network_policy.dart';
import '../domain/rapid_transfer.dart';

typedef _CallNative =
    Pointer<Utf8> Function(Pointer<Utf8> method, Pointer<Utf8> args);
typedef _CallDart =
    Pointer<Utf8> Function(Pointer<Utf8> method, Pointer<Utf8> args);
typedef _FreeNative = Void Function(Pointer<Utf8> pointer);
typedef _FreeDart = void Function(Pointer<Utf8> pointer);
typedef _InitNative = Int32 Function(Pointer<Utf8> config);
typedef _InitDart = int Function(Pointer<Utf8> config);

class _Bindings {
  _Bindings(DynamicLibrary library)
    : call = library.lookupFunction<_CallNative, _CallDart>('wenxi_ffi_call'),
      free = library
          .lookupFunction<_FreeNative, _FreeDart>('wenxi_ffi_free_string'),
      init = library.lookupFunction<_InitNative, _InitDart>('wenxi_ffi_init');
  final _CallDart call;
  final _FreeDart free;
  final _InitDart init;
}

/// Bridge to the Rust core (`libwenxi_ffi.so`).
///
/// The Flutter UI keeps its widgets; link parsing, cloud connectors, resource
/// search and the download engine are dispatched to the Rust rewrite through
/// one JSON entry point. On platforms where the library is not bundled the
/// Dart implementation stays in charge.
class RustCore {
  RustCore._();

  static _Bindings? _bindings;
  static bool? _available;
  static String _config = '{}';

  /// Must be called once at startup with the app's private directories.
  static void configure({
    required String downloadDir,
    String searchEndpoint = '',
    String searchClientId = '',
  }) {
    _config = jsonEncode({
      'downloadDir': downloadDir,
      'searchEndpoint': searchEndpoint,
      'searchClientId': searchClientId,
    });
  }

  static DynamicLibrary _open() {
    if (Platform.isAndroid || Platform.isLinux) {
      return DynamicLibrary.open('libwenxi_ffi.so');
    }
    if (Platform.isMacOS) return DynamicLibrary.open('libwenxi_ffi.dylib');
    return DynamicLibrary.open('wenxi_ffi.dll');
  }

  static _Bindings get _b => _bindings ??= _Bindings(_open());

  static bool get available {
    final cached = _available;
    if (cached != null) return cached;
    try {
      _init();
      return _available = true;
    } catch (_) {
      return _available = false;
    }
  }

  static void _init() {
    final b = _b;
    final config = _config.toNativeUtf8();
    try {
      b.init(config);
    } finally {
      malloc.free(config);
    }
  }

  static Object? _invoke(String method, Json args) {
    final b = _b;
    _init();
    final nativeMethod = method.toNativeUtf8();
    final nativeArgs = jsonEncode(args).toNativeUtf8();
    try {
      final pointer = b.call(nativeMethod, nativeArgs);
      if (pointer == nullptr) {
        throw const AppException('Rust 核心返回空结果');
      }
      try {
        return _decode(pointer.toDartString());
      } finally {
        b.free(pointer);
      }
    } finally {
      malloc.free(nativeMethod);
      malloc.free(nativeArgs);
    }
  }

  static Object? _decode(String text) {
    final value = asJson(jsonDecode(text));
    if (value.boolean('ok')) return value['value'];
    throw _error(value.obj('error'));
  }

  static AppException _error(Json error) {
    final message = error.str('message');
    switch (error.str('kind')) {
      case 'loginRequired':
        return AccountLoginRequired(message);
      case 'ucAuthorizationRequired':
        return UcTvAuthorizationRequired(message);
      case 'downloadNetworkPolicy':
        return const DownloadNetworkPolicyException();
      case 'rapidTransferUnavailable':
        return RapidTransferUnavailable(
          message,
          mayHaveSaved: error.boolean('mayHaveSaved', true),
        );
      case 'httpConnection':
      case 'httpTimeout':
      case 'httpCancelled':
      case 'httpStatus':
        return HttpRequestFailure(
          message,
          kind: error.str('kind'),
          retryable: error.boolean('retryable'),
          requestNotSent: error.boolean('requestNotSent'),
          status: error.integer('status') > 0 ? error.integer('status') : null,
          retryAfter: error.str('retryAfter'),
        );
      default:
        return AppException(message);
    }
  }

  /// Synchronous call on the current isolate (link parsing and other cheap
  /// operations).
  static Object? callSync(String method, Json args) {
    if (!available) throw const AppException('Rust 核心不可用');
    return _invoke(method, args);
  }

  /// Network / disk calls run on a helper isolate so the UI stays responsive.
  static Future<Object?> call(String method, Json args) async {
    if (!available) throw const AppException('Rust 核心不可用');
    final request = jsonEncode([method, args, _config]);
    return Isolate.run(() => _isolateInvoke(request));
  }
}

Object? _isolateInvoke(String request) {
  final list = jsonDecode(request) as List;
  final method = list[0] as String;
  final args = asJson(list[1]);
  final config = list[2] as String;
  final library = Platform.isAndroid || Platform.isLinux
      ? DynamicLibrary.open('libwenxi_ffi.so')
      : Platform.isMacOS
      ? DynamicLibrary.open('libwenxi_ffi.dylib')
      : DynamicLibrary.open('wenxi_ffi.dll');
  final b = _Bindings(library);
  final configPtr = config.toNativeUtf8();
  try {
    b.init(configPtr);
  } finally {
    malloc.free(configPtr);
  }
  final nativeMethod = method.toNativeUtf8();
  final nativeArgs = jsonEncode(args).toNativeUtf8();
  try {
    final pointer = b.call(nativeMethod, nativeArgs);
    if (pointer == nullptr) {
      throw const AppException('Rust 核心返回空结果');
    }
    try {
      return RustCore._decode(pointer.toDartString());
    } finally {
      b.free(pointer);
    }
  } finally {
    malloc.free(nativeMethod);
    malloc.free(nativeArgs);
  }
}
