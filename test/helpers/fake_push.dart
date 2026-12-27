import 'dart:async';

import 'package:tutor_app_management/services/push_service.dart';

/// Push notifications without Firebase. [log] keeps the calls in order.
class FakePush implements PushService {
  FakePush({this.launchedByTap = false, List<String>? log})
      : log = log ?? [];

  final bool launchedByTap;
  final List<String> log;
  final receivedController = StreamController<String>.broadcast();
  final openedController = StreamController<void>.broadcast();

  @override
  Future<void> start(String uid) async => log.add('start $uid');

  @override
  Future<void> stop() async => log.add('stop');

  @override
  Stream<String> get received => receivedController.stream;

  @override
  Stream<void> get opened => openedController.stream;

  @override
  Future<bool> openedFromLaunch() async => launchedByTap;
}
