import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

typedef LibrusLoginC = Pointer<Utf8> Function(Pointer<Utf8> login, Pointer<Utf8> pass);
typedef LibrusLoginDart = Pointer<Utf8> Function(Pointer<Utf8> login, Pointer<Utf8> pass);

typedef LibrusGetGradesC = Pointer<Utf8> Function();
typedef LibrusGetGradesDart = Pointer<Utf8> Function();

typedef LibrusGetLuckyNumberC = Pointer<Utf8> Function();
typedef LibrusGetLuckyNumberDart = Pointer<Utf8> Function();

typedef LibrusFreeStringC = Void Function(Pointer<Utf8> s);
typedef LibrusFreeStringDart = void Function(Pointer<Utf8> s);

class NativeBridge {
  static late final DynamicLibrary _dylib;
  static late final LibrusLoginDart login;
  static late final LibrusGetGradesDart getGrades;
  static late final LibrusGetLuckyNumberDart getLuckyNumber;
  static late final LibrusFreeStringDart freeString;

  static void init() {
    if (Platform.isAndroid) {
      _dylib = DynamicLibrary.open('liblibrusek_rust.so');
    } else if (Platform.isWindows) {
      _dylib = DynamicLibrary.open('librusek_rust.dll');
    } else if (Platform.isLinux) {
      _dylib = DynamicLibrary.open('liblibrusek_rust.so');
    } else if (Platform.isMacOS || Platform.isIOS) {
      _dylib = DynamicLibrary.process();
    } else {
      throw UnsupportedError('Unsupported platform');
    }

    login = _dylib.lookupFunction<LibrusLoginC, LibrusLoginDart>('librus_login');
    getGrades = _dylib.lookupFunction<LibrusGetGradesC, LibrusGetGradesDart>('librus_get_grades');
    getLuckyNumber = _dylib.lookupFunction<LibrusGetLuckyNumberC, LibrusGetLuckyNumberDart>('librus_get_lucky_number');
    freeString = _dylib.lookupFunction<LibrusFreeStringC, LibrusFreeStringDart>('librus_free_string');
  }

  static String callAndFree(Pointer<Utf8> Function() fn) {
    final ptr = fn();
    final str = ptr.toDartString();
    freeString(ptr);
    return str;
  }
}
