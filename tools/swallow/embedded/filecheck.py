# The part of LLVM's FileCheck that vendor/swift-tests uses: NEXT, SAME, NOT, DAG, LABEL,
# EMPTY, COUNT-n, {{regex}}, [[NAME:regex]], [[NAME]], [[@LINE+n]].
import re


class CheckError(Exception):
    pass


def _canonical(s):
    return re.sub(r'[ \t]+', ' ', s)


def _directives(check, prefixes):
    kinds = r'(?:-(NEXT|SAME|NOT|DAG|LABEL|EMPTY|COUNT-\d+))?'
    pattern = re.compile(r'(?<![\w-])(' + '|'.join(sorted(map(re.escape, prefixes), key=len, reverse=True)) + ')' + kinds + ':(.*)')
    out = []
    for number, line in enumerate(check.split('\n'), 1):
        m = pattern.search(line)
        if m and 'RUN:' not in line:
            out.append((m[2] or '', _canonical(m[3]).strip(), number))
    return out


def _regex(text, number, variables):
    """The regex of a pattern, and the names it defines."""
    out, names, at = '', [], 0
    for m in re.finditer(r'\{\{(.*?)\}\}|\[\[(.*?)\]\](?!\])', text):
        out += re.escape(text[at:m.start()])
        at = m.end()
        if m[1] is not None:
            out += '(?:' + _posix(m[1]) + ')'
            continue
        v = m[2]
        line = re.fullmatch(r'#?@LINE\s*([+-]\s*\d+)?', v)
        if line:
            out += str(number + int((line[1] or '0').replace(' ', '')))
        elif ':' in v:
            name, r = v.split(':', 1)
            out += '(' if name not in names else '('
            out += _posix(r) + ')'
            names.append(name)
        elif v in names:
            out += '\\%d' % (names.index(v) + 1)
        elif v in variables:
            out += re.escape(variables[v])
        else:
            raise CheckError('line %d: no variable %s' % (number, v))
    out += re.escape(text[at:])
    return re.compile(out, re.M), names


def _posix(r):
    # Groups of the pattern itself must not count.
    r = re.sub(r'(?<!\\)\((?!\?)', '(?:', r)
    return r.replace('[[:space:]]', r'\s').replace('[:alnum:]', 'A-Za-z0-9').replace('[:digit:]', '0-9')


def filecheck(check, text, prefixes=('CHECK',), implicit_not=()):
    """Raises CheckError if `text` isn't what the directives in `check` say."""
    ds = _directives(check, prefixes)
    if not ds:
        raise CheckError('no directives for ' + ', '.join(prefixes))
    if not text.strip() and any(k not in ('NOT',) for k, _, _ in ds):
        raise CheckError('no output')
    text = _canonical(text)
    variables = {}
    at, nots, dag_from = 0, [], None

    def forbid(low, high):
        for r, n, p in nots + [(re.compile(re.escape(i)), 0, i) for i in implicit_not]:
            m = r.search(text, low, high)
            if m:
                raise CheckError('line %d: %s is there: %s' % (n, p, m[0][:80]))

    for k, (kind, pattern, number) in enumerate(ds):
        times = 1
        if kind.startswith('COUNT-'):
            times, kind = int(kind[6:]), ''
        if kind == 'EMPTY':
            r, names = re.compile(r'\n[ ]*(?=\n)'), []
        else:
            r, names = _regex(pattern, number, variables)
        if kind == 'NOT':
            nots.append((r, number, pattern))
            continue
        for _ in range(times):
            if kind == 'DAG':
                if dag_from is None:
                    dag_from, dag_end = at, at
                m = r.search(text, dag_from)
            else:
                if dag_from is not None:
                    at, dag_from = dag_end, None
                m = r.search(text, at)
            if not m:
                near = text[at:].strip('\n').split('\n')[:3]
                raise CheckError('line %d: no "%s" after: %s' % (number, pattern, ' | '.join(near)[:200]))
            between = text.count('\n', at, m.start())
            if kind == 'NEXT' and between != 1:
                raise CheckError('line %d: "%s" isn\'t on the next line: %s' % (number, pattern, ' | '.join(text[at:].split('\n')[:3])[:200]))
            if kind == 'SAME' and between:
                raise CheckError('line %d: "%s" isn\'t on the same line' % (number, pattern))
            for name, v in zip(names, m.groups()):
                variables[name] = v
            if kind == 'DAG':
                dag_end = max(dag_end, m.end())
            else:
                forbid(at, m.start())
                nots = []
                at = m.end()
    if dag_from is not None:
        at = dag_end
    forbid(at, len(text))
