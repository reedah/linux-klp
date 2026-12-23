#!/usr/bin/env python3
"""OpenPGP public key and signatures from an RSA key file, through openssl.

usage: openpgp.py key <rsa key> <user id> <creation time>    > key.asc
       openpgp.py clearsign <rsa key> <creation time> <file>  > InRelease
"""
import base64
import hashlib
import re
import struct
import subprocess
import sys
import time


def openssl(*args, data=None):
  return subprocess.run(["openssl", *args], input=data, stdout=subprocess.PIPE, check=True).stdout


def mpi(n):
  return struct.pack(">H", n.bit_length()) + n.to_bytes((n.bit_length() + 7) // 8, "big")


def packet(tag, body):
  return bytes([0xC0 | tag, 255]) + struct.pack(">I", len(body)) + body


def subpacket(kind, body):
  return bytes([len(body) + 1, kind]) + body


def public_body(key, created):
  text = openssl("rsa", "-in", key, "-noout", "-modulus").decode()
  exponent = openssl("rsa", "-in", key, "-noout", "-text").decode()
  n = int(text.split("=")[1], 16)
  e = int(re.search(r"publicExponent: (\d+)", exponent).group(1))
  return b"\x04" + struct.pack(">I", created) + b"\x01" + mpi(n) + mpi(e)


def framed(body):
  return b"\x99" + struct.pack(">H", len(body)) + body


def signature(key, public, kind, data, when, extra=b""):
  fpr = hashlib.sha1(framed(public)).digest()
  hashed = subpacket(2, struct.pack(">I", when)) + subpacket(33, b"\x04" + fpr) + extra
  head = bytes([4, kind, 1, 10]) + struct.pack(">H", len(hashed)) + hashed
  signed = data + head + b"\x04\xff" + struct.pack(">I", len(head))
  sig = openssl("dgst", "-sha512", "-sign", key, data=signed)
  other = subpacket(16, fpr[-8:])
  return packet(2, head + struct.pack(">H", len(other)) + other
                + hashlib.sha512(signed).digest()[:2] + mpi(int.from_bytes(sig, "big")))


def armor(kind, data):
  crc = 0xB704CE
  for byte in data:
    crc ^= byte << 16
    for _ in range(8):
      crc = (crc << 1) ^ (0x1864CFB if crc & 0x800000 else 0)
  b64 = base64.b64encode(data).decode()
  lines = [b64[i:i + 64] for i in range(0, len(b64), 64)]
  check = base64.b64encode(crc.to_bytes(3, "big")).decode()
  return "\n".join([f"-----BEGIN PGP {kind}-----", "", *lines, "=" + check, f"-----END PGP {kind}-----", ""])


def main():
  if len(sys.argv) != 5 or sys.argv[1] not in ("key", "clearsign"):
    sys.exit(__doc__)
  key = sys.argv[2]
  if sys.argv[1] == "key":
    uid, created = sys.argv[3].encode(), int(sys.argv[4])
    public = public_body(key, created)
    data = framed(public) + b"\xb4" + struct.pack(">I", len(uid)) + uid
    sig = signature(key, public, 0x13, data, created, subpacket(27, b"\x03"))
    print(armor("PUBLIC KEY BLOCK", packet(6, public) + packet(13, uid) + sig), end="")
    return
  lines = [line.rstrip(" \t\r") for line in open(sys.argv[4], encoding="utf-8").read().rstrip("\n").split("\n")]
  sig = signature(key, public_body(key, int(sys.argv[3])), 1, "\r\n".join(lines).encode(), int(time.time()))
  print("-----BEGIN PGP SIGNED MESSAGE-----\nHash: SHA512\n")
  print("\n".join("- " + line if line.startswith("-") else line for line in lines))
  print(armor("SIGNATURE", sig), end="")


main()
