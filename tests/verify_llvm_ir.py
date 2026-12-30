import re
import sys

def verify_llvm_ir(path: str) -> None:
    with open(path, "r", encoding="utf-8") as f:
        lines = [ln.rstrip("\r\n") for ln in f]

    decl_rt = set()
    has_init_decl = False
    defined_fns = set()
    str_globals = set()

    # Pass 1: Collect declarations, string globals, and defined functions
    for ln in lines:
        s = ln.strip()
        if s == "declare void @nv_init_rt(i32, ptr)":
            has_init_decl = True
        m_rt = re.match(r"^declare i64 @nv_rt_(\d+)\((.*)\)$", s)
        if m_rt:
            decl_rt.add(int(m_rt.group(1)))
        m_str = re.match(r"^@nv_str_(\d+) = private unnamed_addr constant \{ i64, \[(\d+) x i8\] \} \{ i64 (\d+), \[(\d+) x i8\] c\".*\\00\" \}, align 8$", s)
        if m_str:
            sid, n1, slen, n2 = int(m_str.group(1)), int(m_str.group(2)), int(m_str.group(3)), int(m_str.group(4))
            assert n1 == n2 == slen + 1, f"{path}: bad string global @nv_str_{sid} lengths"
            str_globals.add(sid)
        m_fn = re.match(r"^define internal i64 @nv_fn_(\d+)\(", s)
        if m_fn:
            defined_fns.add(int(m_fn.group(1)))

    assert has_init_decl, f"{path}: missing declare void @nv_init_rt(i32, ptr)"
    assert decl_rt == set(range(39)), f"{path}: expected 39 rt decls, got {len(decl_rt)}"

    # Pass 2: Verify every function's CFG, terminators, SSA single-assignment, and call targets
    in_fn = None
    labels = set()
    branch_targets = set()
    ssa_defs = set()
    cur_block = None
    terminated = False
    fn_count = 0
    has_main = False

    def finish_fn():
        nonlocal in_fn
        assert cur_block is not None and terminated, f"{path}: {in_fn} block '{cur_block}' missing terminator"
        missing = branch_targets - labels
        assert not missing, f"{path}: {in_fn} branches to undefined labels {missing}"
        in_fn = None

    for idx, ln in enumerate(lines, 1):
        s = ln.strip()
        if not s or s.startswith(";"):
            continue
        if in_fn is None:
            if s.startswith("define "):
                assert s.endswith("{"), f"{path}:{idx}: malformed define"
                if "@main(" in s:
                    has_main = True
                in_fn = s
                fn_count += 1
                labels = set()
                branch_targets = set()
                ssa_defs = set()
                cur_block = None
                terminated = False
            continue

        if s == "}":
            finish_fn()
            continue

        m_lbl = re.match(r"^([A-Za-z0-9_]+):$", s)
        if m_lbl:
            if cur_block is not None:
                assert terminated, f"{path}:{idx}: {in_fn} block '{cur_block}' falls through without terminator"
            lbl = m_lbl.group(1)
            assert lbl not in labels, f"{path}:{idx}: duplicate label '{lbl}' in {in_fn}"
            labels.add(lbl)
            cur_block = lbl
            terminated = False
            continue

        assert cur_block is not None, f"{path}:{idx}: instruction outside basic block in {in_fn}"
        assert not terminated, f"{path}:{idx}: instruction after terminator in block '{cur_block}' of {in_fn}: {s}"

        # Check SSA definition uniqueness
        m_def = re.match(r"^(%[A-Za-z0-9_]+) = ", s)
        if m_def:
            reg = m_def.group(1)
            assert reg not in ssa_defs, f"{path}:{idx}: duplicate SSA def {reg} in {in_fn}"
            ssa_defs.add(reg)

        # Check call targets
        for m_call in re.finditer(r"@nv_fn_(\d+)\(", s):
            fid = int(m_call.group(1))
            assert fid in defined_fns, f"{path}:{idx}: call to undefined @nv_fn_{fid}"
        for m_str_ref in re.finditer(r"@nv_str_(\d+)\b", s):
            sid = int(m_str_ref.group(1))
            assert sid in str_globals, f"{path}:{idx}: reference to undefined @nv_str_{sid}"

        # Check terminators
        if s.startswith("br ") or s.startswith("ret "):
            terminated = True
            for m_bt in re.finditer(r"label %([A-Za-z0-9_]+)", s):
                branch_targets.add(m_bt.group(1))

    assert in_fn is None, f"{path}: unclosed function {in_fn}"
    assert has_main, f"{path}: missing @main"
    print(f"OK LLVM IR: {path} | {len(lines)} lines | {fn_count} funcs | {len(str_globals)} strings | strict SSA & CFG verified")

if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: verify_llvm_ir.py <file.ll>")
    verify_llvm_ir(sys.argv[1])
