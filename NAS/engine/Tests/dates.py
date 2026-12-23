#!/usr/bin/env python3
"""Synthetic calendar dates only. Verify that civil dates survive process time-zone changes."""
from datetime import date, timedelta
from pathlib import Path
import json
import os
import subprocess
import sys

ROOT = Path(__file__).resolve().parent
ENGINE = sys.argv[1:] or [str(ROOT / '.local' / 'engine')]
EXAMPLE = json.loads((ROOT / 'example.json').read_text())


def run(day, zone):
    payload = json.dumps(dict(mode='view', today=day, day=day, document=EXAMPLE)).encode()
    reply = subprocess.check_output(ENGINE, input=payload, env={**os.environ,'TZ':zone}, timeout=15)
    return json.loads(reply)['view']


tested = 0
for key in ('2026-05-11', '2026-03-08', '2026-11-01', '2027-01-01', '2028-02-29', '2028-04-02', '2028-10-01'):
    baseline = run(key, 'Asia/Shanghai')
    today = date.fromisoformat(key)
    dates = [str(today + timedelta(days=d-today.weekday())) for d in range(7)]
    assert [item['day'] for item in baseline['week']] == dates
    assert baseline['day'] == key == baseline['today']
    for zone in ('UTC', 'America/New_York', 'Australia/Lord_Howe', 'Pacific/Kiritimati', 'America/Adak'):
        actual = run(key, zone)
        assert actual == baseline, (zone, key)
        tested += 1
print('PASS', tested, 'cross-zone view comparisons including DST, leap day and year boundary')
