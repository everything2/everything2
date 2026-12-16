package Everything::API::category;

use Moose;
use JSON;
use Encode qw(decode_utf8);
extends 'Everything::API';

# API endpoint for category operations
# Route: /api/category/*

sub routes {
  return {
    'create'          => 'create',
    'update'          => 'update_category',
    'update_meta'     => 'update_category_meta',
    'reorder_members' => 'reorder_members',
    'remove_member'   => 'remove_member',
    'add_member'      => 'add_member',
    'lookup_owner'    => 'lookup_owner',
    'list'            => 'list_categories',
    'node_categories' => 'node_categories'
  };
}

# POST /api/category/update
# Updates a category's description
sub update_category {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP  = $self->APP;
  my $DB   = $self->DB;

  # Must be logged in
  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Must be logged in to edit categories' }];
  }

  # Parse request body
  my $postdata = $REQUEST->POSTDATA;
  # do NOT decode_utf8 - decode_json expects UTF-8 bytes

  my $data;
  my $json_ok = eval {
    $data = JSON::decode_json($postdata);
    1;
  };
  unless ($json_ok && $data) {
    return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
  }

  my $node_id = $self->as_id($data->{node_id});
  my $doctext = $data->{doctext};

  unless ($node_id) {
    return [$self->HTTP_OK, { success => 0, error => 'node_id is required' }];
  }

  # Get the category node
  my $category = $APP->node_by_id($node_id);
  unless ($category) {
    return [$self->HTTP_OK, { success => 0, error => 'Category not found' }];
  }

  # Verify it's actually a category
  my $node_type = $category->NODEDATA->{type}{title} || '';
  unless ($node_type eq 'category') {
    return [$self->HTTP_OK, { success => 0, error => 'Node is not a category' }];
  }

  # Check permissions
  my $guest_user_id = $self->CONF->guest_user;
  my $is_public = $category->NODEDATA->{author_user} == $guest_user_id;
  my $can_edit = 0;

  if ($user->is_admin) {
    $can_edit = 1;
  }
  elsif ($category->NODEDATA->{author_user} == $user->node_id) {
    # User owns this category
    $can_edit = 1;
  }
  elsif ($is_public) {
    # Public category - any logged-in user can edit
    $can_edit = 1;
  }
  else {
    # Check if user is in the usergroup that maintains this category
    foreach my $ug (@{ $user->usergroup_memberships || [] }) {
      if ($ug->node_id == $category->NODEDATA->{author_user}) {
        $can_edit = 1;
        last;
      }
    }
  }

  unless ($can_edit) {
    return [$self->HTTP_OK, { success => 0, error => 'You do not have permission to edit this category' }];
  }

  # Update the category description
  # doctext can be empty/undefined - that's valid
  $doctext //= '';

  # updateNode writes the change and bumps the category's version, so every worker reloads it.
  my $NODE = $category->NODEDATA;
  $NODE->{doctext} = $doctext;
  my $result = $DB->updateNode($NODE, -1);

  if ($result) {
    return [$self->HTTP_OK, { success => 1, message => 'Category updated successfully' }];
  }
  else {
    return [$self->HTTP_OK, { success => 0, error => 'Failed to update category' }];
  }
}

