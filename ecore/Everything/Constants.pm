package Everything::Constants;

use strict;
use warnings;

# What is the same on every site and never changes. What a site can set for itself goes in
# Everything::Configuration (Everything::Globals has the whole rule). Node ids count as the same
# everywhere because every site starts from production's nodes: db/fixtures and tools/seeds.pl keep their ids.

## no critic (ProhibitConstantPragma)
# Using constant pragma is appropriate for this constants-only module
#nodes
use constant GUEST_USER => 779713;

#dates
# Sentinel date replacing the legacy '0000-00-00 00:00:00' zero-date on
# NOT NULL date columns ahead of the MySQL 8.4 NO_ZERO_DATE migration (#4074).
# Value is E2's data-derived "birthday": the earliest real createtime on the
# site (CmdrTaco's node 321 at 1998-03-23 20:20:43). Midnight that day sorts
# cleanly before the first real node.
use constant ZERO_DATE_SENTINEL => '1998-03-23 00:00:00';

#nodelets
use constant NODELET_EPICENTER => 262;
use constant NODELET_MESSAGES => 2044453;
use constant NODELET_CHATTERBOX => 170070;
use constant NODELET_OTHERUSERS => 91;
use constant NODELET_NEWWRITEUPS => 263;
use constant NODELET_READTHIS => 1157024;
use constant NODELET_VITALS => 165437;
use constant NODELET_CURRENTUSERPOLL => 1689202;
use constant NODELET_SIGNIN => 2029388;
use constant NODELET_RECOMMENDEDREADING => 2027508;
use constant NODELET_FORREVIEW => 2068913;
use constant NODELET_MOSTWANTED => 1986723;
use constant NODELET_NOTIFICATIONS => 1930708;
use constant NODELET_USERGROUPWRITEUPS => 1924754;
use constant NODELET_NEWLOGS => 1923735;
use constant NODELET_NOTELET => 1290534;
use constant NODELET_RECENTNODES => 1322699;
use constant NODELET_STATISTICS => 838296;
use constant NODELET_EVERYTHINGDEVELOPER => 836984;
use constant NODELET_PERSONALLINKS => 174581;
use constant NODELET_RANDOMNODES => 457857;
use constant NODELET_QUICKREFERENCE => 2146276;
use constant NODELET_FAVORITENODERS => 1876005;
use constant NODELET_CATEGORIES => 1935779;
use constant NODELET_NEGLECTEDDRAFTS => 2051342;
use constant NODELET_MASTERCONTROL => 1687135;

1;
