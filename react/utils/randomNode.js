import api from './api'
// Navigate to a random content node via the randomnode API (was op=randomnode).
// The API reads the randomnodes DataStash and returns a { node_id }; we then
// hard-navigate to /node/<id>. #4335 Phase 3.
export async function goToRandomNode() {
  try {
    const data = await api.get('/api/randomnode')
    if (data.node_id) {
      window.location.href = `/node/${data.node_id}`
    }
  } catch (err) {
    // no-op: leave the user where they are on failure
  }
}