# POST /api/category/update_meta
# Updates category title and/or owner (editors+ only)
sub update_category_meta {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP  = $self->APP;
  my $DB   = $self->DB;

  # Must be logged in as editor+
  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Must be logged in' }];
  }
  unless ($user->is_editor) {
    return [$self->HTTP_OK, { success => 0, error => 'Only editors can change category settings' }];
  }

  # Parse request body
  my $postdata = $REQUEST->POSTDATA;
  # do NOT decode_utf8 - decode_json expects UTF-8 bytes

  my $data;
  my $json_ok = eval {
    $data = JSON::decode_json($postdata);
    1;
  };
  unless ($json_ok && $data) {
    return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
  }

  my $node_id = $self->as_id($data->{node_id});
  unless ($node_id) {
    return [$self->HTTP_OK, { success => 0, error => 'node_id is required' }];
  }

  # Get the category node
  my $category = $APP->node_by_id($node_id);
  unless ($category) {
    return [$self->HTTP_OK, { success => 0, error => 'Category not found' }];
  }

  # Verify it's actually a category
  my $node_type = $category->NODEDATA->{type}{title} || '';
  unless ($node_type eq 'category') {
    return [$self->HTTP_OK, { success => 0, error => 'Node is not a category' }];
  }

  my %updates;

  # Handle title change
  if (defined $data->{title} && $data->{title} ne $category->title) {
    my $new_title = $APP->cleanNodeName($data->{title});

    unless ($new_title && length($new_title) > 0) {
      return [$self->HTTP_OK, { success => 0, error => 'Title cannot be empty' }];
    }

    # Check for duplicate category names
    my $existing = $DB->getNode($new_title, 'category');
    if ($existing && $existing->{node_id} != $node_id) {
      return [$self->HTTP_OK, { success => 0, error => "A category named '$new_title' already exists" }];
    }

    $updates{title} = $new_title;
  }

  # Handle owner change
  if (defined $data->{author_user}) {
    my $new_author_id = $data->{author_user};

    # Validate the new owner exists (user or usergroup)
    my $new_owner = $APP->node_by_id($new_author_id);
    unless ($new_owner) {
      return [$self->HTTP_OK, { success => 0, error => 'Invalid owner' }];
    }

    my $owner_type = $new_owner->NODEDATA->{type}{title} || '';
    my $guest_user_id = $self->CONF->guest_user;

    # Must be user, usergroup, or guest user
    unless ($owner_type eq 'user' || $owner_type eq 'usergroup' || $new_author_id == $guest_user_id) {
      return [$self->HTTP_OK, { success => 0, error => 'Owner must be a user or usergroup' }];
    }

    $updates{author_user} = $new_owner->node_id;
  }

  unless (%updates) {
    return [$self->HTTP_OK, { success => 1, message => 'No changes to save' }];
  }

  # updateNode writes the change and bumps the category's version, so every worker reloads it.
  my $NODE = $category->NODEDATA;
  @$NODE{keys %updates} = values %updates;
  my $result = $DB->updateNode($NODE, -1);

  if ($result) {
    return [$self->HTTP_OK, { success => 1, message => 'Category settings updated', title => $NODE->{title} }];
  }
  else {
    return [$self->HTTP_OK, { success => 0, error => 'Failed to update category settings' }];
  }
}

# POST /api/category/reorder_members
# Reorders category members (owner or editors)
sub reorder_members {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP  = $self->APP;
  my $DB   = $self->DB;

  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Must be logged in' }];
  }

  # Parse request body
  my $postdata = $REQUEST->POSTDATA;
  # do NOT decode_utf8 - decode_json expects UTF-8 bytes

  my $data;
  my $json_ok = eval {
    $data = JSON::decode_json($postdata);
    1;
  };
  unless ($json_ok && $data) {
    return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
  }

  my $node_id = $self->as_id($data->{node_id});
  my $member_ids = $data->{member_ids};

  unless ($node_id) {
    return [$self->HTTP_OK, { success => 0, error => 'node_id is required' }];
  }
  unless ($member_ids && ref($member_ids) eq 'ARRAY') {
    return [$self->HTTP_OK, { success => 0, error => 'member_ids array is required' }];
  }

  # Get the category node
  my $category = $APP->node_by_id($node_id);
  unless ($category) {
    return [$self->HTTP_OK, { success => 0, error => 'Category not found' }];
  }

  # Verify it's actually a category
  my $node_type = $category->NODEDATA->{type}{title} || '';
  unless ($node_type eq 'category') {
    return [$self->HTTP_OK, { success => 0, error => 'Node is not a category' }];
  }

  # Check permissions - editors can manage any category, owners can manage non-public
  my $guest_user_id = $self->CONF->guest_user;
  my $is_public = $category->NODEDATA->{author_user} == $guest_user_id;
  my $can_manage = 0;

  if ($user->is_editor) {
    $can_manage = 1;
  }
  elsif (!$is_public && $category->NODEDATA->{author_user} == $user->node_id) {
    $can_manage = 1;
  }
  elsif (!$is_public) {
    # Check usergroup membership
    foreach my $ug (@{ $user->usergroup_memberships || [] }) {
      if ($ug->node_id == $category->NODEDATA->{author_user}) {
        $can_manage = 1;
        last;
      }
    }
  }

  unless ($can_manage) {
    return [$self->HTTP_OK, { success => 0, error => 'You cannot manage members of this category' }];
  }

  # Get the category linktype
  my $category_linktype = $DB->getNode('category', 'linktype');
  my $linktype_id = $category_linktype->{node_id};

  # Update food values for each member in order
  my $food = 10;
  foreach my $member_id (grep { $_ } map { $self->as_id($_) } @$member_ids) {
    $DB->sqlUpdate(
      'links',
      { food => $food },
      "from_node = $node_id AND to_node = $member_id AND linktype = $linktype_id"
    );
    $food += 10;
  }

  return [$self->HTTP_OK, { success => 1, message => 'Member order updated' }];
}

