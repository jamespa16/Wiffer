#!/usr/bin/env python3
"""Venus protocol code generator (VENUS_ROADMAP.md, phase VK5).

Reads the pinned registry XML in tools/venus/ (vk.xml plus the two Venus
protocol XMLs) and tools/venus/allowlist.txt, and writes
lib/venus/venus_generated.swift: Swift value types for the allowlisted
commands' structs, enums, flags and handles, an encoder per command, and a
decoder and encoder per reply, in the Venus wire format (wire format
version 1, as virglrenderer 1.2.0 decodes it). The runtime it calls is
hand-written in lib/venus/venus_codec.swift.

    python3 tools/gen_venus.py           # regenerate
    python3 tools/gen_venus.py --check   # exit 1 if the output is stale

The host test (lib/venus/tests) runs --check, so the checked-in output
always matches the inputs. Never edit the output by hand.

Python 3 standard library only. This is our own generator: the wire rules
follow the VK_EXT_command_serialization description (the README in
tools/venus/ says where it comes from), cross-checked against bytes from
Mesa's encoder.

Generated Swift
---------------
  VkFoo (enum)        struct VkFoo { var rawValue: Int32; static let bar }
  VkFooFlags          struct VkFooFlags: OptionSet (VkFooFlagBits = alias)
  VkFoo (handle)      struct VkFoo { var id: UInt64 }   (guest object id)
  VkFoo (struct)      struct with Vulkan's member names, minus sType;
                      pNext as [VkFooNext] when any allowlisted struct
                      extends it; arrays as [T] (empty means NULL); single
                      pointers as T?; strings as String / String?
  VkFooNext           enum, one case per allowlisted extending struct
  VenusEncoder.vkFoo(commandFlags:...)   encode a command
  VenusDecoder.vkFooReply()              decode its reply
  VenusEncoder.vkFooReply(_:)            encode a reply (host side, tests,
                                         reply sizes via VenusEncoder.measure)
"""

import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VENUS_DIR = ROOT / 'tools' / 'venus'
XMLS = [VENUS_DIR / 'vk.xml',
        VENUS_DIR / 'VK_EXT_command_serialization.xml',
        VENUS_DIR / 'VK_MESA_venus_protocol.xml']
ALLOWLIST = VENUS_DIR / 'allowlist.txt'
OUT = ROOT / 'lib' / 'venus' / 'venus_generated.swift'

# The Venus wire format version these inputs describe. It is not in the XML
# (venus-protocol keeps it in its generator); virglrenderer 1.2.0 reports 1
# (vn_info_wire_format_version) and so does Mesa 25.1's driver.
WIRE_FORMAT_VERSION = 1

ALWAYS_EXTENSIONS = ['VK_EXT_command_serialization', 'VK_MESA_venus_protocol']

# Unions are hand-written in venus_codec.swift (only these two are needed).
CUSTOM_UNIONS = {'VkClearColorValue': [], 'VkClearValue': ['VkClearDepthStencilValue']}

# Members that are sent only when a condition holds (NULL otherwise), as
# Mesa's encoder and virglrenderer's decoder agree: struct -> {member: Swift
# condition on `self`}.
IGNORABLE = {
    'VkImageCreateInfo': {'pQueueFamilyIndices': 'self.sharingMode == .concurrent'},
    'VkBufferCreateInfo': {'pQueueFamilyIndices': 'self.sharingMode == .concurrent'},
}

SWIFT_KEYWORDS = {
    'associatedtype', 'class', 'deinit', 'enum', 'extension', 'fileprivate',
    'func', 'import', 'init', 'inout', 'internal', 'let', 'open', 'operator',
    'private', 'protocol', 'public', 'rethrows', 'static', 'struct',
    'subscript', 'typealias', 'var', 'break', 'case', 'continue', 'default',
    'defer', 'do', 'else', 'fallthrough', 'for', 'guard', 'if', 'in',
    'repeat', 'return', 'switch', 'where', 'while', 'as', 'Any', 'catch',
    'false', 'is', 'nil', 'super', 'self', 'Self', 'throw', 'throws', 'true',
    'try', 'Type', 'Protocol', 'any', 'some',
}

TAGS = {'KHR', 'EXT', 'MESA', 'AMD', 'NV', 'NVX', 'INTEL', 'ARM', 'QCOM',
        'GOOGLE', 'HUAWEI', 'VALVE', 'FB', 'IMG', 'QNX', 'SEC', 'MSFT',
        'LUNARG', 'ANDROID', 'FUCHSIA', 'GGP', 'NN', 'MVK', 'BRCM', 'GIGA'}

# name -> (Swift type, encoder/decoder method, wire bytes, default)
PRIMITIVES = {
    'uint32_t': ('UInt32', 'u32', 4, '0'),
    'int32_t': ('Int32', 'i32', 4, '0'),
    'uint64_t': ('UInt64', 'u64', 8, '0'),
    'int64_t': ('Int64', 'i64', 8, '0'),
    'float': ('Float', 'f32', 4, '0'),
    'double': ('Double', 'f64', 8, '0'),
    'uint8_t': ('UInt8', 'u8', 4, '0'),
    'uint16_t': ('UInt16', 'u16', 4, '0'),
    'size_t': ('UInt64', 'u64', 8, '0'),
    'VkBool32': ('Bool', 'bool32', 4, 'false'),
}


class GenError(Exception):
    pass


def api_ok(elem):
    api = elem.get('api')
    return api is None or 'vulkan' in api.split(',')


def inner_text(elem):
    s = elem.text or ''
    for c in elem:
        if c.tag != 'comment':
            s += ''.join(c.itertext())
        s += c.tail or ''
    return s


def esc(name):
    return '`%s`' % name if name in SWIFT_KEYWORDS else name


# --- Registry ---------------------------------------------------------------

class Var:
    """A struct member or command parameter."""

    def __init__(self, elem, consts):
        self.name = elem.find('name').text
        self.type = elem.find('type').text
        text = inner_text(elem)
        pre, rest = text.split(self.type, 1)
        mid, post = rest.split(self.name, 1)
        self.const = 'const' in pre
        self.ptr = mid.count('*')
        self.dims = []
        for d in re.findall(r'\[([^\]]+)\]', post):
            d = d.strip()
            if d.isdigit():
                self.dims.append(int(d))
            elif d in consts:
                self.dims.append(consts[d])
            else:
                raise GenError('unknown array size %s in %s' % (d, self.name))
        self.bitfield = ':' in post
        lens = elem.get('altlen') or elem.get('len')
        self.lens = lens.split(',') if lens else []
        self.optional = elem.get('optional', '')
        self.noauto = elem.get('noautovalidity') == 'true'
        self.values = elem.get('values')

    @property
    def is_optional(self):
        return self.optional.split(',')[0] == 'true'


