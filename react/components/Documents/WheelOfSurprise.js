import React, { useState } from 'react'
import ParseLinks from '../ParseLinks'

/**
 * Wheel of Surprise - Gamble 5 GP for random prizes
 *
 * Phase 4a migration from delegation/document.pm
 * Awards: GP, easter eggs, tokens, C!s, or nothing
 */
const WheelOfSurprise = ({ data, user }) => {
  const [result, setResult] = useState(data.result || null)
  const [spinning, setSpinning] = useState(false)
  const [error, setError] = useState(null)
  const [fadeOut, setFadeOut] = useState(false)
  const [currentGP, setCurrentGP] = useState(data.userGP)
  const fadeTimerRef = React.useRef(null)
  const clearTimerRef = React.useRef(null)

  const handleSpin = async () => {
    // Clear any existing timers from previous spins
    if (fadeTimerRef.current) {
      clearTimeout(fadeTimerRef.current)
      fadeTimerRef.current = null
    }
    if (clearTimerRef.current) {
      clearTimeout(clearTimerRef.current)
      clearTimerRef.current = null
    }

    // Clear previous result immediately on new spin
    if (result) {
      setResult(null)
    }

    setSpinning(true)
    setError(null)
    setFadeOut(false)

    try {
      const response = await fetch('/api/wheel/spin', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json'
        },
        credentials: 'same-origin'
      })

      if (!response.ok) {
        const errorData = await response.json()
        throw new Error(errorData.error || `HTTP ${response.status}`)
      }

      const resultData = await response.json()
      setResult(resultData.message)

      // Update GP from API response
      if (resultData.user && resultData.user.GP !== undefined) {
        setCurrentGP(resultData.user.GP)
      }

      // Start fade-out after 2.5 seconds
      fadeTimerRef.current = setTimeout(() => {
        setFadeOut(true)
        // Clear result completely after fade completes
        clearTimerRef.current = setTimeout(() => {
          setResult(null)
        }, 500) // Match transition duration
      }, 2500)
    } catch (err) {
      console.error('Failed to spin wheel:', err)
      setError(err.message)
    } finally {
      setSpinning(false)
    }
  }

  const isGuest = user?.guest
  const isHalloween = data.isHalloween || false
  const spinCost = isHalloween ? 0 : 5

  // Guest users
  if (isGuest) {
    return (
      <div className="wheel-of-surprise">
        <p>You must be logged in to be surprised.</p>
      </div>
    )
  }

  // GP opt-out users
  if (data.hasGPOptout) {
    return (
      <div className="wheel-of-surprise">
        <p>
          Your vow of poverty does not allow you to gamble. You need to{' '}
          <ParseLinks text="[User Settings|opt in to]" /> the GP System in order to spin the wheel.
        </p>
      </div>
    )
  }

  return (
    <div className="wheel-of-surprise">
      <h3>
        {isHalloween ? (
          <>
            Welcome, welcome, one and all. Tonight we're offering a Trick or Treat Special - and it's
            free to spin, all night long! Who knows what mysterious wonders will emerge?
          </>
        ) : (
          <>
            Welcome, welcome, one and all. Step right up, put your{' '}
            <ParseLinks text="[5 GP|nickel]" /> in the hat and spin the wonderful Wheel of Surprise! Who
            knows what mysterious wonders will emerge?
          </>
        )}
      </h3>

      <p className="wheel-of-surprise__disclaimer">
        <small>
          {isHalloween
            ? 'Guarantee void in Transylvania.'
            : 'All rights reserved. Must be 18 to play (19 in Quebec and Alabama). Contest open to legal residents of Earth and overseas territories only. Wash cold, tumble dry low. Guarantee void in Tennessee.'}
        </small>
      </p>

      {error && (
        <div className="wheel-of-surprise__error">
          Error: {error}
        </div>
      )}

      {/* Only the button goes: a spin that leaves too little GP for another still shows its prize */}
      {currentGP < spinCost ? (
        <p>
          Sorry, you don't have enough GP to spin the wheel. You need {spinCost} GP, but you only have{' '}
          {currentGP} GP.
        </p>
      ) : (
        <form onSubmit={(e) => { e.preventDefault(); handleSpin(); }}>
          <button
            type="submit"
            disabled={spinning}
            className="wheel-of-surprise__button"
          >
            {spinning ? 'Spinning...' : 'Spin'}
          </button>
        </form>
      )}

      <p className="wheel-of-surprise__gp-info">
        Current GP: {currentGP} | Cost per spin: {spinCost} GP
      </p>

      {result && (
        <div className={`wheel-of-surprise__result ${fadeOut ? 'wheel-of-surprise__result--fading' : ''}`}>
          <ParseLinks text={result} />
        </div>
      )}
    </div>
  )
}

export default WheelOfSurprise
