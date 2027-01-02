// Decode the lossless screenshot using the PNG reader shipped with the
// pinned Playwright driver. Coordinates are CSS or device pixels as captured.
import { createRequire } from 'node:module'
const require = createRequire(import.meta.url)

export function decode(buffer) {
  const { PNG } = require(process.env.FUNCTORIUM_DRIVER + '/lib/utilsBundle.js')
  const {width, height, data} = PNG.sync.read(buffer)
  function getpixel([x, y]) {
    if (!(Number.isInteger(x) && Number.isInteger(y) && x >= 0 && y >= 0 && x < width && y < height))
      throw RangeError('Pixel outside capture ' + [x, y])
    const i = (y * width + x) * 4
    return [data[i], data[i+1], data[i+2]]
  }
  return { width, height, data, getpixel }
}
