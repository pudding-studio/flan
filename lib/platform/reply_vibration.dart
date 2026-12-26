export 'reply_vibration_io.dart'
    if (dart.library.js_interop) 'reply_vibration_web.dart';

enum VibrationControl { amplitude, duration, fixed, unavailable }
