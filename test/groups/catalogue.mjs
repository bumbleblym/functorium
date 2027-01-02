import { catalogue, operationsOf, slices } from '../../dist/data.js'
import { initialPoint, charts as coordinates } from '../../dist/space.js'
import { prose } from '../../dist/markup.js'
import { publication } from '../public-reference.mjs'
import assert from 'node:assert/strict'
import { isDeepStrictEqual } from 'node:util'
import { ordered, freshDocument } from '../checks.mjs'
import { loadCube } from '../playwright.mjs'
import { setMotion } from '../drawing.mjs'

const data = publication()

function only(values) {
  assert.equal(values.length, 1)
  return values[0]
}
async function inspectorBook(page, published, owners) {
  // Keep the observations and claims from this live document. Transfer
  // plain JSON once instead of serialising every object and property
  // through the driver, including unused trials of unrelated classes.
  const book = JSON.parse(
    await page.evaluate(async (owners) => {
      const {
        claims,
        observations,
        statements,
        contexts,
        articles,
        modules,
        works,
        quotations,
        trials,
        shapeTrials,
      } = (await import('./data.js')).catalogue.lawBook
      const selected = (law) => owners.includes(law.lawOwner.class)
      return JSON.stringify({
        claims,
        observations,
        statements,
        contexts,
        articles,
        modules,
        works,
        quotations,
        trials: trials.filter(([law]) => selected(law)),
        shapeTrials: shapeTrials.filter((t) => selected(t.law)),
      })
    }, owners),
  )
  // A missing trial must not disappear from both the expected and the
  // displayed list. Compare the complete selection to the download.
  ordered(
    book.trials,
    published.trials.filter((row) => owners.includes(row[0].lawOwner.class)),
  )
  ordered(
    book.shapeTrials,
    published.shapeTrials.filter((row) => owners.includes(row.law.lawOwner.class)),
  )
  return book
}

