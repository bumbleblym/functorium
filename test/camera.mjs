import assert from 'node:assert/strict'
import { align, rotate, interpolate, resetPose, placeLabels } from '../dist/camera.js'
import { projectSpace, charts } from '../dist/space.js'
for (const i of [0, 1, 2])
  for (const sign of [-1, 1]) {
    const pose = align(i, sign)
    const axis = rotate(
      pose,
      [0, 1, 2].map((j) => (i === j ? sign : 0)),
    )
    assert(Math.abs(axis[2] - 1) < 1e-10)
    for (let j = 0; j <= 20; j++) {
      const q = interpolate(resetPose, pose, j / 20)
      assert(Math.abs(Math.hypot(...q) - 1) < 1e-10)
      for (const { coordinates, flip } of Object.values(charts)) {
        const layer = (angle) => projectSpace(angle, 0, coordinates, q).filter((p) => p.opacity)
        const back = layer(Math.PI)
        for (const p of layer(0)) {
          const other = back.find((v) => v.op === flip(p.op, 3))
          assert(Math.hypot(p.x - other.x, p.y - other.y) < 1e-9)
        }
        const labels = projectSpace(0, 1, coordinates, q).map(({ x, y, depth }) => ({
          px: 150 + x * 105,
          py: 153 + y * 129,
          depth,
          width: 75,
          height: 25,
          opacity: 1,
        }))
        placeLabels(labels, 300, 306)
        for (const [k, a] of labels.entries())
          for (const b of labels.slice(k + 1)) assert(Math.abs(a.x - b.x) >= 75 || Math.abs(a.y - b.y) >= 25)
      }
    }
  }
