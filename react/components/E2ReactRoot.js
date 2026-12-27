import React, { Suspense, lazy } from 'react'
import { urlParams } from '../utils/urlParams'

// EAGER LOADING: Guest-default nodelets (always needed for first page load)
// These are the nodelets shown to non-logged-in users per guest_nodelets config
import SignIn from './Nodelets/SignIn'
import RecommendedReading from './Nodelets/RecommendedReading'
import NewWriteups from './Nodelets/NewWriteups'

// LAZY LOADING: User-preference nodelets (only loaded when user has them enabled)
// Code splitting creates separate bundles, reducing initial page load time
const Vitals = lazy(() => import('./Nodelets/Vitals'))
const Epicenter = lazy(() => import('./Nodelets/Epicenter'))
const Developer = lazy(() => import('./Nodelets/Developer'))
const ReadThis = lazy(() => import('./Nodelets/ReadThis'))
const NewLogs = lazy(() => import('./Nodelets/NewLogs'))
const RandomNodes = lazy(() => import('./Nodelets/RandomNodes'))
const NeglectedDrafts = lazy(() => import('./Nodelets/NeglectedDrafts'))
const QuickReference = lazy(() => import('./Nodelets/QuickReference'))
const MasterControl = lazy(() => import('./Nodelets/MasterControl'))
const Statistics = lazy(() => import('./Nodelets/Statistics'))
const Notelet = lazy(() => import('./Nodelets/Notelet'))
const Categories = lazy(() => import('./Nodelets/Categories'))
const MostWanted = lazy(() => import('./Nodelets/MostWanted'))
const RecentNodes = lazy(() => import('./Nodelets/RecentNodes'))
const FavoriteNoders = lazy(() => import('./Nodelets/FavoriteNoders'))
const PersonalLinks = lazy(() => import('./Nodelets/PersonalLinks'))
const CurrentUserPoll = lazy(() => import('./Nodelets/CurrentUserPoll'))
const UsergroupWriteups = lazy(() => import('./Nodelets/UsergroupWriteups'))
const OtherUsers = lazy(() => import('./Nodelets/OtherUsers'))
const Chatterbox = lazy(() => import('./Nodelets/Chatterbox'))
const Messages = lazy(() => import('./Nodelets/Messages'))
const Notifications = lazy(() => import('./Nodelets/Notifications'))
const ForReview = lazy(() => import('./Nodelets/ForReview'))

import { E2IdleHandler } from './E2IdleHandler'
import ErrorBoundary from './ErrorBoundary'
import { SidebarAd } from './Layout/GoogleAds'
import { reportClientError } from '../utils/reportClientError'

const E2Constants = {"defaultGuestNode": 2030780, "defaultNode": 124}

// Loading fallback for lazy-loaded nodelets
// Reserve minimum height to prevent CLS (Cumulative Layout Shift)
const NodeletLoadingFallback = () => (
  <div className="nodelet-loading-fallback">
    <small>Loading...</small>
  </div>
)

class E2ReactRoot extends React.Component {

  getRandomNodesPhrase = () => {
    let choices = ['cousin','sibling','grandpa','grandma'];
    let person = choices[Math.floor(Math.random()*choices.length)];
    let rn = Math.random();

    let phrases = [
        `Nodes your ${person} would have liked:`,
        'After stirring Everything, these nodes rose to the top:',
        'Look at this mess the Death Borg made!',
        'Just another sprinkling of '+(rn<0.5?'indeterminacy':'randomness'),
        'The '+(rn<0.5?'best':'worst')+' nodes of all time:',
        (rn<0.5?'Drink up!':'Food for thought:'),
        'Things you could have written:',
        'What you are reading:',
        'Read this. You know you want to:',
        'Nodes to '+(rn<0.5?'live by':'die for')+':',
        'Little presents from the Node Fairy:'
     ];

     return phrases[Math.floor(Math.random()*phrases.length)];
  }

