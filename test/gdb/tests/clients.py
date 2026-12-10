#!/usr/bin/env python3
# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
import os
import selectors
import socket
import subprocess
import sys
import threading


def run_client(binary, elf, commands):
    server = socket.socket()
    server.bind(("127.0.0.1", 0))
    server.listen(1)
    port = server.getsockname()[1]
    mock = subprocess.Popen([binary], stdin=subprocess.PIPE, stdout=subprocess.PIPE)

    def bridge():
        try:
            conn, _ = server.accept()
            with conn, selectors.DefaultSelector() as selector:
                selector.register(conn, selectors.EVENT_READ, mock.stdin)
                selector.register(mock.stdout, selectors.EVENT_READ, conn)
                while True:
                    for key, _ in selector.select():
                        data = os.read(key.fileobj.fileno(), 4096)
                        if not data:
                            return
                        if isinstance(key.data, socket.socket):
                            key.data.sendall(data)
                        else:
                            key.data.write(data)
                            key.data.flush()
        except (BrokenPipeError, ConnectionResetError):
            pass

    thread = threading.Thread(target=bridge, daemon=True)
    thread.start()
    command = [s.format(port=port, elf=elf) for s in commands]
    try:
        result = subprocess.run(command, capture_output=True, text=True, timeout=60)
    finally:
        server.close()
        mock.terminate()
        mock.wait(timeout=10)
    if result.returncode:
        raise AssertionError(f"{command[0]} failed:\n{result.stdout}\n{result.stderr}")
    return result.stdout + result.stderr


def main(binary, elf, lldb):
    output = run_client(binary, elf, [
        lldb, "-b", "-o", "target create {elf}",
        "-o", "gdb-remote 127.0.0.1:{port}",
        "-o", "register read pc x10 ctx0_x5 pa_cie",
        "-o", "register write x10 0x13572468",
        "-o", "register write ctx0_x5 0xabcdef01",
        "-o", "register write pa_cie 0x00000004",
        "-o", "memory write --size 1 0x1010 0x12 0x34",
        "-o", "memory read --size 1 --count 2 0x1010",
        "-o", "thread step-inst",
        "-o", "register read x10 ctx0_x5 pa_cie",
        "-o", "process detach",
    ])
    assert "13572468" in output.lower(), output
    assert "abcdef01" in output.lower() and "0x00000004" in output, output
    assert "0x12 0x34" in output, output
    assert "ctx0_x5" in output and "pa_cie" in output, output
    print("PASS: LLDB remote connection and registers")

    output = run_client(binary, elf, [
        "gdb", "-nx", "-batch", "{elf}",
        "-ex", "target remote 127.0.0.1:{port}",
        "-ex", "p/x $a0", "-ex", "p/x $ctx0_x5",
        "-ex", "set $a0 = 0x24681357", "-ex", "p/x $a0",
        "-ex", "detach",
    ])
    assert "24681357" in output.lower(), output
    assert "10000005" in output.lower(), output
    print("PASS: GDB remote connection and registers")


if __name__ == "__main__":
    main(*sys.argv[1:])
