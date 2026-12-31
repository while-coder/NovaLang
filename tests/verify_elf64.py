import struct
import sys

def verify_elf64(path: str, expected_osabi: int, expected_exit_sys: int) -> None:
    with open(path, "rb") as f:
        data = f.read()

    assert len(data) >= 0x3000, f"{path}: file too small ({len(data)})"
    assert data[0:4] == b"\x7fELF", f"{path}: bad ELF magic"
    assert data[4] == 2, f"{path}: not 64-bit ELF"
    assert data[5] == 1, f"{path}: not little-endian"
    assert data[6] == 1, f"{path}: bad ELF version"
    assert data[7] == expected_osabi, f"{path}: EI_OSABI={data[7]}, expected {expected_osabi}"

    e_type, e_machine, e_version, e_entry, e_phoff, e_shoff, e_flags, e_ehsize, e_phentsize, e_phnum = struct.unpack_from(
        "<HHIQQQIHHH", data, 16
    )
    assert e_type == 2, f"{path}: e_type={e_type} (expected ET_EXEC=2)"
    assert e_machine == 0x3E, f"{path}: e_machine={hex(e_machine)} (expected EM_X86_64=0x3E)"
    assert e_version == 1
    assert e_entry == 0x401000, f"{path}: e_entry={hex(e_entry)} (expected 0x401000)"
    assert e_phoff == 64 and e_ehsize == 64 and e_phentsize == 56 and e_phnum == 2

    ph0 = struct.unpack_from("<IIQQQQQQ", data, 64)
    ph1 = struct.unpack_from("<IIQQQQQQ", data, 120)
    p0_type, p0_flags, p0_off, p0_vaddr, p0_paddr, p0_filesz, p0_memsz, p0_align = ph0
    p1_type, p1_flags, p1_off, p1_vaddr, p1_paddr, p1_filesz, p1_memsz, p1_align = ph1

    assert p0_type == 1 and p0_flags == 5, f"{path}: bad PT_LOAD[0] ({p0_type}, {p0_flags})"
    assert p0_off == 0 and p0_vaddr == 0x400000 and p0_vaddr == p0_paddr
    assert p0_filesz == p0_memsz and p0_align == 0x1000 and (p0_filesz % 0x1000) == 0
    assert p0_vaddr <= e_entry < p0_vaddr + p0_memsz

    assert p1_type == 1 and p1_flags == 6, f"{path}: bad PT_LOAD[1] ({p1_type}, {p1_flags})"
    assert p1_off == p0_filesz and p1_vaddr == p0_vaddr + p0_memsz and p1_vaddr == p1_paddr
    assert p1_filesz == 0x1000 and p1_memsz == 0x1000 and p1_align == 0x1000
    assert p1_off + p1_filesz == len(data), f"{path}: trailing/missing bytes"

    # Inspect _start at file offset 0x1000 (vaddr 0x401000)
    code_off = 0x1000
    start_prefix = bytes([0x48, 0x8B, 0x3C, 0x24, 0x48, 0x8D, 0x74, 0x24, 0x08, 0x48, 0x83, 0xE4, 0xF0, 0xE8])
    assert data[code_off:code_off + len(start_prefix)] == start_prefix, f"{path}: bad _start prologue"

    init_rel = struct.unpack_from("<i", data, code_off + 14)[0]
    init_vaddr = 0x401000 + 18 + init_rel
    assert 0x401000 < init_vaddr < p0_vaddr + p0_memsz, f"{path}: bad rt_init target {hex(init_vaddr)}"

    # lea r15, [rip + disp32] at offset +18 (4C 8D 3D disp32)
    assert data[code_off + 18:code_off + 21] == bytes([0x4C, 0x8D, 0x3D])
    rt_tbl_rel = struct.unpack_from("<i", data, code_off + 21)[0]
    rt_tbl_vaddr = 0x401000 + 25 + rt_tbl_rel
    assert rt_tbl_vaddr == p1_vaddr + 0x40, f"{path}: g_rt_table={hex(rt_tbl_vaddr)}, expected {hex(p1_vaddr + 0x40)}"

    # call user_main at offset +25 (E8 disp32)
    assert data[code_off + 25] == 0xE8
    main_rel = struct.unpack_from("<i", data, code_off + 26)[0]
    main_vaddr = 0x401000 + 30 + main_rel
    assert init_vaddr < main_vaddr < p0_vaddr + p0_memsz, f"{path}: bad main target {hex(main_vaddr)}"

    # mov rdi, rax; mov eax, <exit_sys>; syscall at offset +30
    assert data[code_off + 30:code_off + 34] == bytes([0x48, 0x89, 0xC7, 0xB8])
    exit_sys = struct.unpack_from("<I", data, code_off + 34)[0]
    assert exit_sys == expected_exit_sys, f"{path}: exit syscall={exit_sys}, expected {expected_exit_sys}"
    assert data[code_off + 38:code_off + 40] == bytes([0x0F, 0x05])

    # Verify all 42 RT_TABLE entries emitted inside rt_init
    # rt_init starts with 8B push + 6B mov + 7B lea r13,[rip+g_rt_table] = 21 bytes
    init_file = init_vaddr - 0x400000
    assert data[init_file + 14:init_file + 17] == bytes([0x4C, 0x8D, 0x2D])
    cur = init_file + 21
    rt_addrs = []
    for i in range(42):
        assert data[cur:cur + 3] == bytes([0x48, 0x8D, 0x05]), f"{path}: rt_init slot {i} bad lea"
        rel = struct.unpack_from("<i", data, cur + 3)[0]
        target = 0x400000 + cur + 7 + rel
        assert init_vaddr < target < p0_vaddr + p0_memsz, f"{path}: rt[{i}] out of range ({hex(target)})"
        rt_addrs.append(target)
        assert data[cur + 7:cur + 10] == bytes([0x49, 0x89, 0x85]), f"{path}: rt_init slot {i} bad store"
        slot_off = struct.unpack_from("<i", data, cur + 10)[0]
        assert slot_off == i * 8, f"{path}: rt_init slot {i} offset={slot_off}"
        cur += 14
    assert rt_addrs == sorted(rt_addrs), f"{path}: rt function addresses not monotonic"

    print(
        f"OK ELF64 ({'FreeBSD' if expected_osabi == 9 else 'Linux'}): {path} "
        f"| size={len(data)}B | entry={hex(e_entry)} | main={hex(main_vaddr)} "
        f"| rt_table={hex(rt_tbl_vaddr)} (42/42 slots verified) | exit_sys={exit_sys}"
    )

if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit("usage: verify_elf64.py <linux|freebsd> <elf_path>")
    kind, path = sys.argv[1], sys.argv[2]
    if kind == "linux":
        verify_elf64(path, 0, 231)
    elif kind == "freebsd":
        verify_elf64(path, 9, 1)
    else:
        sys.exit(f"unknown kind: {kind}")
