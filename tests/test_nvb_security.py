"""
Negative security tests for the .nvb Bytecode Verifier:
  1. Single-bit tampering (caught by FNV-1a checksum)
  2. Forged valid-checksum .nvb with operand stack underflow
  3. Forged valid-checksum .nvb with out-of-bounds local slot
  4. Forged valid-checksum .nvb with mismatched CallRt arity
"""
import json
import os
import struct
import subprocess
import sys

NOVA = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "build/stage2.exe")
VALID_NVB = os.path.abspath("build/fc.nvb")
OUT_DIR = os.path.abspath("build")


def fnv1a_32(data: bytes) -> int:
    h = 2166136261
    for b in data:
        h = ((h ^ b) * 16777619) & 0xFFFFFFFF
    return h


def build_forged_nvb(ops_bytes: bytes, local_count: int = 0) -> bytes:
    buf = bytearray()
    buf += b"NVBC"
    buf += struct.pack("<III", 1, 0, 0)  # ver=1, flags=0, main=0
    buf += struct.pack("<I", 0)          # 0 strings
    buf += struct.pack("<I", 1)          # 1 func
    buf += struct.pack("<I", 4) + b"main"
    buf += struct.pack("<III", 0, local_count, len(ops_bytes))
    buf += ops_bytes
    buf += struct.pack("<I", 0)          # 0 tests
    buf += struct.pack("<I", fnv1a_32(bytes(buf)))
    return bytes(buf)


def build_forged_nvb_raw(op_count: int, ops_payload: bytes, local_count: int = 0) -> bytes:
    buf = bytearray()
    buf += b"NVBC"
    buf += struct.pack("<III", 1, 0, 0)
    buf += struct.pack("<I", 0)
    buf += struct.pack("<I", 1)
    buf += struct.pack("<I", 4) + b"main"
    buf += struct.pack("<III", 0, local_count, op_count)
    buf += ops_payload
    buf += struct.pack("<I", 0)
    buf += struct.pack("<I", fnv1a_32(bytes(buf)))
    return bytes(buf)


def assert_rejected(name: str, payload: bytes, expected_substr: str) -> None:
    p = os.path.join(OUT_DIR, f"bad_{name}.nvb")
    with open(p, "wb") as f:
        f.write(payload)
    res = subprocess.run([NOVA, "interp", p, "--json-diag"], capture_output=True, text=True)
    assert res.returncode != 0, f"{name}: malicious .nvb was NOT rejected!"
    obj = json.loads(res.stderr.strip())
    assert obj["ok"] is False and obj["code"] == "E_BYTECODE", f"{name}: bad diag {obj}"
    assert expected_substr in obj["message"], f"{name}: expected '{expected_substr}' in '{obj['message']}'"
    print(f"  PASS rejected {name}: {obj['message']}")


def main() -> None:
    # 1. Flip 1 bit in valid fc.nvb
    with open(VALID_NVB, "rb") as f:
        tampered = bytearray(f.read())
    tampered[24] ^= 0x01
    assert_rejected("tampered_bit", bytes(tampered), "checksum mismatch")

    # 2. Valid checksum, stack underflow: Pop (op 4) on empty stack + Ret (op 38)
    assert_rejected("stack_underflow", build_forged_nvb_raw(2, bytes([4, 38])), "underflow")

    # 3. Valid checksum, out-of-bounds local slot: LoadLocal(99) + Ret
    bad_local = bytes([2]) + struct.pack("<i", 99) + bytes([38])
    assert_rejected("oob_local", build_forged_nvb_raw(2, bad_local, local_count=1), "local slot out of bounds")

    # 4. Valid checksum, wrong CallRt arity: CallRt(RT_PRINT=1, argc=3)
    bad_rt = bytes([0]) + struct.pack("<q", 0) + bytes([37]) + struct.pack("<ii", 1, 3) + bytes([38])
    assert_rejected("bad_rt_arity", build_forged_nvb_raw(3, bad_rt), "runtime call arity mismatch")

    print("PASS: All 4 .nvb bytecode security & verifier negative tests rejected!")


if __name__ == "__main__":
    main()
