"""Shared release diagnostic proof boundary for native and browser supervision."""
import json
import re


def parse_ready(output):
    plain = re.sub(r'\x1b\[[0-?]*[ -/]*[@-~]', '', output)
    for line in reversed(plain.splitlines()):
        if 'RELEASE_READY ' in line:
            return json.loads(line.split('RELEASE_READY ', 1)[1].strip())
    return None


def valid_ready(value):
    if not isinstance(value, dict):
        return False
    if not all(value.get(key) is True for key in ('sessionBuilt', 'jobCompleted', 'accepted')):
        return False
    count = value.get('commandCount')
    if type(count) is not int or count < 1:
        return False
    before, after = value.get('beforeHash'), value.get('afterHash')
    return (isinstance(before, str) and isinstance(after, str)
            and bool(before) and bool(after) and before != after)


def has_release_ready(output):
    try:
        return valid_ready(parse_ready(output))
    except (ValueError, TypeError):
        return False