  constructor(props) {
    super(props)
    let initialState = {
      user: {},
      node: {},
      guest: true,
      lastCommit: "",

      use_local_assets: 0,
      assets_location: "",

      developerNodelet: {page: {}, news: {}},

      newWriteups: [],

      // Section display
      vit_maintenance: true,
      vit_nodeinfo: true,
      vit_list: true,
      vit_nodeutil: true,
      vit_misc: true,

      edn_util: true,
      edn_edev: true,

      num_newwus: 20,
      nw_nojunk: false,
      collapsedNodelets: '',

      newwriteups_show: true,
      everythingdeveloper_show: true,
      vitals_show: true,
      epicenter_show: true,
      recommendedreading_show: true,
      newlogs_show: true,
      randomnodes_show: true,
      neglecteddrafts_show: true,
      quickreference_show: true,
      mastercontrol_show: true,
      statistics_show: true,
      categories_show: true,
      mostwanted_show: true,
      recentnodes_show: true,
      favoritenoders_show: true,
      personallinks_show: true,
      currentuserpoll_show: true,
      usergroupwriteups_show: true,
      otherusers_show: true,
      chatterbox_show: true,
      notelet_show: true,

      signin_show: false,

      coolnodes: [],
      staffpicks: [],
      daylogLinks: [],
      newLogs: [],
      news: [],

      randomNodes: [],

      neglectedDrafts: {},

      epicenter: {},

      loginMessage: "",

      quickRefSearchTerm: "",

      // Track current room ID for chatterbox filtering
      currentRoomId: null,

      // Room name and topic for chatterbox display
      roomName: null,
      roomTopic: null
    }

    const toplevelkeys = ["user","node","developerNodelet","newWriteups","lastCommit","architecture","collapsedNodelets","coolnodes","staffpicks","daylogLinks", "newLogs", "news", "randomNodes","neglectedDrafts", "quickRefSearchTerm", "epicenter", "masterControl", "statistics", "categories", "currentNodeId", "nodeCategories", "bounties", "recentNodes", "favoriteWriteups", "personalLinks", "canAddCurrent", "currentNodeTitle", "currentPoll", "usergroupData", "otherUsersData", "noteletData", "messagesData", "notificationsData", "forReviewData", "nodeletorder"]
    const managedNodelets = ["newwriteups","vitals","epicenter","everythingdeveloper","recommendedreading","readthis","newlogs","neglecteddrafts","quickreference","mastercontrol","statistics","categories","mostwanted","recentnodes","favoritenoders","personallinks","currentuserpoll","usergroupwriteups","otherusers","chatterbox","messages","notifications","forreview","randomnodes","notelet"]

    toplevelkeys.forEach((key) => {
      initialState[key] = e2[key]
    })

    // Initialize currentRoomId from user's in_room
    if (e2.user && e2.user.in_room !== undefined) {
      initialState.currentRoomId = e2.user.in_room
    }

    // Initialize room name and topic from chatterbox data
    if (e2.chatterbox) {
      initialState.roomName = e2.chatterbox.roomName
      initialState.roomTopic = e2.chatterbox.roomTopic
    }

    initialState['randomNodesPhrase'] = this.getRandomNodesPhrase();

    const nodeletSections = {"vit": ["maintenance","nodeinfo","list","nodeutil","misc"], "edn": ["util","edev"], "rtn": ["cwu","edc","nws"], "epi": ["admins","ces"], "stat": ["personal","fun","advancement"]}

    Object.keys(nodeletSections).forEach((nodelet) => {
      nodeletSections[nodelet].forEach((section) => {
        const prefKey = nodelet+"_hide"+section;
        // Default to showing section if preference is undefined or 0
        // Hide section only if preference is explicitly set to 1
        // Use Number() to handle string values from user preferences
        initialState[nodelet+"_"+section] = (Number(e2.display_prefs[prefKey]) !== 1);
      })
    })

    if(e2["guest"] == 0)
    {
      initialState["guest"] = false
    }

    if(initialState["guest"])
    {
      initialState["loginGoto"] = initialState["node"]["node_id"]

      if(initialState["loginGoto"] == E2Constants["defaultGuestNode"])
      {
        initialState["loginGoto"] = E2Constants["defaultNode"]
      }

      if(urlParams().flag("trylogin"))
      {
        initialState["loginMessage"] = "Login failed. Try resetting your password or contacting support"
        initialState["signin_show"] = true
      }
    }

    initialState["num_newwus"] = e2.display_prefs["num_newwus"]
    initialState["nw_nojunk"] = e2.display_prefs["nw_nojunk"]

    managedNodelets.forEach((nodelet) => {
      let keyname = nodelet + "_show"
      const collapsedNodelets = initialState['collapsedNodelets'] || ''
      if(collapsedNodelets.match(nodelet+'!'))
      {
        initialState[keyname] = false
      }else{
        initialState[keyname] = true
      }
    })

    this.state = initialState

    this.idleTimer = null
    this.onPrompt = this.onPrompt.bind(this)
    this.onIdle = this.onIdle.bind(this)
    this.onAction = this.onAction.bind(this)
    this.onActive = this.onActive.bind(this)
  }

