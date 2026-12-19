#!/usr/bin/env python3
"""Tests for the Remote Gamepad receiver.

Run from linux-server/:
    python3 -m unittest discover -s tests -v

These tests do NOT need /dev/uinput. They inject a fake ``evdev`` module and
a fake UInput class, then exercise packet math, the virtual gamepad mapping
and the UDP server (discovery, data, timeout reset and rumble forwarding).
"""

import importlib.util
import json
import os
import socket
import struct
import sys
import threading
import time
import types
import unittest

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER_PATH = os.path.join(os.path.dirname(HERE), "remotegamepad-server")
APP_PATH = os.path.join(os.path.dirname(HERE), "remotegamepad-app")


def build_fake_ecodes():
    """Minimal stand-in for evdev.ecodes, matching the Linux input codes."""
    e = types.SimpleNamespace()
    e.EV_KEY, e.EV_ABS, e.EV_SYN = 1, 3, 0
    e.BUS_USB = 0x03
    keys = {
        "BTN_SOUTH": 0x130, "BTN_EAST": 0x131, "BTN_WEST": 0x134, "BTN_NORTH": 0x133,
        "BTN_TL": 0x136, "BTN_TR": 0x137, "BTN_TL2": 0x138, "BTN_TR2": 0x139,
        "BTN_SELECT": 0x13A, "BTN_START": 0x13B, "BTN_MODE": 0x13C,
        "BTN_THUMBL": 0x13D, "BTN_THUMBR": 0x13E,
        "BTN_DPAD_UP": 0x220, "BTN_DPAD_DOWN": 0x221, "BTN_DPAD_LEFT": 0x222, "BTN_DPAD_RIGHT": 0x223,
    }
    for i in range(1, 16):
        keys["BTN_TRIGGER_HAPPY%d" % i] = 0x2C0 + i - 1
    for name, value in keys.items():
        setattr(e, name, value)
    for i, name in enumerate(("ABS_X", "ABS_Y", "ABS_Z", "ABS_RX", "ABS_RY", "ABS_RZ")):
        setattr(e, name, 0x00 + i)
    return e


class FakeUInput:
    """Records every write() call so tests can check the emitted events."""

    def __init__(self, events=None, name="", vendor=0, product=0, version=0,
                 bustype=0, phys="", uniq=""):
        self.events = events
        self.name = name
        self.vendor = vendor
        self.product = product
        self.version = version
        self.bustype = bustype
        self.phys = phys
        self.uniq = uniq
        self.writes = []       # list of (events_tuple, syn_bool)
        self._pending = []     # events queued until syn()
        self.closed = False
        self.device = types.SimpleNamespace(path="/dev/input/event99")

    def write(self, *args, syn=True):
        # Real evdev writes one event at a time: write(etype, code, value).
        # Accept the legacy batched form write((etype, code, value), ...) too.
        if len(args) == 1 and isinstance(args[0], tuple) and len(args[0]) == 3 \
                and not isinstance(args[0][0], tuple):
            self._pending.append(args[0])
        elif len(args) == 3:
            self._pending.append((args[0], args[1], args[2]))
        else:
            for item in args:
                if isinstance(item, tuple):
                    self._pending.append(item)

    def syn(self):
        if self._pending:
            self.writes.append((tuple(self._pending), True))
            self._pending = []

    def close(self):
        self.closed = True


class FakeAbsInfo(tuple):
    def __new__(cls, value, minimum, maximum, fuzz, flat, resolution):
        return super().__new__(cls, (value, minimum, maximum, fuzz, flat, resolution))


def load_server_module():
    fake_evdev = types.ModuleType("evdev")
    fake_evdev.ecodes = build_fake_ecodes()
    fake_evdev.UInput = FakeUInput
    fake_evdev.AbsInfo = FakeAbsInfo
    sys.modules["evdev"] = fake_evdev
    from importlib.machinery import SourceFileLoader
    loader = SourceFileLoader("remotegamepad_server", SERVER_PATH)
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    sys.modules[loader.name] = module
    loader.exec_module(module)
    return module


S = load_server_module()


