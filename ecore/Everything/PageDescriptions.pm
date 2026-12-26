package Everything::PageDescriptions;

use strict;
use warnings;
use Readonly;

=head1 Everything::PageDescriptions

What search engines and link previews say about the main public pages, by title. Pages that
aren't here get the site's own description (Everything::Node::metadescription).

Keep each under about 160 characters, which is all a search result shows.

=cut

Readonly my %DESCRIPTIONS => (
    'cool archive' => q{Writeups that Everything2's members marked "cool", newest first: decades of picks from fiction, essays, poetry and fact.},
    'writeups by type' => q{Browse the newest writeups on Everything2 by type: essays, fiction, poetry, reviews, recipes, how-tos, dream logs and more.},
    'page of cool' => q{The latest writeups cooled by Everything2's members, along with the pages its editors have endorsed.},
    'editor endorsements' => q{Browse the pages each of Everything2's editors has picked out as worth reading.},
    'nodes of the year' => q{The best-loved writeups on Everything2, year by year.},
    'a year ago today' => q{What people were writing on Everything2 on this day in past years.},
    'news for noders. stuff that matters.' => q{Announcements and site news from the people who run Everything2.},
    'display categories' => q{Browse Everything2's categories: collections of related writing put together by its members.},
    q{everything's best users} => q{Everything2's most experienced and most prolific writers.},
    q{everything's biggest stars} => q{The members who have earned the most stars on Everything2.},
    'everything poll archive' => q{Questions put to Everything2's members over the years, and how they answered.},
    'log archive' => q{Day logs, dream logs and editor logs from Everything2, month by month.},
    'historical iron noder stats' => q{Results of past Iron Noder challenges, where writers try to publish 30 writeups in the 30 days of November.},
    'iron noder progress' => q{How this year's Iron Noders are doing in the challenge to publish 30 writeups in the 30 days of November.},
    'everything user search' => q{Look up everything a member of Everything2 has written.},
    'e2 full text search' => q{Search the full text of nearly half a million writeups on Everything2.},
    'e2 staff' => q{The editors and administrators who look after Everything2, and what they do.},
    'everything i ching' => q{Ask a question and cast an I Ching hexagram, with readings written by Everything2's members.},
    'the everything2 voting/experience system' => q{How voting, C!s, experience points and levels work on Everything2.},
    'e2 acceptable use policy' => q{The rules for using Everything2.},
    'sign up' => q{Join Everything2, a writing website about everything. Create a free account to publish your own work, vote and take part.},
);

# The description for a page's title, or undef
sub for_title {
    my ($title) = @_;
    return unless defined $title;
    return $DESCRIPTIONS{ lc $title };
}

1;