# POST /api/category/remove_member
# Removes a node from a category (owner or editors)
sub remove_member {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP  = $self->APP;
  my $DB   = $self->DB;

  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Must be logged in' }];
  }

  # Parse request body
  my $postdata = $REQUEST->POSTDATA;
  # do NOT decode_utf8 - decode_json expects UTF-8 bytes

  my $data;
  my $json_ok = eval {
    $data = JSON::decode_json($postdata);
    1;
  };
  unless ($json_ok && $data) {
    return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
  }

  my $node_id = $self->as_id($data->{node_id});
  my $member_id = $self->as_id($data->{member_id});

  unless ($node_id && $member_id) {
    return [$self->HTTP_OK, { success => 0, error => 'node_id and member_id are required' }];
  }

  # Get the category node
  my $category = $APP->node_by_id($node_id);
  unless ($category) {
    return [$self->HTTP_OK, { success => 0, error => 'Category not found' }];
  }

  # Verify it's actually a category
  my $node_type = $category->NODEDATA->{type}{title} || '';
  unless ($node_type eq 'category') {
    return [$self->HTTP_OK, { success => 0, error => 'Node is not a category' }];
  }

  # Check permissions - editors can manage any category, owners can manage non-public
  my $guest_user_id = $self->CONF->guest_user;
  my $is_public = $category->NODEDATA->{author_user} == $guest_user_id;
  my $can_manage = 0;

  if ($user->is_editor) {
    $can_manage = 1;
  }
  elsif (!$is_public && $category->NODEDATA->{author_user} == $user->node_id) {
    $can_manage = 1;
  }
  elsif (!$is_public) {
    # Check usergroup membership
    foreach my $ug (@{ $user->usergroup_memberships || [] }) {
      if ($ug->node_id == $category->NODEDATA->{author_user}) {
        $can_manage = 1;
        last;
      }
    }
  }

  unless ($can_manage) {
    return [$self->HTTP_OK, { success => 0, error => 'You cannot manage members of this category' }];
  }

  # Get the category linktype
  my $category_linktype = $DB->getNode('category', 'linktype');
  my $linktype_id = $category_linktype->{node_id};

  # Delete the link
  my $result = $DB->sqlDelete(
    'links',
    "from_node = $node_id AND to_node = $member_id AND linktype = $linktype_id"
  );

  if ($result) {
    return [$self->HTTP_OK, { success => 1, message => 'Member removed from category' }];
  }
  else {
    return [$self->HTTP_OK, { success => 0, error => 'Member not found in category' }];
  }
}

# GET /api/category/lookup_owner?name=X
# Looks up a user or usergroup by name (editors+ only)
sub lookup_owner {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $DB   = $self->DB;

  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Must be logged in' }];
  }
  unless ($user->is_editor) {
    return [$self->HTTP_OK, { success => 0, error => 'Only editors can lookup owners' }];
  }

  my $name = $REQUEST->cgi->param('name');
  unless ($name && length($name) > 0) {
    return [$self->HTTP_OK, { success => 0, error => 'name parameter is required' }];
  }

  # Try to find as user first
  my $found_node = $DB->getNode($name, 'user');

  # If not found as user, try usergroup
  unless ($found_node) {
    $found_node = $DB->getNode($name, 'usergroup');
  }

  if ($found_node) {
    return [$self->HTTP_OK, {
      success => 1,
      found => 1,
      node_id => $found_node->{node_id},
      title => $found_node->{title},
      type => $found_node->{type}{title} || ''
    }];
  }
  else {
    return [$self->HTTP_OK, { success => 1, found => 0 }];
  }
}

