#!/usr/bin/env python3
# -*- coding: utf-8 -*-
# ******************************************************************************
# ZYNTHIAN PROJECT: Software update progress display
#
# Renders the software update progress screen, following the update log:
#   ">>> <text>" lines are progress messages; "[n/N] xx%" in them sets the bar.
#   Any other line is shown as the current detail line.
#
# Used in two ways:
#   + As a module by the zynthian UI, which shows the screen while it is running.
#   + As a program that draws directly on the framebuffer, while the UI is
#     stopped (low-memory updates) or not running:
#       zynthian_update_progress.py [--log FILE] [--fb DEVICE] [--rotate DEG] [--wait-x]
#     It puts the console in graphics mode, so the kernel doesn't draw text over it,
#     and leaves it so when stopped (SIGTERM): the console isn't shown between the
#     update steps. The kernel doesn't switch VTs away from a console in graphics
#     mode, so before starting the UI (X needs its own VT):
#       zynthian_update_progress.py --release-console
#     sets text mode, with the console cleared and the cursor hidden (black screen).
#     Once the UI is running:
#       zynthian_update_progress.py --restore-console
#     shows the cursor again.
#
# Copyright (C) 2026 Brian Walton <riban@zynthian.org>
#
# ******************************************************************************
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License as
# published by the Free Software Foundation; either version 2 of
# the License, or any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE. See the
# GNU General Public License for more details.
#
# For a full copy of the GNU General Public License see the LICENSE.txt file.
#
# ******************************************************************************

import os
import re
import sys
import glob
import time
import fcntl
import struct
import signal
import argparse

from PIL import Image, ImageDraw, ImageFont

try:
    import numpy
except ImportError:
    numpy = None

ZYNTHIAN_DIR = os.environ.get("ZYNTHIAN_DIR", "/zynthian")
UPDATE_LOG = "/tmp/zynthian_update.log"
UPDATE_STATE_DIR = "/run/zynthian_update"
# Start time (epoch seconds) of the update and of the current step
UPDATE_START_FILE = f"{UPDATE_STATE_DIR}/start_time"
STEP_START_FILE = f"{UPDATE_STATE_DIR}/step_time"
# VT used by the progress display (graphics mode / hidden cursor)
VT_FILE = f"{UPDATE_STATE_DIR}/vt"

LOGO_FILES = [
    f"{ZYNTHIAN_DIR}/zynthian-webconf/img/logo/zynthian_logo_black_trans_big.png",
    f"{ZYNTHIAN_DIR}/zynthian-webconf/img/logo/zynthian_logo_black_trans_640.png",
    f"{ZYNTHIAN_DIR}/zynthian-ui/icons/zynthian_logo.png",
]
FONT_FILES = [
    "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/truetype/freefont/FreeSans.ttf",
]
COLOR_BG = (0, 0, 0)
COLOR_TX = (255, 255, 255)
COLOR_DIM = (160, 160, 160)
COLOR_HINT = (230, 180, 60)
COLOR_WARNING_BG = (170, 20, 20)
COLOR_BAR = (0, 160, 230)
COLOR_BAR_BG = (50, 50, 50)
COLOR_BAR_PULSE = (110, 110, 110)
COLOR_BAR_PULSE_DONE = (90, 200, 250)
COLOR_BANNER = (25, 25, 25)
COLOR_LEVEL_OK = (60, 190, 90)
COLOR_LEVEL_WARN = (230, 170, 40)
COLOR_LEVEL_BAD = (230, 60, 50)

# Free disk space below these (bytes) is shown amber / red
DISK_FREE_WARN = 1024 ** 3
DISK_FREE_BAD = 500 * 1024 ** 2
# CPU temperature bar color: (from °C, color), highest first; below them all => blue. The Pi throttles from 80°C.
TEMP_COLORS = (
    (80, COLOR_LEVEL_BAD),     # red
    (75, (240, 130, 30)),      # orange
    (60, (230, 210, 50)),      # yellow
    (20, COLOR_LEVEL_OK),      # green
)
COLOR_TEMP_COLD = (70, 140, 230)  # blue
# CPU temperature bar full scale (°C)
TEMP_MAX = 90

