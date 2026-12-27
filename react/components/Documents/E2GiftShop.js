import React, { useState, useCallback } from 'react'
import LinkNode from '../LinkNode'
import RoomTopic from '../RoomTopic'
import usePageData from '../../hooks/usePageData'

// "1 egg", "2 eggs"
const plural = (n, one, many = `${one}s`) => `${n} ${n === 1 ? one : many}`

// A section's result line. Sections that switch to their "you don't have any
// left" view after spending the last one render it there too, so the
// confirmation isn't lost with the form (#4867).
const ShopMessage = ({ message }) => {
  if (!message) return null
  return (
    <div className={message.type === 'success' ? 'giftshop-success' : 'giftshop-error'} role="status">
      {message.text}
    </div>
  )
}

// Gift of Star section
const GiftOfStar = ({ data, onUpdate }) => {
  const [recipient, setRecipient] = useState('')
  const [color, setColor] = useState('Gold')
  const [reason, setReason] = useState('')
  const [loading, setLoading] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, starCost, gp, gpOptOut } = data

  if (gpOptOut) return null
  if (userLevel < 1) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Star</h3>
        <p className="giftshop-paragraph">
          Sorry, you must be at least <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 1" /> to purchase a Star.
        </p>
      </div>
    )
  }

  const canAfford = gp >= starCost

  const handleSubmit = async (e) => {
    e.preventDefault()
    setLoading(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/star', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ recipient, color, reason }),
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: result.message })
        setRecipient('')
        setReason('')
        onUpdate({ gp: result.newGP })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">The Gift of Star</h3>
      <p className="giftshop-paragraph">
        Because you are Level 1 or higher, you have the power to purchase a Star to reward other users.
        For Level {userLevel} users, Stars currently cost <span className="giftshop-highlight">{starCost} GP</span>.
        {starCost > 25 && ' Gain another level to reduce the Star cost by 5 GP.'}
      </p>
      <p className="giftshop-paragraph">
        Giving a user a Star sends them a private message telling them that you have given them a Star
        and informing them of the reason why they earned it.
      </p>

      {!canAfford ? (
        <p className="giftshop-paragraph">
          Sorry, you do not have enough GP to buy a Star right now. Please come back when you have <span className="giftshop-highlight">{starCost} GP</span>.
        </p>
      ) : (
        <>
          <p className="giftshop-paragraph">You have <span className="giftshop-highlight">{gp} GP</span>.</p>
          <form onSubmit={handleSubmit} className="giftshop-form">
            <div className="giftshop-form-row">
              <span className="giftshop-label">Yes! Please give a</span>
              <input
                type="text"
                value={color}
                onChange={(e) => setColor(e.target.value)}
                className="giftshop-input giftshop-input--medium"
                placeholder="Gold"
              />
              <span className="giftshop-label">Star to noder</span>
              <input
                type="text"
                value={recipient}
                onChange={(e) => setRecipient(e.target.value)}
                className="giftshop-input giftshop-input--wide"
                placeholder="username"
                required
              />
            </div>
            <div className="giftshop-form-row">
              <span className="giftshop-label">because</span>
              <input
                type="text"
                value={reason}
                onChange={(e) => setReason(e.target.value)}
                className="giftshop-input giftshop-input--flex"
                placeholder="they wrote a great writeup..."
                required
              />
            </div>
            <button
              type="submit"
              className="giftshop-btn"
              disabled={loading}
            >
              {loading ? 'Giving Star...' : 'Star Them!'}
            </button>
          </form>
        </>
      )}
      <ShopMessage message={message} />
    </div>
  )
}

// Gift of Sanctity section
const GiftOfSanctity = ({ data, user }) => {
  const { userLevel } = data
  const isEditor = !!user?.editor

  if (userLevel < 11 && !isEditor) return null

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">The Gift of Sanctity</h3>
      <p className="giftshop-paragraph">
        You are at least <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 11" />,
        so you have the power to <LinkNode type="superdoc" title="Sanctify user" display="Sanctify" /> other users with GP.
        Would you like to <LinkNode type="superdoc" title="Sanctify user" display="sanctify someone" />?
      </p>
      <p className="giftshop-paragraph">
        You may also sanctify other users by clicking on the link on their homenode, or by using the /sanctify command in the Chatterbox.
      </p>
    </div>
  )
}