  onPrompt = () => {}
  onIdle = () => {}
  onActive = () => {}
  onAction = () => {}


  componentDidMount() {
    // Listen for user state updates from other components (e.g., gift shop buying votes)
    window.addEventListener('e2:userUpdate', this.handleUserUpdate)
    // Listen for room topic updates from gift shop
    window.addEventListener('e2:roomTopicUpdate', this.handleRoomTopicUpdate)
    // Create Room and the Decloaker change who and where the user is
    window.addEventListener('e2:otherUsersUpdate', this.handleOtherUsersUpdate)
  }

  componentWillUnmount() {
    window.removeEventListener('e2:userUpdate', this.handleUserUpdate)
    window.removeEventListener('e2:roomTopicUpdate', this.handleRoomTopicUpdate)
    window.removeEventListener('e2:otherUsersUpdate', this.handleOtherUsersUpdate)
  }

  handleUserUpdate = (event) => {
    const updates = event.detail
    if (updates) {
      // Update user state with the provided changes
      this.setState(prevState => ({
        user: { ...prevState.user, ...updates }
      }))
      // Also update window.e2.user for consistency
      if (window.e2?.user) {
        Object.assign(window.e2.user, updates)
      }
    }
  }

  // A new topic for the room outside
  handleRoomTopicUpdate = (event) => {
    const { roomTopic } = event.detail || {}
    if (roomTopic !== undefined && !this.state.currentRoomId) {
      this.setState({ roomTopic })
    }
  }

  apiEndpoint = () => {
    return location.protocol + '//' + location.host + '/api'
  }

  updatePreference = async (payload) => {
    let currentPreferences = {}
    fetch (this.apiEndpoint() + '/preferences/set', {method: "post", credentials: "same-origin", mode: "same-origin", headers: {"Content-Type": "application/json"}, body: JSON.stringify(payload)})
      .then(resp => {
        if(resp.status === 200) {
          return resp.json()
        } else {
          return Promise.reject("e2error")
        }
      })
      .then(dataReceived => {
        currentPreferences = dataReceived
      })
      .catch(err => {
        if(err === "e2error") return
        reportClientError('network_error', err.message, {
          action: 'saving a preference',
          request_url: '/api/preferences/set',
          request_method: 'POST'
        }, err.stack)
      })
    return currentPreferences
  } 

  refreshNewWriteups = async () => {
    const lists = [['newWriteups', '/newwriteups']]
    // Only members with the New Logs nodelet have that list to refresh
    if (this.state.newLogs.length !== 0) lists.push(['newLogs', '/newwriteups/logs'])
    const idleString = this.idleTimer.isIdle() ? '?ajaxIdle=1' : ''

    await Promise.all(lists.map(async ([key, path]) => {
      try {
        const resp = await fetch(this.apiEndpoint() + path + idleString, {credentials: "same-origin", mode: "same-origin"})
        if (resp.status !== 200) return
        const list = await resp.json()
        if (Array.isArray(list) && list.length > 0) this.setState({[key]: list})
      } catch {
        // A dropped connection: keep the list we have, the next refresh tries again
      }
    }))
  }

  toggleSection = async (event,sectionid) => {
    let setPreferenceTo = !this.state[sectionid]
    let legacyPreferenceKey = sectionid.replace(/_/g,"_hide")
    this.setState({[sectionid]: setPreferenceTo})
    return await this.updatePreference({[legacyPreferenceKey]: +!setPreferenceTo})
  }

  showNodelet = async (nodelet, showme) => {
    let prefname = nodelet.toLowerCase()
    prefname = prefname.replace(' ','')+'!'

    var replacement = new RegExp(prefname,'g')
    // Ensure collapsedNodelets is always a string (may be undefined if preference was deleted)
    var currentCollapsed = this.state.collapsedNodelets || ''
    var collapsedPref = currentCollapsed.replace(replacement,'')

    if(!showme)
    {
      collapsedPref += prefname
    }

    this.setState({collapsedNodelets: collapsedPref})

    if(this.state.guest)
    {
      return true
    }else{
      return await this.updatePreference({'collapsedNodelets': collapsedPref})
    }
  }