def load_app_module():
    """Load the GTK app file without GTK (it only imports gi when available)."""
    from importlib.machinery import SourceFileLoader
    loader = SourceFileLoader("remotegamepad_app", APP_PATH)
    spec = importlib.util.spec_from_loader(loader.name, loader)
    module = importlib.util.module_from_spec(spec)
    sys.modules[loader.name] = module
    loader.exec_module(module)
    return module


A = load_app_module()


def make_gamepad(**kwargs):
    return S.VirtualGamepad(uinput_factory=FakeUInput, ecodes=S.load_evdev()[0],
                            abs_info_cls=FakeAbsInfo, **kwargs)


def free_udp_port():
    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


class ProtocolTests(unittest.TestCase):
    def test_packet_is_18_bytes_little_endian(self):
        self.assertEqual(S.PACKET_SIZE, 18)
        state = S.GamepadState(buttons=0x80000005, lx=-32767, ly=32767, rx=-1234,
                               ry=4321, tilt_x=-32767, tilt_y=32767, lt=200, rt=255)
        raw = S.encode_packet(state)
        self.assertEqual(len(raw), 18)
        self.assertEqual(raw[0], 0x05)
        self.assertEqual(raw[3], 0x80)
        self.assertEqual(struct.unpack("<IhhhhhhBB", raw),
                         (0x80000005, -32767, 32767, -1234, 4321, -32767, 32767, 200, 255))
        self.assertEqual(S.decode_packet(raw), state)

    def test_decode_rejects_wrong_length(self):
        with self.assertRaises(ValueError):
            S.decode_packet(b"\x00" * 17)

    def test_rumble_packet(self):
        raw = S.encode_rumble(1000, 50000, 250)
        self.assertEqual(len(raw), 6)
        self.assertEqual(S.decode_rumble(raw), (1000, 50000, 250))
        self.assertEqual(len(S.encode_rumble(999999, -5, 70000)), 6)

    def test_deadzone(self):
        self.assertEqual(S.apply_deadzone(0.05, 0.05, 0.08), (0.0, 0.0))
        x, y = S.apply_deadzone(1.0, 0.0, 0.08)
        self.assertAlmostEqual(x, 1.0, places=4)
        self.assertAlmostEqual(y, 0.0, places=4)
        x, y = S.apply_deadzone(0.5, 0.0, 0.1)
        self.assertAlmostEqual(x, (0.5 - 0.1) / 0.9, places=4)

    def test_axes_mapping_and_triggers(self):
        state = S.GamepadState(lx=32767, ly=-32767, rx=0, ry=0, lt=5, rt=255)
        axes = S.compute_axes(state, deadzone=0.08, trigger_deadzone=0.04)
        # A diagonal full deflection is normalized (radial deadzone) to ~0.707 per axis.
        self.assertAlmostEqual(axes["ABS_X"], 23170, delta=2)
        self.assertAlmostEqual(axes["ABS_Y"], -23170, delta=2)
        full = S.compute_axes(S.GamepadState(lx=32767, ly=0), deadzone=0.08, trigger_deadzone=0.04)
        self.assertEqual((full["ABS_X"], full["ABS_Y"]), (32767, 0))
        self.assertEqual(axes["ABS_RX"], 0)
        self.assertEqual(axes["ABS_Z"], 0)     # below trigger deadzone
        self.assertEqual(axes["ABS_RZ"], 255)
        self.assertEqual(len(axes), 6)

    def test_tilt_blending(self):
        state = S.GamepadState(tilt_x=32767, tilt_y=-32767)
        off = S.compute_axes(state, 0.08, 0.04, tilt_blend=0.0)
        self.assertEqual((off["ABS_RX"], off["ABS_RY"]), (0, 0))
        on = S.compute_axes(state, 0.08, 0.04, tilt_blend=0.5, tilt_target="rx_ry")
        self.assertAlmostEqual(on["ABS_RX"], 16384, delta=2)
        self.assertAlmostEqual(on["ABS_RY"], -16384, delta=2)
        left = S.compute_axes(state, 0.08, 0.04, tilt_blend=1.0, tilt_target="lx_ly")
        self.assertEqual(left["ABS_X"], 32767)
        self.assertEqual(left["ABS_RX"], 0)

    def test_clamping_out_of_range_inputs(self):
        state = S.GamepadState(lx=99999, ly=-99999, rx=32767, ry=32767, lt=999, rt=-5)
        raw = S.encode_packet(state)
        decoded = S.decode_packet(raw)
        self.assertEqual(decoded.lx, 32767)
        self.assertEqual(decoded.ly, -32768)
        self.assertEqual(decoded.lt, 255)
        self.assertEqual(decoded.rt, 0)