async function checkAtlas({ newPage }, root) {
  // Each use of a transformation premise should unfold the complete law set.
  const traversals = ['Traversable1', 'Traversable'].map((cls) => {
    const block = catalogue.lawBook.blocks.filter((b) => b.owner.class === cls)
    const uses = block
      .flatMap((b) => b.definitions.flatMap((law) => law.premises))
      .filter((p) => p.kind === 'transformation')
      .map((p) => p.contents[0])
    const key = only([...new Set(uses)])
    const laws = catalogue.lawSets.find((set) => set.id === key).conditions
    assert(laws.length > 0)
    return [cls, key, laws.length, uses.length]
  })

  assert(
    data.lawBook.facts.readings
      .filter((r) => Object.hasOwn(r, 'document'))
      .some((r) => r.document.documentId === 'comonad-45'),
  )
  const page = await newPage({ reducedMotion: 'reduce' })
  for (const [width, height] of [
    [320, 568],
    [1280, 860],
  ]) {
    // Share only the static assets. Start both sizes in fresh documents
    // and exercise both real reloads and the subsequent hash navigation.
    const url = root + `?atlas=${width}`
    await page.setViewportSize({ width, height })
    await freshDocument(page, url)
    await page.locator('#vertices .chosen').waitFor()
    await page.locator('#toOrion').click()
    assert(page.url().endsWith('#orion=functor'), JSON.stringify(page.url()))
    assert(!(await page.locator('#explore.drawer,.node[aria-pressed=true],.node.provider').count()))
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'Class hierarchy')
    await page.locator('#resumeOperation').click()
    assert(page.url().includes('op=') && !page.url().includes('selected='))
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'zip')
    assert(!(await page.locator('#details .provisions,#nodes [aria-pressed=true]').count()))
    assert((await page.locator('#details .shapeNote').textContent()).includes('type isomorphism'))
    assert(
      await page.locator('#details .methodList').evaluate((list) => {
        const names = [...list.querySelectorAll(':scope > li > code')].map(
          (el) => el.firstChild.textContent.split('.')[0],
        )
        return names.length > 1 && names.length === new Set(names).size && !list.querySelector('details[open]')
      }),
    )
    const slots = page.locator('#details [data-bag]').first()
    await slots.locator('summary').first().click()
    await slots.locator('[data-parallel=First]').selectOption('MonadZip.mzip')
    await slots.locator('[data-parallel=Second]').selectOption('Apply.liftF2')
    assert((await slots.innerText()).includes('Agreement with Apply pairing'))
    assert(
      (await slots.innerText()).includes('mzip gives the minimum of the input lengths') &&
        (await slots.innerText()).includes('liftF2 gives the product of the input lengths'),
    )
    for (const [family, inside, outside] of [
      ['logical', 'Zip.zip', 'Apply.liftF2'],
      ['arithmetic', 'Apply.liftF2', 'Zip.zip'],
    ]) {
      await slots.locator('[data-parallel=family]').selectOption(family)
      const choices = await slots.locator('[data-parallel=First] option').allTextContents()
      assert(choices.some((v) => v.includes(inside)) && !choices.some((v) => v.includes(outside)))
    }
    await slots.locator('summary').first().click()
    const more = page.locator('#details .moreMethods').first()
    assert(!(await more.locator('code').first().isVisible()))
    await more.locator('summary').click()
    assert(await more.locator('code').first().isVisible())
    await more.locator('summary').click()
    assert(!(await more.locator('code').first().isVisible()))
    if (width <= 780) {
      await page.keyboard.press('Escape')
    }
    await page.locator('#clear').click()
    assert(!page.url().includes('op=') && !(await page.locator('.node.provider').count()))
    await page.locator('#resumeOperation').click()
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'zip')
    await page.locator('#details .providerLinks [data-go="Apply"]').click()
    assert(page.url().includes('selected=Apply') && !page.url().includes('op='))
    await page.reload()
    await page.locator('#details .provision.lit').first().waitFor()
    assert(!(await page.locator('#slice').isVisible()))
    assert.deepEqual(await page.locator('.wire.dep[data-a="Functor"][data-b="Apply"]').count(), 1)
    await page.locator('#toOperations').click()
    const pairing = initialPoint.id
    const choice = coordinates.operational.flip(initialPoint, 0).id
    const active = operationsOf('Apply')
    const charts = [...slices.values()].map(({ id, name, rows }) => ({
      id,
      name,
      rows: rows?.map((r) => [r.operation, active.has(r.operation)]),
    }))
    ordered(
      await page.locator('#slice option').evaluateAll((els) => els.map((o) => [o.value, o.textContent])),
      charts.map((c) => [c.id, c.name]),
    )
    const names = Object.fromEntries(charts.map((c) => [c.id, c.name]))

    async function checkPicker(chart) {
      const cube = chart === 'cube'
      const name = names[chart]
      const host = cube ? '.spaceToolbar' : '.chartHeading'
      assert(await page.locator(host + ' .chartPill #slice').isVisible())
      assert.notDeepEqual(await page.locator('#sliceName').isVisible(), cube)
      assert.deepEqual(await page.getByRole('combobox', { name: 'Atlas chart' }).count(), 1)
      assert.deepEqual(
        await page.getByRole('group', { name: 'Projection', exact: true }).count(),
        Math.trunc(cube),
      )
      assert(
        await page.evaluate((name) => {
          if (
            document.querySelectorAll('#slice').length !== 1 ||
            document.querySelectorAll('#sliceName').length !== 1
          )
            return false
          const select = document.querySelector('#slice')
          if (
            document.querySelector('.top #slice') ||
            document.querySelector('#sliceName').textContent !== name
          )
            return false
          const label = select.parentNode,
            pill = label.parentNode
          const rect = (el) => el.getBoundingClientRect()
          const box = rect(select),
            [icon, caret] = [...label.querySelectorAll('svg')].map(rect)
          const group = document.querySelector('#projectionPicker')
          const frame = rect(pill),
            tools = rect(pill.closest('.spaceToolbar,.chartHeading'))
          return (
            label.title === 'Atlas chart · ' + select.selectedOptions[0].textContent &&
            pill.getAnimations().length === 0 &&
            pill.textContent.trim() === select.textContent.trim() &&
            box.width >= 44 &&
            box.height >= 36 &&
            box.left <= icon.left &&
            box.top <= icon.top &&
            icon.bottom <= box.bottom &&
            icon.width > 0 &&
            icon.right <= caret.left &&
            caret.width > 0 &&
            caret.right <= box.right &&
            Math.abs(frame.left - tools.left) < 1 &&
            Math.abs(frame.left - box.left) <= 1 &&
            (group.hidden
              ? !rect(group).width && frame.right - box.right <= 1
              : rect(group).left === box.right &&
                rect(group).right <= frame.right &&
                group.querySelectorAll('button[aria-pressed=true]').length === 1) &&
            [box.left + 3, box.right - 3].every((x) => document.elementFromPoint(x, box.top + 18) === select) &&
            frame.right <= innerWidth
          )
        }, name),
        JSON.stringify([name, width]),
      )
    }

    async function checkApply(point) {
      await checkPicker('cube')
      assert(
        await page.evaluate(
          ([point, pairing, choice]) => {
            const provided = (value) =>
              document.querySelectorAll(`#vertices .provided[data-point="${value}"]`).length
            const chosen = document.querySelectorAll('#vertices .chosen')
            return (
              chosen.length === 1 &&
              chosen[0].dataset.point === point &&
              provided(pairing) === 1 &&
              provided(choice) === 0
            )
          },
          [point, pairing, choice],
        ),
      )
      assert(page.url().includes('selected=Apply'))
    }

    await checkApply(pairing)
    const signatureText = await page.locator('#study .signature').first().textContent()
    for (const text of ['Zip.zip', 'MonadZip.mzip', 'disagree on lists']) {
      assert(signatureText.includes(text), JSON.stringify(text))
    }
    await page.locator('#selectors [data-axis="0"][data-value="Sum"]').click()
    await checkApply(choice)
    await page.reload()
    await page.locator('#vertices .chosen').waitFor()
    await checkApply(choice)
    await page.locator('#selectors [data-axis="0"][data-value="Product"]').click()
    await checkApply(pairing)
    // The same native picker must work both ways without losing class focus.
    await page.getByRole('button', { name: 'Nested cubes', exact: true }).click()
    await page.locator('#slice').focus()
    await page.locator('#slice').selectOption('composition')
    await checkPicker('composition')
    assert(await page.locator('#slice').evaluate((el) => el === document.activeElement))
    await page.locator('#slice').selectOption('cube')
    await checkApply(pairing)
    assert(await page.locator('#slice').evaluate((el) => el === document.activeElement))
    assert.deepEqual(await page.locator('[data-projection=nested]').getAttribute('aria-pressed'), 'true')
    await page.getByRole('button', { name: 'Single cube', exact: true }).click()
    await page.locator('#slice').focus()
    await setMotion(page, false)
    // Scrub the real animations, independent of frame rate on a busy runner.
    assert(
      await page.evaluate(async () => {
        const select = document.querySelector('#slice'),
          pill = select.closest('.chartPill')
        for (const value of ['composition', 'cube']) {
          const before = pill.getBoundingClientRect()
          select.value = value
          select.dispatchEvent(new Event('change'))
          const [animation] = pill.getAnimations()
          if (!animation) return false
          animation.pause()
          animation.currentTime = animation.effect.getTiming().duration / 2
          const mid = pill.getBoundingClientRect()
          animation.finish()
          const end = pill.getBoundingClientRect()
          if (
            !(Math.min(before.width, end.width) < mid.width && mid.width < Math.max(before.width, end.width)) ||
            end.width > before.width !== (value === 'cube') ||
            document.activeElement !== select
          )
            return false
          await new Promise((resolve) => requestAnimationFrame(resolve))
        }
        return true
      }),
    )
    await setMotion(page, true)
    await checkApply(pairing)
    // Leave the pairing table open for the interaction below.
    const tables = charts.filter((c) => c.rows != null)
    let name
    for (const chart of tables.toSorted((a, b) => Number(a.id === 'closed') - Number(b.id === 'closed'))) {
      name = chart.id
      await page.locator('#slice').selectOption(name)
      await checkPicker(name)
      assert(
        page.url().includes('selected=Apply') && page.url().includes(`slice=${name}`),
        JSON.stringify(page.url()),
      )
      const [rows, fits, headings] = await page
        .locator('#tableView')
        .evaluate((el) => [
          [...el.querySelectorAll('tbody tr')].map((tr) => [
            tr.dataset.row,
            tr.getAttribute('aria-selected') === 'true',
          ]),
          el.scrollWidth <= el.clientWidth + 1,
          [...el.querySelectorAll('thead th')].map((th) => th.textContent),
        ])
      ordered(rows, chart.rows)
      assert(
        fits &&
          isDeepStrictEqual(new Set(headings).size, headings.length) &&
          headings.length === 4 &&
          headings.every(Boolean),
        JSON.stringify([name, headings]),
      )
    }
    await page.locator('tbody [data-operation]').first().click()
    assert((await page.locator('#tableView .operationFocus').textContent()).includes('disagree on lists'))
    await page.locator('#tableView [data-inspect]').click()
    assert((await page.locator('#details .operationFocus').textContent()).includes('disagree on lists'))
    for (const cls of ['Apply', 'Zip', 'Applicative']) {
      assert.deepEqual(await page.locator(`#nodes .provider[data-slot="${cls}"]`).count(), 1)
    }
    assert(!(await page.locator('#nodes .provider[data-slot="Alt"]').count()))
    assert(await page.locator('#details .providerLinks [data-go="MonadZip"]').isVisible())
    await page.locator('#searchBtn').click()
    await page.locator('#q').fill('mfix')
    await page.locator('#matches .result').filter({ hasText: 'Operation · Orion' }).first().click()
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'mfix')
    assert(await page.locator('#details .providerLinks [data-go="MonadFix"]').isVisible())
    assert(!(await page.locator('#details .places [data-slice]').count()))
    await page.reload()
    await page.locator('#details .operationFocus').waitFor()
    assert.deepEqual(await page.locator('#nodes .provider[data-slot="MonadFix"]').count(), 1)
    await page.locator('#details .providerLinks [data-go="MonadFix"]').click()
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'MonadFix')
    assert.deepEqual(await page.locator('#details .provision.lit [data-operation]').textContent(), 'mfix')
    const book = await inspectorBook(
      page,
      data.lawBook,
      traversals.map(([cls]) => cls),
    )
    const claims = book.claims
    const equality = ' ≡ '
    const obligations = claims
      .filter((d) => d.kind === 'written' && d.contents[1].kind === 'required')
      .map((d) => d.contents[0])
    const observations = book.observations.map((t) => ({ ...t, law: t.subject ?? t.law }))
    const violations = observations.filter(
      (t) => !isDeepStrictEqual(t.left, t.right) && obligations.some((v) => isDeepStrictEqual(v, t.law)),
    )
    const denials = claims
      .filter((d) => d.kind === 'written' && d.contents[1].kind === 'denial')
      .map((d) => d.contents[1].contents[0])
    const backing = Object.fromEntries(
      (book.statements ?? []).flatMap((s) =>
        s.conclusions.filter((d) => d.kind === 'supports').map((d) => [d.contents[0], s.rationale]),
      ),
    )
    const quotes = observations.filter((t) => denials.some((v) => isDeepStrictEqual(v, t.support)))
    assert(
      violations.every((t) =>
        data.lawAssessment.some(
          ([r, , broken]) =>
            isDeepStrictEqual(r, t.law) && broken.some((head) => isDeepStrictEqual(head, t.instance)),
        ),
      ),
    )
    assert(violations.length && quotes.length)
    function ownerOf(ref) {
      const key = only(Object.values(ref.lawOwner))
      return key
    }

    async function ownerPage(key, family = 'functor') {
      const slot = Object.hasOwn(data.atlas.parallel.slots, key)
      await page.goto(url + '#orion=' + family + '&selected=' + key + (slot ? '&layer=proposed' : ''))
      // Same-document goto can resolve while the previous owner's
      // blockquote is still attached. Wait for the inspector identity
      // independently of the passage the assertion is about to read.
      const label = (slot ? 'Proposal for ' : 'Details for ') + key
      await page.getByRole('region', { name: label, exact: true }).waitFor({ state: 'attached' })
      return slot
    }

    const equations = {
      Foldable: ['Right fold via list', 'List.foldr f z . toList'],
      Divisible: ['Right identity on the diagonal', 'divide delta m conquer' + equality + 'm'],
    }
    const visits = quotes
      .concat(violations)
      .map((t) => ownerOf(t.law))
      .concat(Object.keys(equations))
    let label, law, row
    for (const cls of new Set(visits)) {
      const slot = await ownerPage(cls)
      const body = page.locator('#details [data-section=laws]')
      if (!(await body.evaluate((el) => el.open))) {
        await body.locator(':scope > summary').click()
      }
      assert(await body.evaluate((el) => el.scrollWidth <= el.clientWidth + 1))
      if (Object.hasOwn(equations, cls)) {
        let needle
        ;[law, needle] = equations[cls]
        const block = body.locator('.law').filter({ has: page.locator(`.verdict[data-assessment="${law}"]`) })
        assert((await block.innerText()).includes(needle), JSON.stringify([cls, law]))
      }
      for (const t of quotes.concat(violations)) {
        if (!isDeepStrictEqual(ownerOf(t.law), cls)) {
          continue
        }
        law = t.law.lawName
        const verdict = body.locator(`.verdict[data-assessment="${law}"]`)
        // Several examples can have the same law AND instance.
        // Read the one backed by this statement, without borrowing text from another row.
        row = verdict.locator(`li[data-support=${JSON.stringify(t.support)}]`)
        assert((await row.count()) === 1 && (await row.isVisible()), JSON.stringify([cls, law, t.support]))
        const observed = await row.innerText()
        assert(observed.includes(t.left) && observed.includes(t.right), JSON.stringify([t.support, observed]))
        if (quotes.includes(t)) {
          continue
        }
        const context = slot ? Object.fromEntries(book.contexts)[cls] : cls
        name = only(
          data.concepts[context].instances
            .filter((i) => isDeepStrictEqual(i.key, t.instance))
            .map((i) => i.type),
        )
        if (['ComonadApply', 'Key.Zip'].includes(cls)) {
          label = cls === 'ComonadApply' ? 'Reported and reproduced' : 'Found but unreported'
          assert((await verdict.locator('.reports li').filter({ hasText: name }).innerText()).includes(label))
        }
        if (slot) {
          assert(!(await page.locator('#details .instance').count()))
          const failed = verdict.locator('[data-finding="Falsified"]').filter({ hasText: name })
          assert((await failed.count()) === 1 && (await failed.innerText()).includes('Fails'))
        } else {
          const failed = page.locator('#details .instance').filter({ hasText: name })
          assert(
            (await failed.textContent()).includes('This instance breaks ' + law.replaceAll(' · ', ' — ') + '.'),
          )
        }
        assert(
          observed.includes('Law violation') && observed.includes(backing[t.support]),
          JSON.stringify([t.support, observed]),
        )
        if (t.scope.kind === 'genericProbe') {
          assert(observed.includes('The generic test gives the verdict “Refuted instance”.'))
        }
        assert((await verdict.locator('.tested').innerText()).includes('Bounded search'))
      }
    }
    // Exercise a refuted conjecture with an independent finite success.
    const [mixed, , , , heads] = data.lawAssessment.find(
      ([, rule, , , heads]) =>
        rule === 'Conjecture' &&
        ['Passed', 'Falsified'].every((finding) => heads.some(([, , result]) => result === finding)),
    )
    const owner = ownerOf(mixed)
    const context = (await ownerPage(owner)) ? Object.fromEntries(book.contexts)[owner] : owner
    const body = page.locator('#details [data-section=laws]')
    if (!(await body.evaluate((el) => el.open))) {
      await body.locator(':scope > summary').click()
    }
    const verdict = body.locator('.verdict[data-assessment="' + mixed.lawName + '"]')
    assert.deepEqual(await verdict.getAttribute('data-verdict'), 'Conjecture')
    assert(!(await verdict.evaluate((el) => el.firstChild.textContent)).includes('Checked'))
    for (const [head, level, finding] of heads) {
      label = only(
        data.concepts[context].instances.filter((i) => isDeepStrictEqual(i.key, head)).map((i) => i.type),
      )
      row = verdict.locator('.carrierResults [data-finding="' + finding + '"]').filter({ hasText: label })
      assert(
        (await row.count()) === 1 && (await row.innerText()).includes(finding === 'Passed' ? level : 'Fails'),
      )
    }
    // A closed verdict carries links only. Opening the panel resolves
    // each passage once and keeps the address clear of the preceding date.
    const disclosure = verdict.locator('.carrierResults details.judgements').first()
    const refs = await disclosure.evaluate((d) => JSON.parse(d.dataset.judgements))
    assert(refs.length && !(await disclosure.locator('blockquote').count()))
    await disclosure.evaluate((d) => (d.open = true))
    await disclosure.locator('blockquote').first().waitFor()
    assert.deepEqual(
      await disclosure
        .locator('small')
        .evaluateAll((xs) => xs.map((x) => [x.querySelector('code').textContent, getComputedStyle(x).display])),
      refs.map(([a]) => [a, 'block']),
    )
    await disclosure.evaluate((d) => (d.open = false))
    for (const t of observations) {
      if (isDeepStrictEqual(t.law, mixed) && Object.hasOwn(t.scope, 'evaluatedInputs')) {
        const ending = Math.trunc(t.right) === 1 ? 'comparison agrees' : 'comparisons agree'
        assert((await verdict.textContent()).includes(`${t.left} of ${t.right} ${ending}`))
      }
    }
    assert(await body.evaluate((el) => el.scrollWidth <= el.clientWidth + 1))
    let laws
    for (const [cls, key, count, occurrences] of traversals) {
      await ownerPage(cls)
      laws = page.locator('#details [data-section=laws]')
      if (!(await laws.evaluate((el) => el.open))) {
        await laws.locator(':scope > summary').click()
      }
      assert(await laws.locator('aside.lawSource > blockquote').isVisible())
      assert(
        (await laws.locator('.lawSource b').innerText()).includes(
          cls === 'Traversable1' ? 'No explicit laws' : 'Explicit laws',
        ),
      )
      assert((await laws.locator('.lawSource cite').innerText()).startsWith('Haddock · '))
      let anchors
      if (cls === 'Traversable') {
        assert(await laws.locator('.lawSource cite a').isVisible())
        if (data.lawBook) {
          anchors = book.modules.flatMap(([, mod]) =>
            mod.sections
              .filter(([, ps]) =>
                ps.some(([, ids]) =>
                  ids.some((i) => {
                    const d = claims[i]
                    return (
                      d.kind === 'written' &&
                      d.contents[0].lawOwner.class === cls &&
                      d.contents[0].lawName === book.articles[cls][1].contents
                    )
                  }),
                ),
              )
              .map(([anchor]) => anchor),
          )
          assert(
            anchors.length &&
              (await laws.locator('.lawSource cite a').getAttribute('href')).endsWith('#' + anchors[0]),
          )
        }
      }
      const badges = await laws.locator('.law h4 small').allTextContents()
      assert(badges.filter((label) => label.endsWith(' (coherence)')).length >= 2)
      // Transformation definitions belong to the term. The verdict
      // also has disclosures for per-instance trials and examples.
      const definitions = laws.locator('.law > details')
      const trials = Object.fromEntries(
        book.trials
          .filter(([r, heads]) => isDeepStrictEqual(r.lawOwner.class, cls))
          .map(([r, heads]) => [r.lawName, heads]),
      )
      let section
      for (const [lawName, heads] of Object.entries(trials)) {
        const domains = book.shapeTrials.filter(
          (t) => isDeepStrictEqual(t.law.lawOwner.class, cls) && isDeepStrictEqual(t.law.lawName, lawName),
        )
        section = laws.locator('.verdict[data-assessment="' + lawName + '"]')
        assert(!(await section.getByText('No difference found in samples', { exact: false }).count()))
        const lines = section
          .locator('details')
          .filter({ hasText: 'Counts, shapes and position maps' })
          .locator('li')
        assert.deepEqual(await lines.count(), domains.length)
        const rendered = await lines.allTextContents()
        for (const [t, line] of domains.map((x, i) => [x, rendered[i]])) {
          const region = t.domain
          let extent = region.bound
          if (Number.isInteger(extent)) {
            extent = (extent === 1 ? '' : 'all ') + prose.count(extent, 'shape')
          }
          assert(line.startsWith(`For ${region.carrier} the test covers ${extent}`), JSON.stringify(line))
          assert(
            line.includes(
              'Each input has at most ' + prose.count(region.positionLimit, 'input position') + '.',
            ),
            JSON.stringify(line),
          )
          const expected = t.failure
            ? 'The test found a difference in ' + t.difference + ' across '
            : 'The results agree in '
          assert(line.includes(expected + prose.count(t.cases, 'case') + '.'), JSON.stringify(line))
        }
        for (const [head, n] of heads) {
          assert(
            domains
              .map((x, i) => [x, rendered[i]])
              .some(
                ([t, line]) =>
                  isDeepStrictEqual(t.head, head) &&
                  line.includes('includes ' + prose.count(n, 'sampled input') + '.'),
              ),
          )
        }
      }
      assert.deepEqual(await definitions.count(), occurrences)
      for (const definition of await definitions.all()) {
        assert.deepEqual(await definition.locator('summary').textContent(), key)
        await definition.locator('summary').click()
        assert.deepEqual(await definition.locator('pre:visible').count(), count)
        assert((await definition.locator('pre [data-ref=method]').count()) >= count)
      }
      const audit = laws.locator('.readings')
      await audit.locator(':scope > summary').click()
      if (cls === 'Traversable') {
        assert(badges.filter((value) => value === 'Documented').length >= 2)
        section = audit.locator('details').filter({ hasText: 'Data.Traversable · ' + anchors[0] })
        await section.locator('summary').click()
        assert((await section.innerText()).includes('t . sequenceA' + equality + 'sequenceA . fmap t'))
        const related = audit.locator('details').filter({ hasText: 'Data.Traversable · See also' })
        await related.locator('summary').click()
        const title = 'An Investigation of the Laws of Traversals'
        const link = related.getByRole('link', { name: title })
        const pin = book.works.filter((d) => isDeepStrictEqual(d.citation.title, title)).map((d) => d.pin)[0]
        const edition = pin.contents[0]
        assert.deepEqual(await link.getAttribute('href'), 'https://arxiv.org/abs/' + edition)
        assert((await link.innerText()).includes('Definition 3.3'))
        assert((await link.textContent()).includes('Mauro Jaskelioff & Ondrej Rypacek (2012)'))
        const paper = audit.locator('details').filter({ hasText: '(2012) · Page 45' })
        await paper.locator('summary').click()
        assert.deepEqual(await paper.getByRole('link').getAttribute('href'), 'https://arxiv.org/abs/' + edition)
        for (const quote of await paper.locator('blockquote').all()) {
          assert.deepEqual(
            await quote.locator('xpath=preceding-sibling::*[1]/a').getAttribute('href'),
            'https://arxiv.org/abs/' + edition,
          )
        }
        const paperText = await paper.innerText()
        assert.deepEqual(paperText.split('section 2.4').length - 1, 3)
        for (const law of ['Naturality', 'Identity', 'Composition']) {
          assert(paperText.includes('Traversable — ' + law))
        }
      } else {
        await audit.locator('details').first().locator('summary').click()
        assert((await audit.innerText()).includes('No law stated here.'))
      }
      assert(await laws.evaluate((el) => el.scrollWidth <= el.clientWidth + 1))
    }
    await ownerPage('Strong', 'profunctor')
    await laws.locator('.readings > summary').click()
    const instance = laws
      .locator('.readings details')
      .filter({ hasText: '· Strong (WrappedArrow p) · Instance' })
    await instance.locator('summary').click()
    assert((await instance.innerText()).includes('Hierarchy proposal'))
    assert(
      (await instance.locator('a').getAttribute('href')).includes(
        '/docs/src/Data.Profunctor.Strong.html#line-',
      ),
    )
    await ownerPage('Witherable')
    let audit = laws.locator('.readings')
    await audit.locator(':scope > summary').click()
    const links = audit.locator('a[href$="/Laws.md"], a[href$="/Properties.md"]')
    await links.first().waitFor({ state: 'attached' })
    assert.deepEqual(await links.count(), 2)
    assert(
      (
        await Promise.all(
          (await links.all()).map(async (a) =>
            new RegExp('/blob/[0-9a-f]{40}/').test(await a.getAttribute('href')),
          ),
        )
      ).every(Boolean),
    )
    await ownerPage('Arrow')
    const identity = page.locator('#details .law pre').filter({ hasText: 'arr id' + equality + 'id' })
    // A same-document goto can finish before hashchange renders
    // the new inspector. all_text_contents snapshots without waiting.
    await identity.waitFor({ state: 'attached' })
    assert.deepEqual(await identity.locator('[data-ref=builtin]').allTextContents(), ['id'])
    assert.deepEqual(await identity.locator('[data-ref=method]').allTextContents(), ['arr', 'id'])
    assert.deepEqual(await identity.locator('[title="Category.id"]').count(), 1)
    assert(
      (await laws.locator('aside.lawSource blockquote').textContent()).includes('assoc ((a,b),c) = (a,(b,c))'),
    )
    const excerpts = laws.locator('aside.lawSource blockquote a')
    assert(
      (await excerpts.count()) &&
        (
          await Promise.all(
            (await excerpts.all()).map(async (a) => (await a.getAttribute('href')).includes('/docs/src/')),
          )
        ).every(Boolean),
    )
    const text = identity.locator('..')
    const button = text.locator('button.seeQuote')
    // Scrolling can move a term under the pointer before the
    // intended hover. Start outside it and verify a closed popup
    // after the focus or scroll has reached the compositor.
    await page.mouse.move(0, 0)
    await identity.scrollIntoViewIfNeeded()
    if (width <= 400) {
      await button.focus()
    }
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    const popup = text.locator('.lawQuote')
    assert(!(await popup.count()) && (await button.getAttribute('aria-expanded')) === 'false')
    if (width > 400) {
      await identity.hover()
    } else {
      await button.press('Enter')
    }
    await popup.waitFor()
    assert.deepEqual(await button.getAttribute('aria-expanded'), 'true')
    const rect = await popup.boundingBox()
    assert(0 <= rect.x && rect.x <= width - rect.width && 0 <= rect.y && rect.y <= height - rect.height)
    const ref = popup.locator('a').first()
    await ref.hover()
    assert(await popup.isVisible())
    assert(new RegExp('/package/[^/]+/docs/src/[^/]+[.]html#line-[1-9]').test(await ref.getAttribute('href')))
    const quote = await popup.locator('blockquote').first().textContent()
    assert(book.quotations.includes(quote))
    assert.deepEqual(decodeURIComponent((await ref.getAttribute('href')).split(':~:text=')[1]), quote)
    await page.keyboard.press('Escape')
    assert(!(await popup.count()))
    assert(page.url().includes('selected=Arrow'))
    await ownerPage('Traversable')
    const multiple = laws.locator('.lawText[data-law="Naturality"]')
    // As for the first popover, let keyboard focus scroll the new
    // anchor into view before opening a panel that dismisses on scroll.
    await multiple.locator('.seeQuote').focus()
    await page.evaluate('new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)))')
    await multiple.locator('.seeQuote').press('Enter')
    const sources = multiple.locator('.lawQuote')
    await sources.waitFor()
    assert((await sources.locator('blockquote').count()) >= 2)
    assert.deepEqual(await sources.locator('a[href^="https://arxiv.org/abs/"]').count(), 1)
    await page.keyboard.press('Escape')
    await ownerPage('Monad')
    assert(
      (await laws.locator('aside.lawSource blockquote').textContent()).includes("'pure' and ('<*>') satisfy"),
    )
    audit = laws.locator('.readings')
    assert(!(await audit.locator('blockquote').count()))
    await audit.locator(':scope > summary').press('Enter')
    const reference = audit.locator('details').filter({ hasText: 'See Applicative.' })
    await reference.locator('summary').click()
    assert((await reference.innerText()).includes('satisfy the applicative functor laws'))
    assert(await laws.evaluate((el) => el.scrollWidth <= el.clientWidth + 1))
    assert(await page.evaluate('!localStorage.length && !sessionStorage.length'))
  }
  await page.close()
}

