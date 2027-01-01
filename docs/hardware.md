# Buddy3D camera hardware notes

Recorded 2026-12-31. "Observed" means read from the connected unit. "Reported" means taken from a project or vendor page and not checked on this unit.

## Observed

USB connection to a Mac:

| Item | Value |
|---|---|
| USB device | Silicon Labs CP2102N USB to UART bridge (VID `0x10c4`, PID `0xea60`), 12 Mb/s |
| macOS port | `/dev/cu.usbserial-110` (the suffix can change between ports) |
| Mass storage | None. The SD card is not reachable over USB |
| Serial speed | Replies at 115200 baud, 8N1 |

Serial replies (commands ended with CR or CR LF):

| Sent | Reply |
|---|---|
| `AT` | `OK` |
| `ATI` | `Buddy3D-C1`, `NB.1.1.0`, `OK` |
| Enter alone, `AT+GMR`, `help`, `?` | `ERROR` |

`NB.1.1.0` is the hardware version, not the firmware version, so `ATI` did not change after the firmware update.

Nothing was printed during 15 seconds of listening at 115200 or at 1500000 baud. The camera was not power-cycled, so no boot log has been captured.

Not established: whether the CP2102N is inside the camera or in the cable or adapter and which processor answers the `AT` commands.

## From the Prusa Connect app

Read by the owner on 2026-12-31.

| Item | Value |
|---|---|
| Hardware version | `NB.1.1.0` |
| Firmware version | `3.1.7` |

## From the camera's `system_dump.txt`

Written by firmware 3.1.7 to an exFAT SD card, so the camera can write exFAT. It reports a fan and no motors.

## Observed on the running camera

Read over SSH on 2026-12-31 with this overlay installed.

- `MemAvailable` was about 4.5 MB one minute after boot, with SSH sessions open.
- The stock app runs as `lp_app --noshell --log2file /mnt/sdcard/logs`.
- The stock startup runs `lp_app.sh` from a copy in `/tmp`.
- An exFAT card boots the overlay. It is mounted without execute permission.
- `MemTotal` is 34328 kB. 24576 kB of it is reserved as contiguous memory (CMA), mostly in use while video runs.
- BusyBox has no `rmdir`, `mkswap` or `losetup`.

## Camera app serial commands

The stock `lp_app` reads AT commands from `/dev/ttyS4`, which is the serial port seen over USB. `AT+CLAC` is its command to list them.

| Command | Effect | Tested |
|---|---|---|
| `AT+IR=1` / `2` / `3` | Auto / day / night, immediately | Yes, firmware 3.1.7 |

The program also contains `AT+VERSION?`, `AT+RTSP=`, `AT+WEBRTC=`, `AT+TOKEN=`, `AT+WIFISSID=`, `AT+WIFIPWD=`, `AT+WIFICONNECT`, `AT+PHOTOINT=`, `AT+TAKEPHOTO`, `AT+STATUS`, `AT+REBOOT` and `AT+UPGRADE` (not tested). Anyone with access to the USB port can send them, so it gives control of the camera without a password.

`ir_mode` in `/userdata/xhr_config.ini` uses 1 for day, 2 for night and 3 for auto. The app reads the button from `/dev/input/event0`: a click starts QR scanning, a double click changes night mode, and a 10 second press is a factory reset.

The overlay switches modes by putting `AT+IR` into the input queue of `/dev/ttyS4` (`TIOCSTI`), see `src/night_mode.c`.

## Lights

| Light | Control | Behaviour |
|---|---|---|
| 2 green status LEDs | GPIO 56 | Driven by `lp_app`: blinks about every 2 seconds in normal operation (sampled on the camera), with other patterns for WiFi connecting, WiFi lost and QR scanning (named in the program) |
| Infrared LEDs (believed to be the other 4 on the front, not confirmed by looking) | GPIO 55 enables, PWM 7 (`/sys/class/pwm/pwmchip7/pwm0`, period 10000) sets brightness | Day: GPIO 55 = 0, duty 0. Night: GPIO 55 = 1, duty 8000 (80%) |