class Struct:
    def __init__(self, name, members, extends, union):
        self.name = name
        self.members = members
        self.extends = extends
        self.union = union
        self.stype = None
        for m in members:
            if m.name == 'sType' and m.values:
                self.stype = m.values
        self.has_pnext = any(m.name == 'pNext' for m in members)


class Command:
    def __init__(self, name, ret, params):
        self.name = name
        self.ret = ret
        self.params = params


class Registry:
    def __init__(self, paths):
        self.structs = {}
        self.handles = set()
        self.enum_types = set()
        self.bitmasks = {}        # Flags type -> (width, FlagBits name or None)
        self.basetypes = {}       # name -> underlying C type
        self.type_alias = {}
        self.consts = {}
        self.enums = {}           # enum type -> [(name, value or None, alias or None)]
        self.enum_bitwidth = {}
        self.ext_enums = []       # (extends, name, value, alias, source)
        self.commands = {}
        self.cmd_alias = {}
        self.ext_numbers = {}
        self.ext_spec_versions = {}
        self.header_version = None
        self.header_api = None
        roots = [ET.parse(p).getroot() for p in paths]
        for r in roots:
            self._consts(r)
        for r in roots:
            self._types(r)
            self._enums(r)
            self._commands(r)
        for r in roots:
            self._features(r)
        self.enum_value = {}
        for t, vals in self.enums.items():
            for n, v, a in vals:
                if v is not None:
                    self.enum_value[n] = v
        for _, n, v, a, _ in self.ext_enums:
            if v is not None:
                self.enum_value[n] = v

    def _consts(self, root):
        for e in root.findall('enums'):
            if e.get('type') != 'constants':
                continue
            for c in e.findall('enum'):
                v = c.get('value')
                if v and re.fullmatch(r'\d+', v):
                    self.consts[c.get('name')] = int(v)

    def _types(self, root):
        types = root.find('types')
        if types is None:
            return
        for t in types.findall('type'):
            if not api_ok(t):
                continue
            cat = t.get('category')
            name = t.get('name')
            if name is None and t.find('name') is not None:
                name = t.find('name').text
            if name is None:
                continue
            if t.get('alias'):
                self.type_alias[name] = t.get('alias')
                continue
            if cat in ('struct', 'union'):
                members = [Var(m, self.consts) for m in t.findall('member') if api_ok(m)]
                ext = t.get('structextends')
                self.structs[name] = Struct(name, members, ext.split(',') if ext else [], cat == 'union')
            elif cat == 'handle':
                self.handles.add(name)
            elif cat == 'enum':
                self.enum_types.add(name)
            elif cat == 'bitmask':
                base = t.find('type').text
                bits = t.get('requires') or t.get('bitvalues')
                self.bitmasks[name] = (64 if base == 'VkFlags64' else 32, bits)
            elif cat == 'basetype':
                if t.find('type') is not None:
                    self.basetypes[name] = t.find('type').text
            elif cat == 'define':
                text = inner_text(t)
                m = re.search(r'VK_HEADER_VERSION\s+(\d+)', text)
                if m and name == 'VK_HEADER_VERSION' and self.header_version is None:
                    self.header_version = int(m.group(1))
                m = re.search(r'VK_MAKE_API_VERSION\(0, (\d+), (\d+), VK_HEADER_VERSION\)', text)
                if m and name == 'VK_HEADER_VERSION_COMPLETE' and self.header_api is None:
                    self.header_api = (int(m.group(1)), int(m.group(2)))

    def _enums(self, root):
        for e in root.findall('enums'):
            kind = e.get('type')
            if kind not in ('enum', 'bitmask'):
                continue
            name = e.get('name')
            vals = self.enums.setdefault(name, [])
            if e.get('bitwidth'):
                self.enum_bitwidth[name] = int(e.get('bitwidth'))
            for v in e.findall('enum'):
                if not api_ok(v):
                    continue
                vals.append((v.get('name'), self._value(v, None), v.get('alias')))

    @staticmethod
    def _value(e, extnumber):
        if e.get('value') is not None:
            s = e.get('value')
            try:
                return int(s, 0)
            except ValueError:
                return None
        if e.get('bitpos') is not None:
            return 1 << int(e.get('bitpos'))
        if e.get('offset') is not None:
            n = int(e.get('extnumber') or extnumber)
            v = 1000000000 + (n - 1) * 1000 + int(e.get('offset'))
            return -v if e.get('dir') == '-' else v
        return None

    def _features(self, root):
        for f in root.findall('feature'):
            if not api_ok(f):
                continue
            for req in f.findall('require'):
                if not api_ok(req):
                    continue
                for e in req.findall('enum'):
                    if e.get('extends') and api_ok(e):
                        self.ext_enums.append((e.get('extends'), e.get('name'), self._value(e, None),
                                               e.get('alias'), 'core'))
        exts = root.find('extensions')
        if exts is None:
            return
        for x in exts.findall('extension'):
            xname = x.get('name')
            number = x.get('number')
            self.ext_numbers[xname] = number
            for req in x.findall('require'):
                if not api_ok(req):
                    continue
                for e in req.findall('enum'):
                    if not api_ok(e):
                        continue
                    if e.get('extends'):
                        self.ext_enums.append((e.get('extends'), e.get('name'), self._value(e, number),
                                               e.get('alias'), xname))
                    elif e.get('name', '').endswith('_SPEC_VERSION') and e.get('value'):
                        try:
                            self.ext_spec_versions[xname] = int(e.get('value'))
                        except ValueError:
                            pass

    def _commands(self, root):
        cmds = root.find('commands')
        if cmds is None:
            return
        for c in cmds.findall('command'):
            if not api_ok(c):
                continue
            if c.get('alias'):
                self.cmd_alias[c.get('name')] = c.get('alias')
                continue
            proto = c.find('proto')
            name = proto.find('name').text
            ret = proto.find('type').text
            params = [Var(p, self.consts) for p in c.findall('param') if api_ok(p)]
            self.commands[name] = Command(name, ret, params)

    def resolve(self, name):
        seen = 0
        while name in self.type_alias and seen < 16:
            name = self.type_alias[name]
            seen += 1
        return name


# --- Naming -----------------------------------------------------------------

def camel_words(name):
    return re.findall(r'[A-Z]+(?![a-z])|[A-Z][a-z0-9]*|[a-z0-9]+', name)


