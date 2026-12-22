import { useEffect, useRef } from 'react'
import { useLocation, useNavigationType } from 'react-router-dom'

// The navbar is fixed, so anchored sections need to stop below it.
const NAVBAR_FALLBACK_HEIGHT = 80
const SCROLL_GAP = 16

// Home loads listings above the anchored sections. Those arrive after the
// first paint and push the sections down, which is what used to leave the
// "How It Works" / "About" / "FAQ" links a few hundred pixels off target.
// Keep the target pinned while the page settles, but never fight the user.
const SETTLE_WINDOW_MS = 3000
const SMOOTH_SETTLE_DELAY_MS = 700

function getScrollOffset() {
  const nav = document.querySelector('nav[data-site-nav]')
  const height = nav?.getBoundingClientRect().height || NAVBAR_FALLBACK_HEIGHT
  return height + SCROLL_GAP
}

function getTarget(hash) {
  if (!hash) return null
  let id
  try {
    id = decodeURIComponent(hash.slice(1))
  } catch {
    id = hash.slice(1)
  }
  const target = id ? document.getElementById(id) : null
  // display:none elements (e.g. a desktop-only section) have no client rects.
  return target && target.getClientRects().length > 0 ? target : null
}

function alignTo(hash, behavior = 'instant') {
  const target = getTarget(hash)
  if (!target) return false
  const top = Math.max(
    0,
    Math.round(window.scrollY + target.getBoundingClientRect().top - getScrollOffset())
  )
  if (behavior !== 'smooth' && Math.abs(top - window.scrollY) <= 1) return true
  window.scrollTo({ top, behavior })
  return true
}

function prefersReducedMotion() {
  return window.matchMedia('(prefers-reduced-motion: reduce)').matches
}

// React Router renders new routes without a native page load, so it does not
// scroll for us. This restores the two browser behaviors an SPA loses:
//   · a new page starts at the top (Link -> /services, Link -> /support, ...)
//   · an anchored link lands on its section (Link -> /#about, /#faq, ...)
// It also keeps working when the destination mounts a frame later or grows
// while its data loads.
export default function useScrollToHash() {
  const { pathname, hash, key } = useLocation()
  const navigationType = useNavigationType()
  const previous = useRef(null)

  useEffect(() => {
    const prev = previous.current
    // StrictMode runs mount effects twice with the same location key. Treat
    // that second pass as the same navigation, not a fresh one.
    const isStrictReplay = prev?.key === key
    const samePage = prev?.pathname === pathname
    previous.current = { pathname, key }

    // Back/forward: let the browser restore where the user was.
    if (navigationType === 'POP' && !hash) return

    if (!hash) {
      if (!prev || isStrictReplay) return
      // `instant` bypasses the site-wide `scroll-smooth` class; entering a new
      // page should not animate the old page's scroll position away.
      window.scrollTo({ top: 0, left: 0, behavior: 'instant' })
      return
    }

    const behavior =
      samePage && !isStrictReplay && !prefersReducedMotion() ? 'smooth' : 'instant'
    let cancelled = false
    let frame = 0
    let settleFrame = 0
    let observer = null
    const timers = []

    const stopWatching = () => {
      if (observer) observer.disconnect()
      observer = null
      timers.forEach(clearTimeout)
      timers.length = 0
      if (settleFrame) cancelAnimationFrame(settleFrame)
      settleFrame = 0
    }

    const stopListening = () => {
      window.removeEventListener('wheel', onUserIntent)
      window.removeEventListener('touchstart', onUserIntent)
      window.removeEventListener('keydown', onUserIntent)
      window.removeEventListener('pointerdown', onUserIntent)
    }

    function onUserIntent() {
      stopWatching()
      stopListening()
    }

    // If an async listing load changes the height above the target, move the
    // viewport with it so the section stays exactly under the navbar.
    const keepAligned = () => {
      if (cancelled) return
      if (settleFrame) return
      settleFrame = requestAnimationFrame(() => {
        settleFrame = 0
        if (cancelled) return
        alignTo(hash, 'instant')
      })
    }

    const startSettling = () => {
      if (cancelled) return
      alignTo(hash, 'instant')
      observer = new ResizeObserver(keepAligned)
      if (document.body) observer.observe(document.body)
      window.addEventListener('wheel', onUserIntent, { passive: true })
      window.addEventListener('touchstart', onUserIntent, { passive: true })
      window.addEventListener('keydown', onUserIntent)
      window.addEventListener('pointerdown', onUserIntent)
      // A couple of late passes catch font swaps and data that lands after
      // the ResizeObserver's last body-height change.
      timers.push(setTimeout(keepAligned, 250), setTimeout(keepAligned, 900))
      timers.push(
        setTimeout(() => {
          stopWatching()
          stopListening()
        }, SETTLE_WINDOW_MS)
      )
    }

    // The section is normally in the DOM by the time effects run. If the
    // destination route mounts it a frame later (or it is rendered on demand)
    // wait briefly instead of silently dropping the anchor navigation.
    const startedAt = performance.now()
    const seek = () => {
      if (cancelled) return
      if (getTarget(hash)) {
        alignTo(hash, behavior)
        if (behavior === 'smooth') {
          // Let the smooth scroll finish before the layout watcher takes over.
          timers.push(setTimeout(startSettling, SMOOTH_SETTLE_DELAY_MS))
        } else {
          startSettling()
        }
        return
      }
      if (performance.now() - startedAt < 1500) {
        frame = requestAnimationFrame(seek)
      }
    }
    seek()

    return () => {
      cancelled = true
      if (frame) cancelAnimationFrame(frame)
      stopWatching()
      stopListening()
    }
  }, [pathname, hash, key, navigationType])
}
