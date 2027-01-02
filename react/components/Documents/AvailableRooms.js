import React, { useState } from 'react';
import ParseLinks from '../ParseLinks';
import { usePageData } from '../../hooks/usePageData';
import Loading from '../Loading';

// One of these, at random, heads the list
const QUIPS = [
  'Yeah, yeah, get a room...',
  "I'll take door number three...",
  "Hey, that's a llama back there!",
  'Three doors, down, on your right, just past [Political Asylum]',
  "They can't ALL be locked!?",
  'Why be so stuffed up in a room? [Go outside]!',
];

/**
 * AvailableRooms - List of available chat rooms
 * Styles in CSS: .available-rooms__*
 */
const AvailableRooms = () => {
  const { data, error } = usePageData('/api/chatroom/rooms');
  const [quip] = useState(() => QUIPS[Math.floor(Math.random() * QUIPS.length)]);

  if (error) return <div className="available-rooms"><p className="available-rooms__error">{error}</p></div>;
  if (!data) return <div className="available-rooms"><Loading /></div>;

  return (
    <div className="available-rooms">
      <p className="available-rooms__quip">
        <ParseLinks>{quip}</ParseLinks>
      </p>
      <p className="available-rooms__go-outside">
        ..or you could <a href="/?node=go%20outside">go outside</a>
      </p>
      <ul className="available-rooms__list">
        {data.rooms.map((room) => (
          <li key={room.node_id}>
            <a href={`/?node_id=${room.node_id}`}>{room.title}</a>
          </li>
        ))}
      </ul>
    </div>
  );
};

export default AvailableRooms;