def enum_prefix(type_name):
    """VkImageLayout -> ('VK_IMAGE_LAYOUT_', None); VkFooFlagBitsEXT -> ('VK_FOO_', 'EXT')."""
    words = camel_words(type_name)
    tag = None
    if words and words[-1] in TAGS:
        tag = words.pop()
    out = []
    i = 0
    while i < len(words):
        w = words[i]
        if w == 'Flag' and i + 1 < len(words) and words[i + 1].startswith('Bits'):
            rest = words[i + 1][4:]
            if rest:
                out.append(rest)
            i += 2
            continue
        out.append(w)
        i += 1
    return '_'.join(w.upper() for w in out) + '_', tag


def case_name(value_name, type_name, flags):
    prefix, tag = enum_prefix(type_name)
    s = value_name
    if s.startswith(prefix):
        s = s[len(prefix):]
    elif s.startswith('VK_'):
        s = s[3:]
    if tag and s.endswith('_' + tag):
        s = s[:-len(tag) - 1]
    if flags:
        if s.endswith('_BIT'):
            s = s[:-4]
        else:
            m = re.fullmatch(r'(.*)_BIT_([A-Z]+)', s)
            if m and m.group(2) in TAGS:
                s = m.group(1) + '_' + m.group(2)
    if re.search(r'[a-z]', s):
        name = s  # e.g. vkCreateInstance
    else:
        parts = [p for p in s.split('_') if p]
        if not parts:
            return None
        if parts[0][0].isdigit():
            name = parts[0]
        else:
            name = parts[0].lower()
        for p in parts[1:]:
            name += p if p in TAGS else p[0] + p[1:].lower()
    if name[0].isdigit():
        name = 'e' + name
    return esc(name)


def lower_first(s):
    i = 0
    while i < len(s) and s[i].isupper():
        i += 1
    if i <= 1:
        return s[:1].lower() + s[1:]
    if i == len(s):
        return s.lower()
    return s[:i - 1].lower() + s[i - 1:]


def chain_case(struct_name):
    return esc(lower_first(struct_name[2:]))


# --- Generator --------------------------------------------------------------