// Buy Votes section
const BuyVotes = ({ data, onUpdate }) => {
  const [amount, setAmount] = useState('')
  const [loading, setLoading] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, gp, gpOptOut } = data

  if (gpOptOut) return null
  if (userLevel < 2) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Votes</h3>
        <p className="giftshop-paragraph">
          You are not a high enough level to buy votes yet. Please come back when you reach <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 2" />!
        </p>
      </div>
    )
  }

  if (gp < 1) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Votes</h3>
        <ShopMessage message={message} />
        <p className="giftshop-paragraph">
          You do not have enough GP to buy votes at this time. Please come back when you have more GP!
        </p>
      </div>
    )
  }

  const handleSubmit = async (e) => {
    e.preventDefault()
    setLoading(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/buyvotes', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ amount: parseInt(amount, 10) }),
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: `${result.message} You now have ${plural(result.votesLeft, 'vote')} in total.` })
        setAmount('')
        onUpdate({ gp: result.newGP, votesLeft: result.votesLeft })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">The Gift of Votes</h3>
      <p className="giftshop-paragraph">
        Because you are at least <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 2" /> you can also buy additional votes.
        Each additional vote costs <span className="giftshop-highlight">1 GP</span>. You currently have <span className="giftshop-highlight">{gp} GP</span>.
      </p>
      <p className="giftshop-paragraph">
        Please note that these votes will expire and reset at the end of the day, just like normal votes.
      </p>
      <form onSubmit={handleSubmit} className="giftshop-form">
        <div className="giftshop-form-row">
          <span className="giftshop-label">How many votes would you like to buy?</span>
          <input
            type="number"
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            className="giftshop-input giftshop-input--small"
            min="1"
            max={gp}
            required
          />
          <button
            type="submit"
            className="giftshop-btn"
            disabled={loading}
          >
            {loading ? 'Buying...' : 'Buy Votes'}
          </button>
        </div>
      </form>
      <ShopMessage message={message} />
    </div>
  )
}

// Give Votes section
const GiveVotes = ({ data, onUpdate }) => {
  const [recipient, setRecipient] = useState('')
  const [amount, setAmount] = useState('')
  const [anonymous, setAnonymous] = useState(false)
  const [loading, setLoading] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, votesLeft } = data

  if (userLevel < 9) return null
  if (votesLeft < 1) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">Give Votes</h3>
        <ShopMessage message={message} />
        <p className="giftshop-paragraph">
          Give the gift of votes! If you happen to have votes to spare, you can give up to 25 of them at a time to another user as a gift.
        </p>
        <p className="giftshop-paragraph">
          Sorry, but it looks like you don't have any votes to give away now. Please come back when you have some votes.
        </p>
      </div>
    )
  }

  const handleSubmit = async (e) => {
    e.preventDefault()
    setLoading(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/givevotes', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ recipient, amount: parseInt(amount, 10), anonymous }),
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: result.message })
        setRecipient('')
        setAmount('')
        onUpdate({ votesLeft: result.votesLeft })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">Give Votes</h3>
      <p className="giftshop-paragraph">
        Give the gift of votes! If you happen to have votes to spare, you can give up to 25 of them at a time to another user as a gift. Please use this to encourage newbies.
      </p>
      <p className="giftshop-paragraph">You currently have <span className="giftshop-highlight">{votesLeft}</span> votes.</p>
      <form onSubmit={handleSubmit} className="giftshop-form">
        <div className="giftshop-form-row">
          <span className="giftshop-label">Who's the lucky noder?</span>
          <input
            type="text"
            value={recipient}
            onChange={(e) => setRecipient(e.target.value)}
            className="giftshop-input giftshop-input--wide"
            placeholder="username"
            required
          />
          <span className="giftshop-label">And how many votes?</span>
          <input
            type="number"
            value={amount}
            onChange={(e) => setAmount(e.target.value)}
            className="giftshop-input giftshop-input--small"
            min="1"
            max="25"
            required
          />
        </div>
        <div className="giftshop-form-row">
          <label>
            <input
              type="checkbox"
              checked={anonymous}
              onChange={(e) => setAnonymous(e.target.checked)}
              className="giftshop-checkbox"
            />
            Give anonymously
          </label>
          <button
            type="submit"
            className="giftshop-btn"
            disabled={loading}
          >
            {loading ? 'Giving...' : 'Give Votes!'}
          </button>
        </div>
      </form>
      <ShopMessage message={message} />
    </div>
  )
}