class VirtualGamepadTests(unittest.TestCase):
    def test_xbox360_identity_and_capabilities(self):
        gp = make_gamepad()
        ui = gp.ui
        self.assertEqual(ui.vendor, 0x045E)
        self.assertEqual(ui.product, 0x028E)
        self.assertEqual(ui.bustype, S.load_evdev()[0].BUS_USB)
        self.assertIn("X-Box 360", ui.name)
        keys = ui.events[S.load_evdev()[0].EV_KEY]
        e = S.load_evdev()[0]
        for name in ("BTN_SOUTH", "BTN_EAST", "BTN_TL", "BTN_TR", "BTN_START", "BTN_SELECT", "BTN_DPAD_UP"):
            self.assertIn(getattr(e, name), keys)
        ax = dict((code, info) for code, info in ui.events[e.EV_ABS])
        for name in ("ABS_X", "ABS_Y", "ABS_RX", "ABS_RY"):
            self.assertEqual(ax[getattr(e, name)][1:3], (-32768, 32767))
        for name in ("ABS_Z", "ABS_RZ"):
            self.assertEqual(ax[getattr(e, name)][1:3], (0, 255))
        self.assertEqual(len(gp.key_map), 32)

    def test_button_press_and_release(self):
        gp = make_gamepad()
        e = S.load_evdev()[0]
        gp.update(S.GamepadState(buttons=(1 << S.BTN_A) | (1 << S.BTN_START)))
        events, syn = gp.ui.writes[-1]
        self.assertTrue(syn)
        self.assertIn((e.EV_KEY, e.BTN_SOUTH, 1), events)
        self.assertIn((e.EV_KEY, e.BTN_START, 1), events)
        gp.update(S.GamepadState(buttons=(1 << S.BTN_START)))
        events, _ = gp.ui.writes[-1]
        self.assertIn((e.EV_KEY, e.BTN_SOUTH, 0), events)
        self.assertNotIn((e.EV_KEY, e.BTN_START, 1), events)

    def test_sim_button_maps_to_trigger_happy(self):
        gp = make_gamepad()
        e = S.load_evdev()[0]
        gp.update(S.GamepadState(buttons=1 << S.BTN_HORN))
        events, _ = gp.ui.writes[-1]
        self.assertIn((e.EV_KEY, e.BTN_TRIGGER_HAPPY1, 1), events)
        gp.update(S.GamepadState(buttons=1 << S.BTN_SPECIAL))
        events, _ = gp.ui.writes[-1]
        self.assertIn((e.EV_KEY, e.BTN_TRIGGER_HAPPY1, 0), events)
        self.assertIn((e.EV_KEY, e.BTN_TRIGGER_HAPPY15, 1), events)

    def test_axis_events_and_unchanged_values_are_not_resent(self):
        gp = make_gamepad()
        e = S.load_evdev()[0]
        gp.update(S.GamepadState(lx=-32767, rt=255))
        events, _ = gp.ui.writes[-1]
        self.assertIn((e.EV_ABS, e.ABS_X, -32767), events)
        self.assertIn((e.EV_ABS, e.ABS_RZ, 255), events)
        before = len(gp.ui.writes)
        gp.update(S.GamepadState(lx=-32767, rt=255))
        self.assertEqual(len(gp.ui.writes), before)  # nothing changed -> no write
        gp.update(S.GamepadState(lx=0, rt=0))
        events, _ = gp.ui.writes[-1]
        self.assertIn((e.EV_ABS, e.ABS_X, 0), events)
        self.assertIn((e.EV_ABS, e.ABS_RZ, 0), events)

    def test_reset_centers_axes_and_releases_buttons(self):
        gp = make_gamepad()
        e = S.load_evdev()[0]
        gp.update(S.GamepadState(buttons=(1 << S.BTN_A) | (1 << S.BTN_RT),
                                 lx=32767, ly=32767, rx=32767, ry=32767, lt=255, rt=255))
        gp.reset()
        events, syn = gp.ui.writes[-1]
        self.assertTrue(syn)
        self.assertIn((e.EV_KEY, e.BTN_SOUTH, 0), events)
        self.assertIn((e.EV_KEY, e.BTN_TR2, 0), events)
        for axis in (e.ABS_X, e.ABS_Y, e.ABS_RX, e.ABS_RY, e.ABS_Z, e.ABS_RZ):
            self.assertIn((e.EV_ABS, axis, 0), events)
        # Reset again is a no-op.
        count = len(gp.ui.writes)
        gp.reset()
        self.assertEqual(len(gp.ui.writes), count)

    def test_close_releases_and_closes(self):
        gp = make_gamepad()
        gp.update(S.GamepadState(buttons=1 << S.BTN_A, lx=32767))
        gp.close()
        self.assertTrue(gp.ui.closed)
        self.assertTrue(gp.closed)


