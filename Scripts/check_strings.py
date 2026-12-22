#!/usr/bin/env python3
"""Fails if the code uses a localization key that is missing from a Localizable.strings file,
or if the languages differ in their keys or in the format specifiers (%d, %@) of a text."""
import glob, re, sys, os
os.chdir(os.path.join(os.path.dirname(__file__), ".."))
used = set()
for f in glob.glob("src/App/*.swift"):
    used |= set(re.findall(r'\bL\("([a-zA-Z0-9_.]+)"', open(f).read()))
dynamic = [f"size.{x}" for x in ("mini", "compact", "full")] + \
    [f"settings.section.{x}" for x in ("general", "timer", "sounds", "appearance", "hotkeys", "presets", "stats", "about")] + \
    [f"hotkey.{x}" for x in ("startPause", "reset", "skip", "toggleVisibility", "cycleSize")] + \
    [f"notify.{p}.{m}" for p in ("title", "body") for m in ("focus", "shortBreak", "longBreak")] + \
    [f"mode.{m}" for m in ("focus", "shortBreak", "longBreak")] + [f"theme.{m}" for m in ("system", "light", "dark")] + \
    [f"sound.{s}" for s in ("none classicBell digitalAlarm softBell zenBell tibetanBowl crystalChime woodenKnock marimba minimalBeep "
     "meditationGong mechanicalClock kitchenTimer metronome digitalTick rain thunderstorm fireplace forest ocean cafe "
     "brownNoise").split()]
bad = False
for table in glob.glob("Resources/*.lproj/Localizable.strings"):
    keys = set(re.findall(r'^"([^"]+)"\s*=', open(table).read(), re.M))
    missing = sorted((used | set(dynamic)) - keys)
    if missing:
        bad = True
        print(f"{table}: missing {missing}")
def texts(path): return dict(re.findall(r'^"([^"]+)"\s*=\s*"(.*)";\s*$', open(path).read(), re.M))
tables = {t: texts(t) for t in sorted(glob.glob("Resources/*.lproj/Localizable.strings"))}
every = set().union(*tables.values())
for key in sorted(every):
    absent = [t for t in tables if key not in tables[t]]
    formats = {tuple(re.findall(r"%[d@]", tables[t][key])) for t in tables if key in tables[t]}
    if absent or len(formats) > 1:
        bad = True
        print(f"{key}: " + (f"missing in {absent}" if absent else f"different format specifiers {sorted(formats)}"))
if bad: sys.exit(1)
print("localization keys OK:", len(used | set(dynamic)))