# System resources banner refresh period (seconds)
BANNER_PERIOD = 2
# Log quiet for longer than this (seconds) => tell the user it is still working
IDLE_HINT_TIME = 20
# Long running stages, recognised by their log lines
LONG_STAGE_HINTS = [
    (re.compile(r"Regenerating engines DB|zynthian_lv2\.py", re.IGNORECASE),
     "Scanning LV2 plugins. This can take several minutes..."),
    (re.compile(r"apt-get|Unpacking|Setting up|Get:\d+", re.IGNORECASE),
     "Installing packages. This can take a while..."),
]

re_step = re.compile(r"\[(\d+)/(\d+)\]\s*(\d+)%")


def read_epoch_file(fpath):
    try:
        with open(fpath) as f:
            return float(f.read().strip())
    except (OSError, ValueError):
        return None


def format_time(seconds):
    seconds = max(0, int(seconds))
    if seconds >= 3600:
        return f"{seconds // 3600}:{seconds // 60 % 60:02d}:{seconds % 60:02d}"
    return f"{seconds // 60:02d}:{seconds % 60:02d}"


# ------------------------------------------------------------------------------
# Update progress state, from the update log
# ------------------------------------------------------------------------------

class ProgressState:

    def __init__(self, log_fpath=UPDATE_LOG):
        self.log_fpath = log_fpath
        self.log = None
        self.log_pos = 0
        now = time.time()
        self.start_time = now
        self.step_time = now
        self.last_line_time = now
        self.message = "Starting update..."
        self.percent = 0
        self.detail = ""
        self.hint = ""
        self.finished = False

    def read_log(self):
        """Read new lines from the update log"""
        if self.log is None:
            try:
                self.log = open(self.log_fpath, "r", errors="replace")
                self.log_pos = 0
            except OSError:
                return
        try:
            # Log truncated => a new update started
            if os.path.getsize(self.log_fpath) < self.log_pos:
                self.log.close()
                self.__init__(self.log_fpath)
                self.read_log()
                return
        except OSError:
            pass
        for line in self.log.readlines():
            self.feed(line)
        self.log_pos = self.log.tell()
        # Times saved by the update scripts are better than ours (we may have started late)
        self.start_time = read_epoch_file(UPDATE_START_FILE) or self.start_time
        self.step_time = read_epoch_file(STEP_START_FILE) or self.step_time

    def feed(self, line):
        line = line.strip()
        if not line:
            return
        self.last_line_time = time.time()
        if line == "EOUPDATE":
            self.finished = True
            return
        if line.startswith(">>>"):
            msg = line[3:].strip()
            m = re_step.search(msg)
            if m:
                self.percent = int(m.group(3))
                msg = f"Step {m.group(1)} of {m.group(2)}: " + msg[m.end():].lstrip(" :")
            elif msg.startswith("Restarting"):
                self.percent = 100
            self.message = msg
            self.detail = ""
            self.hint = ""
            self.step_time = self.last_line_time
        else:
            self.detail = line
            if line.startswith("Update Complete"):
                self.message = line
                self.percent = 100
                self.detail = ""
                self.hint = ""
            for regex, hint in LONG_STAGE_HINTS:
                if regex.search(line):
                    self.hint = hint
                    break

    def get_hint(self):
        idle = time.time() - self.last_line_time
        if self.hint:
            return self.hint
        if idle > IDLE_HINT_TIME and not self.finished:
            return f"Still working... (no output for {format_time(idle)})"
        return ""


# ------------------------------------------------------------------------------
# System resources: memory, disk, CPU usage & temperature
# ------------------------------------------------------------------------------