The GPIO numbers match those found by [buddy3d-local](https://github.com/shmuelzon/buddy3d-local). The camera also uses GPIO 34 and 53 for WiFi power: do not touch them.

The overlay's **Infrared brightness** setting (`ir_brightness`, 0 to 100) rewrites the PWM duty while GPIO 55 is on, because `lp_app` sets 8000 at each switch to night. The status LEDs are not controlled by the overlay.

## Auto night mode

Found on 2026-12-31 for firmware 3.1.7, from the stock app's log and by disassembling `/oem/usr/sbin/lp_app`. This camera has light sensor type 1.

**Reading.** ADC channel 1, 10 bits, 1.8 V reference (`/sys/bus/iio/devices/iio:device0/in_voltage1_raw`). The app computes, truncating to a whole number:

```
v    = adc * 1.8 / 1024 - 0.41        (0.41 V offset, type 1 only)
rldr = 10 * v / (1.8 - v)             higher means darker
```

Example: adc 908 gives 19, which matched the app's log.

**Switching**, checked every 2 seconds:

| Sensor type | Night when above | Day when below | Raw ADC equivalent |
|---|---|---|---|
| 1 (this camera) | 25 | 23 | night at 973 or more, day at 946 or less |
| 0 | 21 | 19 | not worked out |

A change needs 5 readings past a limit. A reading past the opposite limit resets the count; readings between the limits do not. In night mode the IR LEDs run at PWM duty 8000 (80% of the period reported by buddy3d-local).

**Adjusting.** The stock limits are constants in the program (`get_ambient_light_threshold`). No config key, AT command or Modbus register for them was found. The overlay's `night_mode=custom` works around that: `night_auto_step` in `sdcard/lib.sh` reads the ADC, applies `night_above` and `night_below`, and holds the app in day or night.

Tested on 2026-12-31: with custom limits the camera changed between night and day as expected, and the app logged no `IRLED AUTO` lines while held in day or night, so its own switching was not running. The lines resumed on returning to Auto.

**Checking a live reading** in Auto mode, over SSH:

```bash
grep "IRLED AUTO" /mnt/sdcard/logs/20*.log | tail -3
```

The limits and the formula were checked against the log. The 5-reading rule comes from the disassembly only and has not been timed on the camera.

## Running out of memory

On 2026-12-31, about 12 minutes after boot, the kernel's out-of-memory killer killed `lp_app` (about 10 MB resident), which stopped the RTSP stream. A preview capture and several web requests were running; no single process stood out. SSH and the web server kept working.

Since then: `lp_app`, `wpa_supplicant` and `udhcpc` have `oom_score_adj` -900, the overlay's processes 500 and a preview capture 900. Captures are skipped below 2500 kB available. If `lp_app` dies from a signal more than 300 seconds after boot, the camera reboots. Both were tested on the camera: after `kill -9` of `lp_app`, the camera rebooted and the stream returned 22 seconds later. Look for `Restarting the camera` in `logs/buddy_boot.log`.

The camera has no `pidof`.

## Load

One-minute samples on 2026-12-31, nobody viewing.

| State | Processor busy | Available memory |
|---|---|---|
| Preview captured every few seconds (old loop) | 35% | about 4.1 MB |
| Capture only on request | 22% | about 4.6 MB |

A preview request took 1.3 to 1.5 seconds.

## Swap: not possible

Checked on 2026-12-31 (kernel 5.10.110, firmware 3.1.7). The SD card cannot be used as extra RAM.

- `/proc/swaps` does not exist and `SwapTotal` is 0 kB, so the kernel has no swap support. That rules out a swap file, a swap partition and zram swap.
- `/sbin/swapon` and `swapoff` are present, but have nothing to act on. `mkswap` is missing.
- Changing this needs a rebuilt and flashed kernel, for which no recovery method is documented.

To recheck after a firmware update: `cat /proc/swaps`.

## Reported

| Component | Detail | Source |
|---|---|---|
| OEM model | Niceboy Guardian PR1 | this repo's README, Prusa help page |
| SoC | Rockchip RV1103(G), ARM Cortex-A7 | README, buddy3d-local |
| RAM | 34 MB, about 7 MB free with the stock app running | README |
| Flash | Winbond W25N01GV, 128 MB SPI NAND | README |
| Sensor | JX-F37P, 1920x1080 | README, buddy3d-local |
| WiFi | Realtek RTL8188FU (USB), 2.4 GHz | README, buddy3d-local |
| Audio | Speaker, no microphone fitted | buddy3d-local |
| Night vision | IR LEDs and switchable IR-cut filter | buddy3d-local, Prusa help page |
| SD card | microSD up to 64 GB, FAT32 or exFAT | Prusa help page |
| Power | USB-C, 5 V 1 A. Prusa documents no data use | Prusa help page |

## Sources

- [Prusa help: Buddy3D camera](https://help.prusa3d.com/article/buddy3d-camera_821264)
- [shmuelzon/buddy3d-local](https://github.com/shmuelzon/buddy3d-local)

## Still to collect

- Boot log over serial while power-cycling
- Over SSH: `/proc/cpuinfo`, `/proc/meminfo`, `/proc/mtd`, `uname -a`