# GET /api/category/list?node_id=X
# Returns categories the user can add a node to
# Separated into "your_categories" and "public_categories"
sub list_categories {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $DB   = $self->DB;

  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Must be logged in' }];
  }

  unless ($self->APP->can_add_to_categories($user->NODEDATA)) {
    return [$self->HTTP_OK, { success => 0, error => 'You need to reach Level 2 to add to categories.' }];
  }

  my $target_node_id = $self->as_id(scalar $REQUEST->cgi->param('node_id'));

  my $guest_user_id = $self->CONF->guest_user;
  my $uid = $user->node_id;

  # Get all usergroups the user is in
  my $sql = "SELECT DISTINCT ug.node_id
    FROM node ug, nodegroup ng
    WHERE ng.nodegroup_id=ug.node_id AND ng.node_id=$uid";

  my $ds = $DB->{dbh}->prepare($sql);
  $ds->execute();

  my @user_group_ids = ($uid);
  while (my $n = $ds->fetchrow_hashref) {
    push @user_group_ids, $n->{node_id};
  }
  my $userGroupClause = join(',', @user_group_ids);

  # Get the category nodetype ID
  my $category_type = $DB->getNode('category', 'nodetype');
  my $category_type_id = $category_type->{node_id};

  # Get the category linktype for checking existing membership
  my $category_linktype = $DB->getNode('category', 'linktype');
  my $linktype_id = $category_linktype->{node_id};

  # Build exclusion clause if we have a target node
  my $exclude_clause = '';
  if ($target_node_id) {
    # Exclude categories that already contain this node
    $exclude_clause = "AND n.node_id NOT IN (
      SELECT from_node FROM links
      WHERE to_node = $target_node_id AND linktype = $linktype_id
    )";
  }

  # Get user's own categories and usergroup categories
  $sql = "SELECT n.node_id, n.title, n.author_user, u.title AS author_username
    FROM node n
    LEFT JOIN node u ON n.author_user = u.node_id
    WHERE n.author_user IN ($userGroupClause)
    AND n.type_nodetype = $category_type_id
    $exclude_clause
    ORDER BY n.title";

  $ds = $DB->{dbh}->prepare($sql);
  $ds->execute();

  my @your_categories = ();
  while (my $n = $ds->fetchrow_hashref) {
    push @your_categories, {
      node_id => $n->{node_id},
      title => $n->{title},
      author_user => $n->{author_user},
      author_username => $n->{author_username}
    };
  }

  # Get public categories (owned by Guest User)
  $sql = "SELECT n.node_id, n.title, n.author_user, u.title AS author_username
    FROM node n
    LEFT JOIN node u ON n.author_user = u.node_id
    WHERE n.author_user = $guest_user_id
    AND n.type_nodetype = $category_type_id
    $exclude_clause
    ORDER BY n.title";

  $ds = $DB->{dbh}->prepare($sql);
  $ds->execute();

  my @public_categories = ();
  while (my $n = $ds->fetchrow_hashref) {
    push @public_categories, {
      node_id => $n->{node_id},
      title => $n->{title},
      author_user => $n->{author_user},
      author_username => $n->{author_username}
    };
  }

  # For editors, also get all other categories (not owned by user or public)
  my @other_categories = ();
  if ($user->is_editor) {
    $sql = "SELECT n.node_id, n.title, n.author_user, u.title AS author_username
      FROM node n
      LEFT JOIN node u ON n.author_user = u.node_id
      WHERE n.author_user NOT IN ($userGroupClause)
      AND n.author_user != $guest_user_id
      AND n.type_nodetype = $category_type_id
      $exclude_clause
      ORDER BY n.title";

    $ds = $DB->{dbh}->prepare($sql);
    $ds->execute();

    while (my $n = $ds->fetchrow_hashref) {
      push @other_categories, {
        node_id => $n->{node_id},
        title => $n->{title},
        author_user => $n->{author_user},
        author_username => $n->{author_username}
      };
    }
  }

  return [$self->HTTP_OK, {
    success => 1,
    your_categories => \@your_categories,
    public_categories => \@public_categories,
    other_categories => \@other_categories,
    is_editor => $user->is_editor ? 1 : 0
  }];
}

