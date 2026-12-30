"""Real refreshes in Firefox at phone width, independently of the worker pool."""
from statistics import mean

from browser import run_all
from mobile import TRACE, trip
from performance import enforce
from render import site, sync_playwright


def budget(name, trace):
    gaps = trace['gaps']
    # A missed 60 Hz refresh exceeds 30 ms. Bound the tail separately
    # so a stalled first tap cannot disappear into 120 smooth frames.
    enforce(name + ' worst gap', gaps, 60, fraction=1)
    enforce(name + ' p90', gaps, 25)
    enforce(name + ' mean', [mean(gaps)], 21)
    assert trace['poses'] >= {'launch': 60, 'pick': 5}.get(name, 14), (name, trace)
    if name != 'pick':
        assert trace['firstChange'] in (1,2) and trace['motion'] is not None, (name, trace)
        enforce(name + ' movement', [trace['motion']], 80)


def controls():
    good = dict(gaps=[17]*29, poses=27, firstChange=1, motion=17)
    budget('open', good)
    for change in [dict(gaps=[17]*i+[61]+[17]*(28-i)) for i in (0,14,28)] + [
            dict(gaps=[33]*3+[17]*26), dict(gaps=[22]*29), dict(poses=1), dict(firstChange=3)]:
        try:
            budget('open', {**good, **change})
        except AssertionError:
            continue
        raise AssertionError(('Firefox accepted a stalled opening', change))


def visit(pw, url, mode):
    # Firefox doesn't implement Playwright's is_mobile emulation. Keep
    # its own UA and run the responsive layout with real touch support.
    with pw.firefox.launch() as browser:
        page = browser.new_page(viewport=dict(width=390, height=664), device_scale_factor=2,
                                has_touch=True, reduced_motion='no-preference')
        errors = []
        page.on('pageerror', lambda e: errors.append(str(e)))
        page.goto(url + '#frontier=' + mode)
        page.locator('.begin').wait_for()
        page.evaluate('document.fonts.ready')

        def sample(name, selector):
            trace = page.evaluate(TRACE, selector)
            gaps = trace['gaps']
            print(f"Firefox {mode} {name} frames={len(gaps)} poses={trace['poses']} "
                  f"first={gaps[0]}ms peak={max(gaps)}ms mean={mean(gaps):.1f}ms "
                  f"gaps={gaps}", flush=True)
            return trace

        actions = trip(sample, cold=False)
        assert not errors, errors
        assert page.locator('#destinations [aria-current=true]').get_attribute('data-stop') == '2'
        assert page.locator('.position').get_attribute('aria-expanded') == 'false'
        run_all(actions, lambda name: budget(name, actions[name]))


if __name__ == '__main__':
    controls()
    with site() as url, sync_playwright() as pw:
        run_all(('mondrian', 'bifrost'), lambda mode: visit(pw, url, mode))
    print('Firefox motion budgets passed', flush=True)