  newWriteupsChange = async (amount) => {
    await this.updatePreference({"num_newwus": amount})
    this.setState({"num_newwus": amount})
    return amount
  }

  noJunkChange = async (value) => {
    await this.updatePreference({"nw_nojunk": +value})
    this.setState({"nw_nojunk": value})
    return value
  }

  editorHideWriteupChange = async (nodeid,notnew) => {
    let verb = (notnew)?('hide'):('show')
    await fetch (this.apiEndpoint() + '/hidewriteups/' + nodeid + '/action/' + verb, {credentials: "same-origin", mode: "same-origin"})
      .then((resp) => {
        if(resp.status === 200) {
          return resp.json()
        }else{
          return Promise.reject("e2error")
        }
      })
      .then((dataReceived) => {
        return dataReceived
      })
      .catch(err => {
        if(err === "e2error") return
        reportClientError('network_error', err.message, {
          action: 'hiding or showing a writeup',
          request_url: '/api/hidewriteups/' + nodeid + '/action/' + verb
        }, err.stack)
      })
    await this.refreshNewWriteups()
    return notnew
  }

  handleOtherUsersUpdate = (event) => this.updateOtherUsersData(event.detail)

  updateOtherUsersData = (data) => {
    // Update otherUsersData and extract currentRoomId for chatterbox filtering
    const newState = {}

    // Handle both cases: data is the full response object or just otherUsersData
    const otherUsersData = data.otherUsersData || data
    newState.otherUsersData = otherUsersData

    if (otherUsersData && otherUsersData.currentRoomId !== undefined) {
      newState.currentRoomId = otherUsersData.currentRoomId
    }

    // Update room name and topic if provided (from change_room or create_room API)
    if (data.room_name !== undefined) {
      newState.roomName = data.room_name
    }
    if (data.room_topic !== undefined) {
      newState.roomTopic = data.room_topic
    }

    this.setState(newState)
    this.props.onOtherUsersUpdate?.(otherUsersData)
  }

