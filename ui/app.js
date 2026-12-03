(() => {
  'use strict'

  const LAP = 3600 // one turn of the dial is an hour
  const MAX = 12 * LAP
  const RING = 58 // dial radius in px, as drawn in the SVG
  const GRAB = 14 // a press this close to the ring takes hold of it

  const $ = (selector) => document.querySelector(selector)
  const card = $('.card')
  const dial = $('.dial')
  const arc = $('.dial__arc')
  const arm = $('.dial__arm')
  const timeInput = $('.time')
  const caption = $('.caption')
  const task = $('.task')
  const mainButton = $('.btn--main')
  const sideButton = $('.btn--side')

  // The native shell: it moves the window, and owns the chime and dock badge
  // so they stay on time even when the page is not being drawn.
  const native = window.webkit?.messageHandlers?.timer
  const post = (message) => native?.postMessage(message)

  const store = {
    get(key, fallback) {
      try {
        return localStorage.getItem(key) ?? fallback
      } catch {
        return fallback
      }
    },
    set(key, value) {
      try {
        localStorage.setItem(key, value)
      } catch {}
    },
  }

  const clamp = (seconds) => Math.min(MAX, Math.max(0, seconds))
  const snap = (seconds) => Math.round(seconds / 60) * 60

  const state = {
    phase: 'idle', // idle | running | paused | finished
    duration: clamp(Number(store.get('duration', 1500)) || 1500),
    remaining: 0,
    endAt: 0,
  }
  let drag = null // { raw, engaged, x, y } while the ring is held
  let settleUntil = 0

  const clock = new Intl.DateTimeFormat(undefined, { hour: 'numeric', minute: '2-digit' })

  function format(seconds) {
    const total = Math.max(0, Math.ceil(seconds))
    const h = Math.floor(total / 3600)
    const m = Math.floor((total % 3600) / 60)
    const s = total % 60
    const pad = (n) => String(n).padStart(2, '0')
    return h ? `${h}:${pad(m)}:${pad(s)}` : `${m}:${pad(s)}`
  }

  // "25" is minutes, "1:30" is minutes and seconds, "1:30:00" has hours
  function parse(text) {
    const parts = text.trim().split(/[:.]/)
    if (parts.length > 3 || parts.every((p) => p === '') || parts.some((p) => !/^\d*$/.test(p))) return null
    const n = parts.map(Number)
    const seconds = n.length === 1 ? n[0] * 60 : n.length === 2 ? n[0] * 60 + n[1] : n[0] * 3600 + n[1] * 60 + n[2]
    return clamp(seconds)
  }

  const current = () =>
    state.phase === 'idle' ? state.duration : state.phase === 'finished' ? 0 : state.remaining

  const settle = () => {
    settleUntil = performance.now() + 550
  }

  const syncNative = () =>
    post(state.phase === 'running' ? { type: 'schedule', endAt: state.endAt } : { type: 'cancel' })

  // Actions

  function start(seconds = state.duration) {
    seconds = clamp(seconds)
    if (seconds <= 0) return
    state.duration = seconds
    store.set('duration', seconds)
    state.phase = 'running'
    state.remaining = seconds
    state.endAt = Date.now() + seconds * 1000
    document.activeElement?.blur?.()
    settle()
    syncNative()
    render()
  }

  function pause() {
    state.remaining = Math.max(0, (state.endAt - Date.now()) / 1000)
    state.phase = 'paused'
    syncNative()
    render()
  }

  function resume() {
    state.endAt = Date.now() + state.remaining * 1000
    state.phase = 'running'
    syncNative()
    render()
  }

  function reset() {
    state.phase = 'idle'
    state.remaining = 0
    settle()
    syncNative()
    render()
  }

  // The shell rings the chime at the same moment, on its own timer
  function finish() {
    state.phase = 'finished'
    state.remaining = 0
    settle()
    render()
  }

  const mainAction = () => ({ idle: start, running: pause, paused: resume, finished: start })[state.phase]()

  function tick() {
    if (state.phase === 'running' && !drag?.engaged) {
      state.remaining = Math.max(0, (state.endAt - Date.now()) / 1000)
      if (state.remaining === 0) return finish()
    }
    render()
  }

  // Drawing

  const LABELS = {
    idle: ['Start', ''],
    running: ['Pause', 'Reset'],
    paused: ['Resume', 'Reset'],
    finished: ['Restart', 'Done'],
  }

  function captionFor(shown, dragging) {
    if (!dragging && state.phase === 'finished') return 'Time’s up'
    if (!dragging && state.phase === 'paused') return 'Paused'
    if (shown <= 0) return 'Drag to set'
    const end = !dragging && state.phase === 'running' ? state.endAt : Date.now() + shown * 1000
    return `Until ${clock.format(end)}`
  }

  function render() {
    const dragging = Boolean(drag?.engaged)
    const value = dragging ? drag.raw : current()
    const shown = dragging ? snap(drag.raw) : value
    const idle = state.phase === 'idle'

    card.dataset.phase = state.phase

    const turns = value / LAP
    let fraction = turns - Math.floor(turns)
    if (value > 0 && fraction === 0) fraction = 1
    arc.style.strokeDasharray = `${fraction} 1`
    arm.style.rotate = `${turns * 360}deg`
    dial.toggleAttribute('data-empty', value <= 0)
    dial.toggleAttribute('data-laps', value >= LAP)
    dial.toggleAttribute('data-dragging', dragging)
    dial.toggleAttribute('data-animated', !dragging && performance.now() < settleUntil)

    if (document.activeElement !== timeInput) {
      const text = format(shown)
      if (timeInput.value !== text) timeInput.value = text
      timeInput.toggleAttribute('data-long', text.length > 5)
    }
    timeInput.readOnly = !idle
    timeInput.tabIndex = idle ? 0 : -1
    caption.textContent = captionFor(shown, dragging)

    const [main, side] = LABELS[state.phase]
    if (mainButton.textContent !== main) mainButton.textContent = main
    if (side && sideButton.textContent !== side) sideButton.textContent = side
    mainButton.dataset.variant = state.phase === 'running' ? 'secondary' : 'primary'
    mainButton.disabled = idle && state.duration <= 0
    sideButton.disabled = idle
  }

  // The dial

  function polar(event) {
    const box = dial.getBoundingClientRect()
    const x = event.clientX - (box.left + box.width / 2)
    const y = event.clientY - (box.top + box.height / 2)
    let turn = Math.atan2(x, -y) / (2 * Math.PI) // clockwise from 12 o'clock
    if (turn < 0) turn += 1
    return { x, y, turn, distance: Math.hypot(x, y) }
  }

  const onRing = (event) => Math.abs(polar(event).distance - RING) <= GRAB

  // Moves the value by the shortest way round to the pointer, so going past
  // 12 o'clock adds or takes an hour, and it stops at zero instead of wrapping
  function follow(turn) {
    const at = drag.raw / LAP
    let delta = turn - (at - Math.floor(at))
    if (delta > 0.5) delta -= 1
    else if (delta < -0.5) delta += 1
    drag.raw = clamp(drag.raw + delta * LAP)
  }

  function engage(event) {
    const p = polar(event)
    post({ type: 'cancel' }) // no chime while the hand is on the dial
    if (state.phase === 'finished') state.phase = 'idle'
    if (state.phase !== 'idle') {
      follow(p.turn)
    } else {
      // Pressing the knob picks it up where it is; pressing anywhere else on
      // the ring sends it there
      const angle = (drag.raw / LAP) * 2 * Math.PI
      const onKnob = Math.hypot(p.x - RING * Math.sin(angle), p.y + RING * Math.cos(angle)) <= 13
      if (!onKnob) {
        const laps = Math.max(0, Math.floor((drag.raw - 1) / LAP))
        drag.raw = clamp((laps + p.turn) * LAP)
      }
    }
    drag.engaged = true
  }

  function commit(seconds) {
    if (state.phase === 'idle') {
      state.duration = seconds
      if (seconds > 0) store.set('duration', seconds)
    } else if (seconds <= 0) {
      return reset()
    } else if (state.phase === 'running') {
      state.remaining = seconds
      state.endAt = Date.now() + seconds * 1000
    } else {
      state.remaining = seconds
    }
    settle()
    syncNative()
  }

  dial.addEventListener('pointerdown', (event) => {
    if (event.button !== 0 || !onRing(event)) return
    dial.setPointerCapture(event.pointerId)
    drag = { raw: current(), engaged: false, x: event.clientX, y: event.clientY }
    // A running timer only changes once the pointer really moves, so a stray
    // click on the ring can't throw the time away
    if (state.phase === 'idle' || state.phase === 'finished') engage(event)
    render()
  })

  dial.addEventListener('pointermove', (event) => {
    if (!drag) return
    if (drag.engaged) follow(polar(event).turn)
    else if (Math.hypot(event.clientX - drag.x, event.clientY - drag.y) >= 3) engage(event)
    render()
  })

  const release = () => {
    if (!drag) return
    const { engaged, raw } = drag
    drag = null
    if (engaged) commit(snap(raw))
    render()
  }
  dial.addEventListener('pointerup', release)
  dial.addEventListener('pointercancel', release)

  // The time, typed

  function commitTime() {
    if (state.phase === 'idle') {
      const seconds = parse(timeInput.value)
      if (seconds !== null) {
        state.duration = seconds
        if (seconds > 0) store.set('duration', seconds)
        settle()
      }
    }
    render()
  }

  timeInput.addEventListener('focus', () => timeInput.select())
  timeInput.addEventListener('blur', commitTime)
  timeInput.addEventListener('input', () => {
    const clean = timeInput.value.replace(/[^\d:.]/g, '').slice(0, 8)
    if (clean !== timeInput.value) timeInput.value = clean
  })

  task.addEventListener('input', () => store.set('task', task.value))

  // Buttons and keys

  mainButton.addEventListener('click', mainAction)
  sideButton.addEventListener('click', reset)
  $('.close').addEventListener('click', () => post({ type: 'close' }))

  document.addEventListener('keydown', (event) => {
    const target = event.target
    const typing = target.matches('input')
    if (event.key === 'Enter' && !event.isComposing) {
      if (target.matches('button')) return
      event.preventDefault()
      if (typing) target.blur()
      if (state.phase === 'idle') start()
    } else if (event.key === 'Escape' && typing) {
      if (target === timeInput) timeInput.value = format(state.duration)
      target.blur()
    } else if (event.key === ' ' && !typing && !target.matches('button')) {
      event.preventDefault()
      mainButton.click()
    }
  })

  // Anywhere that isn't a control or the ring moves the window
  card.addEventListener('mousedown', (event) => {
    if (event.button !== 0 || event.target.closest('input, button') || onRing(event)) return
    post({ type: 'drag' })
  })

  document.addEventListener('contextmenu', (event) => event.preventDefault())
  document.addEventListener('visibilitychange', tick)

  window.thumper = { sync: tick }

  task.value = store.get('task', '')
  render()
  setInterval(tick, 250)
  task.focus()
  task.select()
})()
