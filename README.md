# app-c-freertos

## Overview

A demo application in C on FreeRTOS for the NUCLEO-F767ZI (STM32F767ZI) that runs under the A/B bootloader. It drives the LEDs, reads the user button, answers HWLINK commands over UART and confirms itself to the bootloader after a health check.

## How it fits

![How app-c-freertos fits in](docs/diagrams/system.drawio.svg)

It runs under `bootloader`, whose tools sign and upload the image, and `bootloader-gui` clones, builds and flashes it. `validation-gui` can also control the demo over HWLINK; the two desktop tool links are not drawn.

## Getting started

See [Getting started](docs/getting-started.md).

More detail: [Overview](docs/overview.md).

## License

Dual licensed: AGPL-3.0-only (see [LICENSE](LICENSE)), or a production license for closed-source products (contact info@soccentric.com). Third-party code keeps its own license.
