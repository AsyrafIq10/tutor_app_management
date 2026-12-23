import 'dart:io';

/// Quick "are we online?" check before getting a file. Without it, Firebase
/// Storage keeps retrying for a long time in airplane mode.
class NetworkCheck {
  const NetworkCheck();

  Future<bool> isOnline() async {
    try {
      final socket = await Socket.connect(
        'firebasestorage.googleapis.com',
        443,
        timeout: const Duration(seconds: 5),
      );
      socket.destroy();
      return true;
    } on SocketException {
      return false;
    }
  }
}