// Gift of Ching section
const GiftOfChing = ({ data, onUpdate }) => {
  const [recipient, setRecipient] = useState('')
  const [anonymous, setAnonymous] = useState(false)
  const [loading, setLoading] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, coolsLeft } = data

  if (userLevel < 4) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Ching</h3>
        <p className="giftshop-paragraph">
          Sorry, you must be <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 4" /> to give away C!s.
        </p>
      </div>
    )
  }

  if (coolsLeft < 1) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Ching</h3>
        <ShopMessage message={message} />
        <p className="giftshop-paragraph">
          Give the gift of ching! If you happen to have a C! to spare, why not spread the love and give it to a fellow noder?
        </p>
        <p className="giftshop-paragraph">
          Sorry, but you don't have a C! to give away. Please come back when you have a C!.
        </p>
      </div>
    )
  }

  const handleSubmit = async (e) => {
    e.preventDefault()
    setLoading(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/giveching', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ recipient, anonymous }),
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: result.message })
        setRecipient('')
        onUpdate({ coolsLeft: result.coolsLeft })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">The Gift of Ching</h3>
      <p className="giftshop-paragraph">
        Give the gift of ching! If you happen to have a C! to spare, why not spread the love and give it to a fellow noder?
      </p>
      <form onSubmit={handleSubmit} className="giftshop-form">
        <div className="giftshop-form-row">
          <span className="giftshop-label">Who's the lucky noder?</span>
          <input
            type="text"
            value={recipient}
            onChange={(e) => setRecipient(e.target.value)}
            className="giftshop-input giftshop-input--wide"
            placeholder="username"
            required
          />
        </div>
        <div className="giftshop-form-row">
          <label>
            <input
              type="checkbox"
              checked={anonymous}
              onChange={(e) => setAnonymous(e.target.checked)}
              className="giftshop-checkbox"
            />
            Give anonymously
          </label>
          <button
            type="submit"
            className="giftshop-btn"
            disabled={loading}
          >
            {loading ? 'Giving...' : 'Give C!'}
          </button>
        </div>
      </form>
      <ShopMessage message={message} />
    </div>
  )
}

// Buy Ching section
const BuyChing = ({ data, onUpdate }) => {
  const [loading, setLoading] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, gp, gpOptOut, canBuyChing, chingCooldownMinutes } = data

  if (gpOptOut) return null
  if (userLevel < 12) return null

  const cost = 100
  const canAfford = gp >= cost
  const hours = Math.floor(chingCooldownMinutes / 60)
  const mins = chingCooldownMinutes % 60

  const handleSubmit = async (e) => {
    e.preventDefault()
    setLoading(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/buyching', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: `${result.message} You now have ${plural(result.coolsLeft, 'C!', 'C!s')}.` })
        onUpdate({ gp: result.newGP, coolsLeft: result.coolsLeft, canBuyChing: false })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">Buy C!</h3>
      <p className="giftshop-paragraph">
        If you'd like another ching to use or give away, you might be able to buy one for the bargain price of <span className="giftshop-highlight">{cost} GP</span>.
        You must be at least <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 12" />, and you can only buy one C! every 24 hours.
      </p>
      {!canBuyChing ? (
        <p className="giftshop-paragraph">
          {chingCooldownMinutes > 0
            ? `You bought your last ching recently. You may buy another in ${hours} hours, ${mins} minutes.`
            : 'You just bought a C! Check back tomorrow for another.'}
        </p>
      ) : !canAfford ? (
        <p className="giftshop-paragraph">
          Sorry, you must have at least {cost} GP in order to buy a ching.
        </p>
      ) : (
        <>
          <p className="giftshop-paragraph">You currently have <span className="giftshop-highlight">{gp} GP</span>.</p>
          <form onSubmit={handleSubmit} className="giftshop-form">
            <button
              type="submit"
              className="giftshop-btn"
              disabled={loading}
            >
              {loading ? 'Buying...' : 'Buy Ching!'}
            </button>
          </form>
        </>
      )}
      <ShopMessage message={message} />
    </div>
  )
}

