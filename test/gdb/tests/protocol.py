#!/usr/bin/env python3
# Copyright (C) 2026 H. Peter Anvin <hpa@zytor.com>
import subprocess
import sys
import xml.etree.ElementTree as ET


def word(value):
    return value.to_bytes(4, "little").hex()


class Remote:
    def __init__(self, binary):
        self.proc = subprocess.Popen([binary], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE)
        self.ack = True

    def read(self, n=1):
        data = self.proc.stdout.read(n)
        if len(data) != n:
            raise AssertionError("stub closed the transport")
        return data

    def send(self, payload, checksum=None):
        data = payload.encode("ascii")
        checksum = sum(data) & 255 if checksum is None else checksum
        self.proc.stdin.write(b"$" + data + b"#" + f"{checksum:02x}".encode())
        self.proc.stdin.flush()
        if self.ack:
            return self.read()
        return b""

    def recv(self):
        assert self.read() == b"$"
        data = bytearray()
        encoded = bytearray()
        while True:
            c = self.read()[0]
            if c == ord("#"):
                break
            encoded.append(c)
            if c == ord("}"):
                c = self.read()[0]
                encoded.append(c)
                c ^= 0x20
            data.append(c)
        assert int(self.read(2), 16) == sum(encoded) & 255
        if self.ack:
            self.proc.stdin.write(b"+")
            self.proc.stdin.flush()
        return data.decode("ascii")

    def command(self, packet):
        assert self.send(packet) == (b"+" if self.ack else b"")
        return self.recv()


def main(binary):
    r = Remote(binary)
    assert r.send("?", 0) == b"-"
    assert r.command("?") == "S05"
    assert "qXfer:features:read+" in r.command("qSupported")
    xml = ""
    while True:
        part = r.command(f"qXfer:features:read:target.xml:{len(xml):x},51")
        xml += part[1:]
        if part[0] == "l":
            break
        assert part[0] == "m"
    root = ET.fromstring(xml)
    names = [e.attrib["name"] for e in root.iter("reg")]
    assert names[:3] == ["x0", "x1", "x2"]
    assert names[32] == "pc"
    assert "ctx7_x31" in names and "pa_cie" in names
    assert "ctx1_x5" not in names
    assert len(names) == 33 + 7 * 32 + 24
    assert r.command("qRegisterInfo20").startswith("name:pc;")
    assert r.command("p0") == word(0)
    assert r.command("pa") == word(0x1002000a)
    assert r.command("p20") == word(0x1000)
    ctx3_x5 = 33 + 2 * 32 + 5
    assert r.command(f"p{ctx3_x5:x}") == word(0x10030005)
    assert r.command(f"P{ctx3_x5:x}={word(0xdeadbeef)}") == "OK"
    assert r.command(f"p{ctx3_x5:x}") == word(0xdeadbeef)
    all_regs = r.command("g")
    values = [all_regs[i:i+8] for i in range(0, len(all_regs), 8)]
    values[10] = word(0xaabbccdd)
    values[ctx3_x5] = word(0xabcdef01)
    assert r.command("G" + "".join(values)) == "OK"
    assert r.command("pa") == word(0xaabbccdd)
    assert r.command(f"p{ctx3_x5:x}") == word(0xabcdef01)
    assert r.command("M1010,4:12345678") == "OK"
    assert r.command("m1010,4") == "12345678"
    assert r.command("mfffffff0,20") == "E01"
    assert r.command("m3000,1") == "E02"
    assert r.command("Z0,1010,2") == "OK"
    assert r.command("m1010,4") == "02905678"
    assert r.command("M1011,2:abcd") == "E02"
    assert r.command("M1012,1:ab") == "OK"
    assert r.command("z0,1010,2") == "OK"
    assert r.command("m1010,4") == "1234ab78"
    assert r.command("Z0,1010,4") == "OK"
    assert r.command("m1010,4") == "73001000"
    assert r.command("z0,1010,4") == "OK"
    assert r.command("m1010,4") == "1234ab78"
    assert r.command("QStartNoAckMode") == "OK"
    r.ack = False
    assert r.send("s") == b""
    assert r.recv() == "S05"
    assert r.command("pa") == word(0xaabbccdd)
    assert r.command(f"p{ctx3_x5:x}") == word(0xabcdef01)
    assert r.command("p20") == word(0x1004)
    assert r.command("D") == "OK"
    assert r.proc.wait(timeout=5) == 0
    print("PASS: GDB remote protocol")


if __name__ == "__main__":
    main(sys.argv[1])
