import React, { useState, useCallback } from 'react'
import { urlParams } from '../../utils/urlParams'

/**
 * BuffaloGenerator - Generates random buffalo-style sentences
 *
 * Implements both regular buffalo generator and haiku mode.
 * Based on the linguistic curiosity that "Buffalo buffalo Buffalo buffalo
 * buffalo buffalo Buffalo buffalo" is a grammatically correct sentence.
 *
 * Features:
 * - Random sentence generation with verb-nouns (buffalo, police, bream, etc.)
 * - Optional punctuation for variety
 * - Haiku mode with 5-7-5 syllable structure
 * - "Only buffalo" mode for purists
 * - Client-side generation (no API needed)
 */

const BuffaloGenerator = ({ data }) => {
  const { type } = data

  const isHaiku = type === 'buffalo_haiku_generator'

  // "Only buffalo" mode: ?onlybuffalo=1, or the button below
  const [onlyBuffalo, setOnlyBuffalo] = useState(() => urlParams().flag('onlybuffalo'))

  // Word lists with syllable counts for haiku mode
  // Format: [word, syllables]
  const verbNounsWithSyllables = [
    ['Buffalo', 3],
    ['buffalo', 3],
    ['police', 2],
    ['bream', 1],
    ['perch', 1],
    ['char', 1],
    ['people', 2],
    ['dice', 1],
    ['cod', 1],
    ['smelt', 1],
    ['pants', 1]
  ]

  // For regular mode (no syllable counting needed)
  const verbNouns = onlyBuffalo
    ? ['buffalo']
    : verbNounsWithSyllables.map(([word]) => word)

  // For haiku mode
  const haikuWords = onlyBuffalo
    ? [['buffalo', 3]]
    : verbNounsWithSyllables

  const intermediatePunctuation = [',', ';', ',', ':', '...']
  const finalPunctuation = ['.', '!', '?']

  // Generate a regular buffalo sentence/paragraph
  const generateRegular = useCallback(() => {
    let result = ''

    // Generate 1-3 sentences
    while (true) {
      let sentence = ''

      // Build a sentence with random words
      while (true) {
        const word = verbNouns[Math.floor(Math.random() * verbNouns.length)]
        sentence += word

        // 10% chance to end sentence
        if (Math.random() < 0.1) break

        // 25% chance of intermediate punctuation
        if (Math.random() < 0.25) {
          sentence += intermediatePunctuation[Math.floor(Math.random() * intermediatePunctuation.length)]
        }
        sentence += ' '
      }

      // Capitalize first letter and add final punctuation
      sentence = sentence.charAt(0).toUpperCase() + sentence.slice(1)
      sentence += finalPunctuation[Math.floor(Math.random() * finalPunctuation.length)] + ' '
      result += sentence

      // 40% chance to stop adding sentences
      if (Math.random() < 0.4) break
    }

    return result.trim()
  }, [verbNouns])

  // Generate a buffalo haiku (5-7-5 syllables)
  // For "only buffalo" mode, we approximate since 3 doesn't divide evenly into 5 or 7
  const generateHaiku = useCallback(() => {
    const lineTargets = [5, 7, 5]
    const lines = []

    // Get words that could fit in remaining space
    const getValidWords = (remaining) => {
      return haikuWords.filter(([, s]) => s <= remaining)
    }

    for (const targetSyllables of lineTargets) {
      let line = ''
      let syllables = 0
      let attempts = 0
      const maxAttempts = 100 // Prevent infinite loop

      while (syllables < targetSyllables && attempts < maxAttempts) {
        attempts++
        const remaining = targetSyllables - syllables
        const validWords = getValidWords(remaining)

        // If no words fit exactly, just pick any word (allow slight overage)
        const wordsToChooseFrom = validWords.length > 0 ? validWords : haikuWords

        const picked = wordsToChooseFrom[Math.floor(Math.random() * wordsToChooseFrom.length)]
        const [word, wordSyllables] = picked

        syllables += wordSyllables
        line += word

        // Small chance of punctuation (less than regular mode)
        if (Math.random() < 0.1 && syllables < targetSyllables) {
          line += intermediatePunctuation[Math.floor(Math.random() * intermediatePunctuation.length)]
        }

        if (syllables < targetSyllables) {
          line += ' '
        }
      }

      lines.push(line)
    }

    // Capitalize first letter of haiku
    lines[0] = lines[0].charAt(0).toUpperCase() + lines[0].slice(1)

    return lines
  }, [haikuWords])

  // State for generated content
  const [content, setContent] = useState(() =>
    isHaiku ? generateHaiku() : generateRegular()
  )

  const handleGenerate = () => {
    setContent(isHaiku ? generateHaiku() : generateRegular())
  }

  const outputClass = `buffalo-generator__output${isHaiku ? ' buffalo-generator__output--haiku' : ''}`

  return (
    <div className="buffalo-generator">
      <div className={outputClass}>
        {isHaiku ? (
          // Haiku: three lines, centered
          <div>
            {content.map((line, i) => (
              <div key={i}>{line}</div>
            ))}
          </div>
        ) : (
          // Regular: paragraph
          <p className="buffalo-generator__output-paragraph">{content}</p>
        )}
      </div>

      <div className="buffalo-generator__controls">
        <button onClick={handleGenerate} className="buffalo-generator__button">
          {isHaiku ? 'Furthermore!' : 'MOAR'}
        </button>

        {!onlyBuffalo && (
          <button
            onClick={() => {
              setOnlyBuffalo(true)
              // Generate new content with only buffalo - need to do it manually
              // since state update is async
              if (isHaiku) {
                // For buffalo-only haiku, just use 2 words per line (6 syllables each)
                // since 3 doesn't divide evenly into 5 or 7
                const lines = [
                  'Buffalo buffalo',
                  'buffalo buffalo buffalo',
                  'buffalo buffalo'
                ]
                setContent(lines)
              } else {
                let result = ''
                while (true) {
                  let sentence = ''
                  while (true) {
                    sentence += 'buffalo'
                    if (Math.random() < 0.1) break
                    if (Math.random() < 0.25) {
                      sentence += intermediatePunctuation[Math.floor(Math.random() * intermediatePunctuation.length)]
                    }
                    sentence += ' '
                  }
                  sentence = sentence.charAt(0).toUpperCase() + sentence.slice(1)
                  sentence += finalPunctuation[Math.floor(Math.random() * finalPunctuation.length)] + ' '
                  result += sentence
                  if (Math.random() < 0.4) break
                }
                setContent(result.trim())
              }
            }}
            className="buffalo-generator__button"
          >
            Only buffalo
          </button>
        )}

        {isHaiku ? (
          <button
            onClick={() => { window.location.href = '/title/Buffalo+Generator' }}
            className="buffalo-generator__button"
          >
            More buffalo, less haiku
          </button>
        ) : (
          <button
            onClick={() => { window.location.href = '/title/Buffalo+Haiku+Generator' }}
            className="buffalo-generator__button"
          >
            In haiku form
          </button>
        )}
      </div>

      <div className="buffalo-generator__footer">
        <a
          href="/title/Buffalo+buffalo+Buffalo+buffalo+buffalo+buffalo+Buffalo+buffalo"
          className="buffalo-generator__link"
        >
          {isHaiku ? 'Buffalo buffalo Buffalo buffalo buffalo buffalo Buffalo buffalo' : '...what?'}
        </a>
      </div>
    </div>
  )
}

export default BuffaloGenerator
