import React, { useEffect, useState } from 'react';
import { renderE2Content } from '../Editor/E2HtmlSanitizer';

/**
 * Room - Chat room entry/display page. Opening it is walking in.
 * Styles in CSS: .room__*
 */
export default function Room({ data, user = {} }) {
  const { room, can_enter, go_outside_id } = data;
  const [entered, setEntered] = useState(can_enter ? null : false);
  const [roomLocked, setRoomLocked] = useState(room.roomlocked ? 1 : 0);
  const [lockError, setLockError] = useState('');

  useEffect(() => {
    if (!can_enter) return;
    fetch('/api/chatroom/change_room', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
      credentials: 'same-origin',
      body: JSON.stringify({ room_id: room.node_id }),
    })
      .then((res) => res.json())
      .catch(() => ({}))
      .then((answer) => {
        setEntered(!!answer.success);
        // Tell the sidebar
        if (answer.success) window.dispatchEvent(new CustomEvent('e2:otherUsersUpdate', { detail: answer }));
      });
  }, [room.node_id, can_enter]);

  // Admin lock/unlock -> POST /api/chatroom/lock_room (Everything::Node::room::admits enforces it).
  // Replaces the legacy ?roomlocked= page-reload link.
  const toggleLock = async () => {
    const next = roomLocked ? 0 : 1;
    setLockError('');
    try {
      const res = await fetch('/api/chatroom/lock_room', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'Accept': 'application/json' },
        credentials: 'same-origin',
        body: JSON.stringify({ room_id: room.node_id, locked: next }),
      });
      const d = await res.json();
      if (res.ok && d.success) {
        setRoomLocked(d.roomlocked ? 1 : 0);
      } else {
        setLockError(d.error || `Could not ${next ? 'lock' : 'unlock'} the room`);
      }
    } catch (e) {
      setLockError(`Could not ${next ? 'lock' : 'unlock'} the room: ${e.message}`);
    }
  };

  // Get sanitized HTML for doctext
  const getRenderedDoctext = () => {
    if (!room.doctext) return '';
    const { html } = renderE2Content(room.doctext);
    return html;
  };

  return (
    <div className="room">
      {/* Admin lock/unlock toggle */}
      {!!user.admin && (
        <div className="room__admin-controls">
          <button
            type="button"
            onClick={toggleLock}
            className="room__lock-link"
          >
            {roomLocked ? 'unlock' : 'lock'}
          </button>
          {lockError && <span role="alert"> {lockError}</span>}
        </div>
      )}

      {/* Entry status message */}
      <p className="room__status-message" role="status">
        {entered === true && <>You walk into {room.title}</>}
        {entered === false && <>You cannot go into {room.title}, I&apos;m sorry.</>}
      </p>

      {/* Room description */}
      {room.doctext && (
        <div
          className="room__description"
          dangerouslySetInnerHTML={{ __html: getRenderedDoctext() }}
        />
      )}

      {/* Go outside link */}
      {go_outside_id > 0 && (
        <p className="room__go-outside">
          (<a href={`/?node_id=${go_outside_id}`}>go outside</a>)
        </p>
      )}
    </div>
  );
}