class SystemStats:

    def __init__(self, disk_path="/"):
        self.disk_path = disk_path
        self.cpu_last = None
        self.cpu = 0.0
        self.mem_total = self.mem_used = 0
        self.disk_total = self.disk_free = 0
        self.temp_path = self.find_temp_path()
        self.temp = None  # °C

    @staticmethod
    def find_temp_path():
        """CPU temperature sysfs file: the cpu thermal zone, else the first one, else None"""
        zones = sorted(glob.glob("/sys/class/thermal/thermal_zone*"))
        for zone in zones:
            try:
                with open(os.path.join(zone, "type")) as f:
                    if "cpu" in f.read().lower():
                        return os.path.join(zone, "temp")
            except OSError:
                pass
        return os.path.join(zones[0], "temp") if zones else None

    def update(self):
        # CPU: busy share of the time since the last call
        try:
            with open("/proc/stat") as f:
                v = [int(x) for x in f.readline().split()[1:]]
            idle, total = v[3] + v[4], sum(v[:8])
            if self.cpu_last and total > self.cpu_last[1]:
                self.cpu = 100.0 * (1 - (idle - self.cpu_last[0]) / (total - self.cpu_last[1]))
            self.cpu_last = (idle, total)
        except (OSError, ValueError, IndexError):
            pass
        # Memory (kB)
        try:
            mem = {}
            with open("/proc/meminfo") as f:
                for line in f:
                    k, val = line.split(":", 1)
                    if k in ("MemTotal", "MemFree", "MemAvailable"):
                        mem[k] = int(val.split()[0])
                        if len(mem) == 3:
                            break
            self.mem_total = mem["MemTotal"]
            self.mem_used = self.mem_total - mem.get("MemAvailable", mem.get("MemFree", 0))
        except (OSError, ValueError, KeyError):
            pass
        # Disk (bytes)
        try:
            st = os.statvfs(self.disk_path)
            self.disk_total = st.f_blocks * st.f_frsize
            self.disk_free = st.f_bavail * st.f_frsize
        except OSError:
            pass
        # Temperature (millidegrees)
        if self.temp_path:
            try:
                with open(self.temp_path) as f:
                    self.temp = int(f.read()) / 1000
            except (OSError, ValueError):
                self.temp = None


def format_bytes(n):
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if n < 1024 or unit == "TB":
            return f"{n:.0f}{unit}" if unit in ("B", "KB", "MB") else f"{n:.1f}{unit}"
        n /= 1024


def usage_color(fraction):
    """Bar color for a usage fraction (RAM, CPU): green, amber, red"""
    if fraction >= 0.9:
        return COLOR_LEVEL_BAD
    if fraction >= 0.75:
        return COLOR_LEVEL_WARN
    return COLOR_LEVEL_OK


def temp_color(temp):
    """Bar color for CPU temperature (°C): blue, green, yellow, orange, red"""
    return next((color for limit, color in TEMP_COLORS if temp >= limit), COLOR_TEMP_COLD)


def disk_color(free):
    """Bar color for free disk space (bytes): green, amber, red"""
    if free < DISK_FREE_BAD:
        return COLOR_LEVEL_BAD
    if free < DISK_FREE_WARN:
        return COLOR_LEVEL_WARN
    return COLOR_LEVEL_OK


# ------------------------------------------------------------------------------
# Screen rendering
# ------------------------------------------------------------------------------

