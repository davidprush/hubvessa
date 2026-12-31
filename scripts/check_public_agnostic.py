#!/usr/bin/python3
# Checks a public Hubvessa app, or files that will ship in it, for a particular person's fleet.
# Usage: scripts/check_public_agnostic.py [--debug-source-root DIR] PATH [PATH ...]
# The denylist is stored as digests so the public source does not republish private identifiers.
import os, re, sys, json, hashlib

DIGESTS = [
    "07d046d5fac12b3f82daf5035b9aae86db5adc8275ebfbf05ec83005a4a8ba3e",
    "4534a7f19b785dfcf2705979600838bea201bc30a511ecc2a041f253bac8a60d",
    "462c088c514ab43d6f3e243ab99800498177d2851d25df1f3f0dc023f9a9a3b8",
    "558d374f2388314f441709902138d076f7e7834d04b91062e302c5c408c91142",
    "641c305f5c4dc85516b1cca5ca2298c7de01be89ab9c69ba6195de9ae9fd4edf",
    "6cb784e0f985cba22d0642283892ad0f90dcd48385524de0dec0f51624456a43",
    "7b039dbc252ac9ebc8d36070ad61e92f0040b0e68734d3e747aad0de4ecf5af8",
    "7d5b7faec171375cb5565665b367d17f06b511a72669e102ace6e43f2a6b8bc4",
    "8b282e7678239c3b4535e4e38581edc1e87af8f8145d7c0426900fd9015af1e4",
    "c709ad27f7e57fe146f0f755adec57696466e63159606c76ff00021b71763a48",
    "e2e2381d754d62fea454d4ab11bca6ad8bdf556864cc4e8edceaf6f09c4a68ef",
    "f029433c84520e519c4d5b6c5d842fd93e307cf0d0c7d1c4ae62c88351feca21"
]
FILTERS = {
    5: set([4109699592]),
    6: set([3892586107]),
    7: set([3049445112]),
    8: set([716666711, 2617147476, 3461726048]),
    9: set([2482743483]),
    10: set([1278722369, 1890152760, 3215102234]),
    11: set([3528954519]),
    12: set([2681806109]),
}

IP = re.compile(
    r"\b100\.(?:6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3}\b|"
    r"\b192\.168\.[0-9]{1,3}\.[0-9]{1,3}\b"
)
DENY = set(DIGESTS)
WORD = re.compile(r"[a-z0-9]{5,}")
checked = {}

def private_word(w):
    if w in checked:
        return checked[w]
    result = False
    b = w.encode("ascii")
    n = len(b)
    for length, filters in FILTERS.items():
        if n < length:
            continue
        factor = pow(257, length - 1, 1 << 32)
        v = 0
        for i in range(length):
            v = ((v * 257) + b[i]) & 0xffffffff
        for i in range(n - length + 1):
            if i:
                v = (((v - b[i-1] * factor) * 257) + b[i+length-1]) & 0xffffffff
            if v in filters:
                if hashlib.sha256(b[i:i+length]).hexdigest() in DENY:
                    result = True
                    break
        if result:
            break
    if len(checked) < 200000:
        checked[w] = result
    return result

def decode(data):
    yield data.decode("latin-1")
    utf8 = data.decode("utf-8", errors="replace")
    yield utf8
    for offset in (0, 1):
        part = data[offset:]
        part = part[:len(part) - len(part) % 2]
        yield part.decode("utf-16-le", errors="replace")

def findings(text):
    found = set()
    low = text.lower()
    for w in set(WORD.findall(low)):
        if private_word(w):
            found.add("private fleet identifier")
            break
    if IP.search(low):
        found.add("private network address")
    return found

def main():
    if len(sys.argv) < 2:
        print("Usage: scripts/check_public_agnostic.py PATH [PATH ...]", file=sys.stderr)
        return 2
    args = sys.argv[1:]
    debug_root = None
    if len(args) >= 2 and args[0] == "--debug-source-root":
        debug_root = os.path.realpath(args[1])
        original = args[1].rstrip("/")
        args = args[2:]
    files = []
    for root in args:
        if os.path.isfile(root):
            files.append(root)
        elif os.path.isdir(root):
            for folder, dirs, names in os.walk(root):
                dirs.sort()
                for name in sorted(names):
                    p = os.path.join(folder, name)
                    if os.path.isfile(p):
                        files.append(p)
        else:
            print("Missing: " + root, file=sys.stderr)
            return 2
    failures = []
    for p in files:
        with open(p, "rb") as f:
            data = f.read()
        found = findings(os.path.basename(p))
        for text in decode(data):
            if debug_root:
                text = text.replace(debug_root + "/", "/source/").replace(original + "/", "/source/")
            found.update(findings(text))
        if found:
            failures.append({"file": p, "found": sorted(found)})
    print(json.dumps({"scanned": files, "findings": failures}, sort_keys=True))
    return 1 if failures else 0

if __name__ == "__main__":
    sys.exit(main())
