package com.remotegamepad.remote_gamepad

import android.view.InputDevice
import android.view.KeyEvent
import android.view.MotionEvent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel

/**
 * Forwards Bluetooth / USB controller input to Flutter over an EventChannel
 * so the phone app can pass it through to the PC.
 *
 * Events:
 *   {type: "button", button: "a", pressed: true}
 *   {type: "axes", lx, ly, rx, ry, lt, rt, dpad_up, dpad_down, dpad_left, dpad_right}
 */
class MainActivity : FlutterActivity() {
    private var eventSink: EventChannel.EventSink? = null

    private val keyNames: Map<Int, String> = mapOf(
        KeyEvent.KEYCODE_BUTTON_A to "a",
        KeyEvent.KEYCODE_BUTTON_B to "b",
        KeyEvent.KEYCODE_BUTTON_X to "x",
        KeyEvent.KEYCODE_BUTTON_Y to "y",
        KeyEvent.KEYCODE_BUTTON_L1 to "lb",
        KeyEvent.KEYCODE_BUTTON_R1 to "rb",
        KeyEvent.KEYCODE_BUTTON_L2 to "lt",
        KeyEvent.KEYCODE_BUTTON_R2 to "rt",
        KeyEvent.KEYCODE_BUTTON_SELECT to "back",
        KeyEvent.KEYCODE_BUTTON_START to "start",
        KeyEvent.KEYCODE_BUTTON_MODE to "guide",
        KeyEvent.KEYCODE_BUTTON_THUMBL to "l3",
        KeyEvent.KEYCODE_BUTTON_THUMBR to "r3",
        KeyEvent.KEYCODE_DPAD_UP to "dpad_up",
        KeyEvent.KEYCODE_DPAD_DOWN to "dpad_down",
        KeyEvent.KEYCODE_DPAD_LEFT to "dpad_left",
        KeyEvent.KEYCODE_DPAD_RIGHT to "dpad_right"
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.remotegamepad/hardware_gamepad")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })
    }

    private fun isGamepadSource(source: Int): Boolean {
        return (source and InputDevice.SOURCE_GAMEPAD) == InputDevice.SOURCE_GAMEPAD ||
            (source and InputDevice.SOURCE_JOYSTICK) == InputDevice.SOURCE_JOYSTICK
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        val name = keyNames[event.keyCode]
        if (name != null && isGamepadSource(event.source)) {
            when (event.action) {
                KeyEvent.ACTION_DOWN -> {
                    eventSink?.success(mapOf("type" to "button", "button" to name, "pressed" to true))
                    return true
                }
                KeyEvent.ACTION_UP -> {
                    eventSink?.success(mapOf("type" to "button", "button" to name, "pressed" to false))
                    return true
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun dispatchGenericMotionEvent(event: MotionEvent): Boolean {
        if (event.action == MotionEvent.ACTION_MOVE && isGamepadSource(event.source)) {
            val hatX = event.getAxisValue(MotionEvent.AXIS_HAT_X)
            val hatY = event.getAxisValue(MotionEvent.AXIS_HAT_Y)
            eventSink?.success(
                mapOf(
                    "type" to "axes",
                    "lx" to event.getAxisValue(MotionEvent.AXIS_X).toDouble(),
                    "ly" to event.getAxisValue(MotionEvent.AXIS_Y).toDouble(),
                    "rx" to event.getAxisValue(MotionEvent.AXIS_Z).toDouble(),
                    "ry" to event.getAxisValue(MotionEvent.AXIS_RZ).toDouble(),
                    "lt" to maxOf(0.0, event.getAxisValue(MotionEvent.AXIS_LTRIGGER).toDouble()),
                    "rt" to maxOf(0.0, event.getAxisValue(MotionEvent.AXIS_RTRIGGER).toDouble()),
                    "dpad_left" to (hatX < -0.5f),
                    "dpad_right" to (hatX > 0.5f),
                    "dpad_up" to (hatY < -0.5f),
                    "dpad_down" to (hatY > 0.5f)
                )
            )
            return true
        }
        return super.dispatchGenericMotionEvent(event)
    }
}
