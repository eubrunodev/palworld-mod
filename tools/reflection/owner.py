"""Prints the class (its properties and functions) that owns a given function name."""
import struct, sys
import os
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "properties.py"), encoding="utf-8").read()
exec(src.split("seen = set()")[0].replace("__file__.replace(\"properties.py\", \"signatures.py\")", repr(os.path.join(os.path.dirname(os.path.abspath(__file__)), "signatures.py"))))
for wanted in sys.argv[2:]:
    for name_address in string_addresses(wanted):
        for link_off in references(name_address):
            if section_of(to_va(link_off)) != ".rdata":
                continue
            entry = link_off - 8
            start = entry
            while True:
                fn, nm = qword(start - 16), qword(start - 8)
                if section_of(fn) != ".text" or not cstring(nm):
                    break
                start -= 16
            for holder in references(to_va(start)):
                base = holder - 32
                nf = struct.unpack_from("<i", data, base + 60)[0]
                np_ = struct.unpack_from("<i", data, base + 64)[0]
                if not (0 < nf < 800 and 0 <= np_ < 500):
                    continue
                funcs = function_names(start, nf)
                props = []
                parr = qword(base + 40)
                if np_ and parr:
                    props = property_list(to_off(parr), np_)
                print(f"== {wanted}: class with {np_} properties, {nf} functions")
                print("   properties: " + " ".join(props))
                print("   functions: " + " ".join(funcs))
