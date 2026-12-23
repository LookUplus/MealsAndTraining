#!/usr/bin/env python3
"""Black-box CLI checks. Reads only the neighboring synthetic fixtures."""
from pathlib import Path
from copy import deepcopy
import json
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parent
ENGINE = sys.argv[1:] or [str(ROOT / '.local' / 'engine')]
BLANK = json.loads((ROOT / 'blank.json').read_text())
EXAMPLE = json.loads((ROOT / 'example.json').read_text())
TODAY = '2026-05-11'
count = 0


def request(state=BLANK, day=TODAY, today=TODAY, invalid=False, validate=False, **action):
    global count
    count += 1
    payload = dict(document=state, day=day, today=today, mode='validate' if validate else ('action' if action else 'view'))
    if action:
        payload['action'] = action
    output = subprocess.check_output(ENGINE, input=json.dumps(payload).encode(), timeout=15)
    response = json.loads(output)
    if invalid:
        assert set(response) == {'error'} and response['error'], (action, day, 'expected rejection')
        return
    assert 'error' not in response, (action, response.get('error'))
    if validate:
        assert set(response) == {'document'}
        return response['document']
    assert set(response) == ({'document', 'view'} if action else {'view'})
    view = response['view']
    assert view['day'] == day and view['today'] == today and len(view['week']) == 7
    assert [meal['slot'] for meal in view['meals']] == ['first', 'second']
    assert 'records' not in view and 'deductions' not in view
    return response.get('document', state), view


assert request(validate=True) == BLANK
assert request(EXAMPLE, validate=True) == EXAMPLE
request(dict(BLANK, schema=2), validate=True, invalid=True)
request(dict(BLANK, awayDays=[TODAY, TODAY]), validate=True, invalid=True)
request(day='2026-02-29', invalid=True)
request(day='2026-00-00', invalid=True)
request(today='2026-00-00', invalid=True)
request(type='notAnAction', invalid=True)
request(type='saveItem', name='黄瓜', grams=-1, invalid=True)
request(type='saveItem', name='黄瓜', grams=3.5, invalid=True)
request(type='saveItem', name='黄瓜', grams=100, id='invalid', invalid=True)
request(type='saveItem', name='酸奶', grams=100, invalid=True)
request(type='location', slot='first', location='bad', invalid=True)
for date in ('2026-05-10', '2026-05-12'):
    request(day=date, type='confirm', slot='first', invalid=True)
_, blank = request()
assert not blank['personal'] and 'targets' not in blank
assert not blank['snack']['choices'] and blank['catalog']
assert any('酸奶' in ingredient['name'] for ingredient in blank['catalog'])
assert not any(meal['confirmed'] for meal in blank['meals'])
print('PASS  document round trip, type limits, date bounds, catalog and baseline')

doc, view = request(EXAMPLE)
assert view['personal'] and view['targets']['calories'] == 1925
assert view['targets'] == view['dayTargets']
assert view['mealEstimate']['protein'] >= view['dayTargets']['proteinGrams']
assert not view['newStockStartsTomorrow']
assert not view['pantry'][-1]['eligible']
assert any(x['name'] == '全麦吐司' and x['grams'] == 100 for x in view['meals'][0]['foods'])
assert all(x['name'] != '可乐' for meal in view['meals'] for x in meal['foods'])
assert view['week'][2]['outCount'] == 1 and view['week'][4]['outCount'] == 2
doc, confirmed = request(doc, type='confirm', slot='first')
assert confirmed['newStockStartsTomorrow']
assert doc['pantry']['items'][0]['grams'] == 300
request(doc, type='confirm', slot='first', invalid=True)
request(doc, type='location', slot='first', location='out', invalid=True)
request(doc, type='ruofan', enabled=True, invalid=True)
doc, view = request(doc, type='saveItem', name='全麦面包', grams=400)
assert view['pantry'][0]['grams'] == 700 and view['pantry'][0]['deferred']
doc, view = request(doc, type='undo', slot='first')
assert view['pantry'][0]['grams'] == 800
doc, view = request(doc, type='saveItem', name='三文鱼', grams=250, id=view['pantry'][3]['id'])
assert view['pantry'][3]['grams'] == 250
doc, view = request(doc, type='used', id=view['pantry'][0]['id'])
assert view['pantry'][0]['grams'] == 0 and not view['pantry'][0]['eligible']
doc, view = request(doc, type='saveItem', name='全麦吐司', grams=400)
assert view['pantry'][0]['grams'] == 400 and view['pantry'][0]['deferred']
assert not any(x['name'] == '全麦吐司' for x in view['meals'][0]['foods'])
tomorrow = request(doc, day='2026-05-12')[1]
assert any(x['name'] == '全麦吐司' for x in tomorrow['meals'][0]['foods'])
doc, view = request(doc, type='defer', id=view['pantry'][0]['id'], enabled=False)
assert 'deferred' not in view['pantry'][0]
doc, view = request(doc, type='defer', id=view['pantry'][0]['id'], enabled=True)
assert view['pantry'][0]['deferred']
doc, view = request(doc, type='removeItem', id=view['pantry'][0]['id'])
assert len(view['pantry']) == len(EXAMPLE['pantry']['items']) - 1
print('PASS  profile, food exclusion, stock confirmation, restocking, deferral, undo')