async function checkCatalogue({ newPage }, url) {
  // Keep the shell and navigation stable across subjects, including long names.
  const page = await newPage({ reducedMotion: 'reduce' })
  for (const [w, h, theme] of [
    [320, 568, 'dark'],
    [844, 390, 'light'],
    [1362, 900, 'light'],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await page.emulateMedia({ colorScheme: theme })
    // A recent index can revalidate as HTTP 304 in WebKit. Keep the
    // first root navigation and require a fresh 2xx document at every size.
    await loadCube(page, page.url() === 'about:blank' ? url : new URL(`?catalogue=${w}x${h}`, url).href)
    async function chrome() {
      return await page.evaluate(() =>
        ['.top', '.brand', 'nav', '#searchBtn'].map((s) => {
          const e = document.querySelector(s),
            r = e.getBoundingClientRect(),
            c = getComputedStyle(e)
          return [r.left, r.top, r.width, r.height, c.fontSize, c.backgroundColor]
        }),
      )
    }
    const shell = await chrome()
    for (const target of ['Orion', 'Gemini', 'Operations']) {
      await page.locator('#to' + target).click()
      assert.deepEqual(shell, await chrome(), JSON.stringify([w, h, target]))
      assert(
        await page.locator('main:not([hidden])').evaluate((el) => el.scrollWidth <= el.clientWidth + 1),
        JSON.stringify([w, target]),
      )
    }
    await page.locator('#searchBtn').click()
    const field = page.locator('#q')
    await field.fill('Traversable')
    await field.press('ArrowDown')
    const active = page.locator('#matches [aria-selected="true"]')
    assert.deepEqual(await field.getAttribute('aria-activedescendant'), await active.getAttribute('id'))
    await field.fill('Traversable1')
    await field.press('Enter')
    assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'Traversable1')
    assert.deepEqual(await page.locator('.wire.dep').count(), 5)
    await page.locator('#pairNow').click()
    assert(
      await page.locator('#gemini').evaluate((e) => e.scrollWidth <= e.clientWidth + 1),
      JSON.stringify([w, 'gemini']),
    )
    await page.goto(url + 'licences.html')
    assert.deepEqual(await page.locator('pre').count(), 2)
    assert.deepEqual(
      await page.evaluate("document.documentElement.classList.contains('light')"),
      theme === 'light',
    )
    assert(await page.evaluate('!localStorage.length && !sessionStorage.length'))
  }
  await page.close()
}

