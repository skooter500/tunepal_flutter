#!/usr/bin/env python3
"""Cuts a General MIDI SoundFont down to the instruments the app offers, and adds
the tin whistle from tin_whistle.py. The app's own SoundFont works as the source
too, to change the whistle alone. Needs NumPy.

Usage: python3 tool/subset_soundfont.py FluidR3_GM.sf2 assets/sounds/tunepal.sf2
"""
import math
import struct
import sys

import numpy as np

import tin_whistle

PROGRAMS = [0, 73, 40, 21, 105, 46, 109, 25]  # as in lib/core/instruments.dart
WHISTLE = 78

GEN_INSTRUMENT, GEN_SAMPLE = 41, 53
PAD = 46  # zero samples the format requires after each sample
SIZES = {"phdr": 38, "pbag": 4, "pmod": 10, "pgen": 4,
         "inst": 22, "ibag": 4, "imod": 10, "igen": 4, "shdr": 46}


def chunks(data, start, end):
    while start + 8 <= end:
        name, size = data[start:start + 4].decode(), struct.unpack_from("<I", data, start + 4)[0]
        yield name, start + 8, size
        start += 8 + size + (size & 1)


def records(blob, size):
    return [blob[i:i + size] for i in range(0, len(blob), size)]


def chunk(name, body):
    return name.encode() + struct.pack("<I", len(body)) + body + b"\0" * (len(body) & 1)


def add_whistle(out, pool):
    def zone(bag_table, gen_table, mod_table, generators):
        out[bag_table].append(struct.pack("<HH", len(out[gen_table]), len(out[mod_table])))
        out[gen_table].extend(struct.pack("<Hh", *generator) for generator in generators)

    out["phdr"].append(b"Tin Whistle".ljust(20, b"\0") + struct.pack("<HHHIII", WHISTLE, 0, len(out["pbag"]), 0, 0, 0))
    zone("pbag", "pgen", "pmod", [(GEN_INSTRUMENT, len(out["inst"]))])
    out["inst"].append(b"Tin Whistle".ljust(20, b"\0") + struct.pack("<H", len(out["ibag"])))
    written = list(tin_whistle.WRITTEN)
    for i, key in enumerate(written):
        # It sounds an octave above the music
        sound, loop_start, loop_end = tin_whistle.note(key + 12)
        base = len(pool) // 2
        # A few samples past the loop, for smooth interpolation
        sound = np.concatenate([sound, sound[loop_start:loop_start + 16]])
        pool.extend((np.clip(sound, -1, 1) * 32767).astype("<i2").tobytes() + b"\0" * (PAD * 2))
        low = 0 if i == 0 else key
        high = 127 if i == len(written) - 1 else written[i + 1] - 1
        zone("ibag", "igen", "imod", [
            (43, low | high << 8 if high < 128 else 0),  # keys
            (38, round(1200 * math.log2(0.06))),  # release, in timecents
            (54, 1),  # loop
            (58, key),  # the key that plays it as it is
            (GEN_SAMPLE, len(out["shdr"])),
        ])
        out["shdr"].append(f"Whistle {key}".encode().ljust(20, b"\0") + struct.pack(
            "<5IBbHH", base, base + len(sound), base + loop_start, base + loop_end,
            tin_whistle.RATE, key, 0, 0, 1))


