import React from 'react';
import { formatDate } from '../../utils/dateFormat';
import { usePageData } from '../../hooks/usePageData';
import Loading from '../Loading';

const YEAR_MS = 365 * 24 * 60 * 60 * 1000;

/**
 * MyRecentWriteups - User writeup count since last year
 * Styles in CSS: .my-recent-writeups__*
 */
const MyRecentWriteups = ({ user = {} }) => {
  const { data, error } = usePageData('/api/my_recent_writeups');

  if (error) return <div className="my-recent-writeups"><p>{error}</p></div>;
  if (!data) return <div className="my-recent-writeups"><Loading /></div>;

  const { writeup_count } = data;
  const one_year_ago = formatDate(new Date(Date.now() - YEAR_MS), { weekday: 'long' });
  const user_id = user.node_id;

  return (
    <div className="my-recent-writeups">
      <p className="my-recent-writeups__text">
        Since one year ago, on <strong>{one_year_ago}</strong>,{' '}
        <a href={`/?node_id=${user_id}`} className="my-recent-writeups__link">you</a> have published{' '}
        <strong>{writeup_count}</strong> writeup{writeup_count !== 1 ? 's' : ''}.
      </p>
    </div>
  );
};

export default MyRecentWriteups;
