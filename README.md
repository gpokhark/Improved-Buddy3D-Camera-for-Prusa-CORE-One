# Buddy3D Camera for CORE One Custom Firmware Overlay

**Version 0.2.2**

A set of SD card files that replace the cloud-dependent behavior of the **Prusa Buddy3D Camera** (Core One) with a fully local, self-hosted system. The camera hardware is untouched -- all modifications live on a removable microSD card. Remove the card and reboot to restore factory behavior.

> **Disclaimer:** This project is provided as-is, with no warranty of any kind. Modifying your camera's behavior carries risk, including the possibility of rendering it temporarily or permanently non-functional. By using these files, you accept full responsibility for any consequences. The authors disclaim all liability for damage to hardware, lost data, or voided warranties.

## Features

- **Local web UI** -- configure camera settings, view live snapshots, manage media, all from your browser
- **RTSP streaming** -- view the live feed in VLC, Home Assistant, or any RTSP client at `rtsp://<camera-ip>/live`
- **Cloud blocking** -- optionally block all Prusa cloud endpoints so the camera operates fully offline
- **LAN only mode** -- remove the camera's route to the internet altogether
- **SSH** -- optional key-only remote shell
- **Fresh JPEG on request** -- `http://<camera-ip>/still.jpg`
- **Night mode buttons** -- switch Auto, Day, Night or Custom (your own light limits) instantly from the Capture page
- **OTA firmware updates** -- independent toggle to allow or block Prusa firmware updates
- **WiFi AP fallback** -- automatic access point if WiFi isn't configured, with a dedicated setup page
- **Print timelapse** -- automatically capture snapshots during prints by listening for printer metrics over UDP
- **Regular timelapse** -- scheduled interval captures independent of printing
- **Snapshot capture** -- JPEGs are taken only when requested, via the web UI or `/still.jpg`
- **Custom sounds** -- replace the stock voice announcements with your own audio files
- **NTP time sync** -- accurate timestamps for logs and file naming
- **Web UI password** -- optional HTTP Basic Auth to protect settings
- **No permanent changes** -- every boot restores factory config first, then applies your settings on top

## Tested On

A CORE One Buddy3D camera (hardware `NB.1.1.0`) with Prusa firmware `3.1.7` and an exFAT card. Confirmed on 2026-12-31: web UI, live preview, `/still.jpg`, RTSP video, night mode buttons, custom night limits, automatic restart after the camera app is killed, and SSH. Not yet confirmed on a camera: LAN only mode, restart of the print timelapse listener, and print timelapse itself.

## Hardware

| Component | Detail |
|-----------|--------|
| Camera | Prusa Buddy3D for Core One (OEM: Niceboy Guardian PR1) |
| SoC | Rockchip RV1103 (ARM Cortex-A7, single core) |
| OS | Linux 5.10.110, BusyBox 1.27.2 |
| RAM | 34 MB total (about 4-7 MB available at runtime; no swap) |
| Flash | Winbond W25N01GV 128 MB SPI NAND |
| Sensor | JX-F37P 2MP CMOS (1920x1080) |
| Field of view | About 85° horizontal, 50° vertical, 95° diagonal (measured, see below) |
| WiFi | Realtek RTL8188FU (USB, 802.11n 2.4 GHz) |

Prusa's product and help pages do not list the field of view. These figures were estimated from one 1920x1080 snapshot of a Letter-size ArUco marker sheet lying flat, 73.5 cm from the lens. Lens distortion is not well determined by that photo, so treat them as approximate: fits with different lens models gave 77-90° horizontal, 48-52° vertical and 85-103° diagonal.

## Quick Start

### 1. Prepare the SD Card

- Use a microSD card (any size, 4 GB is plenty)
- **Format as FAT32 or exFAT** (not NTFS). exFAT was tested with firmware 3.1.7; if an older firmware ignores the card, use FAT32

### 2. Copy Files

Copy the contents of the `sdcard/` directory to the **root** of the SD card:

```
SD card root (e.g., D:\)
+-- lp_app.sh
+-- lib.sh
+-- web/
|   +-- server.sh
|   +-- handler.sh
+-- bin/
|   +-- print_timelapse
|   +-- snapshot_grabber
|   +-- libjpeg.so.8
|   +-- dropbearmulti
|   +-- night_mode
+-- tools/
|   +-- compile_timelapse.sh
+-- docs/
|   +-- prusaslicer_setup.md
+-- sounds/
    +-- (your custom .wav files, if any)
```

### 3. Insert and Boot

Insert the SD card into the camera and power cycle it. The camera's init system detects `lp_app.sh` and runs it instead of launching the stock app directly. Your settings file (`buddy_settings.ini`) is created automatically on first boot.

### 4. Access the Web UI

Open `http://<camera-ip>/` in your browser. The camera gets its IP from DHCP -- check your router's device list to find it.

### WiFi AP Fallback

If the camera cannot connect to WiFi within 30 seconds of booting, it automatically creates its own wireless access point:

| Setting | Value |
|---------|-------|
| SSID | `Buddy3D-XXXX` (last 4 hex digits of CPU serial, unique per camera) |
| Password | None (open network) |
| Camera IP | `192.168.4.1` |
| DHCP range | `192.168.4.100` - `192.168.4.200` |

Connect to the `Buddy3D-XXXX` network from your phone or PC (although note that PC seems to be more reliable), then open `http://192.168.4.1/` to access the web UI and configure your WiFi credentials. Once saved, reboot the camera and it will connect to your network normally.

## LAN Only, SSH and Stills

**LAN only** (Settings page) blocks Prusa cloud and firmware updates and removes the default route about 30 seconds after WiFi connects, which leaves time for one clock sync. Set a local NTP server if your router offers one. The Prusa app will not work, and the camera is only reachable from its own subnet.

**SSH** (Security page, off by default). There is no password login.

