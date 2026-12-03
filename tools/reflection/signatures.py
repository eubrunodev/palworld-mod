"""Reads UFunction parameter lists out of the game executable's reflection data.

Usage: sigs.py exe Name [Name...]
For each name, finds the FFunctionParams that point to the name string and prints its
parameters: name, type (EPropertyGenFlags), offset and flags.
"""
import struct
import sys

EXE = sys.argv[1]
data = open(EXE, "rb").read()

pe = struct.unpack_from("<I", data, 0x3C)[0]
sections_count = struct.unpack_from("<H", data, pe + 6)[0]
optional_size = struct.unpack_from("<H", data, pe + 20)[0]
image_base = struct.unpack_from("<Q", data, pe + 24 + 24)[0]
sections = []
offset = pe + 24 + optional_size
for index in range(sections_count):
    name = data[offset:offset + 8].rstrip(b"\0").decode()
    vsize, va, rsize, raw = struct.unpack_from("<IIII", data, offset + 8)
    sections.append((name, va, vsize, raw, rsize))
    offset += 40


def to_va(file_offset):
    for name, va, vsize, raw, rsize in sections:
        if raw <= file_offset < raw + rsize:
            return image_base + va + (file_offset - raw)
    return None


def to_off(address):
    rva = address - image_base
    for name, va, vsize, raw, rsize in sections:
        if va <= rva < va + max(vsize, rsize):
            if rva - va < rsize:
                return raw + (rva - va)
    return None


def section_of(address):
    rva = address - image_base
    for name, va, vsize, raw, rsize in sections:
        if va <= rva < va + max(vsize, rsize):
            return name
    return None


def qword(off):
    return struct.unpack_from("<Q", data, off)[0]


def cstring(address, limit=120):
    off = to_off(address)
    if off is None:
        return None
    end = data.find(b"\0", off, off + limit)
    if end < 0:
        return None
    raw = data[off:end]
    try:
        text = raw.decode("ascii")
    except UnicodeDecodeError:
        return None
    if not text or not all(32 <= ord(c) < 127 for c in text):
        return None
    return text


GEN = {
    0x00: "Byte", 0x01: "Int8", 0x02: "Int16", 0x03: "Int", 0x04: "Int64", 0x05: "UInt16", 0x06: "UInt32",
    0x07: "UInt64", 0x08: "UnsizedInt", 0x09: "UnsizedUInt", 0x0A: "Float", 0x0B: "Double", 0x0C: "Bool",
    0x0D: "SoftClass", 0x0E: "WeakObject", 0x0F: "LazyObject", 0x10: "SoftObject", 0x11: "Class", 0x12: "Object",
    0x13: "Interface", 0x14: "Name", 0x15: "Str", 0x16: "Array", 0x17: "Map", 0x18: "Set", 0x19: "Struct",
    0x1A: "Delegate", 0x1B: "InlineMulticastDelegate", 0x1C: "SparseMulticastDelegate", 0x1D: "Text",
    0x1E: "Enum", 0x1F: "FieldPath", 0x20: "LWCReal",
}

CPF_PARM, CPF_OUT, CPF_RETURN, CPF_REF = 0x80, 0x100, 0x400, 0x8000000


def struct_name(function):
    """Name of the struct a Z_Construct_UScriptStruct_X function builds: follows the first
    RIP-relative lea/mov in its body to the FStructParams and reads NameUTF8."""
    off = to_off(function)
    if off is None:
        return None
    body = data[off:off + 0x60]
    for at in range(len(body) - 7):
        prefix, opcode, modrm = body[at], body[at + 1], body[at + 2]
        if prefix in (0x48, 0x4C) and opcode in (0x8D, 0x8B) and (modrm & 0xC7) == 0x05:
            disp = struct.unpack_from("<i", body, at + 3)[0]
            target = function + at + 7 + disp
            target_off = to_off(target)
            if target_off is None:
                continue
            for slot in range(0, 6):
                text = cstring(qword(target_off + 8 * slot))
                if text and text[0].isupper() and " " not in text:
                    return text
    return None


def describe_property(pointer):
    off = to_off(pointer)
    if off is None:
        return None
    name = cstring(qword(off))
    if not name:
        return None
    flags = qword(off + 16)
    gen = data[off + 24]
    prop_offset = struct.unpack_from("<H", data, off + 56)[0]
    kind = GEN.get(gen & 0x3F, hex(gen))
    if kind == "Struct":
        inner = struct_name(qword(off + 64))
        if inner:
            kind = "Struct(" + inner + ")"
    tags = []
    if flags & CPF_RETURN:
        tags.append("return")
    elif flags & CPF_OUT and not flags & 0x2:
        tags.append("out")
    if flags & CPF_REF:
        tags.append("ref")
    return f"{name}:{kind}@{prop_offset}" + (f"[{','.join(tags)}]" if tags else "")


def function_params(name):
    needle = name.encode() + b"\0"
    results = []
    start = 0
    while True:
        hit = data.find(needle, start)
        if hit < 0:
            break
        start = hit + 1
        if hit > 0 and (chr(data[hit - 1]).isalnum() or data[hit - 1] == ord("_")):
            continue
        address = to_va(hit)
        if address is None:
            continue
        packed = struct.pack("<Q", address)
        ref = 0
        while True:
            ref = data.find(packed, ref)
            if ref < 0:
                break
            if ref % 8 == 0:
                results.append(ref)
            ref += 1
    found = []
    for ref in results:
        # UE 5.1 FFunctionParams: OuterFunc, SuperFunc, NameUTF8, OwningClassName, DelegateName,
        # StructureSize (SIZE_T), PropertyArray, NumProperties (int32), ObjectFlags, FunctionFlags...
        if section_of(to_va(ref)) != ".data" or section_of(qword(ref - 16)) != ".text":
            continue
        size = qword(ref + 24)
        array_pointer = qword(ref + 32)
        count = struct.unpack_from("<i", data, ref + 40)[0]
        function_flags = struct.unpack_from("<I", data, ref + 48)[0]
        if not (0 <= count < 64) or size > 0x10000:
            continue
        params = []
        if count:
            array_off = to_off(array_pointer)
            if array_off is None:
                continue
            for index in range(count):
                described = describe_property(qword(array_off + 8 * index))
                params.append(described or "?")
        found.append((ref, params, size, ["flags %08x" % function_flags]))
    return found


for wanted in sys.argv[2:]:
    found = function_params(wanted)
    if not found:
        print(f"{wanted}: not found")
    for ref, params, size, extra in found:
        owner = ", ".join(x for x in extra if x)
        print(f"{wanted} ({size} bytes{', ' + owner if owner else ''}): {' '.join(params) if params else '(no parameters)'}")
