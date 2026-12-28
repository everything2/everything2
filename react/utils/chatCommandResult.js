/**
 * What to tell somebody whose chat command worked but shows nothing in the room: /msg, /help and
 * /macro. Null for anything else, which they see in the chatter itself.
 *
 * @param {string} message - what they typed
 * @param {Object} data - the answer from /api/chatter/create; its info wins (what a macro did)
 */
export const chatCommandResult = (message, data) => {
  const [, command] = message.trim().match(/^\/(msg|tell|help|macro)\b/i) || []
  if (!command) return null
  return data.info || (command.toLowerCase() === 'help' ? 'Help sent to your messages' : 'Message sent')
}

export default chatCommandResult
