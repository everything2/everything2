import React from 'react';
import { usePageData } from '../../hooks/usePageData';
import Loading from '../Loading';

export default function E2SpermCounter() {
  const { data, error } = usePageData('/api/e2_sperm_counter');
  if (error) return <div className="sperm-counter"><p>{error}</p></div>;
  if (!data) return <div className="sperm-counter"><Loading /></div>;

  return (
    <div className="sperm-counter">
      <p>E2 Users world wide have</p>
      <p className="sperm-counter__number">
        {data.total_sperm.toLocaleString('en-US')}
      </p>
      <p>sperm swimming around.</p>

      <p className="sperm-counter__online-intro">Currently online there are</p>
      <p className="sperm-counter__number">
        {data.online_sperm.toLocaleString('en-US')}
      </p>
      <p>being wasted now, as you node.</p>
    </div>
  );
}