  // Phase 3: Render individual nodelets based on name (no more Portals)
  // Maps nodelet names (lowercase with spaces) to their component JSX
  renderNodelet = (nodeletName) => {
    const nodeletComponents = {
      'vitals': () => (
        <Suspense fallback={<NodeletLoadingFallback />}>
          <Vitals
            id="vitals"
              key="vitals"
            maintenance={this.state.vit_maintenance}
            nodeinfo={this.state.vit_nodeinfo}
            list={this.state.vit_list}
            nodeutil={this.state.vit_nodeutil}
            misc={this.state.vit_misc}
            toggleSection={this.toggleSection}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.vitals_show}
          />
        </Suspense>
      ),
      'epicenter': () => (
        <ErrorBoundary key="epicenter">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <Epicenter
              id="epicenter"
              user={this.state.user}
              localTimeUse={this.state.epicenter?.localTimeUse}
              userSettingsId={this.state.epicenter?.userSettingsId}
              helpPage={this.state.epicenter?.helpPage}
              experienceGain={this.state.epicenter?.experienceGain}
              gpGain={this.state.epicenter?.gpGain}
              serverTime={this.state.epicenter?.serverTime}
              localTime={this.state.epicenter?.localTime}
              showNodelet={this.showNodelet}
              nodeletIsOpen={this.state.epicenter_show}
            />
          </Suspense>
        </ErrorBoundary>
      ),
      'everything_developer': () => (
        <Suspense fallback={<NodeletLoadingFallback />}>
          <Developer
            id="everything_developer"
              key="everythingdeveloper"
            user={this.state.user}
            node={this.state.node}
            developerNodelet={this.state.developerNodelet}
            lastCommit={this.state.lastCommit}
            architecture={this.state.architecture}
            toggleSection={this.toggleSection}
            util={this.state.edn_util}
            edev={this.state.edn_edev}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.everythingdeveloper_show}
          />
        </Suspense>
      ),
      'new_writeups': () => (
        <ErrorBoundary key="newwriteups">
          <NewWriteups
            id="new_writeups"
              newWriteups={this.state.newWriteups}
            limit={this.state.num_newwus}
            noJunk={this.state.nw_nojunk}
            newWriteupsChange={this.newWriteupsChange}
            noJunkChange={this.noJunkChange}
            editorHideWriteupChange={this.editorHideWriteupChange}
            user={this.state.user}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.newwriteups_show}
          />
        </ErrorBoundary>
      ),
      'recommended_reading': () => (
        <ErrorBoundary key="recommendedreading">
          <RecommendedReading
            id="recommended_reading"
              coolnodes={this.state.coolnodes}
            staffpicks={this.state.staffpicks}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.recommendedreading_show}
          />
        </ErrorBoundary>
      ),
      'readthis': () => (
        <ErrorBoundary key="readthis">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <ReadThis
            id="readthis"
              coolnodes={this.state.coolnodes}
            staffpicks={this.state.staffpicks}
            news={this.state.news}
            cwu_show={this.state.rtn_cwu}
            edc_show={this.state.rtn_edc}
            nws_show={this.state.rtn_nws}
            toggleSection={this.toggleSection}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.readthis_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'new_logs': () => (
        <ErrorBoundary key="newlogs">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <NewLogs
            id="new_logs"
            newLogs={this.state.newLogs}
            daylogLinks={this.state.daylogLinks}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.newlogs_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'random_nodes': () => (
        <ErrorBoundary key="randomnodes">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <RandomNodes
            id="random_nodes"
              randomNodes={this.state.randomNodes}
            randomNodesPhrase={this.state.randomNodesPhrase}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.randomnodes_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'sign_in': () => (
        <ErrorBoundary key="signin">
          <SignIn
            id="sign_in"
              nodeletIsOpen={this.state.signin_show}
            user={this.state.user}
            loginGoto={this.state.loginGoto}
            loginMessage={this.state.loginMessage}
          />
        </ErrorBoundary>
      ),
      'neglected_drafts': () => (
        <ErrorBoundary key="neglecteddrafts">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <NeglectedDrafts
            id="neglected_drafts"
              showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.neglecteddrafts_show}
            neglectedDrafts={this.state.neglectedDrafts}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'quick_reference': () => (
        <ErrorBoundary key="quickreference">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <QuickReference
            id="quick_reference"
              showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.quickreference_show}
            quickRefSearchTerm={this.state.quickRefSearchTerm}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'master_control': () => (
        <ErrorBoundary key="mastercontrol">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <MasterControl
            id="master_control"
              user={this.state.user}
            adminSearchForm={this.state.masterControl?.adminSearchForm}
            nodeToolsetData={this.state.masterControl?.nodeToolsetData}
            nodeNotesData={this.state.masterControl?.nodeNotesData}
            currentUserId={this.state.currentUserId}
            adminSection={this.state.masterControl?.adminSection}
            ceSection={this.state.masterControl?.ceSection}
            epi_admins={this.state.epi_admins}
            epi_ces={this.state.epi_ces}
            toggleSection={this.toggleSection}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.mastercontrol_show}
            lastCommit={this.state.lastCommit}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'statistics': () => (
        <ErrorBoundary key="statistics">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <Statistics
            id="statistics"
              statistics={this.state.statistics}
            stat_personal={this.state.stat_personal}
            stat_fun={this.state.stat_fun}
            stat_advancement={this.state.stat_advancement}
            toggleSection={this.toggleSection}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.statistics_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'categories': () => (
        <ErrorBoundary key="categories">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <Categories
              id="categories"
              categories={this.state.categories}
              currentNodeId={this.state.currentNodeId}
              nodeCategories={this.state.nodeCategories}
              updateNodeCategories={(cats) => this.setState({ nodeCategories: cats })}
              user={this.state.user}
              showNodelet={this.showNodelet}
              nodeletIsOpen={this.state.categories_show}
            />
          </Suspense>
        </ErrorBoundary>
      ),
      'most_wanted': () => (
        <ErrorBoundary key="mostwanted">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <MostWanted
            id="most_wanted"
              bounties={this.state.bounties}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.mostwanted_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'recent_nodes': () => (
        <ErrorBoundary key="recentnodes">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <RecentNodes
            id="recent_nodes"
              recentNodes={this.state.recentNodes}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.recentnodes_show}
            onClearTracks={() => this.setState({ recentNodes: [] })}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'favorite_noders': () => (
        <ErrorBoundary key="favoritenoders">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <FavoriteNoders
            id="favorite_noders"
              favoriteWriteups={this.state.favoriteWriteups}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.favoritenoders_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'personal_links': () => (
        <ErrorBoundary key="personallinks">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <PersonalLinks
            id="personal_links"
              personalLinks={this.state.personalLinks}
            canAddCurrent={this.state.canAddCurrent}
            currentNodeId={this.state.currentNodeId}
            currentNodeTitle={this.state.currentNodeTitle}
            isGuest={this.state.guest}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.personallinks_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'current_user_poll': () => (
        <ErrorBoundary key="currentuserpoll">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <CurrentUserPoll
              id="current_user_poll"
              currentPoll={this.state.currentPoll}
              user={this.state.user}
              showNodelet={this.showNodelet}
              nodeletIsOpen={this.state.currentuserpoll_show}
            />
          </Suspense>
        </ErrorBoundary>
      ),
      'usergroup_writeups': () => (
        <ErrorBoundary key="usergroupwriteups">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <UsergroupWriteups
            id="usergroup_writeups"
              usergroupData={this.state.usergroupData}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.usergroupwriteups_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'other_users': () => (
        <ErrorBoundary key="otherusers">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <OtherUsers
            id="other_users"
              otherUsersData={this.state.otherUsersData}
            onOtherUsersDataUpdate={this.updateOtherUsersData}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.otherusers_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'chatterbox': () => (
        <ErrorBoundary key="chatterbox">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <Chatterbox
            id="chatterbox"
              user={this.props.e2?.user}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.chatterbox_show}
            borged={this.props.e2?.chatterbox?.borged}
            numborged={this.props.e2?.chatterbox?.numborged}
            chatSuspended={Boolean(this.props.e2?.chatterbox?.chatSuspended)}
            publicChatterOff={Boolean(this.props.e2?.chatterbox?.publicChatterOff)}
            easterEggs={this.props.e2?.chatterbox?.easterEggs || 0}
            isGuest={Boolean(this.state.guest)}
            showMessagesInChatterbox={Boolean(this.props.e2?.chatterbox?.showMessagesInChatterbox)}
            miniMessages={this.props.e2?.chatterbox?.miniMessages}
            showHelp={this.props.e2?.user?.level < 2}
            roomTopic={this.state.roomTopic}
            roomName={this.state.roomName}
            currentRoom={this.state.currentRoomId}
            initialMessages={this.props.e2?.chatterbox?.messages}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'messages': () => (
        <ErrorBoundary key="messages">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <Messages
            id="messages"
              initialMessages={this.props.e2?.messagesData}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.messages_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'notifications': () => (
        <ErrorBoundary key="notifications">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <Notifications
            id="notifications"
              notificationsData={this.props.e2?.notificationsData}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.notifications_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'for_review': () => (
        <ErrorBoundary key="forreview">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <ForReview
            id="for_review"
              forReviewData={this.props.e2?.forReviewData}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.forreview_show}
          />
          </Suspense>
        </ErrorBoundary>
      ),
      'notelet': () => (
        <ErrorBoundary key="notelet">
          <Suspense fallback={<NodeletLoadingFallback />}>
            <Notelet
            id="notelet"
              noteletData={this.state.noteletData}
            showNodelet={this.showNodelet}
            nodeletIsOpen={this.state.notelet_show}
          />
          </Suspense>
        </ErrorBoundary>
      )
    }

    const renderFn = nodeletComponents[nodeletName]
    return renderFn ? renderFn() : null
  }

  render() {
    // Phase 3: React owns sidebar content (not the wrapper - that's in zen.mc)
    // Get nodeletorder from state (passed from backend via window.e2)
    // Filter out sign_in since it's rendered separately for guests
    const nodeletorder = (this.state.nodeletorder || []).filter(name => name !== 'sign_in')
    const isGuest = this.state.guest

    return <>
      <E2IdleHandler
        ref={ref => { this.idleTimer = ref }}
        timeout={1000*5*60}
      />

      {/* SignIn rendered separately for guest users (not in nodeletorder) */}
      {isGuest && this.renderNodelet('sign_in')}

      {/* Sidebar ad for guests - shown after sign in nodelet */}
      {isGuest && <SidebarAd show={true} />}

      {/* Phase 3: Render nodelets directly (React mounts inside sidebar div) */}
      {/* For guests, inject an ad between recommended_reading and new_writeups */}
      {nodeletorder.map((nodeletName) => (
        <React.Fragment key={nodeletName}>
          {this.renderNodelet(nodeletName)}
          {/* Ad after recommended_reading for guests */}
          {isGuest && nodeletName === 'recommended_reading' && <SidebarAd show={true} />}
          {/* Ad after new_writeups for guests */}
          {isGuest && nodeletName === 'new_writeups' && <SidebarAd show={true} />}
        </React.Fragment>
      ))}
    </>
  }
}

export default E2ReactRoot;