# POST /api/category/add_member
# Adds a node to a category
sub add_member {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $APP  = $self->APP;
  my $DB   = $self->DB;

  if ($user->is_guest) {
    return [$self->HTTP_OK, { success => 0, error => 'Must be logged in' }];
  }

  # Parse request body
  my $postdata = $REQUEST->POSTDATA;
  # do NOT decode_utf8 - decode_json expects UTF-8 bytes

  my $data;
  my $json_ok = eval {
    $data = JSON::decode_json($postdata);
    1;
  };
  unless ($json_ok && $data) {
    return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
  }

  my $category_id = $self->as_id($data->{category_id});
  my $node_id = $self->as_id($data->{node_id});

  unless ($category_id && $node_id) {
    return [$self->HTTP_OK, { success => 0, error => 'category_id and node_id are required' }];
  }

  # Get the category node
  my $category = $APP->node_by_id($category_id);
  unless ($category) {
    return [$self->HTTP_OK, { success => 0, error => 'Category not found' }];
  }

  # Verify it's actually a category
  my $node_type = $category->NODEDATA->{type}{title} || '';
  unless ($node_type eq 'category') {
    return [$self->HTTP_OK, { success => 0, error => 'Node is not a category' }];
  }

  # Level 2 or an editor, then the category's own rule (one rule, #4872)
  unless ($APP->can_add_to_categories($user->NODEDATA)) {
    return [$self->HTTP_OK, { success => 0, error => 'You need to reach Level 2 to add to categories.' }];
  }
  unless ($APP->can_add_to_category($user->NODEDATA, $category->NODEDATA)) {
    return [$self->HTTP_OK, { success => 0, error => 'You cannot add to this category' }];
  }

  # Get the target node
  my $target_node = $APP->node_by_id($node_id);
  unless ($target_node) {
    return [$self->HTTP_OK, { success => 0, error => 'Target node not found' }];
  }

  # Get the category linktype
  my $category_linktype = $DB->getNode('category', 'linktype');
  my $linktype_id = $category_linktype->{node_id};

  # Check if already in category
  my $existing = $DB->sqlSelect(
    'from_node',
    'links',
    "from_node = $category_id AND to_node = $node_id AND linktype = $linktype_id"
  );

  if ($existing) {
    return [$self->HTTP_OK, { success => 0, error => 'Node is already in this category' }];
  }

  # Get the highest food value currently in the category (for ordering)
  my $max_food = $DB->sqlSelect(
    'MAX(food)',
    'links',
    "from_node = $category_id AND linktype = $linktype_id"
  ) || 0;

  # Insert the link
  my $result = $DB->sqlInsert(
    'links',
    {
      from_node => $category_id,
      to_node => $node_id,
      linktype => $linktype_id,
      food => $max_food + 10
    }
  );

  if ($result) {
    return [$self->HTTP_OK, {
      success => 1,
      message => 'Node added to category',
      category_title => $category->title
    }];
  }
  else {
    return [$self->HTTP_OK, { success => 0, error => 'Failed to add node to category' }];
  }
}

