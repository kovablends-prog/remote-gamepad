import 'dart:async';
import 'dart:math' as math;

import 'package:sensors_plus/sensors_plus.dart';

/// Accelerometer-based tilt sensor with one-tap zeroing.
///
/// [roll] follows the phone's left/right tilt (steering / roll axis).
/// [pitch] follows the phone's front/back tilt (nose up/down axis).
/// Both are normalised to -1..1, where 45 degrees of tilt equals 1.
class TiltSensor {
  static const double fullScaleRadians = math.pi / 4;

  StreamSubscription<AccelerometerEvent>? _sub;
  void Function()? onSample;

  bool hasData = false;
  double roll = 0.0;
  double pitch = 0.0;

  /// Raw (un-zeroed) angles in radians for the latest sample.
  double rawRollAngle = 0.0;
  double rawPitchAngle = 0.0;

  /// Calibration zero point in radians.
  double zeroRoll = 0.0;
  double zeroPitch = 0.0;

  bool get isRunning => _sub != null;

  void start() {
    if (_sub != null || _starting) return;
    _starting = true;
    // The stream is created asynchronously so a missing platform plugin
    // (for example in unit tests) cannot leak an unhandled async error.
    Future<Stream<AccelerometerEvent>>.sync(
      () => accelerometerEventStream(samplingPeriod: SensorInterval.gameInterval),
    ).then((stream) {
      _sub = stream.listen(
        _onEvent,
        onError: (_) {},
        cancelOnError: false,
      );
    }).catchError((Object _) {
      _sub = null;
    }).whenComplete(() => _starting = false);
  }

  bool _starting = false;

  void stop() {
    _sub?.cancel();
    _sub = null;
  }

  void setZero(double rollRadians, double pitchRadians) {
    zeroRoll = rollRadians;
    zeroPitch = pitchRadians;
  }

  /// Sets the current phone posture as the neutral (zero) position.
  void recenter() {
    if (!hasData) return;
    zeroRoll = rawRollAngle;
    zeroPitch = rawPitchAngle;
    roll = 0.0;
    pitch = 0.0;
    onSample?.call();
  }

  void _onEvent(AccelerometerEvent e) => processSample(e.x, e.y, e.z);

  /// Feeds one raw accelerometer sample (m/s^2). Public so tests and tools
  /// can exercise the tilt math without a physical sensor.
  void processSample(double ax, double ay, double az) {
    // atan2 keeps the response linear for small angles and bounded for large ones.
    final rollAngle = math.atan2(ay, az);
    final pitchAngle = math.atan2(-ax, math.sqrt(ay * ay + az * az));
    rawRollAngle = rollAngle;
    rawPitchAngle = pitchAngle;
    final targetRoll = ((rollAngle - zeroRoll) / fullScaleRadians).clamp(-1.0, 1.0);
    final targetPitch = ((pitchAngle - zeroPitch) / fullScaleRadians).clamp(-1.0, 1.0);
    // Low-pass filter against accelerometer noise.
    roll += (targetRoll - roll) * 0.35;
    pitch += (targetPitch - pitch) * 0.35;
    hasData = true;
    onSample?.call();
  }
}
