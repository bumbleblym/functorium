// Resolve before CSS can paint. Only an explicit override belongs in storage.
const bindAppearance = (() => {
  const system = matchMedia('(prefers-color-scheme: dark)')
  const key = 'functorium.theme'
  let override
  try {
    const saved = localStorage.getItem(key)
    if (saved === 'dark' || saved === 'light') override = saved
    const legacy = localStorage.getItem('light')
    if (!override && legacy === 'true') {
      override = 'light'
      localStorage.setItem(key, override)
    }
    if (legacy === 'true' || legacy === 'false') localStorage.removeItem('light')
  } catch {}
  const preferred = () => system.matches ? 'dark' : 'light'
  let notify
  function apply() {
    const light = (override ?? preferred()) === 'light'
    document.documentElement.classList.toggle('light', light)
    notify?.(light)
  }
  apply()
  system.addEventListener('change', apply)
  return (button, icon) => {
    notify = light => {
      button.innerHTML = icon(light ? 'moon' : 'sun')
      const source = override ? 'app preference' : 'following system'
      button.title = 'Switch to ' + (light ? 'dark' : 'light') + ' mode (' + source + ')'
      button.setAttribute('aria-label', button.title)
    }
    button.onclick = () => {
      const next = document.documentElement.classList.contains('light') ? 'dark' : 'light'
      override = next === preferred() ? undefined : next
      try {
        if (override) localStorage.setItem(key, override)
        else localStorage.removeItem(key)
      } catch {}
      apply()
    }
    apply()
  }
})()