async function checkOrionSheet({ newPage }, url) {
  // The class sheet covers Orion without moving it or burying the source.
  const page = await newPage({ hasTouch: true, reducedMotion: 'reduce' })

  async function checkSources(selector, count, subject) {
    // Only pinned excerpts may add links to the permanent class sources.
    const panel = page.locator(selector)
    assert.deepEqual(await panel.locator('.crumb a').count(), count)
    const links = panel.locator('.lawSource blockquote > a.excerpt')
    assert.deepEqual(await panel.locator('a').count(), count + (await links.count()), JSON.stringify(subject))
    if (Object.hasOwn(data.lawBook.articles, subject)) {
      assert((await links.count()) > 0, JSON.stringify(subject))
    }
    const laws = panel.locator('[data-section=laws]')
    const collapsed = (await links.count()) && (await panel.locator('[data-section=laws]:not([open])').count())
    if (collapsed) {
      await laws.locator(':scope > summary').click()
    }
    // Check membership in the current document on both sides of the
    // navigation, without copying all quotations for each panel.
    for (const link of await links.all()) {
      const href = await link.getAttribute('href')
      assert(href.includes('/docs/src/') && href.includes('#line-'))
      const quote = decodeURIComponent(href.split(':~:text=')[1])
      assert.deepEqual(quote, await link.textContent())
      assert(
        await page.evaluate(
          async (q) => (await import('./data.js')).catalogue.lawBook.quotations.includes(q),
          quote,
        ),
      )
      const credit = link.locator('xpath=following-sibling::*[1]')
      assert(
        (await credit.isVisible()) &&
          isDeepStrictEqual(await credit.innerText(), await link.getAttribute('title')),
      )
      assert(href.includes((await credit.innerText()).split(' · ')[1].replaceAll(' ', '-')))
    }
    if (collapsed) {
      await laws.locator(':scope > summary').click()
    }
  }

  for (const [w, h, subject] of [
    [320, 568, 'Contra.Representable'],
    [402, 874, 'Apply'],
    [568, 320, 'Monoidal'],
  ]) {
    await page.setViewportSize({ width: w, height: h })
    await freshDocument(page, url + `?sheet=${w}#orion&selected=` + subject)
    await page.locator('#details h1').waitFor()
    await page.evaluate('document.fonts.ready')
    const handle = page.locator('#mobilePeek')
    const sheet = page.locator('#classSheet')
    const body = page.locator('.detailBody')
    const header = page.locator('.classHead')
    const camera = await page.locator('#plane').evaluate((el) => el.style.transform)
    async function check(opened) {
      assert.deepEqual(await handle.getAttribute('aria-expanded'), String(opened).toLowerCase())
      assert.deepEqual(await page.locator('#workspace').evaluate((el) => el.inert), opened)
      assert.notDeepEqual(await page.locator('#details').evaluate((el) => el.inert), opened)
      assert.deepEqual(await page.locator('#plane').evaluate((el) => el.style.transform), camera)
      if (opened) {
        assert.deepEqual(
          await sheet.boundingBox(),
          await page.locator('#workspace').boundingBox(),
          JSON.stringify([w, h]),
        )
        assert(await header.evaluate((el) => el.scrollWidth <= el.clientWidth + 1))
      } else {
        assert(await handle.evaluate((el) => el === document.activeElement))
        assert(
          await handle.evaluate((el) => {
            const name = document.querySelector('#details h1')
            const r = name.getBoundingClientRect(),
              bar = el.getBoundingClientRect()
            return (
              r.top >= bar.top &&
              r.bottom <= bar.bottom + 1 &&
              getComputedStyle(name).fontSize === getComputedStyle(document.querySelector('.crumb')).fontSize &&
              getComputedStyle(el, '::before').content !== 'none'
            )
          }),
          JSON.stringify([w, h]),
        )
      }
    }
    await check(true)
    assert(await header.locator('a').isVisible())
    await checkSources('#details', 1, subject)
    const before = await header.boundingBox()
    await body.evaluate((el) => (el.scrollTop = el.scrollHeight))
    assert(
      (await body.evaluate((el) => el.scrollTop > 0)) && isDeepStrictEqual(await header.boundingBox(), before),
      JSON.stringify(subject),
    )
    await page.keyboard.press('Escape')
    await check(false)
    await handle.press('ArrowUp')
    await check(true)
    await page.locator('.closePane').click()
    await check(false)
    for (const direction of [-1, 1]) {
      const y = (await handle.boundingBox()).y + 9
      await page.mouse.move(w / 2, y)
      await page.mouse.down()
      await page.mouse.move(w / 2, y + direction * 100, { steps: 5 })
      await page.mouse.up()
      await check(direction < 0)
    }
    await handle.click()
    await check(true)
    await page.locator('#pairNow').click()
    await checkSources('#gemini', 2, subject)
    assert(await page.evaluate('!localStorage.length && !sessionStorage.length'))
  }
  await page.close()
}

