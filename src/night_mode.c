/*
 * night_mode: switch the camera's night mode without restarting.
 *
 * The stock lp_app accepts "AT+IR=<n>" on its serial port. Writing to that
 * port would send bytes out to the USB side, so this places the command in the
 * port's input queue (TIOCSTI) as if it had been received. Needs root.
 *
 * Usage: night_mode auto|day|night
 */
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#ifndef SERIAL_PORT
#define SERIAL_PORT "/dev/ttyS4"
#endif

int main(int argc, char **argv) {
    const char *cmd = NULL;

    if (argc == 2 && strcmp(argv[1], "auto") == 0)  cmd = "AT+IR=1\r\n";
    if (argc == 2 && strcmp(argv[1], "day") == 0)   cmd = "AT+IR=2\r\n";
    if (argc == 2 && strcmp(argv[1], "night") == 0) cmd = "AT+IR=3\r\n";
    if (!cmd) {
        fprintf(stderr, "usage: night_mode auto|day|night\n");
        return 2;
    }

    int fd = open(SERIAL_PORT, O_RDWR | O_NOCTTY | O_NONBLOCK);
    if (fd < 0) {
        perror(SERIAL_PORT);
        return 1;
    }
    for (; *cmd; cmd++) {
        if (ioctl(fd, TIOCSTI, cmd) != 0) {
            perror("TIOCSTI");
            close(fd);
            return 1;
        }
    }
    close(fd);
    return 0;
}
