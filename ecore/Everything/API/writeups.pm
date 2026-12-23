package Everything::API::writeups;

use Moose;
extends 'Everything::API::nodes';

# Writeups are made by publishing a draft (POST /api/drafts/:id/publish), never created here
has 'CREATE_ALLOWED' => (is => 'ro', isa => 'Int', default => 0);

# Authors and editors edit writeups in place (InlineWriteupEditor)
has 'UPDATE_ALLOWED' => (is => 'ro', isa => 'Int', default => 1);

# Gate in-place writeuptype changes (issue #4224) before the inherited
# permission wrapper + generic field whitelist run. This only adds the
# editor-only restriction on 'definition'/'lede'; author/editor edit permission
# is still enforced by the parent's `around 'update' => _can_update_okay`.
#
# It MUST be an `around`, not a plain `sub update` override: a subclass method
# would shadow the parent's wrapped method and silently drop that permission
# check. As the most-derived modifier this runs first, sees the raw ($REQUEST,
# $id) route args, and on success delegates straight through to the permission
# wrapper via $orig.
#
# We pass the writeup's *current* type so a non-editor who already owns a
# restricted-type writeup can keep it while editing the body, and never gets
# silently downgraded -- the #3396 trap. Reject as HTTP 200 + success=0 so the
# JSON client sees a clean error, never mod_perl error HTML.
#
# On a successful *type change* we also rewrite the writeup's own node title to
# keep the "<e2node title> (<writeuptype>)" convention. That title is
# convention-only -- all links and navigation key off the parent e2node -- so
# rewriting it is safe and touches no permalinks. Done after $orig (which holds
# the permission check + the doctext/wrtype write) as a second small update.
around 'update' => sub
{
  my ($orig, $self, $REQUEST, $id) = @_;

  return $self->$orig($REQUEST, $id) if $REQUEST->user->is_guest;   # refused there

  my $postdata = $REQUEST->JSON_POSTDATA;
  my ($new_writeuptype, $type_is_changing);

  # A writeup's parent e2node is set when it's published; moving it is the reparent tool's
  # job, not an edit. Resending the current parent is harmless.
  if(ref($postdata) eq "HASH" and exists($postdata->{parent_e2node}))
  {
    my $writeup = $self->APP->node_by_id(int($id));
    if($writeup and $writeup->type and $writeup->type->title eq "writeup"
       and int($postdata->{parent_e2node} // 0) != int($writeup->NODEDATA->{parent_e2node} // 0))
    {
      return [$self->HTTP_OK, {success => 0, error => "parent_change_not_allowed",
        message => "A writeup can't be moved by editing it."}];
    }
  }

  if(ref($postdata) eq "HASH" and defined($postdata->{wrtype_writeuptype}))
  {
    my $writeup = $self->APP->node_by_id(int($id));

    # Only enforce on an actual writeup; anything else falls through to the
    # inherited wrapper, which returns the right 404/permission response.
    if($writeup and $writeup->type and $writeup->type->title eq "writeup")
    {
      $new_writeuptype = $self->APP->node_by_id(int($postdata->{wrtype_writeuptype}));
      unless($new_writeuptype and $new_writeuptype->type and $new_writeuptype->type->title eq "writeuptype")
      {
        $self->devLog("writeup update: invalid writeuptype id '".$postdata->{wrtype_writeuptype}."'");
        return [$self->HTTP_OK, {success => 0, error => "invalid_writeuptype", message => "Invalid writeup type."}];
      }

      my $current_type = $writeup->writeuptype;
      unless($self->APP->can_set_writeuptype({
        is_editor    => $REQUEST->user->is_editor,
        username     => $REQUEST->user->title,
        new_type     => $new_writeuptype->title,
        current_type => $current_type,
      }))
      {
        $self->devLog("writeup update: ".$REQUEST->user->title." may not set writeuptype '".$new_writeuptype->title."'");
        return [$self->HTTP_OK, {success => 0, error => "writeuptype_not_allowed",
          message => "The '".$new_writeuptype->title."' writeup type can only be set by editors."}];
      }

      $type_is_changing = (!defined($current_type)
        || lc($current_type) ne lc($new_writeuptype->title)) ? 1 : 0;
    }
  }

  # A published writeup always says something. Saving one with no text left in it sends it back
  # to the author's drafts (with the text it had), and cutting one to a few words tells the
  # editors who follow blanked writeups.
  my $just_blanked = 0;
  if(ref($postdata) eq "HASH" and exists($postdata->{doctext}))
  {
    my $writeup = $self->APP->node_by_id(int($id));
    if($writeup and $writeup->type and $writeup->type->title eq "writeup" and $writeup->can_update_node($REQUEST->user))
    {
      my $length = $self->APP->visible_text_length($postdata->{doctext});
      return $self->_unpublish_blanked($REQUEST->user, $writeup) unless $length;
      $just_blanked = ($length < 20 and $self->APP->visible_text_length($writeup->NODEDATA->{doctext}) >= 20);
    }
  }

  my $result = $self->$orig($REQUEST, $id);

  if($just_blanked and ref($result) eq "ARRAY" and $result->[0] == $self->HTTP_OK
     and ref($result->[1]) eq "HASH" and $result->[1]->{node_id})
  {
    my $writeup = $self->APP->node_by_id(int($id));
    my $parent  = $self->APP->node_by_id($writeup->NODEDATA->{parent_e2node} || 0);
    $self->APP->add_notification('blankedwriteup', 0, {
      node_id   => int($id),
      title     => ($parent ? $parent->title : $writeup->title),
      author_id => int($writeup->author_user),
    });
  }

  if($type_is_changing
     and ref($result) eq "ARRAY" and $result->[0] == $self->HTTP_OK
     and ref($result->[1]) eq "HASH" and $result->[1]->{node_id})
  {
    my $writeup = $self->APP->node_by_id(int($id));
    my $parent  = $self->APP->node_by_id($writeup->NODEDATA->{parent_e2node});
    if($parent and $parent->node_id)
    {
      my $new_title = $parent->title." (".$new_writeuptype->title.")";
      $writeup->update($REQUEST->user, {title => $new_title});
      $result->[1]->{title} = $new_title;
    }
  }

  return $result;
};

sub _unpublish_blanked
{
  my ($self, $user, $writeup) = @_;
  my $id = int($writeup->node_id);

  # As with removing one: an editor can't take down someone else's insured writeup
  if($writeup->author_user != $user->node_id and $self->DB->sqlSelect('publication_status', 'draft', "draft_id=$id"))
  {
    return [$self->HTTP_OK, {success => 0, error => 'writeup_insured',
      message => "This writeup is insured, so it can't be blanked."}];
  }

  unless($self->APP->unpublish_writeup($user->NODEDATA, $writeup->NODEDATA, 'blanked'))
  {
    return [$self->HTTP_OK, {success => 0, error => 'unpublish_failed', message => "The writeup couldn't be moved to drafts."}];
  }

  return [$self->HTTP_OK, {success => 1, unpublished => 1, node_id => $id,
    message => "A writeup can't be empty, so this one is back in drafts, with the text it had."}];
}

__PACKAGE__->meta->make_immutable;
1;