// Gift of Topic section
const GiftOfTopic = ({ data, user, onUpdate }) => {
  const [newTopic, setNewTopic] = useState('')
  const [loadingBuy, setLoadingBuy] = useState(false)
  const [loadingSet, setLoadingSet] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, gp, gpOptOut, tokens, topicSuspended, lastTopicChange } = data
  const isEditor = !!user?.editor

  if (userLevel < 6 && !isEditor) return null

  const tokenCost = 25
  const canBuyToken = !gpOptOut && gp >= tokenCost
  const canSetTopic = tokens > 0 || isEditor

  if (topicSuspended) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Topic</h3>
        <p className="giftshop-paragraph">You currently have <span className="giftshop-highlight">{tokens}</span> token{tokens === 1 ? '' : 's'}.</p>
        <p className="giftshop-paragraph">
          Your topic privileges have been suspended. Ask nicely and maybe they will be restored.
        </p>
      </div>
    )
  }

  const handleBuyToken = async (e) => {
    e.preventDefault()
    setLoadingBuy(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/buytoken', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: `${result.message} You now have ${plural(result.tokens, 'token')}.` })
        onUpdate({ gp: result.newGP, tokens: result.tokens })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoadingBuy(false)
    }
  }

  const handleSetTopic = async (e) => {
    e.preventDefault()
    setLoadingSet(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/settopic', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ topic: newTopic }),
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: 'The topic has been updated. Go now and enjoy the fruits of your labor.' })
        setNewTopic('')
        onUpdate({ tokens: result.tokens, lastTopicChange: result.lastTopicChange })
        // Dispatch event to update chatterbox room topic immediately
        if (result.newTopic) {
          window.dispatchEvent(new CustomEvent('e2:roomTopicUpdate', {
            detail: { roomTopic: result.newTopic }
          }))
        }
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoadingSet(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">The Gift of Topic</h3>

      {!canSetTopic && !isEditor ? (
        <>
          <p className="giftshop-paragraph">You don't have any tokens right now.</p>
          {canBuyToken ? (
            <>
              <p className="giftshop-paragraph">Wanna buy one? Only {tokenCost} GP...</p>
              <form onSubmit={handleBuyToken} className="giftshop-form">
                <button
                  type="submit"
                  className="giftshop-btn"
                  disabled={loadingBuy}
                >
                  {loadingBuy ? 'Buying...' : 'Buy Token'}
                </button>
              </form>
            </>
          ) : (
            <p className="giftshop-paragraph">
              You can't buy one right now. You need to be at least <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 6" /> and have at least <span className="giftshop-highlight">{tokenCost} GP</span>.
            </p>
          )}
        </>
      ) : (
        <>
          <p className="giftshop-paragraph">
            You currently have <span className="giftshop-highlight">{tokens}</span> token{tokens === 1 ? '' : 's'}.
          </p>
          <p className="giftshop-paragraph">
            You can update the outside room topic for the low cost of <span className="giftshop-highlight">1</span> token
            {isEditor && ' (free for editors)'}.
            The only rules are no insults or harassment of noders, no utter nonsense, and no links to NSFW material.
            Violators will lose their topic-setting privileges.
          </p>
          {lastTopicChange && (
            <p className="giftshop-paragraph"><strong>Last topic change:</strong> At {lastTopicChange.time}, <RoomTopic text={lastTopicChange.details} links={false} /></p>
          )}
          <form onSubmit={handleSetTopic} className="giftshop-form">
            <div className="giftshop-form-row">
              <input
                type="text"
                value={newTopic}
                onChange={(e) => setNewTopic(e.target.value)}
                className="giftshop-input giftshop-input--flex"
                placeholder="New Topic"
                maxLength={200}
                required
              />
              <button
                type="submit"
                className="giftshop-btn"
                disabled={loadingSet}
              >
                {loadingSet ? 'Setting...' : 'Set The Topic'}
              </button>
            </div>
          </form>

          {!gpOptOut && userLevel >= 6 && gp >= tokenCost && (
            <>
              <p className="giftshop-paragraph giftshop-paragraph--spaced">
                Because you are at least Level 6, you can also buy more tokens. One token costs <span className="giftshop-highlight">{tokenCost} GP</span>.
              </p>
              <form onSubmit={handleBuyToken} className="giftshop-form">
                <button
                  type="submit"
                  className="giftshop-btn"
                  disabled={loadingBuy}
                >
                  {loadingBuy ? 'Buying...' : 'Buy Token'}
                </button>
              </form>
            </>
          )}
        </>
      )}
      <ShopMessage message={message} />
    </div>
  )
}

