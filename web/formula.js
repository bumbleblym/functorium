import { smoothstep } from './labels.js'

const symbol = (side) => side.tensor === 'Product' ? '×' : '+'
export function expressions(op) {
  const outer = 'F a ' + symbol(op.codomain) + ' F b'
  const inner = 'F (a ' + symbol(op.domain) + ' b)'
  return op.direction === 'Lax' ? [outer, inner] : [inner, outer]
}

// Each gesture adds a positive step with zero initial and final velocity.
// Adding the responses preserves the previous velocity even on reversal.
// Completed steps are exact integers, bounded by the visual period.
export function phase(period, start) {
  let base = start
  const steps = []
  return {
    add(time, duration) {
      steps.push({ time, duration, elapsed: 0 })
    },
    get moving() {
      return steps.length > 0
    },
    sample(now, speed) {
      let fraction = 0
      for (let i = steps.length - 1; i >= 0; i--) {
        const s = steps[i]
        s.elapsed += Math.max(0, now - s.time) * speed
        s.time = Math.max(now, s.time)
        if (s.elapsed >= s.duration) {
          base = (base + 1) % period
          steps.splice(i, 1)
        } else fraction += smoothstep(0, s.duration, s.elapsed)
      }
      return base + fraction
    },
  }
}

export function orbit(step) {
  const angle = Math.PI * step
  const cosine = Math.cos(angle)
  const sine = Number.isInteger(step) ? 0 : Math.sin(angle)
  return [1, -1].map((sign) => {
    const z = sign * sine
    const scale = 1 / (1 - 0.055 * z)
    return {
      x: -6 * sign * cosine * scale,
      y: 1.25 * z * scale,
      scale,
      opacity: smoothstep(-0.5, -0.12, z),
    }
  })
}

export function setupFormula(frames, prefs, reduced) {
  const text = document.getElementById('equation')
  const copy = document.getElementById('copyFormula')
  const terms = [...document.querySelectorAll('#formulaMotion .expression')]
  const signs = terms.map((term) => term.querySelector('svg'))
  let last, axes
  function draw(now) {
    const [outer, inner, turn] = axes.map((axis) => axis.sample(now, prefs.speed))
    for (const [i, step] of [outer, inner].entries()) {
      if (signs[i].step === step) continue
      signs[i].step = step
      signs[i].style.transform = 'rotate(' + (step * 45 - 45) + 'deg)'
    }
    if (terms[0].turn !== turn) {
      terms[0].turn = turn
      for (const [i, p] of orbit(turn).entries()) {
        terms[i].style.transform =
          'translate(' + p.x + 'ch,calc(' + p.y + ' * var(--orbit-height,1em))) scale(' + p.scale + ')'
        terms[i].style.opacity = p.opacity
      }
    }
    if (axes.some((axis) => axis.moving)) frames.queue('formula', draw)
  }

  return (op, duration, now) => {
    const next = [op.codomain.tensor === 'Sum', op.domain.tensor === 'Sum', op.direction === 'Oplax']
    const changed = next.map((bit, i) => bit !== last?.[i])
    if (changed.some(Boolean)) {
      const [left, right] = expressions(op)
      text.firstChild.data = left + ' '
      text.lastChild.data = ' ' + right
      copy.dataset.copy = text.textContent
    }
    if (!last || !duration || reduced.matches) {
      frames.cancel('formula')
      axes = next.map((bit, i) => phase(i === 2 ? 2 : 8, Number(bit)))
      draw(now)
    } else if (changed.some(Boolean)) {
      changed.forEach((bit, i) => {
        if (bit) axes[i].add(now, duration)
      })
      frames.queue('formula', draw)
    }
    last = next
  }
}
