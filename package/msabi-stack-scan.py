#!/usr/bin/env python3
"""msabi-stack-scan.py <ELF file>... -- finds stack accesses that GCC moved across the stack adjustment of an ms_abi call without
changing their offset (robbert-vdh/yabridge issue 547). Such a call is "sub $N,%rsp; ...; call; ...; add $N,%rsp" in the middle of a
function; the lowest 0x20 bytes in there are the shadow space, which belongs to the callee.
  A  a read of X(%rsp), X < 0x20, between the call and the add: whatever the callee left there
  B  a read of -X(%rsp) in the eight instructions after the add: below the stack pointer
Only the exact shape counts: at most 16 instructions from sub to call, one call, at most 8 from call to add, the same N, no jump in
between. Exit code 1 when there are any. A clean result says nothing about other shapes."""
import re, subprocess, sys
bad = 0
for path in sys.argv[1:]:
    p = subprocess.Popen(["objdump", "-d", "--no-show-raw-insn", "-C", path], stdout=subprocess.PIPE, text=True, errors="replace")
    funcs, cur = [], None
    for l in p.stdout:
        m = re.match(r"[0-9a-f]+ <(.*)>:$", l)
        if m: cur = (m[1], []); funcs.append(cur); continue
        t = l.rstrip("\n").split("\t")
        if len(t) > 1 and cur:   # binutils before 2.37 print callq, retq, addq ...
            cur[1].append((t[0].strip(), re.sub(r"^(call|ret|leave|add|sub|push|pop)q\b", r"\1", re.sub(r"\s+", " ", t[1]).strip())))
    n, hits = 0, []
    for name, c in funcs:
        for k, (_, i) in enumerate(c):
            m = re.match(r"sub \$(0x[0-9a-f]+),%rsp$", i)
            if not m or int(m[1], 16) < 0x20: continue
            j = next((j for j in range(k + 1, min(k + 17, len(c))) if re.match(r"(call|j\w+|ret|add \$0x[0-9a-f]+,%rsp)\b", c[j][1])), None)
            if j is None or not c[j][1].startswith("call"): continue
            e = next((e for e in range(j + 1, min(j + 9, len(c))) if re.match(r"(call|j\w+|ret|(add|sub) \$0x[0-9a-f]+,%rsp)\b", c[e][1])), None)
            if e is None or c[e][1] != "add %s,%%rsp" % ("$" + m[1]): continue
            if any(re.match(r"(pop|leave|ret|sub %fs)", x[1]) for x in c[j:e + 2]): continue        # frame of a small function
            n += 1
            for a, x in c[j + 1:e]:
                r = re.search(r"(?<![-\w])(?:0x([0-9a-f]+))?\(%rsp\),%", x)
                if r and not x.startswith("lea") and int(r[1] or "0", 16) < 0x20: hits.append(("A", a, x, name))
            for a, x in c[e + 1:e + 9]:
                if re.match(r"(call|j\w+|ret|push|pop|(add|sub) .*%rsp$)", x): break
                if re.search(r"-0x[0-9a-f]+\(%rsp\),%", x) and not x.startswith("lea"): hits.append(("B", a, x, name))
    a = sum(h[0] == "A" for h in hits)
    if not any(len(c) for _, c in funcs): sys.exit("%s: objdump shows no code" % path)
    print("%s: %d ms_abi calls, A %d, B %d" % (path, n, a, len(hits) - a)); bad |= bool(hits)
    for h in hits[:12]: print("   ", h[0], h[1], h[2], " in", h[3][:150])
sys.exit(bad)
