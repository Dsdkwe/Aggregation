import 'package:aggregation_ui_prototype/state/instance_store.dart';

/// In-memory [InstanceStorage] for widget tests: no `dart:io`, no real files.
///
/// [failWrites] simulates an unwritable app-private directory so the UI's
/// "memory-only mode" state can be asserted.
class FakeInstanceStorage implements InstanceStorage {
  FakeInstanceStorage({this.data, this.failWrites = false});

  String? data;
  bool failWrites;
  int writeCount = 0;

  @override
  Future<String?> read() async => data;

  @override
  Future<bool> write(String value) async {
    writeCount++;
    if (failWrites) {
      return false;
    }
    data = value;
    return true;
  }
}