class ProgressScreen:

    def __init__(self, width, height, rotate=0):
        self.rotate = rotate
        if rotate in (90, 270):
            self.w, self.h = height, width
        else:
            self.w, self.h = width, height
        self.font_size = max(14, self.h // 14)
        self.font_small_size = max(10, self.h // 24)
        self.font = self.load_font(self.font_size)
        self.font_small = self.load_font(self.font_small_size)
        self.margin = self.w // 20
        self.tick = 0
        self.stats = SystemStats()
        self.stats_font_size = max(9, self.h // 30)
        self.stats_font = self.load_font(self.stats_font_size)
        # Banner across the top: text + bar for each resource
        self.banner_h = self.stats_font_size + max(4, self.h // 80) + self.h // 30
        self.banner = None
        self.banner_time = 0
        self.base = self.create_base()

    @staticmethod
    def load_font(size):
        for fpath in FONT_FILES:
            try:
                return ImageFont.truetype(fpath, size)
            except OSError:
                continue
        try:
            return ImageFont.load_default(size)
        except TypeError:
            return ImageFont.load_default()

    def create_base(self):
        """Background with the logo. Returns the image; sets self.content_y."""
        img = Image.new("RGB", (self.w, self.h), COLOR_BG)
        ImageDraw.Draw(img).rectangle((0, 0, self.w, self.banner_h), fill=COLOR_BANNER)
        y = self.banner_h + self.h // 30
        for fpath in LOGO_FILES:
            try:
                logo = Image.open(fpath).convert("RGBA")
            except Exception:
                continue
            logo.thumbnail((int(self.w * 0.8), int(self.h * 0.22)), Image.LANCZOS)
            img.paste(logo, ((self.w - logo.width) // 2, y), logo)
            y += logo.height
            break
        self.content_y = y + self.h // 18
        return img

    def get_banner(self):
        """Banner image with memory, disk, CPU usage & temperature. Updated every BANNER_PERIOD seconds."""
        now = time.monotonic()
        if self.banner is None or now - self.banner_time >= BANNER_PERIOD:
            self.banner_time = now
            self.banner = Image.new("RGB", (self.w, self.banner_h), COLOR_BANNER)
            self.draw_banner(ImageDraw.Draw(self.banner))
        return self.banner

    def draw_banner(self, draw):
        """Memory, disk, CPU usage & temperature: text + horizontal bar for each, across the top"""
        st = self.stats
        st.update()
        # (texts: alternatives, longest first; sizing text: widest the column should get; bar fraction; bar color)
        items = []
        if st.mem_total:
            frac = st.mem_used / st.mem_total
            mem_total = format_bytes(st.mem_total * 1024)
            mem_used = f"RAM {format_bytes(st.mem_used * 1024)}"
            items.append(([f"{mem_used} / {mem_total}", mem_used],
                          f"RAM {mem_total} / {mem_total}", frac, usage_color(frac)))
        if st.disk_total:
            disk_free = f"{format_bytes(st.disk_free)} free"
            disk_total = format_bytes(st.disk_total)
            items.append(([f"Disk {disk_free} / {disk_total}", f"Disk {disk_free}", disk_free], f"Disk {disk_total} free / {disk_total}",
                          1 - st.disk_free / st.disk_total, disk_color(st.disk_free)))
        items.append(([f"CPU {st.cpu:.0f}%"], "CPU 100%", st.cpu / 100, usage_color(st.cpu / 100)))
        if st.temp is not None:
            items.append(([f"Temp {st.temp:.0f}°C", f"{st.temp:.0f}°C"], "Temp 100°C",
                          st.temp / TEMP_MAX, temp_color(round(st.temp))))

        pad = max(4, self.w // 80)
        widths = self.banner_widths([draw.textlength(item[1], font=self.stats_font) for item in items],
                                    self.w - pad * (len(items) + 1))
        bar_h = max(4, self.h // 80)
        ty = self.h // 90
        by = ty + self.stats_font_size + self.h // 120
        x0 = pad
        for (texts, _, frac, color), width in zip(items, widths):
            x1 = x0 + width
            # The first alternative that fits
            text = next((t for t in texts if draw.textlength(t, font=self.stats_font) <= width), texts[-1])
            text = self.fit_text(draw, text, self.stats_font, x1 - x0)
            draw.text((x0, ty), text, font=self.stats_font, fill=COLOR_TX)
            frac = max(0.0, min(1.0, frac))
            draw.rectangle((x0, by, x1, by + bar_h), fill=COLOR_BAR_BG)
            xf = x0 + int((x1 - x0) * frac)
            if xf > x0:
                draw.rectangle((x0, by, xf, by + bar_h), fill=color)
            x0 = x1 + pad

    @staticmethod
    def banner_widths(wanted, available):
        """Column widths: spare room shared in proportion to the wanted widths; short of room, the widest
        columns are narrowed first, so short items (CPU, temperature) keep their full width."""
        total = sum(wanted)
        if total <= available:
            return [int(w * available / total) for w in wanted]
        # Cap every column at the width that makes them fit
        widths = sorted(wanted)
        for i, w in enumerate(widths):
            cap = (available - sum(widths[:i])) / (len(widths) - i)
            if cap <= w:
                break
        return [int(min(w, cap)) for w in wanted]

    def fit_text(self, draw, text, font, max_width):
        if draw.textlength(text, font=font) <= max_width:
            return text
        while text and draw.textlength(text + "...", font=font) > max_width:
            text = text[:-1]
        return text + "..."

    def draw_centered(self, draw, y, text, font, color):
        text = self.fit_text(draw, text, font, self.w - 2 * self.margin)
        draw.text(((self.w - draw.textlength(text, font=font)) // 2, y), text, font=font, fill=color)

    def render(self, state):
        """Render the progress screen for a ProgressState. Each call advances the activity animation."""
        self.tick += 1
        now = time.time()
        img = self.base.copy()
        img.paste(self.get_banner(), (0, 0))
        draw = ImageDraw.Draw(img)
        margin = self.margin
        y = self.content_y
        small_h = self.font_small_size + self.font_small_size // 2

        self.draw_centered(draw, y, state.message, self.font, COLOR_TX)
        y += self.font_size + self.font_size // 2

        # Progress bar, with a pulse moving along it to show activity
        bar_h = max(8, self.h // 22)
        x0, x1 = margin, self.w - margin
        draw.rectangle((x0, y, x1, y + bar_h), fill=COLOR_BAR_BG)
        xp = x0 + (x1 - x0) * max(0, min(100, state.percent)) // 100
        if not state.finished:
            pulse_w = max(bar_h * 2, (x1 - x0) // 8)
            span = (x1 - x0) + pulse_w
            px = x0 - pulse_w + (self.tick * max(4, span // 24)) % span
            draw.rectangle((max(x0, px), y, min(x1, px + pulse_w), y + bar_h), fill=COLOR_BAR_PULSE)
        if xp > x0:
            draw.rectangle((x0, y, xp, y + bar_h), fill=COLOR_BAR)
        if not state.finished:
            # Pulse over the done part too, so it's visible at any percentage
            if px < xp:
                draw.rectangle((max(x0, px), y, min(xp, px + pulse_w), y + bar_h), fill=COLOR_BAR_PULSE_DONE)
        y += bar_h + self.h // 40

        elapsed = f"Elapsed {format_time(now - state.start_time)}"
        if not state.finished:
            elapsed += f"   This step {format_time(now - state.step_time)}"
        self.draw_centered(draw, y, elapsed, self.font_small, COLOR_DIM)
        y += small_h + self.h // 60

        text = self.fit_text(draw, state.detail, self.font_small, self.w - 2 * margin)
        draw.text((margin, y), text, font=self.font_small, fill=COLOR_DIM)
        y += small_h

        hint = state.get_hint()
        if hint:
            self.draw_centered(draw, y, hint, self.font_small, COLOR_HINT)

        if not state.finished:
            # Warning band across the bottom
            text = "DON'T POWER OFF!"
            band_h = self.font_size + self.font_size // 2
            draw.rectangle((0, self.h - band_h, self.w, self.h), fill=COLOR_WARNING_BG)
            # Center vertically on the drawn glyphs
            top, bottom = draw.textbbox((0, 0), text, font=self.font)[1::2]
            self.draw_centered(draw, self.h - band_h + (band_h - (bottom - top)) // 2 - top,
                               text, self.font, COLOR_TX)

        if self.rotate:
            img = img.rotate(self.rotate, expand=True)
        return img


# ------------------------------------------------------------------------------
# Framebuffer
# ------------------------------------------------------------------------------

class Framebuffer:

    def __init__(self, device):
        name = os.path.basename(device)
        sysfs = f"/sys/class/graphics/{name}"
        self.width, self.height = [int(v) for v in self.read_sysfs(sysfs, "virtual_size").split(",")]
        self.bpp = int(self.read_sysfs(sysfs, "bits_per_pixel"))
        try:
            self.stride = int(self.read_sysfs(sysfs, "stride"))
        except (OSError, ValueError):
            self.stride = self.width * self.bpp // 8
        # Visible size may be smaller than virtual size (double buffering)
        try:
            with open(f"{sysfs}/modes") as f:
                mode = f.readline().strip()  # e.g. "U:480x320p-0"
            w, h = re.search(r"(\d+)x(\d+)", mode).groups()
            self.width, self.height = int(w), int(h)
        except (OSError, AttributeError):
            pass
        if self.bpp not in (16, 24, 32):
            raise ValueError(f"Unsupported framebuffer depth: {self.bpp} bpp")
        self.fd = open(device, "r+b", buffering=0)

    @staticmethod
    def read_sysfs(path, attr):
        with open(f"{path}/{attr}") as f:
            return f.read().strip()

    def to_bytes(self, img):
        if self.bpp == 32:
            data = img.tobytes("raw", "BGRX")
        elif self.bpp == 24:
            data = img.tobytes("raw", "BGR")
        elif numpy is not None:
            a = numpy.asarray(img, dtype=numpy.uint16)
            rgb565 = ((a[:, :, 0] >> 3) << 11) | ((a[:, :, 1] >> 2) << 5) | (a[:, :, 2] >> 3)
            data = rgb565.astype("<u2").tobytes()
        else:
            data = bytearray()
            for r, g, b in img.getdata():
                v = ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)
                data += bytes((v & 0xFF, v >> 8))
        row = self.width * self.bpp // 8
        if self.stride != row:
            pad = bytes(self.stride - row)
            data = b"".join(data[i:i + row] + pad for i in range(0, len(data), row))
        return data

    def show(self, img):
        self.fd.seek(0)
        self.fd.write(self.to_bytes(img))


# ------------------------------------------------------------------------------
# Console (VT) mode: in graphics mode, the kernel console doesn't draw on the display
# ------------------------------------------------------------------------------

KDSETMODE = 0x4B3A
KD_TEXT = 0
KD_GRAPHICS = 1
VT_GETSTATE = 0x5603


def get_active_vt():
    try:
        fd = os.open("/dev/tty0", os.O_RDWR | os.O_NOCTTY)
        try:
            return struct.unpack("HHH", fcntl.ioctl(fd, VT_GETSTATE, bytes(6)))[0]
        finally:
            os.close(fd)
    except OSError:
        return None


def set_vt_mode(vt, mode):
    try:
        fd = os.open(f"/dev/tty{vt}", os.O_RDWR | os.O_NOCTTY)
        try:
            fcntl.ioctl(fd, KDSETMODE, mode)
            return True
        finally:
            os.close(fd)
    except OSError as e:
        print(f"Can't set mode of VT {vt}: {e}", file=sys.stderr)
        return False


def write_vt(vt, data):
    try:
        fd = os.open(f"/dev/tty{vt}", os.O_WRONLY | os.O_NOCTTY)
        try:
            os.write(fd, data)
        finally:
            os.close(fd)
    except OSError as e:
        print(f"Can't write to VT {vt}: {e}", file=sys.stderr)


def get_progress_vt():
    try:
        with open(VT_FILE) as f:
            return int(f.read().strip())
    except (OSError, ValueError):
        return None


def x_running():
    return bool(glob.glob("/tmp/.X*-lock"))


def release_console(hide_cursor=True):
    """Set the progress display VT back to text mode, so VT switching works again.
    It is cleared first, so it shows a black screen, not old console text."""
    vt = get_progress_vt()
    if vt is None:
        return
    # Clear screen & home (+ hide cursor). Drawn when back in text mode.
    write_vt(vt, b"\033[2J\033[H" + (b"\033[?25l" if hide_cursor else b"\033[?25h"))
    set_vt_mode(vt, KD_TEXT)
    if not hide_cursor:
        try:
            os.remove(VT_FILE)
        except OSError:
            pass


def restore_console():
    """Once the UI runs (or with no UI), leave the progress display VT as a normal console"""
    vt = get_progress_vt()
    if vt is None:
        return
    if x_running() and get_active_vt() == vt:
        # X uses this VT: don't touch it. X restores the mode it found when it exits.
        try:
            os.remove(VT_FILE)
        except OSError:
            pass
        return
    release_console(hide_cursor=False)


# ------------------------------------------------------------------------------
# Main: draw on the framebuffer
# ------------------------------------------------------------------------------

running = True


def on_signal(signo, frame):
    global running
    running = False


def main():
    parser = argparse.ArgumentParser(description="Show software update progress on the framebuffer")
    parser.add_argument("--log", default=UPDATE_LOG)
    parser.add_argument("--fb", default=os.environ.get("FRAMEBUFFER", "/dev/fb0") or "/dev/fb0")
    parser.add_argument("--rotate", type=int, default=None, help="Rotation in degrees (0, 90, 180, 270)")
    parser.add_argument("--wait-x", action="store_true", help="Get ready, then wait for the X server to exit")
    parser.add_argument("--release-console", action="store_true",
                        help="Set the console back to text mode (cleared, no cursor) and exit. Before starting the UI.")
    parser.add_argument("--restore-console", action="store_true",
                        help="Leave the console as a normal text console and exit. When the UI is running.")
    args = parser.parse_args()

    if args.release_console:
        release_console()
        return 0
    if args.restore_console:
        restore_console()
        return 0

    rotate = args.rotate
    if rotate is None:
        rotate = 180 if os.environ.get("DISPLAY_ROTATION", "None") == "Inverted" else 0

    signal.signal(signal.SIGTERM, on_signal)
    signal.signal(signal.SIGINT, on_signal)

    try:
        fb = Framebuffer(args.fb)
    except Exception as e:
        print(f"Update progress display not available on {args.fb}: {e}", file=sys.stderr)
        return 1

    screen = ProgressScreen(fb.width, fb.height, rotate)
    state = ProgressState(args.log)
    state.read_log()
    img = screen.render(state)

    # Ready: wait for the UI to release the display
    if args.wait_x:
        timeout = time.monotonic() + 60
        while running and x_running() and time.monotonic() < timeout:
            time.sleep(0.05)

    # Stop the kernel console drawing on the display
    vt = get_active_vt()
    if vt and set_vt_mode(vt, KD_GRAPHICS):
        try:
            with open(VT_FILE, "w") as f:
                f.write(str(vt))
        except OSError:
            pass

    res = 0
    while running:
        try:
            fb.show(img)
        except OSError as e:
            print(f"Can't write to {args.fb}: {e}", file=sys.stderr)
            res = 1
            break
        time.sleep(0.5)
        state.read_log()
        # Redrawn every time: animates the activity pulse and elapsed times
        img = screen.render(state)

    if res:
        # Can't show progress: let the console show
        restore_console()
    return res


if __name__ == "__main__":
    sys.exit(main())