1. With the card in your computer, copy your public key to it (adjust the card's path):

   ```bash
   mkdir -p /Volumes/Untitled/ssh
   cp ~/.ssh/id_ed25519.pub /Volumes/Untitled/ssh/authorized_keys
   ```

2. Insert the card, boot, turn **SSH Access** on in the Security page and restart.
3. Connect with `ssh root@<camera-ip>`, or add this to `~/.ssh/config` and run `ssh prusa-buddy`:

   ```
   Host prusa-buddy
     HostName <camera-ip>
     User root
     IdentityFile ~/.ssh/id_ed25519
   ```

The host key is created on the card at first start. Memory is tight (about 4.5 MB was available shortly after boot with sessions open), so close sessions when done and leave SSH off if you do not need it. If it will not start, the Boot log shows the server's error.

Pictures are taken only when requested, so the camera does no capture work while nobody is viewing. The preview reuses a frame up to 4 seconds old.

**Stills:** `/still.jpg` takes a new frame on each request and uses the web password if one is set. During a print it returns the latest cached frame so the timelapse keeps the camera. `/snapshot.jpg` is the cached preview and needs no password.

## Removing the SD Card

Eject the SD card and reboot the camera. It will return to full factory behavior:

- Cloud connectivity is restored
- All settings revert to Prusa defaults
- RTSP, telnet, web UI, and timelapse are no longer active
- No trace of the custom firmware remains on the camera's flash

This works because `lp_app.sh` restores factory configuration files every boot before applying custom settings. With no SD card present, there is nothing to apply, and the factory config (restored on the last SD card boot) remains in place.

## Web UI Pages

| Page | Description |
|------|-------------|
| **Status** | System dashboard -- uptime, temperature, memory, disk usage, network, services, active print |
| **Media** | Browse and download snapshots, timelapse frames, and print timelapse sessions |
| **Settings** | Camera name, volume, audio mode, IR/night mode, video quality, RTSP, cloud, OTA updates |
| **Capture** | Live JPEG preview, night mode, take snapshots, configure timelapse intervals, print timelapse settings |
| **Network** | WiFi signal, SSID, IP info, DHCP/static toggle, NTP server |
| **Security** | Web UI password, SSH and telnet toggles |
| **Logs** | Log viewer for boot, web, print timelapse, and camera logs |

## Camera Lights

| Light | Meaning |
|---|---|
| 2 green, blinking about every 2 seconds | Normal operation (observed on firmware 3.1.7) |
| 2 green, another pattern | Prusa's program also signals WiFi connecting, WiFi lost and QR scanning. The patterns themselves have not been recorded |
| Infrared LEDs (believed to be the other 4 lights) | Night vision. On in night mode, off in day mode; see [Infrared brightness](#infrared-brightness) |

The green status lights are controlled by Prusa's program and cannot be changed from the web page. Wiring details: [docs/hardware.md](docs/hardware.md#lights).

## How Auto Night Mode Works

The stock Prusa app does the switching; this overlay only selects Auto, Day or Night. In Auto it reads the camera's light sensor every 2 seconds and turns it into a darkness number (higher is darker, about 0 to 33).

| Change | Condition |
|---|---|
| Day to night (IR LEDs on) | Above **25** for 5 readings (about 10 seconds) |
| Night to day (IR LEDs off) | Below **23** for 5 readings |
| No change | 23 to 25 |

The gap stops the camera flickering between modes at dusk. These limits are fixed in Prusa's program.

### Infrared brightness

The slider on the Capture page sets the night vision LEDs from 0% (off) to 100%. Prusa's program uses 80%, which is also the slider's starting value; above that the LEDs run harder than Prusa runs them. It applies when you release the slider, only affects night mode, and is kept after a restart. In Auto mode the stock 80% may show for a few seconds after each switch to night.

### Custom limits

To switch at different light levels, set **Night above** and **Day below** on the Capture page and choose **Custom**. The page shows the current light reading, so you can pick limits from what you see by day and at dusk. Use whole numbers: 3 to 32 for Night above and 1 to 30 for Day below, at least 2 apart.

In Custom mode the overlay holds Prusa's program in Day or Night and does the switching itself, the same way (a reading every 2 seconds, 5 readings to switch), so the two never compete. The Prusa app will show Day or Night, and a change made there or with the camera button is undone within seconds. Select another mode to hand control back. Details: [docs/hardware.md](docs/hardware.md#auto-night-mode).

## Print Timelapse

The camera can automatically capture a snapshot at every layer change (or at a timed interval) during a print. This works by listening for UDP metrics that the Prusa Core One can stream over your local network.

Layer capture uses the explicit `M118` marker proposed in [issue #2](https://github.com/tlchandler/Improved-Buddy3D-Camera-for-Prusa-CORE-One/issues/2), implemented directly on the camera without the synthetic-Z relay.

### How It Works

1. You add a few lines of G-code to your PrusaSlicer printer profile
2. The printer sends explicit `START`, `LAYER`, and `COMPLETE` markers
3. The `print_timelapse` binary uses only those markers to manage the session
4. It captures a fresh frame for each layer and completion marker
5. Snapshots are saved as numbered JPEG frames in a session folder on the SD card

### Start G-code

Add the following to the **end** of your **Start G-code** in PrusaSlicer (Printer Settings > Custom G-code):

```gcode
; === Camera Timelapse Start ===
M334 <camera_ip> 8514 13514
M331 gcode
M118 BUDDY_TIMELAPSE_START:{input_filename_base}
G4 P100
M118 BUDDY_TIMELAPSE_START:{input_filename_base}
M332 gcode
```

Replace `<camera_ip>` with your camera's IP address.

The first time you use a new metrics destination, the printer's LCD will ask you
to approve it. Tap **Yes**. The `M334` destination persists across reboots.
`M331` and `M332` enable the G-code metric only for the short marker window.
The duplicate marker protects against UDP loss. Every new start event creates a
new session and supersedes an unterminated session from an interrupted print.
The camera combines its print-time timestamp with `{input_filename_base}` for a
descriptive, unique directory such as `20260918_143027_gearbox-cover`.

If you are upgrading from the older Z-based setup and have not rebooted the
printer, run `M332 pos_z` once to stop the old Z stream. A reboot also clears
that runtime metric selection; the new setup never enables it.

### End G-code

Next, add this at the **beginning** of your **End G-code**, before the existing
shutdown commands:

```gcode
; === Camera Timelapse Complete ===
G10
G90
{if layer_z < max_print_height}G1 Z{z_offset+min(max_layer_z+1, max_print_height)} F720{endif}
G1 X0 Y210 F9000
M400
G4 P500
M331 gcode
M118 BUDDY_TIMELAPSE_COMPLETE:{total_layer_count}
G4 P100
M118 BUDDY_TIMELAPSE_COMPLETE:{total_layer_count}
M332 gcode
G4 P5000
```

This lifts and parks the head, captures the finished model, and closes the
session. Its five-second dwell happens once at print completion, not after each
layer. The three marker types define the complete session lifecycle. If a print
is interrupted before `COMPLETE`, the next `START` closes its session and
creates a new, uniquely named one.

### Lightweight Layer Capture

For layer mode, add this to your **After layer change G-code**:

```gcode
; === Camera Timelapse Layer Capture ===
M400
M331 gcode
M118 BUDDY_TIMELAPSE_LAYER:{layer_num}
G4 P100
M118 BUDDY_TIMELAPSE_LAYER:{layer_num}
M332 gcode
```

This is the required layer-marker block. `M400` lets the completed layer finish
physically before the marker is sent, but the printer is free to continue as
soon as the marker block ends. The camera may therefore catch the print head
moving into or printing the next layer.

### Parked Layer Capture

For a cleaner, more consistent composition, **replace** the lightweight block
with this parked-head version:

```gcode
; === Camera Timelapse Layer Capture with Parking ===
G10
G1 X0 Y210 F9000
M400
G4 P500
M331 gcode
M118 BUDDY_TIMELAPSE_LAYER:{layer_num}
G4 P100
M118 BUDDY_TIMELAPSE_LAYER:{layer_num}
M332 gcode
G4 P5000
G1 X{first_layer_print_min[0]} Y{first_layer_print_min[1]} F9000
G11
```

“After” is intentional: PrusaSlicer has already raised Z for the upcoming
layer but has not extruded it yet, giving the parked XY move clearance above
the layer being photographed.

The optional version retracts and parks the print head, allows vibration to
settle, and holds it there for five seconds while the camera captures. You can
shorten or remove that dwell if the extra print time is not worthwhile. The
duplicate marker protects against UDP loss, and the layer number prevents
duplicate frames in either version.

See [`sdcard/docs/prusaslicer_setup.md`](sdcard/docs/prusaslicer_setup.md) for the full setup guide.

## Compiling Timelapse Videos

The camera has only ~7 MB of free RAM at runtime, which is not enough to run a video encoder. Timelapse frames are saved as individual JPEG files and must be compiled into video on your PC.

### Using the included script

```bash
./tools/compile_timelapse.sh /path/to/sdcard/timelapse/SESSION_FOLDER
```

### Manual ffmpeg command

```bash
# Print timelapse (numbered frames)
ffmpeg -framerate 30 -i frame_%05d.jpg -c:v libx264 -pix_fmt yuv420p timelapse.mp4

# Regular timelapse (timestamped frames)
ffmpeg -framerate 30 -pattern_type glob -i "*.jpg" -c:v libx264 -pix_fmt yuv420p timelapse.mp4
```

Copy the resulting `timelapse.mp4` back to the session folder on the SD card to view it in the web UI's Media page.

## Custom Sounds

The camera plays voice announcements for events like WiFi connection, pairing, and mode changes. You can replace these with your own audio files.

1. Set **Audio Announcements** to **Custom** in the web UI settings
2. Place your WAV files in the `sounds/` folder on the SD card
3. Name each file to match the stock file you want to replace

### Audio Format Requirements

Files **must** be:

- **Mono** (1 channel)
- **16000 Hz** sample rate
- **Signed 16-bit PCM**
- **WAV** format

The camera's audio player (`simple_ao`) has no resampling capability. Files in the wrong format will play at the wrong speed or sound distorted.

### Replaceable Sound Files

| Filename | Event |
|----------|-------|
| `wifi_success.wav` | WiFi connected |
| `wifi_failed.wav` | WiFi connection failed |
| `volume_changed.wav` | Volume adjusted |
| `upgrading.wav` | Firmware update in progress |
| `stop_scanning.wav` | QR scanning stopped |
| `start_scanning.wav` | QR scanning started |
| `rtsp_enable.wav` | RTSP stream enabled |
| `rtsp_disable.wav` | RTSP stream disabled |
| `pairing_successful.wav` | Pairing complete |
| `pairing_error.wav` | Pairing failed |
| `night_mode.wav` | Night mode activated |
| `invalid_qr_code.wav` | Invalid QR code scanned |
| `factory_reset.wav` | Factory reset triggered |
| `di.wav` | Generic beep |
| `day_mode.wav` | Day mode activated |
| `auto_night_mode.wav` | Auto night mode activated |
| `as.wav` | Generic announcement |
| `application_exit.wav` | Camera app exiting |

Any stock sound without a matching file in `sounds/` plays normally.

## Network Access

| Service | Address | Notes |
|---------|---------|-------|
| Web UI | `http://<camera-ip>/` | Settings, snapshots, system dashboard |
| RTSP | `rtsp://<camera-ip>/live` | Live video (VLC, Home Assistant, etc.) |
| Telnet | `telnet <camera-ip>` port 23 | Root shell (disabled by default) |
| SSH | `ssh root@<camera-ip>` port 22 | Root shell, key login only (disabled by default) |
| Fresh JPEG | `http://<camera-ip>/still.jpg` | Uses the web password if set |

## SD Card File Layout (at runtime)

```
SD card root
+-- lp_app.sh                     # Boot script (entry point)
+-- lib.sh                        # Shell helpers used by the boot script and web handler
+-- ssh/                          # authorized_keys (yours) and the host key
+-- buddy_settings.ini            # User settings (auto-created on first boot)
+-- hosts.factory                  # Backup of original /etc/hosts
+-- xhr_config.ini.factory         # Backup of original camera config
+-- web/
|   +-- server.sh                 # HTTP server launcher (inetd)
|   +-- handler.sh                # HTTP request router + page generator
+-- bin/
|   +-- print_timelapse            # UDP listener for printer metrics
|   +-- dropbearmulti              # SSH server
|   +-- night_mode                 # Switches night mode without a restart
|   +-- libjpeg.so.8               # JPEG library for snapshot_grabber
|   +-- snapshot_grabber           # JPEG capture from video pipeline
+-- tools/
|   +-- compile_timelapse.sh       # PC-side ffmpeg wrapper for video compilation
+-- docs/
|   +-- prusaslicer_setup.md       # PrusaSlicer configuration guide
+-- sounds/                        # Custom WAV files (optional)
+-- snapshots/                     # On-demand snapshots (auto-created)
+-- timelapse/                     # Timelapse frames (auto-created)
|   +-- 2026-03-30/                # Regular timelapse (daily folders)
|   +-- 20260330_143022/           # Print timelapse (per-session folders)
+-- logs/
    +-- buddy_boot.log             # Boot script log
    +-- web_access.log             # HTTP request log
    +-- print_timelapse.log        # Print listener log
```

## Building from Source

The `src/` directory contains the C source for two ARM binaries and the build script for the SSH server. All are pre-compiled in `sdcard/bin/` -- you only need to rebuild if you modify the source.

### print_timelapse

Statically linked, standard ARM cross-compile. No external dependencies.

```bash
MSYS_NO_PATHCONV=1 docker run --rm \
  -v "C:/path/to/src:/src" \
  -w /src gcc:12 \
  bash build_print_timelapse.sh
```

### snapshot_grabber

Dynamically linked against `librockit.so` (Rockchip MPI). **Requires the Luckfox Pico uclibc toolchain** -- the generic `arm-linux-gnueabihf-gcc` produces glibc binaries that will not run on the camera.

```bash
MSYS_NO_PATHCONV=1 docker run --rm \
  -v "C:/path/to/src:/build/src" \
  -v "C:/path/to/rkmpi_example:/build/rkmpi" \
  -v "C:/path/to/uclibc_toolchain:/build/toolchain" \
  -e "PATH=/build/toolchain/bin:/usr/local/bin:/usr/bin:/bin" \
  -w /build/src \
  gcc:12 bash build_snapshot_grabber.sh
```

**Windows note:** Extracting the Luckfox toolchain on Windows breaks Linux symlinks. See the header of `src/build_snapshot_grabber.sh` for a one-time Docker fix command.

### dropbearmulti (SSH server)

Static Dropbear, built with Zig. Needs `git`, `make` and `python3`:

```bash
sh src/build_dropbear.sh
```

### night_mode

Small static helper that passes `AT+IR` to the stock camera app. Built with Zig:

```bash
sh src/build_night_mode.sh
```

## Testing

```bash
sh tests/run.sh
```

Runs the web handler and print listener on your computer. It does not replace a test on the camera.

## How It Works (Technical)

The camera's init system (`/oem/usr/bin/RkLunch.sh`) checks for `/mnt/sdcard/lp_app.sh` on boot. If present, it runs that script instead of launching the stock camera app directly.

`lp_app.sh` does the following on every boot:

1. **Backs up** factory config (first boot only)
2. **Restores** factory config (clean slate)
3. **Applies** custom settings from `buddy_settings.ini`
4. **Applies** saved WiFi credentials (if configured via web UI)
5. **Blocks** cloud endpoints in `/etc/hosts` (if cloud disabled)
6. **Blocks** OTA endpoint (if firmware updates disabled)
7. **Syncs** system clock via NTP
8. **Starts** background services (SSH if enabled, web server, timelapse, print listener, storage cleanup)
9. **Waits** up to 30s for WiFi -- if no connection, enters AP-only mode (does not start lp_app). In LAN only mode, the default route is then removed
10. **Launches** the stock `lp_app` camera binary (which handles RTSP, video encoding, WiFi)

The web UI is a shell-script HTTP server -- `server.sh` configures BusyBox `inetd` to listen on port 80 and spawn `handler.sh` per connection. No external web server or runtime is needed.

## Known Limitations

- **No on-device video encoding** -- there is too little free RAM for ffmpeg
- **No extra RAM from the SD card** -- the kernel has no swap support ([details](docs/hardware.md#swap-not-possible))
- **No `rmdir`** -- the camera's BusyBox lacks it (relevant if you edit the scripts)
- **Single-threaded web server** -- inetd spawns one handler per connection, sequentially
- **No HTTPS** -- all traffic is plaintext (local network only)
- **No NTFS** -- use FAT32 or exFAT SD cards
- **Low memory** -- the video stream gets priority: Linux kills the overlay's programs before the camera app, and preview captures pause when less than 2.5 MB is available. If the camera app is still killed or crashes more than 5 minutes after startup, the camera restarts itself
- **Night mode after restart** -- the choice saved on the web page wins over changes made in the Prusa app or with the camera button
- **No execute bit on FAT32/exFAT** -- all scripts are invoked via `sh /path/to/script.sh`; binaries are copied to `/tmp` and `chmod +x`'d at runtime

## License

This project is not affiliated with or endorsed by Prusa Research. "Prusa" and "Core One" are trademarks of Prusa Research a.s.

This project is released under the MIT License.
