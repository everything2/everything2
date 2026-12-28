// Props that let the keyboard work something clickable that isn't a <button>, usually because it
// holds more than a label: Tab reaches it, and Enter or Space does what a click does.
//
//   <div className="draft" {...pressable(() => open(draft))}>
//
// Without a function (nothing to do right now) it gives no props at all.
export const pressable = (onPress) => {
  if (!onPress) return {}
  return {
    role: 'button',
    tabIndex: 0,
    onClick: onPress,
    onKeyDown: (event) => {
      // A key pressed on a link or button inside belongs to that one
      if (event.target !== event.currentTarget) return
      if (event.key !== 'Enter' && event.key !== ' ') return
      event.preventDefault()    // Space scrolls the page
      onPress(event)
    }
  }
}