class ServerIntegrationTests(unittest.TestCase):
    """Real UDP sockets on loopback with ephemeral ports."""

    def setUp(self):
        self.data_port = free_udp_port()
        self.disc_port = free_udp_port()
        self.ctrl_port = free_udp_port()
        self.created = []

        def factory(slot, name):
            gp = S.VirtualGamepad(
                name=name, uinput_factory=FakeUInput,
                ecodes=S.load_evdev()[0], abs_info_cls=FakeAbsInfo)
            self.created.append((slot, gp))
            return gp

        self.server = S.RemoteGamepadServer(
            factory, data_port=self.data_port, discovery_port=self.disc_port,
            control_port=self.ctrl_port, beacon=False, name="test-pc")
        self.thread = threading.Thread(target=self.server.run, daemon=True)
        self.thread.start()
        time.sleep(0.15)
        self.phones = []
        self.phone = self._new_phone()

    def _new_phone(self):
        sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        sock.bind(("127.0.0.1", 0))
        sock.settimeout(2.0)
        self.phones.append(sock)
        return sock

    def tearDown(self):
        self.server.running = False
        self.thread.join(timeout=3.0)
        for sock in self.phones:
            sock.close()
        for sock in (self.server.data_sock, self.server.disc_sock, self.server.ctrl_sock):
            try:
                sock.close()
            except OSError:
                pass

    def test_discovery_ping_pong(self):
        probe = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        probe.bind(("127.0.0.1", 0))
        probe.settimeout(2.0)
        probe.sendto(b"RGPING", ("127.0.0.1", self.disc_port))
        data, _ = probe.recvfrom(2048)
        probe.close()
        self.assertTrue(data.startswith(b"RGPONG "))
        payload = json.loads(data[len(b"RGPONG "):].decode())
        self.assertEqual(payload["port"], self.data_port)
        self.assertEqual(payload["name"], "test-pc")
        self.assertEqual(payload["version"], S.PROTOCOL_VERSION)

    def test_ping_on_data_port(self):
        self.phone.sendto(b"RGPING", ("127.0.0.1", self.data_port))
        data, _ = self.phone.recvfrom(2048)
        self.assertTrue(data.startswith(b"RGPONG "))
        self.assertEqual(self.server.sessions, {})  # pings do not count as a connection

    def test_data_packets_drive_gamepad_and_rumble_returns(self):
        state = S.GamepadState(buttons=1 << S.BTN_A, lx=32767, rt=200)
        for _ in range(5):
            self.phone.sendto(S.encode_packet(state), ("127.0.0.1", self.data_port))
        time.sleep(0.2)
        e = S.load_evdev()[0]
        self.assertEqual(len(self.server.sessions), 1)
        session = next(iter(self.server.sessions.values()))
        self.assertEqual(session.slot, 1)
        self.assertGreaterEqual(session.packet_count, 1)
        self.assertIn((e.EV_ABS, e.ABS_X, 32767), self.server.devices[1].ui.writes[-1][0])
        self.assertIn((e.EV_ABS, e.ABS_RZ, 200), self.server.devices[1].ui.writes[-1][0])

        # Local rumble control channel forwards a 6-byte packet to the phone.
        ctrl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        ctrl.sendto(b"RUMBLE 12000 45000 350", ("127.0.0.1", self.ctrl_port))
        ctrl.close()
        data, _ = self.phone.recvfrom(2048)
        self.assertEqual(S.decode_rumble(data), (12000, 45000, 350))

    def test_disconnect_timeout_resets_gamepad(self):
        state = S.GamepadState(buttons=(1 << S.BTN_A) | (1 << S.BTN_DPAD_LEFT), lx=30000, lt=255)
        self.phone.sendto(S.encode_packet(state), ("127.0.0.1", self.data_port))
        time.sleep(0.2)
        self.assertEqual(len(self.server.sessions), 1)
        time.sleep(0.75)  # > 500 ms
        self.assertEqual(self.server.sessions, {})
        e = S.load_evdev()[0]
        events, _ = self.server.devices[1].ui.writes[-1]
        self.assertIn((e.EV_ABS, e.ABS_X, 0), events)
        self.assertIn((e.EV_ABS, e.ABS_Z, 0), events)
        self.assertIn((e.EV_KEY, e.BTN_SOUTH, 0), events)
        self.assertIn((e.EV_KEY, e.BTN_DPAD_LEFT, 0), events)

    def test_does_not_connect_for_garbage(self):
        self.phone.sendto(b"hello", ("127.0.0.1", self.data_port))
        self.phone.sendto(b"\x00" * 5, ("127.0.0.1", self.data_port))
        time.sleep(0.1)
        self.assertEqual(self.server.sessions, {})
        self.assertEqual(self.server.devices, {})
        # A zero-filled 18-byte packet is a valid neutral state, so it connects
        # and produces no new events (all axes are already centered).
        self.phone.sendto(b"\x00" * 18, ("127.0.0.1", self.data_port))
        time.sleep(0.1)
        self.assertEqual(len(self.server.sessions), 1)
        self.assertIn(1, self.server.devices)
        e = S.load_evdev()[0]
        for events, _syn in self.server.devices[1].ui.writes:
            self.assertFalse(any(ev[0] == e.EV_KEY for ev in events))

    def test_multiple_phones_get_independent_gamepads(self):
        p2 = self._new_phone()
        self.phone.sendto(S.encode_packet(S.GamepadState(buttons=1 << S.BTN_A)),
                          ("127.0.0.1", self.data_port))
        p2.sendto(S.encode_packet(S.GamepadState(buttons=1 << S.BTN_B)),
                  ("127.0.0.1", self.data_port))
        time.sleep(0.25)
        self.assertEqual(len(self.server.sessions), 2)
        self.assertEqual(sorted(self.server.devices), [1, 2])
        self.assertIn("#2", self.server.devices[2].name)
        e = S.load_evdev()[0]
        writes1 = self.server.devices[1].ui.writes[-1][0]
        writes2 = self.server.devices[2].ui.writes[-1][0]
        self.assertIn((e.EV_KEY, e.BTN_SOUTH, 1), writes1)
        self.assertNotIn((e.EV_KEY, e.BTN_EAST, 1), writes1)
        self.assertIn((e.EV_KEY, e.BTN_EAST, 1), writes2)
        self.assertNotIn((e.EV_KEY, e.BTN_SOUTH, 1), writes2)

        # Rumble control without a slot goes to every connected phone.
        ctrl = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        ctrl.sendto(b"RUMBLE 12000 45000 350", ("127.0.0.1", self.ctrl_port))
        ctrl.close()
        data1, _ = self.phone.recvfrom(2048)
        data2, _ = p2.recvfrom(2048)
        self.assertEqual(S.decode_rumble(data1), (12000, 45000, 350))
        self.assertEqual(S.decode_rumble(data2), (12000, 45000, 350))

    def test_eight_controllers_and_ninth_is_ignored(self):
        phones = [self._new_phone() for _ in range(9)]
        bits = [S.BTN_A, S.BTN_B, S.BTN_X, S.BTN_Y,
                S.BTN_LB, S.BTN_RB, S.BTN_LT, S.BTN_RT, S.BTN_BACK]
        for phone, bit in zip(phones[:8], bits[:8]):
            phone.sendto(S.encode_packet(S.GamepadState(buttons=1 << bit)),
                         ("127.0.0.1", self.data_port))
        time.sleep(0.3)
        self.assertEqual(len(self.server.sessions), 8)
        self.assertEqual(sorted(self.server.devices), list(range(1, 9)))

        ninth = phones[8]
        ninth.sendto(S.encode_packet(S.GamepadState(buttons=1 << bits[8])),
                     ("127.0.0.1", self.data_port))
        time.sleep(0.15)
        self.assertEqual(len(self.server.sessions), 8)
        self.assertNotIn(ninth.getsockname(), self.server.sessions)
        self.assertEqual(len(self.server.devices), 8)


