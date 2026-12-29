#!/usr/bin/env python3
"""Builds assets/data/tunes.db from the Android app's tunepal.db.

The result is in git, so this is only for updating the collection. It needs the
original Tunepal project beside this one, in a folder named tunepal. Copies only
what the app reads: the server's registration, query log and download tables are
left out.

Usage: python3 tool/build_database.py
"""
import os
import sqlite3
import unicodedata

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
SOURCE = os.path.join(ROOT, "../tunepal/app/src/main/assets/tunepal.db")
TARGET = os.path.join(ROOT, "assets/data/tunes.db")

# Same groups as OfflineSearch.matchesTimeSig, numbered as in lib/core/library.dart
METERS = {
    "C": 1, "C|": 1, "4/4": 1, "2/4": 1, "2/2": 1, "4/2": 1,
    "6/8": 2, "12/8": 2,
    "9/8": 3,
    "3/4": 4,
    "3/8": 5,
    "3/2": 6, "6/4": 6,
}


def fold(text):
    """Lower case without accents or apostrophes. Keep in step with foldTitle in library.dart."""
    text = text.lower().translate(str.maketrans(
        {"'": "", "`": "", "\u2018": "", "\u2019": "", "\u00f8": "o", "\u0142": "l", "\u00e6": "ae", "\u00df": "ss"}))
    decomposed = unicodedata.normalize("NFD", text)
    return "".join(c for c in decomposed if not unicodedata.combining(c))


def decode(raw):
    """Some of the older collections were imported as Latin-1."""
    try:
        return raw.decode("utf-8")
    except UnicodeDecodeError:
        return raw.decode("cp1252", "replace")


def main():
    os.makedirs(os.path.dirname(TARGET), exist_ok=True)
    if os.path.exists(TARGET):
        os.remove(TARGET)
    source = sqlite3.connect(f"file:{os.path.abspath(SOURCE)}?mode=ro", uri=True)
    source.text_factory = decode
    target = sqlite3.connect(TARGET)
    target.executescript("""
        CREATE TABLE sources (id INTEGER PRIMARY KEY, name TEXT NOT NULL, short_name TEXT NOT NULL, url TEXT NOT NULL);
        CREATE TABLE tunes (id INTEGER PRIMARY KEY, tunepal_id TEXT NOT NULL, x INTEGER NOT NULL,
            title TEXT NOT NULL, alt_title TEXT NOT NULL, folded TEXT NOT NULL, source INTEGER NOT NULL,
            type TEXT NOT NULL, key_sig TEXT NOT NULL, meter TEXT NOT NULL, meter_group INTEGER NOT NULL,
            notation TEXT NOT NULL);
        CREATE TABLE keys (position INTEGER PRIMARY KEY, tune INTEGER NOT NULL, search_key TEXT NOT NULL);
    """)
    target.executemany(
        "INSERT INTO sources VALUES (?,?,?,?)",
        source.execute("SELECT id, source, shortName, url FROM source WHERE id > 0"))
    rows = source.execute("""
        SELECT id, tunepalid, x, title, coalesce(alt_title, ''), source, coalesce(tune_type, ''),
               coalesce(key_sig, ''), time_sig, notation
        FROM tuneindex WHERE source IN (SELECT id FROM source)""")
    target.executemany(
        "INSERT INTO tunes VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
        ((i, tid, x, title, alt, fold(title + "\n" + alt), src, kind, key, meter,
          METERS.get(meter.strip(), 0), notation)
         for i, tid, x, title, alt, src, kind, key, meter, notation in rows))
    # Same order as the Android app loads them, which decides ties
    target.executemany(
        "INSERT INTO keys (tune, search_key) VALUES (?,?)",
        source.execute("""
            SELECT tuneindex.id, search_key FROM tuneindex, tunekeys, source
            WHERE tunekeys.tuneid = tuneindex.id AND tuneindex.source = source.id
            ORDER BY title, alt_title"""))
    target.commit()
    target.execute("VACUUM")
    for table in ("sources", "tunes", "keys"):
        print(table, target.execute(f"SELECT count(*) FROM {table}").fetchone()[0])
    print(f"{os.path.getsize(TARGET) / 1e6:.1f} MB")


main()
