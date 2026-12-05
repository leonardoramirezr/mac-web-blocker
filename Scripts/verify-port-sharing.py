#!/usr/bin/env python3
"""Checks that the installed WebBlocker helper leaves ports 80 and 443 to other processes.

Run it as a normal user (not with sudo) while the helper is installed and
blocking is on:

    make verify-ports

The helper (root) listens on ports 80 and 443 of 127.0.0.234 only. For each
port, this script listens on every address the way unprivileged servers do
(0.0.0.0, and :: in dual-stack mode) and checks that:

  * the bind succeeds,
  * connections to 127.0.0.234 still reach WebBlocker,
  * connections to 127.0.0.1 and ::1 reach the new listener,

and that an unprivileged process cannot listen on 127.0.0.234 itself, which
would let it take WebBlocker's connections.

Exit status: 0 when every check passes, 1 when one fails, 2 when the checks
cannot run.
"""

import errno
import os
import select
import socket
import sys

BLOCK_ADDRESS = "127.0.0.234"
PORTS = (80, 443)
TIMEOUT = 2.0

# (description, family, address, options besides SO_REUSEADDR)
LISTENERS = (
    ("0.0.0.0:{port}", socket.AF_INET, "0.0.0.0", ()),
    ("0.0.0.0:{port} with SO_REUSEPORT", socket.AF_INET, "0.0.0.0", (socket.SO_REUSEPORT,)),
    ("[::]:{port} (dual-stack)", socket.AF_INET6, "::", ()),
)


class Report:
    def __init__(self):
        self.failures = 0

    def check(self, passed, message, indent=0):
        print(("PASS  " if passed else "FAIL  ") + "  " * indent + message)
        if not passed:
            self.failures += 1
        return passed


def describe(error):
    if error.errno is None:
        return str(error) or type(error).__name__
    name = errno.errorcode.get(error.errno, "errno {}".format(error.errno))
    return "{} ({})".format(name, error.strerror)


def connect(family, address, port):
    sock = socket.socket(family, socket.SOCK_STREAM)
    sock.settimeout(TIMEOUT)
    try:
        sock.connect((address, port))
    except OSError:
        sock.close()
        raise
    return sock


def is_listening(family, address, port):
    try:
        connect(family, address, port).close()
        return True
    except OSError:
        return False


def listen_on(family, address, port, options):
    """Listens the way the reproduction does: SO_REUSEADDR (plus `options`), bind, listen."""
    sock = socket.socket(family, socket.SOCK_STREAM)
    try:
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        for option in options:
            sock.setsockopt(socket.SOL_SOCKET, option, 1)
        if family == socket.AF_INET6:
            sock.setsockopt(socket.IPPROTO_IPV6, socket.IPV6_V6ONLY, 0)
        sock.bind((address, port))
        sock.listen()
    except OSError:
        sock.close()
        raise
    return sock


def has_pending_connection(listener, timeout):
    readable, _, _ = select.select([listener], [], [], timeout)
    if not readable:
        return False
    connection, _ = listener.accept()
    connection.close()
    return True


def reaches_webblocker(listener, port):
    """Connects to the block address; returns (passed, detail)."""
    try:
        client = connect(socket.AF_INET, BLOCK_ADDRESS, port)
    except OSError as error:
        return False, "could not connect: " + describe(error)
    with client:
        if port == 80:
            # Favicon requests get a response without being recorded as a blocked visit.
            client.sendall(b"GET /favicon.ico HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n")
        else:
            # Not a TLS ClientHello: WebBlocker closes the connection without recording anything.
            client.sendall(b"\r\n")
        if has_pending_connection(listener, 0.5):
            return False, "the new listener received it"
        try:
            reply = client.recv(4096)
        except OSError as error:
            return False, "no answer: " + describe(error)
    if port == 80:
        if b"\r\nX-Blocked-By: WebBlocker\r\n" not in reply:
            return False, "unexpected answer: {!r}".format(reply[:80])
        return True, "block page server answered"
    if reply:
        return False, "unexpected answer: {!r}".format(reply[:80])
    return True, "TLS listener closed the connection"


def reaches_listener(listener, family, address, port):
    try:
        client = connect(family, address, port)
    except OSError as error:
        return False, "could not connect: " + describe(error)
    with client:
        if has_pending_connection(listener, TIMEOUT):
            return True, "accepted"
    return False, "the new listener did not receive it"


def main():
    if os.geteuid() == 0:
        print("Run this as a normal user, without sudo: it checks what unprivileged processes can do.")
        return 2

    for port in PORTS:
        if not is_listening(socket.AF_INET, BLOCK_ADDRESS, port):
            print("WebBlocker is not listening on {}:{}. Install the helper and turn blocking on, "
                  "then run this again.".format(BLOCK_ADDRESS, port))
            return 2
        for family, address in ((socket.AF_INET, "127.0.0.1"), (socket.AF_INET6, "::1")):
            if is_listening(family, address, port):
                print("Another program is already listening on port {} ({} answers). "
                      "Stop it and run this again.".format(port, address))
                return 2

    print("Checking as uid {} that WebBlocker leaves ports {} to other processes.".format(
        os.getuid(), " and ".join(map(str, PORTS))))
    report = Report()
    for port in PORTS:
        for description, family, address, options in LISTENERS:
            name = description.format(port=port)
            try:
                listener = listen_on(family, address, port, options)
            except OSError as error:
                report.check(False, "listen on {}: {}".format(name, describe(error)))
                continue
            report.check(True, "listen on " + name)
            with listener:
                passed, detail = reaches_webblocker(listener, port)
                report.check(passed, "{}:{} reaches WebBlocker: {}".format(BLOCK_ADDRESS, port, detail), 1)
                targets = [(socket.AF_INET, "127.0.0.1")]
                if family == socket.AF_INET6:
                    targets.append((socket.AF_INET6, "::1"))
                for target_family, target in targets:
                    passed, detail = reaches_listener(listener, target_family, target, port)
                    shown = "[{}]".format(target) if target_family == socket.AF_INET6 else target
                    report.check(passed, "{}:{} reaches the new listener: {}".format(shown, port, detail), 1)

        try:
            listen_on(socket.AF_INET, BLOCK_ADDRESS, port, (socket.SO_REUSEPORT,)).close()
            report.check(False, "listen on {}:{} succeeded: its connections can be taken from WebBlocker".format(
                BLOCK_ADDRESS, port))
        except OSError as error:
            report.check(True, "cannot listen on {}:{} itself: {}".format(BLOCK_ADDRESS, port, describe(error)))

    if report.failures:
        print("{} check(s) failed.".format(report.failures))
        return 1
    print("All checks passed.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