doc, view = request(type='saveItem', name='黄瓜', grams=500)
doc, view = request(doc, type='confirm', slot='first')
request(doc, type='snack', id='黄瓜/stock', invalid=True)
doc, view = request(doc, type='confirm', slot='second')
assert doc['pantry']['records'][-1].get('snackBudget')
remaining = view['pantry'][0]['grams']
choices = view['snack']['choices']
assert choices[0]['id'] == '黄瓜/stock' and not choices[1]['stock']
request(doc, type='snack', id='unavailable', invalid=True)
doc, view = request(doc, type='snack', id=choices[0]['id'])
assert view['pantry'][0]['grams'] == remaining - 100
assert view['snack']['recorded']['stock'] and not view['snack']['choices']
request(doc, type='snack', id=choices[0]['id'], invalid=True)
doc, view = request(doc, type='undoSnack')
assert view['pantry'][0]['grams'] == remaining
doc, view = request(doc, type='snack', id=choices[1]['id'])
assert view['pantry'][0]['grams'] == remaining
assert request(doc, today='2026-05-12')[1]['snack']['recorded']
print('PASS  two-meal gate, budget, snack options, 100g deduction and undo, history')

doc, view = request(type='away', enabled=True, through='2026-05-14')
assert len(doc['awayDays']) == 4 and view['week'][3]['away'] and not view['week'][4]['away']
doc, view = request(doc, type='sick', enabled=True)
assert view['away'] and view['sick'] and view['workout']['kind'] == 'rest'
doc, view = request(doc, type='location', location='home', slot='second')
assert view['week'][0]['outCount'] == 1 and view['meals'][1].get('calories')
doc, view = request(doc, type='confirm', slot='first')
assert not view['newStockStartsTomorrow']
assert 'mealEstimate' not in view
doc, view = request(doc, type='away', enabled=False)
assert not view['away'] and view['meals'][0]['location'] == 'out'
assert TODAY not in doc['mealLocations']
request(type='away', enabled=True, through='2027-06-01', invalid=True)
request(type='away', enabled=True, through='2026-05-10', invalid=True)
doc, view = request(type='coffee', choice='latte', milk=250, makeUsual=True)
assert view['coffee']['choice'] == 'latte' and view['coffee']['usualMilk'] == 250
doc, view = request(doc, type='coffee', choice='americano')
assert view['coffee']['choice'] == 'americano'
doc, view = request(doc, type='coffee', choice='usual')
assert view['coffee']['choice'] == 'latte' and view['coffee']['milk'] == 250
request(type='coffee', choice='latte', milk=700, invalid=True)
doc, view = request(doc, type='ruofan', enabled=True)
assert view['meals'][0]['ruofan'] and '270' in view['shake']['preparation']
print('PASS  date range, travel, sick day, per-meal location, coffee, shake')

day = '2026-05-12'
base = dict(BLANK, forecasts={day: {'minimumTemperature': 15, 'predictsRain': True}}, forecastTime=time.time()-30)
doc, view = request(base, day=day)
assert view['workout']['indoor'] and view['workout']['forecast'] and not view['workout']['manual']
assert 'forecast' not in request(base, day=day, today='2026-05-13')[1]['workout']
assert not request(dict(base, forecastTime=time.time()-86400), day=day)[1]['workout']['indoor']
doc, view = request(doc, day=day, type='weather', rain=False, temperature=10)
assert view['workout']['kind'] == 'run' and not view['workout']['indoor']
doc, view = request(doc, day=day, type='weather', rain=False, temperature=9.9)
assert view['workout']['manual'] and view['workout']['kind'] in ('hiit', 'core', 'strength')
doc, view = request(doc, day=day, type='weather', rain=False)
assert view['workout']['indoor'] and view['workout']['forecast'] and not view['workout']['manual']
print('PASS  automatic forecast, stale data exclusion, manual override, 10°C cutoff')

doc, view = request(type='profile', profile=EXAMPLE['profile'])
assert view['profile'] == EXAMPLE['profile']
request(doc, type='profile', profile=dict(EXAMPLE['profile'], age=10), invalid=True)
doc, view = request(doc, type='clearProfile')
assert not view['personal'] and 'profile' not in doc
food = next(f for f in view['meals'][0]['foods'] if f['alternatives'])
request(doc, type='swap', slot='first', name=food['name'], replacement='可乐', invalid=True)
replacement = food['alternatives'][0]['name']
doc, view = request(doc, type='swap', slot='first', name=food['name'], replacement=replacement)
assert view['meals'][0]['customized'] and any(f['name'] == replacement for f in view['meals'][0]['foods'])
doc, view = request(doc, type='restore', slot='first')
assert not view['meals'][0]['customized'] and 'mealOverrides' not in doc['pantry']
print('PASS  profile settings, replacement, invalid choices and restore')

doc, view = request(EXAMPLE, type='confirm', slot='first')
doc, view = request(doc, type='confirm', slot='second')
targets = view['dayTargets']
meals = view['meals']
doc, view = request(doc, today='2026-05-12', type='clearProfile')
assert 'targets' not in view
assert view['dayTargets'] == targets and view['meals'] == meals
assert not view['snack']['choices'] and '没有记录加餐' in view['snack']['message']
request(doc, today='2026-05-12', type='undo', slot='first', invalid=True)
print('PASS  historical targets survive profile changes and new day rollover')
print('Verified', count, 'isolated engine requests')
