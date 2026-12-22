"""Instruction class names, shared by the lib/nativesil generators."""
import os, re

_T = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..',
                  'lib/nativesil/nsil_tables_generated.swift')


def lower(cls):
    if cls.startswith('COM'): return 'com' + cls[3:]
    return cls[0].lower() + cls[1:]


with open(_T) as f:
    INST_CLASSES = re.findall(r'^    case \.\w+: inst = (\w+)\(\)$', f.read(), re.M)