# GET /api/category/node_categories?node_id=X
# Returns categories that contain this node, with permission info for removal
# and prev/next navigation within each category
sub node_categories {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  my $DB   = $self->DB;

  # Guest users can see categories but not remove
  my $is_guest = $user->is_guest;
  my $uid = $is_guest ? 0 : $user->node_id;

  my $node_id = $self->as_id(scalar $REQUEST->cgi->param('node_id'));
  unless ($node_id) {
    return [$self->HTTP_OK, { success => 0, error => 'node_id is required' }];
  }

  my $guest_user_id = $self->CONF->guest_user;

  # Get usergroups the user is in (for permission checking)
  my @user_group_ids = ($uid);
  unless ($is_guest) {
    my $sql = "SELECT DISTINCT ug.node_id
      FROM node ug, nodegroup ng
      WHERE ng.nodegroup_id=ug.node_id AND ng.node_id=$uid";

    my $ds = $DB->{dbh}->prepare($sql);
    $ds->execute();

    while (my $n = $ds->fetchrow_hashref) {
      push @user_group_ids, $n->{node_id};
    }
  }

  # Get the category linktype
  my $category_linktype = $DB->getNode('category', 'linktype');
  my $linktype_id = $category_linktype->{node_id};

  # Get all categories containing this node
  my $sql = "SELECT c.node_id, c.title, c.author_user, u.title AS author_username
    FROM links l
    JOIN node c ON l.from_node = c.node_id
    LEFT JOIN node u ON c.author_user = u.node_id
    WHERE l.to_node = $node_id AND l.linktype = $linktype_id
    ORDER BY c.title";

  my $ds = $DB->{dbh}->prepare($sql);
  $ds->execute();

  my @categories = ();
  while (my $row = $ds->fetchrow_hashref) {
    my $is_public = $row->{author_user} == $guest_user_id;

    # Determine if user can remove from this category
    my $can_remove = 0;
    unless ($is_guest) {
      if ($user->is_editor) {
        $can_remove = 1;
      }
      elsif (!$is_public) {
        # Check if user owns or is in the owning usergroup
        foreach my $gid (@user_group_ids) {
          if ($gid == $row->{author_user}) {
            $can_remove = 1;
            last;
          }
        }
      }
      # Public categories: no one can remove (anyone can add, but removal is restricted)
    }

    # Get prev/next navigation within this category
    my $nav = $self->_get_category_navigation($row->{node_id}, $node_id, $linktype_id);

    push @categories, {
      node_id => $row->{node_id},
      title => $row->{title},
      author_user => $row->{author_user},
      author_username => $row->{author_username},
      is_public => $is_public ? 1 : 0,
      can_remove => $can_remove,
      prev_node => $nav->{prev},
      next_node => $nav->{next},
      position => $nav->{position},
      total => $nav->{total}
    };
  }

  return [$self->HTTP_OK, {
    success => 1,
    categories => \@categories
  }];
}

# Internal helper: Get prev/next navigation for a node within a category
# Returns { prev => { node_id, title, type } or undef, next => { ... } or undef, position, total }
sub _get_category_navigation {
  my ($self, $category_id, $node_id, $linktype_id) = @_;
  my $DB = $self->DB;

  # Get all members of this category ordered by food value
  my $sql = "SELECT l.to_node, n.title, nt.title AS node_type
    FROM links l
    JOIN node n ON l.to_node = n.node_id
    JOIN node nt ON n.type_nodetype = nt.node_id
    WHERE l.from_node = ? AND l.linktype = ?
    ORDER BY l.food ASC, n.title ASC";

  my $ds = $DB->{dbh}->prepare($sql);
  $ds->execute($category_id, $linktype_id);

  my @members = ();
  my $current_idx = -1;
  my $idx = 0;

  while (my $row = $ds->fetchrow_hashref) {
    push @members, {
      node_id => $row->{to_node},
      title => $row->{title},
      type => $row->{node_type}
    };
    if ($row->{to_node} == $node_id) {
      $current_idx = $idx;
    }
    $idx++;
  }

  my $total = scalar @members;
  my $prev = undef;
  my $next = undef;

  if ($current_idx > 0) {
    $prev = $members[$current_idx - 1];
  }
  if ($current_idx >= 0 && $current_idx < $total - 1) {
    $next = $members[$current_idx + 1];
  }

  return {
    prev => $prev,
    next => $next,
    position => $current_idx + 1,  # 1-indexed for display
    total => $total
  };
}

