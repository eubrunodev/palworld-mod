"""Lists the properties (and functions) of every class or struct that has a property named X.

Usage: props.py exe PropertyName [PropertyName...]
"""
import struct
import sys

source = open(__file__.replace("properties.py", "signatures.py"), encoding="utf-8").read()
exec(source.split("for wanted in sys.argv[2:]:")[0])


def references(address, aligned=True):
    packed = struct.pack("<Q", address)
    found, at = [], 0
    while True:
        at = data.find(packed, at)
        if at < 0:
            return found
        if not aligned or at % 8 == 0:
            found.append(at)
        at += 1


def string_addresses(name):
    needle = name.encode() + b"\0"
    found, at = [], 0
    while True:
        hit = data.find(needle, at)
        if hit < 0:
            return found
        at = hit + 1
        if hit > 0 and (chr(data[hit - 1]).isalnum() or data[hit - 1] == ord("_")):
            continue
        found.append(to_va(hit))


def property_list(array_off, count):
    names = []
    for index in range(count):
        described = describe_property(qword(array_off + 8 * index))
        names.append(described or "?")
    return names


def function_names(link_off, count):
    names = []
    for index in range(count):
        names.append(cstring(qword(link_off + 16 * index + 8)) or "?")
    return names


seen = set()
for wanted in sys.argv[2:]:
    for name_address in string_addresses(wanted):
        for param_off in references(name_address):
            # a FPropertyParams starts with the name pointer; find the pointer arrays holding it
            param_va = to_va(param_off)
            for slot_off in references(param_va):
                # walk back to the start of the pointer array
                start = slot_off
                while True:
                    previous = qword(start - 8)
                    prev_off = to_off(previous) if previous else None
                    if prev_off is None or not cstring(qword(prev_off)):
                        break
                    start -= 8
                array_va = to_va(start)
                for holder in references(array_va):
                    if holder in seen:
                        continue
                    seen.add(holder)
                    # class: PropertyArray at +40 of FClassParams, counts at +56..
                    class_count = struct.unpack_from("<i", data, holder + 24)[0] if False else None
                    candidates = []
                    # FClassParams: +32 FunctionLinkArray, +40 PropertyArray, +60 NumFunctions, +64 NumProperties
                    base = holder - 40
                    num_functions = struct.unpack_from("<i", data, base + 60)[0]
                    num_properties = struct.unpack_from("<i", data, base + 64)[0]
                    if 0 < num_properties < 400 and 0 <= num_functions < 600:
                        links = qword(base + 32)
                        link_off = to_off(links) if links else None
                        functions = function_names(link_off, num_functions) if link_off else []
                        print(f"== class with {wanted} ({num_properties} properties, {num_functions} functions)")
                        print("   properties: " + " ".join(property_list(start, num_properties)))
                        if functions:
                            print("   functions: " + " ".join(functions))
                        continue
                    # struct: FStructParams OuterFunc, SuperFunc, StructOpsFunc, NameUTF8, SizeOf(SIZE_T), AlignOf, PropertyArray, NumProperties
                    for name_at in (24,):
                        for array_at in (40, 48, 56):
                            base = holder - array_at
                            struct_name_text = cstring(qword(base + name_at))
                            count = struct.unpack_from("<i", data, holder + 8)[0]
                            if struct_name_text and 0 < count < 400:
                                print(f"== struct {struct_name_text} ({count} properties)")
                                print("   properties: " + " ".join(property_list(start, count)))
                                break
                        else:
                            continue
                        break
