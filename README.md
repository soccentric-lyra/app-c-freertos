# app-c-freertos

LED, button and serial demo in C on FreeRTOS for the NUCLEO-F767ZI, running under the Lyra A/B bootloader.

It shows what an application needs to live in a bootloader slot: a signed image, a health check, watchdog supervision and confirmation after an update. Use it as the starting point for a C product on this board.

## Features

- C11, FreeRTOS V10.2.0 and the STM32Cube HAL (STM32CubeF7 v1.17.4)
- Four tasks: Health, Comms, Button and LED
- Runs from either bootloader slot; the build also writes a bootloader image
- Seven LED patterns on LD1 and LD2; LD3 shows faults and failed health checks
- User button B1: a short press changes the pattern, a two-second press restores the defaults
- HWLINK serial protocol at 115200 or 921600 baud: status, LED control, baud rate, reset and entry to the bootloader
- After start-up only the health check feeds the watchdog; it confirms a new image after five seconds
- FlatBuffers messages through a fixed-size flatcc arena; no C library heap
- Portable logic (CRC, framing, LED patterns, button timing) has host unit tests with sanitizers
- Build fails above 128 KB of flash or 64 KB of RAM

## Status

A debug log recorded from a board is in the [overview](docs/overview.md). It shows version 0.1.0 starting on trial under BOOT and confirming itself after five seconds. The host unit tests and the boot-contract check pass. No other bench results are recorded.

Known gaps:

- `make test` and the pipeline test stage do nothing here. Run `make test-host` instead.

## Requirements

- A NUCLEO-F767ZI board that already runs the Lyra [bootloader](https://github.com/soccentric-lyra/bootloader)
- A Linux host with Docker (usable without `sudo`), GNU Make, Git and Python 3
- A checkout of `bootloader` next to this repository, for the signing and upload tools
- `pyserial` and `cryptography` for Python, used by those tools
- Network access for the first build, which creates the container image

## Quick start

```bash
git clone https://github.com/soccentric-lyra/bootloader.git
git clone https://github.com/soccentric-lyra/app-c-freertos.git
python3 -m pip install -r bootloader/tools/requirements.txt
cd app-c-freertos
make setup    # check Docker; installs it if it is missing
make build
```

Connect the board over USB, then sign the image and upload it through the bootloader:

```bash
make flash PORT=/dev/ttyACM0
```

Leave out `PORT` to let the tool find the board. The build writes `build/app.elf`, `.bin`, `.hex` and `.map`, copies named `demo.*`, and the bootloader image `build/demo.img`.

## Usage

### Serial ports

| Port | Setting | Content |
|---|---|---|
| ST-LINK virtual COM port (USART3) | 115200 8N1 | HWLINK, a binary protocol used by the host tools |
| PG14, Arduino pin D1 (USART6) | 115200 8N1 | Readable debug log; needs a USB serial adapter |

`make serial` opens the ST-LINK port, so it does not show the debug log.

### Signing

`make flash` uses the bootloader's published development key. Anyone can sign with that key, so use it on the bench only. For a product, build the bootloader with your own key and pass `SIGN_KEY=/path/to/key.pem`.

### Settings

| Variable | Default | Purpose |
|---|---|---|
| `PORT` | found automatically | Serial port for `make flash` |
| `BOOTCTL` | `../bootloader/tools/bootctl.py` | Upload tool; the signing tool is taken from the same checkout |
| `SIGN_KEY` | development key | Key that signs the image |
| `SECURITY_COUNTER` | `3` | Anti-rollback value; must not be lower than that of the confirmed image on the board |
| `BUILD_TYPE` | `Release` | `Release` or `Debug` |
| `NATIVE` | `0` | `1` runs OpenOCD, GDB and the serial console on the host |
| `STM32_IMAGE` | `stm32-dev:latest` | Container image |

To test rollback, build with the CMake option `DEMO_FAIL_HEALTH`. The health check then fails on a trial start and the bootloader returns to the previous image.

## Commands

| Command | Purpose |
|---|---|
| `make build` | Build the firmware |
| `make rebuild` | Clean, then build |
| `make flash` | Build, sign, upload and activate |
| `make erase-all` | Erase the whole flash, bootloader included; asks first |
| `make reset` | Reset the board |
| `make probe` | Detect the ST-LINK and the chip |
| `make debug` | Build, load the ELF and open GDB at reset |
| `make gdbserver` | Start OpenOCD with GDB on port 3333 |
| `make serial` | Open the ST-LINK serial port |
| `make lint` | Run clang-tidy; `make lint-strict` fails on any finding |
| `make cppcheck` | Run cppcheck from the host |
| `make format` | Format `src/` and `board/` with the host clang-format |
| `make docs` | Build the Doxygen API pages with the host doxygen |
| `make size` | Show the firmware size |
| `make image` | Build the container image again |
| `make help` | List the main targets |

`make debug` writes the program without the bootloader's image records. Run `make flash` afterwards to return to a normal installation.

On Windows with Docker Desktop, commands that need the ST-LINK over USB do not work in the container. `make flash PORT=COM3` runs on the host, so it does not have this limit.

## Testing

```bash
make test-host       # CRC, HWLINK framing, LED pattern and button tests
make coverage-host   # the same tests with gcov
make boot-contract   # slot and metadata addresses against the BOOT layout
```

`make test-host` needs a C compiler on the host, not Docker. It runs the tests again with the address and undefined-behaviour sanitizers when the compiler supports them.

## Repository layout

| Path | Contents |
|---|---|
| `src/app/` | Entry point, FreeRTOS hooks and bootloader hand-over |
| `src/tasks/` | Health, Comms, Button and LED tasks |
| `src/drivers/` | Clock, cache and MPU, watchdog and USART3 |
| `src/services/` | Log, fault record, identity and flash confirmation |
| `src/protocol/` | HWLINK framing and the flatcc arena |
| `src/generated/` | Generated FlatBuffers headers; do not edit |
| `board/`, `ld/` | Pin map, FreeRTOS and HAL configuration, linker script |
| `protocol/` | HWLINK message schema |
| `tests/host/` | Host unit tests |
| `docker/`, `scripts/`, `ci/` | Build container, build and test scripts, release packaging |

## How it fits

![How app-c-freertos fits in](docs/diagrams/system.drawio.svg)

It runs under `bootloader`, whose tools sign and upload the image, and `bootloader-gui` clones, builds and flashes it. `validation-gui` can also control the demo over HWLINK; the two desktop tool links are not drawn.

## Documentation

- [Getting started](docs/getting-started.md)
- [Overview](docs/overview.md)
- [HWLINK schema](protocol/README.md)
- [Build container](docker/README.md)
- [Changelog](CHANGELOG.md)

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems as described in [SECURITY.md](SECURITY.md), not in a public issue.

## License

Dual licensed: AGPL-3.0-only ([LICENSE](LICENSE)) or a [proprietary license](LICENSE-PROPRIETARY.md). Third-party code keeps its own license.