def main(source, target):
    data = open(source, "rb").read()
    info, samples, tables = b"", None, {}
    for name, at, size in chunks(data, 12, len(data)):
        kind = data[at:at + 4]
        for sub, sub_at, sub_size in chunks(data, at + 4, at + size):
            body = data[sub_at:sub_at + sub_size]
            if kind == b"INFO":
                info += chunk(sub, body)
            elif sub == "smpl":
                samples = body
            elif sub in SIZES:
                tables[sub] = records(body, SIZES[sub])

    out = {name: [] for name in SIZES}
    pool = bytearray()
    instruments, sample_ids = {}, {}

    def add_sample(old):
        if old in sample_ids:
            return sample_ids[old]
        new = sample_ids[old] = len(out["shdr"])
        raw = tables["shdr"][old]
        start, end, loop_start, loop_end, rate = struct.unpack_from("<5I", raw, 20)
        pitch, correction, link, kind = struct.unpack_from("<BbHH", raw, 40)
        base = len(pool) // 2
        pool.extend(samples[start * 2:end * 2] + b"\0" * (PAD * 2))
        # Stereo partners are played as separate zones, so the link isn't needed
        out["shdr"].append(raw[:20] + struct.pack(
            "<5IBbHH", base, base + end - start, base + loop_start - start,
            base + loop_end - start, rate, pitch, correction, 0, 1))
        return new

    def copy_zones(bags, bag_table, gen_table, mod_table, link, resolve):
        """Copies zones, renumbering the generator that points at the next level."""
        first = len(out[bag_table])
        for bag in bags:
            gen, mod = struct.unpack("<HH", tables[bag_table][bag])
            gen_end, mod_end = struct.unpack("<HH", tables[bag_table][bag + 1])
            generators = []
            for raw in tables[gen_table][gen:gen_end]:
                operator, amount = struct.unpack("<HH", raw)
                if operator == link:
                    raw = struct.pack("<HH", operator, resolve(amount))
                generators.append(raw)
            out[bag_table].append(struct.pack("<HH", len(out[gen_table]), len(out[mod_table])))
            out[gen_table].extend(generators)
            out[mod_table].extend(tables[mod_table][mod:mod_end])
        return first

    def add_instrument(old):
        if old not in instruments:
            instruments[old] = len(instruments)
        return instruments[old]

    for raw in tables["phdr"][:-1]:
        index = tables["phdr"].index(raw)
        program, bank, bag = struct.unpack_from("<HHH", raw, 20)
        if bank or program not in PROGRAMS:
            continue
        bag_end = struct.unpack_from("<H", tables["phdr"][index + 1], 24)[0]
        first = copy_zones(range(bag, bag_end), "pbag", "pgen", "pmod", GEN_INSTRUMENT, add_instrument)
        out["phdr"].append(raw[:24] + struct.pack("<H", first) + raw[26:])
        print(program, raw[:20].rstrip(b"\0").decode())
    for old in list(instruments):
        raw = tables["inst"][old]
        bag = struct.unpack_from("<H", raw, 20)[0]
        bag_end = struct.unpack_from("<H", tables["inst"][old + 1], 20)[0]
        first = copy_zones(range(bag, bag_end), "ibag", "igen", "imod", GEN_SAMPLE, add_sample)
        out["inst"].append(raw[:20] + struct.pack("<H", first))

    add_whistle(out, pool)

    # Every table ends in a terminal record
    out["phdr"].append(b"EOP".ljust(20, b"\0") + struct.pack("<HHHIII", 0, 0, len(out["pbag"]), 0, 0, 0))
    out["inst"].append(b"EOI".ljust(20, b"\0") + struct.pack("<H", len(out["ibag"])))
    out["shdr"].append(b"EOS".ljust(46, b"\0"))
    for bag, gen, mod in (("pbag", "pgen", "pmod"), ("ibag", "igen", "imod")):
        out[bag].append(struct.pack("<HH", len(out[gen]), len(out[mod])))
        out[gen].append(b"\0" * 4)
        out[mod].append(b"\0" * 10)

    body = (chunk("LIST", b"INFO" + info)
            + chunk("LIST", b"sdta" + chunk("smpl", bytes(pool)))
            + chunk("LIST", b"pdta" + b"".join(chunk(n, b"".join(out[n])) for n in SIZES)))
    result = chunk("RIFF", b"sfbk" + body)
    open(target, "wb").write(result)
    print(f"{len(out['shdr']) - 1} samples, {len(result) / 1e6:.1f} MB")


main(*sys.argv[1:])