class Gen:
    def __init__(self, reg, allow):
        self.reg = reg
        self.commands = []
        self.pnext_allow = []
        self.force_structs = []
        self.extensions = list(ALWAYS_EXTENSIONS)
        for kind, name in allow:
            if kind == 'command':
                self.commands.append(name)
            elif kind == 'pnext':
                self.pnext_allow.append(name)
            elif kind == 'struct':
                self.force_structs.append(name)
            elif kind == 'extension':
                self.extensions.append(name)
            else:
                raise GenError('allowlist: unknown kind %s' % kind)
        for c in self.commands:
            if c not in reg.commands:
                raise GenError('allowlist: no command %s' % c)
        for s in self.pnext_allow + self.force_structs:
            if reg.resolve(s) not in reg.structs:
                raise GenError('allowlist: no struct %s' % s)
        self.modes = {}         # struct -> set of 'in' / 'out'
        self.chains = {}        # base struct -> [extending structs]
        self.handles = set()
        self.enums = set()
        self.bitmasks = set()
        self.stypes = set()
        self.out = []
        self._closure()

    # -- type classification

    def cat(self, t):
        t = self.reg.resolve(t)
        if t in PRIMITIVES:
            return 'prim'
        if t in self.reg.basetypes:
            return 'prim'
        if t in self.reg.handles:
            return 'handle'
        if t in CUSTOM_UNIONS:
            return 'union'
        if t in self.reg.structs:
            if self.reg.structs[t].union:
                raise GenError('union %s needs a hand-written type' % t)
            return 'struct'
        if t in self.reg.bitmasks:
            return 'bitmask'
        if t in self.reg.enum_types:
            if self.flags_of_bits(t):
                return 'bitmask'
            return 'enum'
        if t in ('char', 'void'):
            return t
        raise GenError('unknown type %s' % t)

    def prim(self, t):
        t = self.reg.resolve(t)
        seen = 0
        while t not in PRIMITIVES and t in self.reg.basetypes and seen < 8:
            t = self.reg.basetypes[t]
            seen += 1
        if t not in PRIMITIVES:
            raise GenError('unsupported scalar %s' % t)
        return PRIMITIVES[t]

    def flags_of_bits(self, bits):
        for f, (w, b) in sorted(self.reg.bitmasks.items()):
            if b == bits:
                return f
        return None

    def bitmask_type(self, t):
        """Swift type name and width for a Flags or FlagBits type."""
        t = self.reg.resolve(t)
        if t in self.reg.bitmasks:
            return t, self.reg.bitmasks[t][0]
        f = self.flags_of_bits(t)
        return f, self.reg.bitmasks[f][0]

    def swift_scalar(self, t):
        c = self.cat(t)
        t = self.reg.resolve(t)
        if c == 'prim':
            return self.prim(t)[0]
        if c == 'bitmask':
            return self.bitmask_type(t)[0]
        return t

    def default(self, t):
        c = self.cat(t)
        if c == 'prim':
            return self.prim(t)[3]
        return '%s()' % self.swift_scalar(t)

    def wire_min(self, t):
        c = self.cat(t)
        if c == 'prim':
            return self.prim(t)[2]
        if c == 'handle':
            return 8
        if c == 'bitmask':
            return self.bitmask_type(t)[1] // 8
        return 4

    def enc_scalar(self, t, x):
        c = self.cat(t)
        if c == 'prim':
            return 'e.%s(%s)' % (self.prim(t)[1], x)
        if c == 'enum':
            return 'e.i32(%s.rawValue)' % x
        if c == 'bitmask':
            return 'e.%s(%s.rawValue)' % ('u64' if self.bitmask_type(t)[1] == 64 else 'u32', x)
        if c == 'handle':
            return 'e.u64(%s.id)' % x
        raise GenError('not a scalar: %s' % t)

    def dec_scalar(self, t, d='d'):
        c = self.cat(t)
        if c == 'prim':
            return 'try %s.%s()' % (d, self.prim(t)[1])
        if c == 'enum':
            return '%s(rawValue: try %s.i32())' % (self.swift_scalar(t), d)
        if c == 'bitmask':
            return '%s(rawValue: try %s.%s())' % (self.swift_scalar(t), d,
                                                  'u64' if self.bitmask_type(t)[1] == 64 else 'u32')
        if c == 'handle':
            return '%s(try %s.u64())' % (self.swift_scalar(t), d)
        raise GenError('not a scalar: %s' % t)

    def is_scalar(self, t):
        return self.cat(t) in ('prim', 'enum', 'bitmask', 'handle')

    def note_type(self, t):
        c = self.cat(t)
        t = self.reg.resolve(t)
        if c == 'handle':
            self.handles.add(t)
        elif c == 'enum':
            self.enums.add(t)
        elif c == 'bitmask':
            self.bitmasks.add(self.bitmask_type(t)[0])

    def var_kind(self, v):
        t = self.reg.resolve(v.type)
        if v.bitfield:
            raise GenError('bitfield member %s' % v.name)
        if v.name == 'sType' and t == 'VkStructureType':
            return 'stype'
        if v.name == 'pNext' and t == 'void':
            return 'pnext'
        if t == 'VkAllocationCallbacks':
            return 'allocator'
        if v.dims:
            if len(v.dims) != 1 or v.ptr:
                raise GenError('multi-dimensional or pointer array %s' % v.name)
            return 'static'
        if v.ptr == 0:
            return 'value'
        if t == 'char' and v.ptr == 1:
            return 'string'
        if t == 'char' and v.ptr == 2 and len(v.lens) == 2 and v.lens[1] == 'null-terminated':
            return 'strings'
        if t == 'void' and v.ptr == 1 and v.lens:
            return 'blob'
        if v.ptr == 1 and v.lens:
            return 'array'
        if v.ptr == 1:
            return 'single'
        raise GenError('unsupported declaration of %s' % v.name)

    # -- closure

    def _need(self, name, mode):
        name = self.reg.resolve(name)
        if name in CUSTOM_UNIONS:
            for dep in CUSTOM_UNIONS[name]:
                self._need(dep, mode)
            return
        s = self.reg.structs[name]
        modes = self.modes.setdefault(name, set())
        if mode in modes:
            return
        modes.add(mode)
        if s.stype:
            self.stypes.add(s.stype)
        for m in s.members:
            k = self.var_kind(m)
            if k in ('stype', 'allocator'):
                continue
            if k == 'pnext':
                for ext in self.pnext_allow:
                    ext = self.reg.resolve(ext)
                    if name in self.reg.structs[ext].extends:
                        lst = self.chains.setdefault(name, [])
                        if ext not in lst:
                            lst.append(ext)
                        self._need(ext, mode)
                continue
            if mode == 'out' and k not in ('value', 'static'):
                raise GenError('out struct %s has pointer member %s' % (name, m.name))
            c = self.cat(m.type)
            if c in ('struct', 'union'):
                self._need(m.type, mode)
            elif c in ('void', 'char'):
                pass
            else:
                self.note_type(m.type)

    def _closure(self):
        for cname in self.commands:
            cmd = self.reg.commands[cname]
            if cmd.ret not in ('void',):
                self.note_type(cmd.ret)
            for p in cmd.params:
                k = self.var_kind(p)
                if k == 'allocator':
                    continue
                c = self.cat(p.type)
                mode = 'out' if (p.ptr and not p.const) else 'in'
                if c in ('struct', 'union'):
                    self._need(p.type, mode)
                elif c not in ('void', 'char'):
                    self.note_type(p.type)
        for s in self.force_structs:
            self._need(s, 'in')
        for base in self.chains:
            self.chains[base].sort()
        self.enums.add('VkResult')
        self.enums.add('VkStructureType')

    # -- emit helpers

    def w(self, line=''):
        self.out.append(line)

    # -- enums, flags, handles

    def enum_cases(self, tname, flags):
        """[(swift name, value)] for an enum or FlagBits type."""
        vals = []
        seen = set()
        exts = set(self.extensions)

        def add(n, v):
            if v is None:
                return
            sn = case_name(n, tname, flags)
            if sn is None or sn in seen:
                return
            seen.add(sn)
            vals.append((sn, v))

        for n, v, a in self.reg.enums.get(tname, []):
            if a is None:
                add(n, v)
        for ext, n, v, a, src in self.reg.ext_enums:
            if ext != tname or a is not None:
                continue
            if src == 'core' or src in exts:
                add(n, v)
        return vals

    def emit_enum(self, t):
        if t == 'VkStructureType':
            cases = []
            for st in sorted(self.stypes):
                v = self.reg.enum_value.get(st)
                if v is None:
                    raise GenError('no value for %s' % st)
                cases.append((case_name(st, t, False), v))
        else:
            cases = self.enum_cases(t, False)
        self.w('struct %s: Equatable, Hashable {' % t)
        self.w('    var rawValue: Int32')
        self.w('    init(rawValue: Int32) { self.rawValue = rawValue }')
        self.w('    init() { rawValue = 0 }')
        for n, v in cases:
            self.w('    static let %s = %s(rawValue: %d)' % (n, t, v))
        self.w('}')
        self.w()

    def emit_bitmask(self, t):
        width, bits = self.reg.bitmasks[t]
        raw = 'UInt64' if width == 64 else 'UInt32'
        cases = self.enum_cases(bits, True) if bits else []
        self.w('struct %s: OptionSet, Equatable, Hashable {' % t)
        self.w('    var rawValue: %s' % raw)
        self.w('    init(rawValue: %s) { self.rawValue = rawValue }' % raw)
        for n, v in cases:
            if v <= 0 or v >= (1 << width):
                continue
            self.w('    static let %s = %s(rawValue: 0x%x)' % (n, t, v))
        self.w('}')
        if bits:
            self.w('typealias %s = %s' % (bits, t))
        self.w()

    def on_self(self, start, var):
        """Rewrite lines from `start` on to use `self` for the encoder or
        decoder variable `var` (inside VenusEncoder/VenusDecoder methods)."""
        for i in range(start, len(self.out)):
            line = re.sub(r'(?<![\w.])%s\.' % var, 'self.', self.out[i])
            self.out[i] = re.sub(r'&%s\b' % var, '&self', line)

    def emit_handle(self, t):
        self.w('struct %s: Equatable, Hashable {' % t)
        self.w('    var id: UInt64')
        self.w('    init(_ id: UInt64 = 0) { self.id = id }')
        self.w('    static let null = %s(0)' % t)
        self.w('}')
        self.w()

    # -- struct Swift types

    def member_swift(self, v):
        """(Swift type, default) for a struct member, or None if not stored."""
        k = self.var_kind(v)
        c = self.cat(v.type)
        if k in ('stype', 'allocator', 'pnext'):
            return None
        if k == 'value':
            if c == 'struct' or c == 'union':
                t = self.reg.resolve(v.type)
                return t, '%s()' % t
            return self.swift_scalar(v.type), self.default(v.type)
        if k == 'static':
            if c == 'char':
                return 'String', '""'
            return '[%s]' % self.elem_swift(v.type), '[]'
        if k == 'string':
            return 'String?', 'nil'
        if k == 'strings':
            return '[String]', '[]'
        if k == 'blob':
            return '[UInt8]', '[]'
        if k == 'array':
            return '[%s]' % self.elem_swift(v.type), '[]'
        if k == 'single':
            return '%s?' % self.elem_swift(v.type), 'nil'
        raise GenError('member %s' % v.name)

    def elem_swift(self, t):
        c = self.cat(t)
        if c in ('struct', 'union'):
            return self.reg.resolve(t)
        return self.swift_scalar(t)

    def emit_struct_type(self, name):
        s = self.reg.structs[name]
        fields = []
        if s.has_pnext and self.chains.get(name):
            fields.append(('pNext', '[%sNext]' % name, '[]'))
        for m in s.members:
            ty = self.member_swift(m)
            if ty:
                fields.append((m.name, ty[0], ty[1]))
        self.w('struct %s: Equatable {' % name)
        for n, t, d in fields:
            self.w('    var %s: %s' % (esc(n), t))
        if fields:
            args = ', '.join('%s: %s = %s' % (esc(n), t, d) for n, t, d in fields)
            self.w('    init(%s) {' % args)
            for n, t, d in fields:
                self.w('        self.%s = %s' % (esc(n), esc(n)))
            self.w('    }')
        else:
            self.w('    init() {}')
        self.w('}')
        self.w()

    def emit_chain_enum(self, base):
        exts = self.chains[base]
        modes = self.modes[base]
        en = '%sNext' % base
        # indirect: a constant struct whose chain holds a non-empty array
        # crashed swift-frontend's IRGen (6.5-dev snapshot 2026-11-01) when
        # the enum stored its payloads inline. Chains are short; the boxes
        # cost little.
        self.w('indirect enum %s: Equatable, VenusChainElement {' % en)
        for x in exts:
            self.w('    case %s(%s)' % (chain_case(x), x))
        self.w()
        self.w('    var venusStructType: Int32 {')
        self.w('        switch self {')
        for x in exts:
            self.w('        case .%s: return VkStructureType.%s.rawValue' % (
                chain_case(x), case_name(self.reg.structs[x].stype, 'VkStructureType', False)))
        self.w('        }')
        self.w('    }')
        self.w()
        self.w('    func venusEncodeBody(_ e: inout VenusEncoder) {')
        self.w('        switch self {')
        for x in exts:
            self.w('        case .%s(let v): v.venusEncodeSelf(&e)' % chain_case(x))
        self.w('        }')
        self.w('    }')
        self.w()
        self.w('    func venusEncodeBodyPartial(_ e: inout VenusEncoder) {')
        if 'out' in modes:
            self.w('        switch self {')
            for x in exts:
                self.w('        case .%s(let v): v.venusEncodeSelfPartial(&e)' % chain_case(x))
            self.w('        }')
        self.w('    }')
        self.w()
        self.w('    static func venusDecodeBody(_ d: inout VenusDecoder, type: Int32) throws(VenusError) -> %s {' % en)
        if 'out' in modes:
            self.w('        switch type {')
            for x in exts:
                self.w('        case VkStructureType.%s.rawValue: return .%s(try %s.venusDecodeSelf(&d))' % (
                    case_name(self.reg.structs[x].stype, 'VkStructureType', False), chain_case(x), x))
            self.w('        default: throw .unknownStructType(type)')
            self.w('        }')
        else:
            self.w('        throw .unknownStructType(type)')
        self.w('    }')
        self.w('}')
        self.w()

    # -- length expressions

    def len_expr(self, expr, lookup):
        """Swift Int expression for a len/altlen expression. lookup(name)
        gives (swift accessor, C type) for the first identifier of a path."""
        def repl(m):
            path = m.group(0).split('->')
            acc, t = lookup(path[0])
            for p in path[1:]:
                st = self.reg.structs[self.reg.resolve(t)]
                mm = [x for x in st.members if x.name == p]
                if not mm:
                    raise GenError('len path %s' % expr)
                acc = '%s.%s' % (acc, esc(p))
                t = mm[0].type
            c = self.cat(t)
            if c in ('enum', 'bitmask'):
                acc += '.rawValue'
            return 'Int(truncatingIfNeeded: %s)' % acc
        out = re.sub(r'[A-Za-z_][A-Za-z0-9_]*(?:->[A-Za-z_][A-Za-z0-9_]*)*', repl, expr)
        return out

    def len_targets(self, vars_):
        """Names used as the length of another (non-fixed) array."""
        names = set()
        for v in vars_:
            if v.dims:
                continue
            for l in v.lens[:1]:
                if l != 'null-terminated':
                    m = re.match(r'[A-Za-z_][A-Za-z0-9_]*', l)
                    if m:
                        names.add(m.group(0))
        return names

    # -- value encode/decode statements

    def enc_value(self, v, x, ind, count_of, partial=False):
        """Statements encoding variable v (Swift expression x).
        count_of(v) -> Swift Int expression for v's array length."""
        k = self.var_kind(v)
        c = self.cat(v.type)
        t = self.reg.resolve(v.type)
        p = ' ' * ind
        out = []
        if k == 'value':
            if c == 'struct':
                out.append('%s%s.venusEncode%s(&e)' % (p, x, 'Partial' if partial else ''))
            elif c == 'union':
                out.append('%s%s.venusEncode(&e)' % (p, x))
            else:
                out.append(p + self.enc_scalar(t, x))
        elif k == 'static':
            n = v.dims[0]
            if c == 'char':
                out.append('%se.fixedString(%s, size: %d)' % (p, x, n))
            elif self.cat(t) == 'prim' and self.prim(t)[1] == 'u8':
                out.append('%se.arraySize(%d)' % (p, n))
                out.append('%sif %s.count > %d { e.fail(.invalidArgument) }' % (p, x, n))
                out.append('%se.padded(Array(%s.prefix(%d)) + [UInt8](repeating: 0, count: max(0, %d - %s.count)))'
                           % (p, x, n, n, x))
            else:
                el = self.elem_swift(t)
                out.append('%se.arraySize(%d)' % (p, n))
                out.append('%sif %s.count > %d { e.fail(.invalidArgument) }' % (p, x, n))
                out.append('%sfor i in 0..<%d {' % (p, n))
                out.append('%s    let x: %s = i < %s.count ? %s[i] : %s' % (p, el, x, x, self.default(t)))
                if c == 'struct':
                    out.append('%s    x.venusEncode%s(&e)' % (p, 'Partial' if partial else ''))
                else:
                    out.append('%s    %s' % (p, self.enc_scalar(t, 'x')))
                out.append('%s}' % p)
        elif k == 'string':
            out.append('%se.string(%s)' % (p, x))
        elif k in ('strings', 'blob', 'array'):
            cnt = count_of(v)
            out.append('%sif %s.isEmpty {' % (p, x))
            if not v.is_optional and not v.noauto:
                # virglrenderer rejects NULL for a required array whose
                # count is not 0 (the stream turns fatal); catch it here.
                out.append('%s    if %s != 0 { e.fail(.invalidArgument) }' % (p, cnt))
            out.append('%s    e.arraySize(0)' % p)
            out.append('%s} else {' % p)
            out.append('%s    e.checkCount(%s.count, %s)' % (p, x, cnt))
            out.append('%s    e.arraySize(%s.count)' % (p, x))
            if k == 'strings':
                out.append('%s    for s in %s { e.string(s) }' % (p, x))
            elif k == 'blob' or (c == 'prim' and self.prim(t)[1] == 'u8'):
                out.append('%s    e.padded(%s)' % (p, x))
            elif c == 'struct':
                out.append('%s    for x in %s { x.venusEncode%s(&e) }' % (p, x, 'Partial' if partial else ''))
            elif c == 'union':
                out.append('%s    for x in %s { x.venusEncode(&e) }' % (p, x))
            else:
                out.append('%s    for x in %s { %s }' % (p, x, self.enc_scalar(t, 'x')))
            out.append('%s}' % p)
        elif k == 'single':
            out.append('%sif let x = %s {' % (p, x))
            out.append('%s    e.pointer(true)' % p)
            if c == 'struct' or c == 'union':
                out.append('%s    x.venusEncode(&e)' % p)
            else:
                out.append('%s    %s' % (p, self.enc_scalar(t, 'x')))
            out.append('%s} else {' % p)
            out.append('%s    e.pointer(false)' % p)
            out.append('%s}' % p)
        else:
            raise GenError('cannot encode %s (%s)' % (v.name, k))
        return out

    def dec_value(self, v, target, ind):
        """Statements decoding a value-or-static member into `target`."""
        k = self.var_kind(v)
        c = self.cat(v.type)
        t = self.reg.resolve(v.type)
        p = ' ' * ind
        out = []
        if k == 'value':
            if c == 'struct':
                out.append('%s%s = try %s.venusDecode(&d)' % (p, target, t))
            elif c == 'union':
                raise GenError('union decode %s' % v.name)
            else:
                out.append('%s%s = %s' % (p, target, self.dec_scalar(t)))
        elif k == 'static':
            n = v.dims[0]
            if c == 'char':
                out.append('%s%s = try d.fixedString(size: %d)' % (p, target, n))
            elif c == 'prim' and self.prim(t)[1] == 'u8':
                out.append('%s%s = try d.padded(try d.fixedArraySize(%d, minElementSize: 0))' % (p, target, n))
            else:
                el = self.elem_swift(t)
                out.append('%sdo {' % p)
                out.append('%s    let n = try d.fixedArraySize(%d, minElementSize: %d)' % (p, n, self.wire_min(t)))
                out.append('%s    var a: [%s] = []' % (p, el))
                out.append('%s    for _ in 0..<n {' % p)
                if c == 'struct':
                    out.append('%s        a.append(try %s.venusDecode(&d))' % (p, t))
                else:
                    out.append('%s        a.append(%s)' % (p, self.dec_scalar(t)))
                out.append('%s    }' % p)
                out.append('%s    %s = a' % (p, target))
                out.append('%s}' % p)
        else:
            raise GenError('cannot decode %s (%s)' % (v.name, k))
        return out

    # -- struct code

    def emit_struct_code(self, name):
        s = self.reg.structs[name]
        modes = self.modes[name]
        chain = bool(s.has_pnext and self.chains.get(name))
        body = [m for m in s.members if self.var_kind(m) not in ('stype', 'pnext')]
        stype = case_name(s.stype, 'VkStructureType', False) if s.stype else None
        if s.stype is None and s.has_pnext:
            raise GenError('struct %s has pNext but no sType' % name)

        def count_of(v):
            def lookup(n):
                mm = [x for x in s.members if x.name == n]
                if not mm:
                    raise GenError('len %s in %s' % (n, name))
                return 'self.%s' % esc(n), mm[0].type
            return self.len_expr(v.lens[0], lookup)

        self.w('extension %s {' % name)
        # full encode
        if s.stype:
            self.w('    func venusEncode(_ e: inout VenusEncoder) {')
            self.w('        e.i32(VkStructureType.%s.rawValue)' % stype)
            if chain:
                self.w('        e.chain(self.pNext)')
            elif s.has_pnext:
                self.w('        e.pointer(false)')
            self.w('        venusEncodeSelf(&e)')
            self.w('    }')
            self.w()
            self.w('    func venusEncodeSelf(_ e: inout VenusEncoder) {')
        else:
            self.w('    func venusEncode(_ e: inout VenusEncoder) {')
        ignorable = IGNORABLE.get(name, {})
        for m in body:
            if m.name in ignorable:
                self.w('        if %s {' % ignorable[m.name])
                for line in self.enc_value(m, 'self.%s' % esc(m.name), 12, count_of):
                    self.w(line)
                self.w('        } else {')
                self.w('            e.arraySize(0)')
                self.w('        }')
                continue
            for line in self.enc_value(m, 'self.%s' % esc(m.name), 8, count_of):
                self.w(line)
        self.w('    }')
        if 'out' in modes:
            # partial encode: only what the host needs to know the shape
            targets = self.len_targets(s.members)
            self.w()
            if s.stype:
                self.w('    func venusEncodePartial(_ e: inout VenusEncoder) {')
                self.w('        e.i32(VkStructureType.%s.rawValue)' % stype)
                if chain:
                    self.w('        e.chainPartial(self.pNext)')
                elif s.has_pnext:
                    self.w('        e.pointer(false)')
                self.w('        venusEncodeSelfPartial(&e)')
                self.w('    }')
                self.w()
                self.w('    func venusEncodeSelfPartial(_ e: inout VenusEncoder) {')
            else:
                self.w('    func venusEncodePartial(_ e: inout VenusEncoder) {')
            for m in body:
                c = self.cat(m.type)
                k = self.var_kind(m)
                if m.name in targets:
                    lines = self.enc_value(m, 'self.%s' % esc(m.name), 8, count_of)
                elif c == 'handle' or (c == 'struct' and k in ('value', 'static')):
                    lines = self.enc_value(m, 'self.%s' % esc(m.name), 8, count_of, partial=True)
                else:
                    lines = ['        // %s: not sent' % m.name]
                for line in lines:
                    self.w(line)
            self.w('    }')
            # decode
            self.w()
            if s.stype:
                self.w('    static func venusDecode(_ d: inout VenusDecoder) throws(VenusError) -> %s {' % name)
                self.w('        try d.sType(.%s)' % stype)
                if chain:
                    self.w('        let next = try d.chain(%sNext.self)' % name)
                elif s.has_pnext:
                    self.w('        try d.emptyChain()')
                if chain:
                    self.w('        var s = try venusDecodeSelf(&d)')
                    self.w('        s.pNext = next')
                    self.w('        return s')
                else:
                    self.w('        return try venusDecodeSelf(&d)')
                self.w('    }')
                self.w()
                self.w('    static func venusDecodeSelf(_ d: inout VenusDecoder) throws(VenusError) -> %s {' % name)
            else:
                self.w('    static func venusDecode(_ d: inout VenusDecoder) throws(VenusError) -> %s {' % name)
            self.w('        var s = %s()' % name)
            for m in body:
                for line in self.dec_value(m, 's.%s' % esc(m.name), 8):
                    self.w(line)
            self.w('        return s')
            self.w('    }')
        self.w('}')
        self.w()

    # -- commands

    def cmd_params(self, cmd):
        """[(var, role)] with role in: in, count (in/out count), outScalar,
        outHandle, outStruct, outArray."""
        targets = self.len_targets(cmd.params)
        res = []
        for p in cmd.params:
            k = self.var_kind(p)
            if k == 'allocator':
                res.append((p, 'allocator'))
                continue
            if p.ptr and not p.const:
                if p.name in targets and k == 'single':
                    res.append((p, 'count'))
                elif k == 'single':
                    c = self.cat(p.type)
                    if c == 'struct':
                        res.append((p, 'outStruct'))
                    elif c == 'handle':
                        res.append((p, 'outHandle'))
                    elif c in ('prim', 'enum', 'bitmask'):
                        res.append((p, 'outScalar'))
                    else:
                        raise GenError('out %s in %s' % (p.name, cmd.name))
                elif k == 'array':
                    c = self.cat(p.type)
                    if c not in ('struct', 'handle'):
                        raise GenError('out scalar array %s in %s' % (p.name, cmd.name))
                    res.append((p, 'outArray'))
                else:
                    raise GenError('out %s (%s) in %s' % (p.name, k, cmd.name))
            else:
                res.append((p, 'in'))
        return res

    def param_swift(self, p, role):
        k = self.var_kind(p)
        c = self.cat(p.type)
        if role == 'count':
            return self.swift_scalar(p.type), None
        if role in ('outHandle', 'outStruct'):
            t = self.elem_swift(p.type)
            return t, '%s()' % t if role == 'outStruct' else None
        if role == 'outArray':
            return '[%s]' % self.elem_swift(p.type), '[]'
        # in
        if k == 'value':
            return self.elem_swift(p.type), None
        if k == 'string':
            return ('String?', 'nil') if p.is_optional else ('String', None)
        if k == 'strings':
            return '[String]', '[]'
        if k == 'blob':
            return '[UInt8]', '[]'
        if k == 'array':
            return '[%s]' % self.elem_swift(p.type), '[]'
        if k == 'single':
            t = self.elem_swift(p.type)
            return ('%s?' % t, 'nil') if p.is_optional else (t, None)
        raise GenError('param %s' % p.name)

    def emit_command(self, cname):
        cmd = self.reg.commands[cname]
        params = self.cmd_params(cmd)
        ctype = case_name('VK_COMMAND_TYPE_%s_EXT' % cname, 'VkCommandTypeEXT', False)
        types = {p.name: p.type for p in cmd.params}

        def lookup(n):
            if n not in types:
                raise GenError('len %s in %s' % (n, cname))
            return esc(n), types[n]

        def count_of(v):
            return self.len_expr(v.lens[0], lookup)

        # encoder
        args = ['commandFlags: VkCommandFlagsEXT = []']
        for p, role in params:
            if role in ('allocator', 'outScalar'):
                continue
            t, d = self.param_swift(p, role)
            args.append('%s: %s%s' % (esc(p.name), t, ' = %s' % d if d else ''))
        self.w('extension VenusEncoder {')
        self.w('    /// %s' % cname)
        self.w('    mutating func %s(%s) {' % (cname, ', '.join(args)))
        self.w('        commandHeader(.%s, commandFlags)' % ctype)
        start = len(self.out)
        for p, role in params:
            x = esc(p.name)
            c = self.cat(p.type)
            t = self.reg.resolve(p.type)
            k = self.var_kind(p)
            if role == 'allocator':
                self.w('        e.pointer(false) // %s' % p.name)
            elif role == 'in':
                if k == 'single' and not p.is_optional:
                    self.w('        e.pointer(true)')
                    if c in ('struct', 'union'):
                        self.w('        %s.venusEncode(&e)' % x)
                    else:
                        self.w('        ' + self.enc_scalar(t, x))
                elif k == 'string' and not p.is_optional:
                    self.w('        e.string(%s)' % x)
                else:
                    for line in self.enc_value(p, x, 8, count_of):
                        self.w(line)
            elif role == 'count':
                self.w('        e.pointer(true)')
                self.w('        ' + self.enc_scalar(t, x))
            elif role == 'outScalar':
                self.w('        e.pointer(true) // %s (out)' % p.name)
            elif role == 'outHandle':
                self.w('        e.pointer(true)')
                self.w('        e.u64(%s.id)' % x)
            elif role == 'outStruct':
                self.w('        e.pointer(true)')
                self.w('        %s.venusEncodePartial(&e)' % x)
            elif role == 'outArray':
                for line in self.enc_value(p, x, 8, count_of, partial=True):
                    self.w(line)
        self.on_self(start, 'e')
        self.w('    }')
        self.w('}')
        self.w()

        # reply
        outs = [(p, r) for p, r in params if r in ('count', 'outScalar', 'outHandle', 'outStruct', 'outArray')]
        has_ret = cmd.ret != 'void'
        rname = 'Vk%sReply' % cname[2:]
        if has_ret or outs:
            fields = []
            if has_ret:
                fields.append(('result', self.swift_scalar(cmd.ret), self.default(cmd.ret)))
            for p, r in outs:
                if r == 'outArray':
                    fields.append((p.name, '[%s]' % self.elem_swift(p.type), '[]'))
                else:
                    fields.append((p.name, '%s?' % self.elem_swift(p.type), 'nil'))
            self.w('/// The reply to %s.' % cname)
            self.w('struct %s: Equatable {' % rname)
            for n, t, d in fields:
                self.w('    var %s: %s' % (esc(n), t))
            self.w('    init(%s) {' % ', '.join('%s: %s = %s' % (esc(n), t, d) for n, t, d in fields))
            for n, t, d in fields:
                self.w('        self.%s = %s' % (esc(n), esc(n)))
            self.w('    }')
            self.w('}')
            self.w()
        out_names = {p.name for p, r in outs}

        # reply decoder
        self.w('extension VenusDecoder {')
        if has_ret or outs:
            self.w('    mutating func %sReply() throws(VenusError) -> %s {' % (cname, rname))
            start = len(self.out)
            self.w('        try d.replyHeader(.%s)' % ctype)
            self.w('        var r = %s()' % rname)
            if has_ret:
                self.w('        r.result = %s' % self.dec_scalar(cmd.ret))
            for p, role in outs:
                x = esc(p.name)
                t = self.reg.resolve(p.type)
                c = self.cat(p.type)
                if role == 'outArray':
                    self.w('        do {')
                    self.w('            let n = try d.arraySize(minElementSize: %d)' % self.wire_min(t))
                    first = re.match(r'[A-Za-z_][A-Za-z0-9_]*', p.lens[0]).group(0)
                    if first in out_names and '->' not in p.lens[0]:
                        self.w('            if n != 0 && n != Int(r.%s ?? 0) { throw .countMismatch }' % esc(first))
                    self.w('            var a: [%s] = []' % self.elem_swift(t))
                    self.w('            for _ in 0..<n {')
                    if c == 'struct':
                        self.w('                a.append(try %s.venusDecode(&d))' % t)
                    else:
                        self.w('                a.append(%s)' % self.dec_scalar(t))
                    self.w('            }')
                    self.w('            r.%s = a' % x)
                    self.w('        }')
                else:
                    self.w('        if try d.pointer() {')
                    if c == 'struct':
                        self.w('            r.%s = try %s.venusDecode(&d)' % (x, t))
                    else:
                        self.w('            r.%s = %s' % (x, self.dec_scalar(t)))
                    self.w('        }')
            self.on_self(start, 'd')
            self.w('        return r')
        else:
            self.w('    mutating func %sReply() throws(VenusError) {' % cname)
            self.w('        try replyHeader(.%s)' % ctype)
        self.w('    }')
        self.w('}')
        self.w()

        # reply encoder (host side)
        self.w('extension VenusEncoder {')
        if has_ret or outs:
            self.w('    mutating func %sReply(_ r: %s) {' % (cname, rname))
        else:
            self.w('    mutating func %sReply() {' % cname)
        start = len(self.out)
        self.w('        e.i32(VkCommandTypeEXT.%s.rawValue)' % ctype)
        if has_ret:
            self.w('        ' + self.enc_scalar(cmd.ret, 'r.result'))
        for p, role in outs:
            x = 'r.%s' % esc(p.name)
            t = self.reg.resolve(p.type)
            c = self.cat(p.type)
            if role == 'outArray':
                self.w('        e.arraySize(%s.count)' % x)
                if c == 'struct':
                    self.w('        for x in %s { x.venusEncode(&e) }' % x)
                else:
                    self.w('        for x in %s { %s }' % (x, self.enc_scalar(t, 'x')))
            else:
                self.w('        if let x = %s {' % x)
                self.w('            e.pointer(true)')
                if c == 'struct':
                    self.w('            x.venusEncode(&e)')
                else:
                    self.w('            ' + self.enc_scalar(t, 'x'))
                self.w('        } else {')
                self.w('            e.pointer(false)')
                self.w('        }')
        self.on_self(start, 'e')
        self.w('    }')
        self.w('}')
        self.w()

    # -- everything

    def generate(self):
        reg = self.reg
        w = self.w
        w('// GENERATED by tools/gen_venus.py from tools/venus/*.xml and')
        w('// tools/venus/allowlist.txt. Do not edit; regenerate with')
        w('//     python3 tools/gen_venus.py')
        w('//')
        w('// The Venus wire format for the allowlisted subset of Vulkan (see')
        w('// venus_codec.swift for the runtime and the rules).')
        w()
        api = reg.header_api or (1, 0)
        w('/// Venus wire format version these encoders speak.')
        w('let venusWireFormatVersion: UInt32 = %d' % WIRE_FORMAT_VERSION)
        w('/// vk.xml version of the inputs (VK_MAKE_API_VERSION(0, %d, %d, %d)).' % (api[0], api[1], reg.header_version))
        w('let venusVkXmlVersion: UInt32 = 0x%x' % ((api[0] << 22) | (api[1] << 12) | reg.header_version))
        w('/// VK_EXT_command_serialization spec version of the inputs.')
        w('let venusCommandSerializationSpecVersion: UInt32 = %d' %
          reg.ext_spec_versions.get('VK_EXT_command_serialization', 0))
        w('/// VK_MESA_venus_protocol spec version of the inputs.')
        w('let venusProtocolSpecVersion: UInt32 = %d' % reg.ext_spec_versions.get('VK_MESA_venus_protocol', 0))
        w()

        # command types and flags
        w('struct VkCommandTypeEXT: Equatable, Hashable {')
        w('    var rawValue: Int32')
        w('    init(rawValue: Int32) { self.rawValue = rawValue }')
        for n, v, a in reg.enums['VkCommandTypeEXT']:
            if a is None:
                w('    static let %s = VkCommandTypeEXT(rawValue: %d)' % (case_name(n, 'VkCommandTypeEXT', False), v))
        w('}')
        w()
        self.emit_bitmask('VkCommandFlagsEXT')

        for t in sorted(self.enums):
            self.emit_enum(t)
        for t in sorted(self.bitmasks):
            if t != 'VkCommandFlagsEXT':
                self.emit_bitmask(t)
        for t in sorted(self.handles):
            self.emit_handle(t)
        for s in sorted(self.modes):
            self.emit_struct_type(s)
        for s in sorted(self.chains):
            self.emit_chain_enum(s)
        for s in sorted(self.modes):
            self.emit_struct_code(s)
        for c in self.commands:
            self.emit_command(c)
        while self.out and self.out[-1] == '':
            self.out.pop()
        return '\n'.join(self.out) + '\n'


def read_allowlist(path):
    items = []
    for i, line in enumerate(path.read_text().splitlines(), 1):
        line = line.split('#', 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) != 2:
            raise GenError('%s:%d: expected "<kind> <name>"' % (path.name, i))
        items.append((parts[0], parts[1]))
    return items


def main():
    check = '--check' in sys.argv[1:]
    try:
        reg = Registry(XMLS)
        gen = Gen(reg, read_allowlist(ALLOWLIST))
        text = gen.generate()
    except GenError as e:
        print('gen_venus: %s' % e, file=sys.stderr)
        return 2
    if check:
        cur = OUT.read_text() if OUT.exists() else ''
        if cur != text:
            print('gen_venus: %s is stale; run python3 tools/gen_venus.py' % OUT.relative_to(ROOT),
                  file=sys.stderr)
            return 1
        return 0
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(text)
    print('gen_venus: wrote %s (%d lines, %d commands, %d structs)' % (
        OUT.relative_to(ROOT), text.count('\n'), len(gen.commands), len(gen.modes)))
    return 0


if __name__ == '__main__':
    sys.exit(main())