class AppLogicTests(unittest.TestCase):
    """The desktop app turns server output lines into GUI state."""

    def test_state_tracks_address_connect_disconnect(self):
        state = A.new_state()
        A.update_state_from_line(
            state, "PC address: 192.168.1.20   (phone: auto-discover, or enter this IP)")
        self.assertEqual(state["ips"], ["192.168.1.20"])
        A.update_state_from_line(
            state, "PC 192.168.1.20 | UDP 5555 | waiting for controller (discovery UDP 5556) | rumble ctrl UDP 5557 | Ctrl+C to quit")
        self.assertFalse(state["connected"])
        A.update_state_from_line(
            state, "PC 192.168.1.20 | UDP 5555 | CONNECTED 192.168.1.50:41234  60 pkt/s  last packet 3 ms ago | rumble ctrl UDP 5557")
        self.assertTrue(state["connected"])
        self.assertEqual(state["addr"], "192.168.1.50")
        self.assertEqual(state["rate"], 60)
        A.update_state_from_line(
            state, "[Remote Gamepad] Disconnected: 192.168.1.50:41234 timed out (500 ms). Axes centered, buttons released.")
        self.assertFalse(state["connected"])
        self.assertEqual(state["rate"], 0)

    def test_state_detects_permission_error(self):
        state = A.new_state()
        A.update_state_from_line(
            state, 'evdev.uinput.UInputError: "/dev/uinput" cannot be opened for writing')
        self.assertEqual(state["problem"], "permission")
        state = A.new_state()
        A.update_state_from_line(
            state, "Remote Gamepad needs python3-evdev.")
        self.assertEqual(state["problem"], "evdev")

    def test_state_keeps_only_recent_log_lines(self):
        state = A.new_state()
        for i in range(350):
            A.update_state_from_line(state, "line %d" % i)
        self.assertEqual(len(state["lines"]), 300)
        self.assertEqual(state["lines"][-1], "line 349")

    def test_state_tracks_multiple_controllers(self):
        state = A.new_state()
        A.update_state_from_line(
            state, "[Remote Gamepad] Connected controller #1: 192.168.1.50:41234 (1/8)")
        A.update_state_from_line(
            state, "[Remote Gamepad] Connected controller #2: 192.168.1.51:41235 (2/8)")
        self.assertTrue(state["connected"])
        self.assertEqual(state["count"], 2)
        self.assertEqual(state["controllers"], {1: "192.168.1.50", 2: "192.168.1.51"})
        A.update_state_from_line(
            state, "PC 192.168.1.20 | UDP 5555 | 2/8 controllers: #1 192.168.1.50:41234 60 pkt/s, "
                   "#2 192.168.1.51:41235 58 pkt/s | rumble ctrl UDP 5557 | Ctrl+C to stop")
        self.assertTrue(state["connected"])
        self.assertEqual(state["count"], 2)
        A.update_state_from_line(
            state, "[Remote Gamepad] Disconnected controller #1: 192.168.1.50:41234 timed out (500 ms). Axes centered, buttons released.")
        self.assertTrue(state["connected"])
        self.assertEqual(state["count"], 1)
        self.assertEqual(state["controllers"], {2: "192.168.1.51"})
        A.update_state_from_line(
            state, "[Remote Gamepad] Disconnected controller #2: 192.168.1.51:41235 timed out (500 ms). Axes centered, buttons released.")
        self.assertFalse(state["connected"])
        self.assertEqual(state["count"], 0)

    def test_state_reads_zero_controller_status(self):
        state = A.new_state()
        A.update_state_from_line(
            state, "PC 192.168.1.20 | UDP 5555 | 0/8 controllers - waiting (discovery UDP 5556) | rumble ctrl UDP 5557 | Ctrl+C to stop")
        self.assertFalse(state["connected"])
        self.assertEqual(state["count"], 0)


if __name__ == "__main__":
    unittest.main(verbosity=2)
