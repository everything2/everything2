import React from 'react'
import LoginForm from '../LoginForm'
import LinkNode from '../LinkNode'
import { returnPathFromLocation } from '../../utils/returnPath'

/**
 * The login page. A page that needs a signed-in member sends guests here with ?return=<path>;
 * signing in takes them back there (#4895). Without one, signing in goes to the front page.
 */
const Login = ({ user }) => {
  const returnTo = returnPathFromLocation()
  const signedIn = !!(user && user.node_id && !user.guest)

  if (signedIn) {
    return (
      <div className="login-page">
        <h2 className="login-page__heading">Already signed in</h2>
        <p className="login-page__text">
          You're already signed in as <LinkNode type="user" title={user.title} />.
        </p>
        {returnTo && (
          <div className="login-page__link-list">
            <a href={returnTo} className="login-page__link login-page__link--primary">
              Continue to the page you were opening
            </a>
          </div>
        )}
      </div>
    )
  }

  return (
    <div className="login-page">
      <h2 className="login-page__heading">Sign In</h2>

      <p className="login-page__text login-page__text--welcome">
        {returnTo ? 'Sign in to see that page.' : 'Welcome to Everything2. Sign in to continue:'}
      </p>

      <LoginForm autoFocus={true} showForgotPassword={true} redirectTo={returnTo || '/'} />

      <div className="login-page__footer">
        <p>
          Don't have an account?{' '}
          <a href="/title/Sign%20Up" className="login-page__inline-link">Create one</a>!
        </p>
      </div>
    </div>
  )
}

export default Login