// Buy Eggs section
const BuyEggs = ({ data, onUpdate }) => {
  const [loading, setLoading] = useState(false)
  const [loadingFive, setLoadingFive] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, gp, gpOptOut, easterEggs } = data

  if (gpOptOut) return null
  if (userLevel < 7) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Eggs</h3>
        <p className="giftshop-paragraph">
          You are not a high enough level to buy easter eggs yet. Please come back when you reach <LinkNode type="superdoc" title="The Everything2 Voting/Experience System" display="Level 7" />.
        </p>
      </div>
    )
  }

  const eggCost = 25
  const canAfford = gp >= eggCost
  const canAffordFive = gp >= eggCost * 5

  if (!canAfford) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">The Gift of Eggs</h3>
        <ShopMessage message={message} />
        <p className="giftshop-paragraph">
          You do not have enough GP to buy an easter egg right now. Please come back when you have at least {eggCost} GP.
        </p>
      </div>
    )
  }

  const handleBuy = async (amount) => {
    const setLoadingFn = amount === 5 ? setLoadingFive : setLoading
    setLoadingFn(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/buyeggs', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ amount }),
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: `${result.message} You now have ${plural(result.easterEggs, 'egg')}.` })
        onUpdate({ gp: result.newGP, easterEggs: result.easterEggs })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoadingFn(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">The Gift of Eggs</h3>
      <p className="giftshop-paragraph">
        You also can buy Easter Eggs if you want. Only <span className="giftshop-highlight">{eggCost} GP</span> per egg!
      </p>
      <p className="giftshop-paragraph">
        You currently have <span className="giftshop-highlight">{easterEggs || 'no'}</span> Easter Egg{easterEggs === 1 ? '' : 's'}.
      </p>
      <div className="giftshop-btn-row">
        <button
          onClick={() => handleBuy(1)}
          className="giftshop-btn"
          disabled={loading}
        >
          {loading ? 'Buying...' : 'Buy Easter Egg'}
        </button>
        {canAffordFive && (
          <button
            onClick={() => handleBuy(5)}
            className="giftshop-btn"
            disabled={loadingFive}
          >
            {loadingFive ? 'Buying...' : 'Buy Five (5) Easter Eggs'}
          </button>
        )}
      </div>
      <ShopMessage message={message} />
    </div>
  )
}

// Give Eggs section
const GiveEggs = ({ data, onUpdate }) => {
  const [recipient, setRecipient] = useState('')
  const [anonymous, setAnonymous] = useState(false)
  const [loading, setLoading] = useState(false)
  const [message, setMessage] = useState(null)

  const { userLevel, easterEggs } = data

  if (userLevel < 7) return null
  if (easterEggs < 1) {
    return (
      <div className="giftshop-section">
        <h3 className="giftshop-section-title">Give Eggs</h3>
        <ShopMessage message={message} />
        <p className="giftshop-paragraph">
          Give the gift of eggs! If you happen to have some easter eggs to spare, you can give one to another user as a gift.
        </p>
        <p className="giftshop-paragraph">
          Sorry, but it looks like you don't have any eggs to give away now. Please come back when you have an egg.
        </p>
      </div>
    )
  }

  const handleSubmit = async (e) => {
    e.preventDefault()
    setLoading(true)
    setMessage(null)

    try {
      const response = await fetch('/api/giftshop/giveegg', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        credentials: 'include',
        body: JSON.stringify({ recipient, anonymous }),
      })
      const result = await response.json()

      if (result.success) {
        setMessage({ type: 'success', text: result.message })
        setRecipient('')
        onUpdate({ easterEggs: result.easterEggs })
      } else {
        setMessage({ type: 'error', text: result.error })
      }
    } catch (err) {
      setMessage({ type: 'error', text: 'An error occurred. Please try again.' })
    } finally {
      setLoading(false)
    }
  }

  return (
    <div className="giftshop-section">
      <h3 className="giftshop-section-title">Give Eggs</h3>
      <p className="giftshop-paragraph">
        Give the gift of eggs! If you happen to have some easter eggs to spare, you can give one to another user as a gift.
        Please use this to encourage newbies.
      </p>
      <form onSubmit={handleSubmit} className="giftshop-form">
        <div className="giftshop-form-row">
          <span className="giftshop-label">Who's the lucky noder?</span>
          <input
            type="text"
            value={recipient}
            onChange={(e) => setRecipient(e.target.value)}
            className="giftshop-input giftshop-input--wide"
            placeholder="username"
            required
          />
        </div>
        <div className="giftshop-form-row">
          <label>
            <input
              type="checkbox"
              checked={anonymous}
              onChange={(e) => setAnonymous(e.target.checked)}
              className="giftshop-checkbox"
            />
            Give anonymously
          </label>
          <button
            type="submit"
            className="giftshop-btn"
            disabled={loading}
          >
            {loading ? 'Giving...' : 'Egg them!'}
          </button>
        </div>
      </form>
      <ShopMessage message={message} />
    </div>
  )
}