# POST /api/category/create  { title, maintainer, doctext }
# Create a category with a chosen maintainer (the category's author_user / access
# owner) and description. Restores the behavior the legacy `category_create`
# maintenance hook provided via a POSTed `maintainer` form field -- the op=new ->
# /api/node/create migration dropped it, because the JSON API doesn't populate the
# global $query the hook reads, so every new category defaulted to creator-owned.
# Validation mirrors that hook: a maintainer must be the creator, "Any Noder"
# (guest), or a usergroup the creator belongs to. #4340.
## no critic (ProhibitBuiltinHomonyms)
sub create {
  my ($self, $REQUEST) = @_;

  my $user = $REQUEST->user;
  if ($user->is_guest) {
    return [$self->HTTP_UNAUTHORIZED, { success => 0, error => 'Must be logged in' }];
  }

  my $APP = $self->APP;
  my $DB  = $self->DB;

  my $data;
  my $ok = eval { $data = JSON::decode_json($REQUEST->POSTDATA // '{}'); 1 };
  unless ($ok && ref($data) eq 'HASH') {
    return [$self->HTTP_OK, { success => 0, error => 'Invalid request body' }];
  }

  my $title = defined $data->{title} ? $data->{title} : '';
  $title =~ s/^\s+|\s+$//g;
  unless (length $title) {
    return [$self->HTTP_BAD_REQUEST, { success => 0, error => 'title is required' }];
  }

  # Must be allowed to create a category at all.
  my $TYPE = $DB->getType('category');
  unless ($DB->canCreateNode($user->NODEDATA, $TYPE)) {
    return [$self->HTTP_FORBIDDEN, { success => 0, error => 'Permission denied' }];
  }

  if ($APP->is_node_forbidden($user)) {
    return [$self->HTTP_OK, { success => 0, error => 'You are forbidden from creating categories.' }];
  }

  # Same rule as adding to one (#4872): a category you can't add to would stay empty.
  unless ($APP->can_add_to_categories($user->NODEDATA)) {
    return [$self->HTTP_OK, { success => 0, error => 'You need to reach Level 2 to create categories.' }];
  }

  # Resolve + validate the maintainer (author_user). Default to the creator.
  my $guest_user_id = $self->CONF->guest_user;
  my $maint_id = $self->as_id($data->{maintainer}) || $user->node_id;
  my $MAINT      = $APP->node_by_id($maint_id);
  my $maint_type = $MAINT ? $MAINT->type->title : '';

  unless ($maint_type eq 'user' || $maint_type eq 'usergroup') {
    return [$self->HTTP_OK, { success => 0, error => 'Maintainer must be a user or usergroup' }];
  }
  if ($maint_type eq 'user'
      && $maint_id != $user->node_id && $maint_id != $guest_user_id) {
    return [$self->HTTP_FORBIDDEN, { success => 0,
      error => 'You can only create a category maintained by yourself or Any Noder' }];
  }
  if ($maint_type eq 'usergroup'
      && !$APP->inUsergroup($user->NODEDATA, $MAINT->NODEDATA)) {
    return [$self->HTTP_FORBIDDEN, { success => 0,
      error => 'You must belong to that usergroup to make it the maintainer' }];
  }

  my $doctext  = defined $data->{doctext} ? $data->{doctext} : '';
  my $nodename = $APP->cleanNodeName($title, 1);

  # Create with the maintainer + doctext set up front, and skip the create
  # maintenance hook (it would re-default author_user from the absent form param).
  my $node_id = $DB->insertNode($nodename, $TYPE, $user->node_id,
    { author_user => $maint_id, doctext => $doctext }, 1);

  unless ($node_id) {
    # Already exists -> return the existing id without modifying it (op=new behavior).
    $node_id = $DB->sqlSelect('node_id', 'node',
      'title=' . $DB->quote($nodename) . ' AND type_nodetype=' . $TYPE->{node_id});
    return [$self->HTTP_OK, { success => 1, node_id => int($node_id), existing => 1 }];
  }

  return [$self->HTTP_OK, {
    success    => 1,
    node_id    => int($node_id),
    maintainer => int($maint_id),
  }];
}

__PACKAGE__->meta->make_immutable;
1;
