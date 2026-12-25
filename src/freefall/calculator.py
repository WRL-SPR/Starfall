"""Small, explicit Korean Calculator requests. No screen coordinates or global keys."""
import asyncio
import re
from .instant import InstantError

OPS = {'더하기': '+', '빼기': '-', '곱하기': '×', '나누기': '÷'}
NUM = r'(?:0|[1-9][0-9]{0,4}|[일이삼사오육칠팔구십백천]{1,7})'


def number(word):
    if word.isascii():
        return int(word)
    total, digit, previous = 0, 0, 10000
    for c in word:
        unit = {'십': 10, '백': 100, '천': 1000}.get(c)
        if unit:
            if unit >= previous:
                return None
            total += (digit or 1) * unit
            digit, previous = 0, unit
        elif digit:
            return None
        else:
            digit = ' 일이삼사오육칠팔구'.index(c)
    return total + digit


def parse(text):
    match = re.fullmatch(
        rf'계산기(?:앱)?(?:을|를)?(?:열어서|열고|에서|로)({NUM})(더하기|빼기|곱하기|나누기|[+×÷*/-])({NUM})'
        r'[을를]?(?:(?:계산|실행)(?:하고결과를?확인)?)?해(?:줘|주세요)[.!?]?',
        re.sub(r'[ ,]+', '', text.strip()) if not re.search(r'[0-9][ ,]+[0-9]', text) else '')
    if not match:
        return None
    x, op, y = match.groups()
    a, b = number(x), number(y)
    op = OPS.get(op, {'*': '×', '/': '÷'}.get(op, op))
    if a is None or b is None or (op == '÷' and (not b or a % b)):
        return None
    result = {'+': a+b, '-': a-b, '×': a*b, '÷': a//(b or 1)}[op]
    return str(a), op, str(b), str(result)


def controls(table):
    buttons, values = {}, []
    if not table or table.truncated:
        return {}, []
    for n, e in table.elements.items():
        if e.get('layer') or e.get('role') in ('AXSheet', 'AXDialog'):
            return {}, []
        if e['role'] == 'AXButton' and e.get('enabled') is not False:
            name = e.get('label') or e.get('title')
            buttons[name] = n if name not in buttons else None
        if e['role'] == 'AXStaticText' and e.get('value'):
            values.append(re.sub(r'[\s,]', '', e['value']).replace('−', '-'))
    return buttons, values


async def calculate(brain, request):
    a, op, b, result = parse(request)
    expression = a + op + b
    operator = next(k for k, v in OPS.items() if v == op)
    store = brain.elements

    async def wait(check, stage):
        try:
            async with asyncio.timeout(4):
                table = store.latest
                while True:
                    buttons, values = controls(table)
                    if buttons.get('등호') and buttons.get(operator) and values and check(values):
                        return table, buttons, values
                    table = await store.next_table(table)
        except TimeoutError:
            raise InstantError(f'계산기에서 {stage} 확인하지 못해 멈췄어요.') from None

    async def press(table, buttons, names):
        if not all(buttons.get(name) for name in names) or brain.interrupted.is_set():
            raise InstantError('계산기 버튼을 확인하지 못했거나 작업이 중지됐어요.')
        start = len(brain.timings)
        try:
            await brain.raw([f'press #{buttons[name]}' for name in names], pinned=table)
        except ValueError:
            raise InstantError('계산기 버튼이 바뀌어 멈췄어요.') from None
        actions = brain.timings[start:]
        if len(actions) != len(names) or any(t.extra.get('error') or t.extra.get('verdict') == 'deny' for t in actions):
            raise InstantError('계산기 버튼 입력이 완료되지 않았어요.')

    table, keys, values = await wait(bool, '표시창을')
    for _ in range(2):
        if values == ['0']:
            break
        await press(table, keys, ['모두 지우기' if keys.get('모두 지우기') else '지우기'])
        table, keys, values = await wait(lambda v: v != values, '초기화를')
    if values != ['0']:
        raise InstantError('계산기가 초기화되지 않았어요.')
    await press(table, keys, [*a, operator, *b])
    table, keys, _ = await wait(lambda v: v == [expression], '새 수식을')
    await press(table, keys, ['등호'])
    await wait(lambda v: sorted(v) == sorted([expression, result]), '최종 결과를')
    return f'{a} {op} {b} = {result}'