async function checkInspectorActions({ newPage }, url) {
  // Use the same controls on a construction, its Orion entry and a comparison.
  const page = await newPage({ viewport: { width: 402, height: 874 }, reducedMotion: 'reduce' })
  await page.addInitScript(`Object.defineProperty(navigator, 'clipboard', {
      value: {writeText(text) { window.copied = text }}
    })`)
  await page.goto(url + '#operations=dual-product.dual-product')
  await page.locator('#vertices .chosen').waitFor()
  for (let _ = 0; _ < 2; _++) {
    await page.locator('#sheetHandle').press('ArrowUp')
  }
  async function copy(block, imports = '') {
    const text = await block.locator('pre').textContent()
    const button = block.getByRole('button', { name: 'Copy' })
    await page.evaluate('window.copied = null')
    await button.press('Enter')
    assert.deepEqual(await page.evaluate('window.copied'), imports + text)
    assert(await button.evaluate((b) => document.activeElement === b))
    return text
  }
  const operation = page.locator('#study .signature').first()
  await operation.locator('summary').first().press('Enter')
  const source = await copy(operation.locator('.snippet:visible').first())
  assert(source.startsWith('unapply ::') && source.includes('<$>'))
  await operation.locator('button[data-go=Functor]').press('Enter')
  const definition = await copy(page.locator('#sec-def .snippet'))
  assert(definition.includes('class Functor'))
  const instances = page.locator('#sec-instances')
  await page.locator('[data-section=instances] > summary').press('Enter')
  const expected = data.concepts.Functor.instances
  assert.deepEqual(
    await instances.locator('.instance').count(),
    expected.filter((i) => Boolean(i.description)).length,
  )
  await instances.locator('.otherInstances summary').press('Enter')
  const rest = instances.locator('.otherInstances code')
  assert(await rest.first().isVisible())
  assert.deepEqual(
    await rest.allTextContents(),
    expected.filter((i) => !i.description).map((i) => i.type),
  )
  assert(await instances.evaluate((e) => e.scrollWidth <= e.clientWidth + 1))
  await page.locator('[data-section=instances] > summary').press('Enter')
  const laws = page.locator('[data-section=laws]')
  await laws.locator(':scope > summary').press('Space')
  assert(await page.locator('#sec-laws').isVisible())
  await page.locator('#sec-rel [data-go=Apply]').first().press('Enter')
  assert.deepEqual(await page.locator('#details h1 .subject').textContent(), 'Apply')
  assert(await page.locator('#sec-laws').isVisible())
  const imports = await page.locator('#sec-example .imports').textContent()
  await copy(
    page.locator('#sec-example .snippet'),
    imports +
      `
`,
  )
  await laws.locator(':scope > summary').press('Enter')
  assert(await page.locator('#sec-laws').isHidden())
  await page.locator('#pairNow').press('Enter')
  const title = await page.locator('#gemini h1').innerText()
  assert(
    ['Apply', new URLSearchParams(new URL(page.url()).hash.slice(1)).get('b')].every((name) =>
      title.includes(name),
    ),
    JSON.stringify(title),
  )
  assert(page.url().includes('#gemini=1&'))
  assert((await copy(page.locator('#gemini .snippet').first())).includes('Apply'))
  await page.goto(url + '#gemini=1&a=MonadZip&b=Monad')
  const report = page.locator('#gemini .parallelReport')
  await report.locator('summary').first().click()
  await report.locator('[data-parallel=First]').selectOption('MonadZip.mzip')
  await report.locator('[data-parallel=Second]').selectOption('Monad.>>=')
  assert((await report.innerText()).includes('No law ties these methods'))
  await page.goto(url + '#gemini=1&a=Apply&b=Applicative')
  const contexts = page.locator('#gemini .contextGaps')
  const confirmed = contexts.locator('.contextGap').filter({ hasText: 'Confirmed separator' })
  await confirmed.waitFor()
  assert(
    (await confirmed.innerText()).includes('First Bool') && (await confirmed.innerText()).includes('Monoid a'),
  )
  assert((await contexts.innerText()).includes('quantified constraints'))
  assert(
    (await confirmed.innerText()).includes('Checked') &&
      (await confirmed.textContent()).includes('model/edge/'),
  )
  for (const swapped of [false, true]) {
    if (swapped) {
      await page.locator('#swap').click()
    }
    const possible = contexts.locator('details').filter({ hasText: 'Apply without Applicative' })
    assert(!(await possible.locator('.contextGap').count()))
    await possible.locator('summary').click()
    await possible.locator('.contextGap').first().waitFor()
    assert(!(await possible.locator('strong').count()))
    assert(await page.locator('#gemini').evaluate((e) => e.scrollWidth <= e.clientWidth + 1))
  }
  for (const [other, heading] of [
    ['Apply', 'Instances and concrete types'],
    ['Monoidal', 'Concrete types'],
  ]) {
    await page.goto(url + '#gemini=1&a=Semigroupal&b=' + other)
    await page.getByRole('heading', { name: heading, exact: true }).waitFor()
    assert(await page.locator('#gemini').evaluate((e) => e.scrollWidth <= e.clientWidth + 1))
  }
  await page.close()
}

export default async function (context) {
  const { url, run } = context
  await run('atlas', async () => {
    await checkAtlas(context, url)
  })
  await run('catalogue', async () => {
    await checkCatalogue(context, url)
  })
  await run('orion_sheet', async () => {
    await checkOrionSheet(context, url)
  })
  await run('inspector_actions', async () => {
    await checkInspectorActions(context, url)
  })
}