// Self Examination section
const SelfExamination = ({ data }) => {
  const { gpOptOut, gp, easterEggs, tokens } = data

  return (
    <div className="giftshop-self-exam">
      <h3 className="giftshop-section-title">Self Eggsamination</h3>
      {gpOptOut ? (
        <p className="giftshop-paragraph">
          You currently have <span className="giftshop-highlight">{easterEggs || 0}</span> easter egg{easterEggs === 1 ? '' : 's'} and <span className="giftshop-highlight">{tokens || 0}</span> token{tokens === 1 ? '' : 's'}.
        </p>
      ) : (
        <p className="giftshop-paragraph">
          You currently have <span className="giftshop-highlight">{gp} GP</span>, <span className="giftshop-highlight">{easterEggs || 0}</span> easter egg{easterEggs === 1 ? '' : 's'}, and <span className="giftshop-highlight">{tokens || 0}</span> token{tokens === 1 ? '' : 's'}.
        </p>
      )}
    </div>
  )
}

// Main component
const E2GiftShop = ({ user }) => {
  const { data, error } = usePageData('/api/giftshop/status')

  if (error) return <p className="error-message">{error}</p>
  if (!data) return <p>Loading...</p>
  return <Shop data={{ ...data, userLevel: data.level }} user={user} />
}

const Shop = ({ data, user }) => {
  const [shopData, setShopData] = useState(data)
  const viewer = user || window.e2?.user || {}

  const handleUpdate = useCallback((updates) => {
    setShopData(prev => ({ ...prev, ...updates }))

    // Dispatch event to update E2ReactRoot state (updates epicenter, etc.)
    // Map gift shop data keys to user object keys
    const userUpdates = {}
    if (updates.gp !== undefined) userUpdates.gp = updates.gp
    if (updates.votesLeft !== undefined) userUpdates.votesleft = updates.votesLeft
    if (updates.coolsLeft !== undefined) userUpdates.coolsleft = updates.coolsLeft

    if (Object.keys(userUpdates).length > 0) {
      window.dispatchEvent(new CustomEvent('e2:userUpdate', { detail: userUpdates }))
    }
  }, [])

  return (
    <div className="giftshop-container">
      <div className="giftshop-header">
        <h2 className="giftshop-title">Welcome to the Everything2 Gift Shop!</h2>
      </div>

      <GiftOfStar data={shopData} user={viewer} onUpdate={handleUpdate} />
      <GiftOfSanctity data={shopData} user={viewer} />
      <BuyVotes data={shopData} user={viewer} onUpdate={handleUpdate} />
      <GiveVotes data={shopData} user={viewer} onUpdate={handleUpdate} />
      <GiftOfChing data={shopData} user={viewer} onUpdate={handleUpdate} />
      <BuyChing data={shopData} user={viewer} onUpdate={handleUpdate} />
      <GiftOfTopic data={shopData} user={viewer} onUpdate={handleUpdate} />
      <BuyEggs data={shopData} user={viewer} onUpdate={handleUpdate} />
      <GiveEggs data={shopData} user={viewer} onUpdate={handleUpdate} />
      <SelfExamination data={shopData} user={viewer} />
    </div>
  )
}

export default E2GiftShop
