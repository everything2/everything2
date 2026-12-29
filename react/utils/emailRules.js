/**
 * Email and real name limits for the sign up and profile forms (#4914).
 *
 * The server enforces the same limits (max_email_length in Everything::Node::user,
 * max_realname_length, email_problem) in POST /api/signup and POST /api/user/edit.
 * user.email used to hold 40 characters and prod cut longer addresses off silently.
 */
export const MAX_EMAIL_LENGTH = 254 // the most SMTP can deliver (RFC 5321)
export const MAX_REALNAME_LENGTH = 40
