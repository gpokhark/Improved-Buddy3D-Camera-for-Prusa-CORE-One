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
| SD card | microSD up to 64 GB, FAT32 or exFAT (this repo's README says FAT32 only) | Prusa help page |
| Power | USB-C, 5 V 1 A. Prusa documents no data use | Prusa help page |

## Sources

- [Prusa help: Buddy3D camera](https://help.prusa3d.com/article/buddy3d-camera_821264)
- [shmuelzon/buddy3d-local](https://github.com/shmuelzon/buddy3d-local)

## Still to collect

- Boot log over serial while power-cycling
- From a shell on the camera: `/proc/cpuinfo`, `/proc/meminfo`, `/proc/mtd`, `uname -a`
